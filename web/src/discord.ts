// Accesso con Discord: client pubblico con PKCE, nessun segreto (vedi `DiscordLogin.swift`).

import type { Credentials } from "./aws.js";
import type { LiveEndpoint } from "./live.js";
import type { Team } from "./teams.js";

const applicationID = "1580580273588797532";
const sessionKey = "discord-session";
const attemptKey = "discord-attempt";

export interface Session {
  accessToken: string;
  refreshToken: string;
  /** Millisecondi. */
  expiresAt: number;
}

export interface Lease extends Credentials {
  user: string;
  expiration: string;
  /** Dove ascoltare gli avvisi in tempo reale; assente se il server li ha spenti. */
  events?: LiveEndpoint;
  /** I team di chi entra; assente se il server non li conosce. */
  teams?: readonly Team[];
}

/** L'accesso non vale più: bisogna rifarlo. */
export class LoginAgain extends Error {
  constructor() {
    super("L’accesso Discord è scaduto: accedi di nuovo.");
  }
}

/** Ciò che serve dal browser; nei test si sostituisce. */
export interface Environment {
  origin: string;
  /** La sessione, che resta fra una visita e l'altra. */
  local: Pick<Storage, "getItem" | "setItem" | "removeItem">;
  /** Il tentativo di accesso in corso, solo per questa scheda. */
  tab: Pick<Storage, "getItem" | "setItem" | "removeItem">;
  fetch: typeof fetch;
  now: () => number;
  /** Esegue una cosa alla volta fra tutte le schede: il token di rinnovo si usa una volta sola. */
  exclusive: <T>(work: () => Promise<T>) => Promise<T>;
}

const base64URL = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
const random = () => base64URL(crypto.getRandomValues(new Uint8Array(32)));

export async function challenge(verifier: string): Promise<string> {
  return base64URL(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier))));
}

export class Account {
  private lease: Lease | undefined;

  constructor(private readonly env: Environment) {}

  private get redirectURI() {
    return `${this.env.origin}/`;
  }

  get session(): Session | undefined {
    try {
      const value = JSON.parse(this.env.local.getItem(sessionKey) ?? "null");
      const valid = typeof value?.accessToken === "string" && typeof value.refreshToken === "string"
        && typeof value.expiresAt === "number";
      return valid ? value : undefined;
    } catch {
      return undefined;
    }
  }

  /** L'indirizzo di Discord da aprire per accedere. */
  async authorizationURL(): Promise<string> {
    const attempt = { state: random(), verifier: random() };
    this.env.tab.setItem(attemptKey, JSON.stringify(attempt));
    return `https://discord.com/oauth2/authorize?${new URLSearchParams({
      response_type: "code",
      client_id: applicationID,
      redirect_uri: this.redirectURI,
      scope: "identify",
      state: attempt.state,
      code_challenge: await challenge(attempt.verifier),
      code_challenge_method: "S256",
    })}`;
  }

  /** Completa l'accesso con la query dell'indirizzo di ritorno, solo se risponde al tentativo di questa scheda. */
  async finish(query: URLSearchParams): Promise<void> {
    const attempt = JSON.parse(this.env.tab.getItem(attemptKey) ?? "null");
    this.env.tab.removeItem(attemptKey);
    if (!attempt || query.get("state") !== attempt.state) {
      throw new Error("Accesso non completato: risposta non riconosciuta. Riprova.");
    }
    const code = query.get("code");
    if (!code) {
      const denied = query.get("error") === "access_denied";
      throw new Error(`Accesso non completato: ${denied ? "autorizzazione negata" : "manca il codice"}.`);
    }
    await this.token({
      grant_type: "authorization_code", code, redirect_uri: this.redirectURI, code_verifier: attempt.verifier,
    });
  }

  /** Dimentica la sessione su questo browser. Il token non si revoca: scollegherebbe tutti i dispositivi. */
  signOut() {
    this.lease = undefined;
    this.env.local.removeItem(sessionKey);
  }

  /** Credenziali AWS valide, tenute solo in memoria. */
  async credentials(): Promise<Lease> {
    // Prima la sessione: se un'altra scheda è uscita dall'account, le credenziali di questa non valgono più.
    const session = this.session;
    if (!session) throw new LoginAgain();
    if (this.lease && Date.parse(this.lease.expiration) > this.env.now() + 5 * 60_000) return this.lease;
    let current = session.expiresAt <= this.env.now() + 60 * 60_000 ? await this.refresh(session) : session;
    let response = await this.borrow(current);
    if (response.status === 401 && current === session) {
      // Può essere stato revocato prima della scadenza: si prova a rinnovarlo una volta.
      current = await this.refresh(session);
      response = await this.borrow(current);
    }
    if (response.status === 401) throw new LoginAgain();
    const body: any = await response.json().catch(() => ({}));
    if (!response.ok) {
      throw new Error(body.message ?? `Il servizio di accesso non risponde (HTTP ${response.status}).`);
    }
    return (this.lease = body as Lease);
  }

  /** Il token Discord, per i servizi che controllano chi sei (PSO). Con `renew` ne chiede uno nuovo. */
  async accessToken(renew = false): Promise<string> {
    const session = this.session;
    if (!session) throw new LoginAgain();
    return (renew || session.expiresAt <= this.env.now() + 60_000 ? await this.refresh(session) : session).accessToken;
  }

  private borrow(session: Session) {
    return this.env.fetch("/broker", {
      method: "POST",
      headers: { Authorization: `Bearer ${session.accessToken}` },
      signal: AbortSignal.timeout(20_000),
    });
  }

  private refresh(old: Session): Promise<Session> {
    return this.env.exclusive(async () => {
      // Un'altra scheda può averlo già rinnovato mentre si aspettava.
      const saved = this.session;
      if (!saved) throw new LoginAgain();
      if (saved.refreshToken !== old.refreshToken) return saved;
      return this.token({ grant_type: "refresh_token", refresh_token: saved.refreshToken });
    });
  }

  private async token(fields: Record<string, string>): Promise<Session> {
    const response = await this.env.fetch("https://discord.com/api/oauth2/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ client_id: applicationID, ...fields }).toString(),
      signal: AbortSignal.timeout(20_000),
    });
    const body: any = await response.json().catch(() => ({}));
    if (!response.ok) {
      if (body.error === "invalid_grant") throw new LoginAgain();
      throw new Error(`Discord ha rifiutato la richiesta (${body.error ?? `HTTP ${response.status}`}).`);
    }
    const session: Session = {
      accessToken: body.access_token,
      refreshToken: body.refresh_token,
      expiresAt: this.env.now() + body.expires_in * 1000,
    };
    // Discord cambia anche il token di rinnovo: la sessione nuova va sempre salvata.
    this.env.local.setItem(sessionKey, JSON.stringify(session));
    return session;
  }
}
