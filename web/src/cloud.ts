// Quando sincronizzare, e com'è andata (vedi `CloudSync.swift`).

import { LoginAgain } from "./discord.js";
import { Unreachable } from "./network.js";
import { SyncRejected } from "./sync.js";

/** `offline`: manca la rete, e non c'è niente da correggere. */
export type CloudState = "idle" | "syncing" | "offline" | "error" | "login";

export class Cloud {
  state: CloudState = "idle";
  message = "";
  /** Millisecondi dell'ultima sincronizzazione riuscita. */
  lastSync: number | undefined;
  /** Collegato agli avvisi in tempo reale: le modifiche fatte altrove arrivano da sole. */
  live = false;
  onChange: () => void = () => {};
  private timer: ReturnType<typeof setTimeout> | undefined;
  private running: Promise<void> | undefined;
  private again = false;

  /** Dopo una modifica si aspetta un momento, per non scrivere a ogni clic. */
  constructor(private readonly work: () => Promise<void>, private readonly delay = 3000) {}

  schedule() {
    clearTimeout(this.timer);
    this.timer = setTimeout(() => void this.sync(), this.delay);
  }

  /** Non fallisce mai: l'esito è in `state`. Chiamata mentre lavora, fa un altro giro alla fine. */
  sync(): Promise<void> {
    clearTimeout(this.timer);
    if (this.running) this.again = true;
    return this.running ??= this.run().finally(() => { this.running = undefined; });
  }

  private async run() {
    do {
      this.again = false;
      this.set("syncing");
      try {
        await this.work();
        this.lastSync = Date.now();
        this.set("idle");
      } catch (error) {
        this.set(error instanceof LoginAgain ? "login" : error instanceof Unreachable ? "offline" : "error", error instanceof Error ? error.message : String(error));
        // Un mazzo rifiutato non riguarda gli altri: ciò che è cambiato intanto si sincronizza lo stesso.
        if (!(error instanceof SyncRejected)) return;
      }
    } while (this.again);
  }

  private set(state: CloudState, message = "") {
    [this.state, this.message] = [state, message];
    this.onChange();
  }
}
