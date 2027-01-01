// Gli avvisi in tempo reale di AppSync Events (vedi `LiveUpdates.swift`): dicono che cosa è cambiato in tabella, poi ci si
// sincronizza come sempre.

import { sign, type Credentials } from "./aws.js";

export interface LiveEndpoint {
  /** L'indirizzo che si firma. */
  host: string;
  /** Quello a cui ci si collega. */
  realtime: string;
}

/** Un elemento cambiato: `id` è la chiave in tabella (mazzo, o `<mazzo>#v#<versione>`). */
export interface LiveChange { id: string; ver: number }

/** Vuoto: il segno di vita del server, e ciò che non conosciamo. */
export type LiveMessage =
  { connected?: number; subscribed?: string; refused?: string; changes?: LiveChange[] };

export function parseLive(text: string): LiveMessage {
  let json: any;
  try { json = JSON.parse(text); } catch { return {}; }
  switch (json?.type) {
    case "connection_ack": {
      const limit = json.connectionTimeoutMs;
      return { connected: typeof limit === "number" && limit > 0 && limit < 86_400_000 ? limit : 300_000 };
    }
    case "subscribe_success": return typeof json.id === "string" ? { subscribed: json.id } : {};
    case "data": return { changes: changesIn(json.event) };
    case "connection_error": case "subscribe_error": case "error": {
      const kind = json.errors?.[0]?.errorType;
      return { refused: typeof kind === "string" ? kind : json.type };
    }
    default: return {};
  }
}

/** `event` è il testo pubblicato, da solo o in un elenco. Un avviso che non si legge resta un avviso: elenco vuoto. */
function changesIn(event: unknown): LiveChange[] {
  try {
    return (Array.isArray(event) ? event : [event]).flatMap((text) => {
      const { changes } = JSON.parse(text);
      if (!changes.every((c: any) => typeof c.id === "string" && Number.isInteger(c.ver))) throw new TypeError();
      return changes;
    });
  } catch {
    return [];
  }
}

export const liveChannels = (user: string) => [`/decks/${user}`, "/decks/shared"];

/** L'autorizzazione firmata: per collegarsi (senza canale) o per ascoltare un canale. */
export async function liveAuthorization(
  channel: string | null, { host }: LiveEndpoint, credentials: Credentials, date = new Date(),
): Promise<Record<string, string>> {
  const { "X-Amz-Date": stamp, ...headers } = await sign({
    method: "POST", url: `https://${host}/event`, body: JSON.stringify(channel === null ? {} : { channel }),
    headers: {
      accept: "application/json, text/javascript", "content-encoding": "amz-1.0",
      "content-type": "application/json; charset=UTF-8",
    },
  }, credentials, "eu-central-1", "appsync", date);
  return { ...headers, host, "x-amz-date": stamp! };
}

/** Da 1 secondo a 5 minuti, con una parte casuale. `chance` va da 0 a 1. */
export const retryDelay = (attempt: number, chance = Math.random()) =>
  Math.min(300, 2 ** Math.min(attempt, 20)) * (0.5 + chance / 2) * 1000;

/** Ciò che serve di un `WebSocket`. */
export type LiveSocket = Pick<WebSocket, "send" | "close" | "onopen" | "onmessage" | "onclose">;

export interface LiveEnvironment {
  /** Chi è entrato, con le sue credenziali; senza `events` il server ha spento gli avvisi. */
  open: () => Promise<{ user: string; credentials: Credentials; events?: LiveEndpoint }>;
  socket: (url: string, protocols: string[]) => LiveSocket;
  /** Collegati, o non più. Appena collegati bisogna sincronizzarsi: gli avvisi di prima sono persi. */
  onState: (live: boolean) => void;
  onChanges: (changes: LiveChange[]) => void;
  retry?: (attempt: number) => number;
}

export class Live {
  private socket: LiveSocket | undefined;
  private timer: ReturnType<typeof setTimeout> | undefined;
  /** Cambia a ogni avvio e a ogni fermata: ciò che era cominciato prima non vale più. */
  private turn = 0;
  private attempt = 0;
  private live = false;

  constructor(private readonly env: LiveEnvironment) {}

  /** Si collega, o riprova subito se il collegamento era caduto. */
  start() {
    if (this.live) return;
    this.stop();
    void this.connect(this.turn);
  }

  stop() {
    this.turn += 1;
    clearTimeout(this.timer);
    this.drop();
  }

  private drop() {
    const { socket } = this;
    this.socket = undefined;
    if (socket) {
      socket.onopen = socket.onmessage = socket.onclose = null;
      socket.close();
    }
    if (this.live) {
      this.live = false;
      this.env.onState(false);
    }
  }

  private async connect(turn: number) {
    let since: number | undefined;
    const again = () => {
      if (turn !== this.turn) return;
      clearTimeout(this.timer);
      this.drop();
      if (since !== undefined && Date.now() - since > 60_000) this.attempt = 0;
      this.timer = setTimeout(() => void this.connect(turn), (this.env.retry ?? retryDelay)(this.attempt));
      this.attempt += 1;
    };
    /** Se il server tace troppo a lungo il collegamento è caduto, anche se il browser non lo sa. */
    const expect = (time: number) => {
      clearTimeout(this.timer);
      this.timer = setTimeout(again, time);
    };
    try {
      const { user, credentials, events } = await this.env.open();
      if (turn !== this.turn || !events) return;
      const header = btoa(JSON.stringify(await liveAuthorization(null, events, credentials)))
        .replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
      if (turn !== this.turn) return;
      const socket = this.env.socket(`wss://${events.realtime}/event/realtime`, [`header-${header}`, "aws-appsync-event-ws"]);
      this.socket = socket;
      const waiting = new Set(liveChannels(user).map((_, index) => `decks-${index}`));
      let limit = 30_000;
      expect(limit);
      const subscribe = async () => {
        for (const [index, channel] of liveChannels(user).entries()) {
          const authorization = await liveAuthorization(channel, events, credentials);
          if (this.socket !== socket) return;
          socket.send(JSON.stringify({ type: "subscribe", id: `decks-${index}`, channel, authorization }));
        }
      };
      socket.onopen = () => socket.send('{"type":"connection_init"}');
      socket.onclose = again;
      socket.onmessage = ({ data }) => {
        const message = parseLive(String(data));
        if (message.refused !== undefined) return again();
        if (message.connected !== undefined) {
          limit = message.connected;
          subscribe().catch(again);
        }
        expect(limit);
        if (message.subscribed !== undefined && waiting.delete(message.subscribed) && waiting.size === 0) {
          since = Date.now();
          this.live = true;
          this.env.onState(true);
        }
        if (message.changes) this.env.onChanges(message.changes);
      };
    } catch {
      // Senza rete o con l'accesso scaduto: lo dice già la sincronizzazione.
      again();
    }
  }
}
