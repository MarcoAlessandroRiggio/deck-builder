// La vita della pagina dopo l'accesso: apre la libreria, la tiene allineata e mostra i mazzi.

import { start } from "./app.js";
import { loadCatalog } from "./cards-cache.js";
import { Cloud } from "./cloud.js";
import { LoginAgain } from "./discord.js";
import type { PSOClient } from "./pso-client.js";
import { openStore } from "./idb.js";
import { Live, type LiveEnvironment } from "./live.js";
import { Library, OwnerChanged, type Table } from "./library.js";
import type { Team } from "./teams.js";
import { showMessage } from "./ui.js";

export interface Session {
  root: HTMLElement;
  /** Nome dell'archivio, dei blocchi e del canale fra le schede. */
  name: string;
  /** Chi è entrato e la sua tabella; fallisce con `LoginAgain` se l'accesso non vale più. */
  open: () => Promise<{ user: string; table: Table; teams?: readonly Team[] }>;
  /** Gli avvisi in tempo reale. */
  live: Pick<LiveEnvironment, "open" | "socket">;
  pso: PSOClient;
  /** Si torna da PSO con questa query. */
  linking?: URLSearchParams;
  /** Dimentica l'accesso su questo browser. */
  forget: () => void;
  signIn: () => void;
  askToSignIn: () => void;
  fail: (error: unknown) => void;
}

const shortName = (user: string) => user.replace(/^deckbuilder-/, "");

/** `entered`: si torna ora dall'accesso, quindi prima di mostrare i mazzi si controlla di chi sono. */
export async function run({ root, name, open, live: connection, pso, linking, forget, signIn, askToSignIn, fail }: Session, entered: boolean) {
  showMessage(root, "Deck Builder", "Carico i mazzi…");
  const channel = new BroadcastChannel(name);
  const library = new Library({
    store: await openStore(name), now: Date.now, announce: () => channel.postMessage("changed"),
    exclusive: <T>(lock: string, work: () => Promise<T>) => navigator.locks.request(`${name} ${lock}`, work) as Promise<T>,
  });
  const [catalog] = await Promise.all([loadCatalog(), library.reload()]);

  let stop: (() => void) | undefined;
  /** C'è una domanda sullo schermo, a cui si risponde prima di mostrare i mazzi. */
  let asking = false;
  const cloud = new Cloud(async () => {
    try {
      await library.sync(open);
    } catch (error) {
      if (error instanceof OwnerChanged) askOwner(error);
      throw error;
    }
  });

  const live = new Live({
    ...connection,
    onState: (connected) => {
      cloud.live = connected;
      cloud.onChange();
      if (connected) void cloud.sync();
    },
    // Di solito un avviso già noto è di ciò che ha scritto questo browser.
    onChanges: (changes) => {
      if (changes.length === 0 || !changes.every((change) => library.knows(change))) void cloud.sync();
    },
  });

  const signOut = async () => {
    live.stop();
    stop?.();
    showMessage(root, "Deck Builder", "Esco…");
    await library.wipe(forget);
    channel.postMessage("left");
    askToSignIn();
  };

  function askOwner({ previous, user }: OwnerChanged) {
    live.stop();
    stop?.();
    stop = undefined;
    asking = true;
    const [before, now] = [shortName(previous), shortName(user)];
    const then = (work: () => Promise<void>) => () => { work().then(begin).catch(fail); };
    showMessage(root, `I mazzi in questo browser sono di ${before}`,
      `Sei entrato come ${now}. Scegli cosa farne: ${library.pending === 0 ? "sono tutti sincronizzati nell’account di "
        + `${before}, e togliendoli da qui restano là.` : `alcune modifiche di ${before} non sono ancora `
        + "sincronizzate, e togliendoli da qui andrebbero perse."} Si cancellano anche le copie di «Recupera mazzo».`,
      [`Togli i mazzi di ${before} da qui`, then(() => library.wipe())],
      [`Copia i mazzi nell’account di ${now}`, then(() => library.adopt(user))],
      ["Annulla l’accesso", () => { forget(); askToSignIn(); }]);
  }

  /** Con i mazzi già nel browser si mostrano subito e si allineano intanto; altrimenti prima si scaricano. */
  async function begin() {
    asking = false;
    if (library.owner === undefined || entered) {
      showMessage(root, "Deck Builder", "Carico i mazzi…");
      await cloud.sync();
      if (asking) return;
      if (library.owner === undefined) {
        if (cloud.state === "login") throw new LoginAgain();
        throw new Error(cloud.message);
      }
    }
    entered = false;
    stop = start(root, { library, cloud, catalog, pso, linking, signOut, signIn });
    linking = undefined;
    if (cloud.lastSync === undefined) void cloud.sync();
    if (document.visibilityState === "visible") live.start();
  }

  channel.onmessage = ({ data }) => {
    if (data === "left") location.reload();
    else void library.reload().catch(() => {});
  };
  const resume = () => {
    // Una scheda nascosta non ascolta: si allinea quando torna in vista.
    if (stop && document.visibilityState === "visible") live.start();
    else live.stop();
    const recent = cloud.lastSync !== undefined && Date.now() - cloud.lastSync < 30_000;
    const wanted = !recent || library.pending > 0 || cloud.state === "offline";
    if (stop && document.visibilityState === "visible" && wanted) void cloud.sync();
  };
  document.addEventListener("visibilitychange", resume);
  addEventListener("online", resume);
  await begin();
}
