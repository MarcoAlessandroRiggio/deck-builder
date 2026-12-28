// Le richieste al nostro server, che le inoltra a Play Sorcery Online (vedi `PSOClient.swift`): passano da `/pso`, sullo
// stesso indirizzo del sito. Client secret e token di PSO restano là; da qui parte solo il token Discord.

import type { Catalog } from "./catalog.js";
import type { Deck, PSOLink } from "./deck.js";
import { LoginAgain } from "./discord.js";
import { bodyFor, isWritable, linkOf, matchesRemote, PSOError, synced, type PSODeck, type PSODeckBody } from "./pso.js";

export interface PSOAccount {
  /** L'ID Discord con cui si accede a PSO. */
  id: string;
  name: string;
}

export interface PSOEnvironment {
  fetch: typeof fetch;
  /** Il token Discord; con `true` va rinnovato perché il server lo ha rifiutato. */
  token: (renew: boolean) => Promise<string>;
  /** Il collegamento in corso, solo per questa scheda. */
  tab: Pick<Storage, "getItem" | "setItem" | "removeItem">;
  /** Apre la pagina di PSO al posto del sito. */
  go: (url: string) => void;
}

/** Com'è andato un caricamento: `choose` se su PSO è cambiato, `missing` se là non c'è più. */
export type Push = { link: PSOLink } | "choose" | "missing";

const attemptKey = "pso-attempt";
const host = "playsorcery.online";
const unreadable = () => new PSOError("server", "Risposta di PSO non riconosciuta: riprova.");

/** Un indirizzo che non sia di PSO (server compromesso o risposta sbagliata) non si apre. */
export function isAuthorizationPage(address: string): boolean {
  if (!URL.canParse(address)) return false;
  const { protocol, hostname, port, username } = new URL(address);
  return protocol === "https:" && port === "" && username === "" && (hostname === host || hostname.endsWith(`.${host}`));
}

/** Un identificativo preso da una risposta o da un mazzo scaricato: niente `/`, `..` o altro che porti altrove. */
export function segment(id: string): string {
  if (id && id !== "." && id !== ".." && id.length <= 128) {
    try { return encodeURIComponent(id); } catch { /* un carattere a metà: non è un identificativo */ }
  }
  throw new PSOError("server", "Identificativo PSO non valido.");
}

function readDeck(value: any): PSODeck {
  const text = (item: unknown) => item === undefined || item === null || typeof item === "string";
  const valid = [value?.id, value?.title, value?.kind, value?.revision].every((item) => typeof item === "string")
    && (value.cards === undefined || value.cards === null || (Array.isArray(value.cards) && value.cards.every((card: any) =>
      Number.isSafeInteger(card?.quantity) && [card.name, card.cardId, card.variantSlug, card.zone].every(text))));
  if (!valid) throw unreadable();
  const { id, title, kind, revision, editable, cards } = value;
  return {
    id, title, kind, revision, ...(typeof editable === "boolean" ? { editable } : {}),
    ...(cards ? {
      cards: cards.map(({ quantity, ...card }: any) => ({
        quantity, ...Object.fromEntries(["name", "cardId", "variantSlug", "zone"].filter((key) => card[key]).map((key) => [key, card[key]])),
      })),
    } : {}),
  };
}

function readAccount(value: any): PSOAccount {
  if (typeof value?.id !== "string" || typeof value.name !== "string") throw unreadable();
  return { id: value.id, name: value.name };
}

export class PSOClient {
  constructor(private readonly env: PSOEnvironment) {}

  // MARK: Account

  /** Va su PSO per autorizzare l'app; `deckID` è il mazzo da riaprire al ritorno. */
  async startLink(deckID?: string): Promise<void> {
    const { url } = await this.send("POST", "link");
    const state = typeof url === "string" && isAuthorizationPage(url) ? new URL(url).searchParams.get("state") : null;
    if (!state) throw new PSOError("server", "Il server ha indicato una pagina che non è di PSO: collegamento annullato.");
    this.env.tab.setItem(attemptKey, JSON.stringify({ state, deckID }));
    this.env.go(url);
  }

  /** Completa il collegamento con la query dell'indirizzo di ritorno, solo se risponde al tentativo di questa scheda. */
  async finishLink(query: URLSearchParams): Promise<{ account: PSOAccount; deckID: string | undefined }> {
    const attempt: { state: string; deckID?: string } | null = JSON.parse(this.env.tab.getItem(attemptKey) ?? "null");
    this.env.tab.removeItem(attemptKey);
    const code = query.get("code");
    if (!attempt || query.get("state") !== attempt.state) throw unreadable();
    if (query.has("error")) throw new PSOError("server", "Collegamento non autorizzato su PSO.");
    if (!code) throw unreadable();
    return { account: readAccount(await this.send("POST", "accounts", { code, state: attempt.state })), deckID: attempt.deckID };
  }

  async accounts(): Promise<PSOAccount[]> {
    return list((await this.send("GET", "accounts")).accounts).map(readAccount);
  }

  async unlink(account: string): Promise<void> {
    await this.send("DELETE", `accounts/${segment(account)}`);
  }

  // MARK: Mazzi

  async decks(account: string): Promise<PSODeck[]> {
    return list((await this.send("GET", `accounts/${segment(account)}/decks`)).decks).map(readDeck);
  }

  async deck(id: string, account: string): Promise<PSODeck> {
    return readDeck(await this.send("GET", `accounts/${segment(account)}/decks/${segment(id)}`));
  }

  /** Crea il mazzo sull'account, collegato o no. */
  async upload(deck: Deck, account: string, catalog: Catalog): Promise<PSOLink> {
    const body = bodyFor(deck, undefined, catalog);
    return synced(readDeck(await this.send("POST", `accounts/${segment(account)}/decks`, body)), deck, catalog);
  }

  /** Porta su PSO il mazzo. Senza `overwrite` non sovrascrive ciò che là è cambiato. */
  async push(deck: Deck, account: string, catalog: Catalog, overwrite = false): Promise<Push> {
    const link = linkOf(deck, account);
    if (!link) return { link: await this.upload(deck, account, catalog) };
    let current: PSODeck;
    try {
      current = await this.deck(link.deckID, account);
    } catch (error) {
      if (error instanceof PSOError && error.kind === "notFound") return "missing";
      throw error;
    }
    if (!isWritable(current)) throw new PSOError("server", "Su PSO questo mazzo non è modificabile.");
    if (!overwrite && current.revision !== link.revision) {
      return matchesRemote(current, deck, catalog) ? { link: synced(current, deck, catalog) } : "choose";
    }
    const body = bodyFor(deck, current, catalog);
    try {
      const saved = await this.send("PUT", `accounts/${segment(account)}/decks/${segment(current.id)}`, body, current.revision);
      return { link: synced(readDeck(saved), deck, catalog) };
    } catch (error) {
      if (error instanceof PSOError && error.kind === "conflict") return "choose";
      throw error;
    }
  }

  // MARK: Richieste

  private async send(method: string, path: string, body?: PSODeckBody | Record<string, string>, revision?: string): Promise<any> {
    for (let renew = false; ; renew = true) {
      const response = await this.env.fetch(`/pso/${path}`, {
        method,
        headers: {
          Authorization: `Bearer ${await this.env.token(renew)}`,
          ...(body ? { "Content-Type": "application/json" } : {}), ...(revision === undefined ? {} : { "If-Match": `"${revision}"` }),
        },
        ...(body ? { body: JSON.stringify(body) } : {}),
        signal: AbortSignal.timeout(30_000),
      });
      const answer: any = await response.json().catch(() => undefined);
      if (response.ok) {
        // Una pagina al posto dei dati: la richiesta non è arrivata al server.
        if (typeof answer !== "object" || answer === null) throw unreadable();
        return answer;
      }
      switch (response.status) {
        case 401:
          if (answer?.error === "relink") throw new PSOError("relink");
          // Il token Discord può essere stato revocato prima della scadenza: si rinnova una volta.
          if (renew) throw new LoginAgain();
          continue;
        case 404: throw new PSOError("notFound");
        case 409: throw new PSOError("conflict");
        case 429: throw new PSOError("server", "Troppe richieste a PSO: riprova fra un po’.");
        default:
          throw new PSOError("server", typeof answer?.message === "string" ? answer.message : `PSO non risponde (HTTP ${response.status}).`);
      }
    }
  }
}

function list(value: unknown): unknown[] {
  if (!Array.isArray(value)) throw unreadable();
  return value;
}
