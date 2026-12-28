// Le finestre di Play Sorcery Online: caricamento di un mazzo, a mano o su un account collegato, e importazione (vedi
// `PSOViews.swift` e `PublishSheet`).

import type { Catalog } from "./catalog.js";
import type { Deck } from "./deck.js";
import { newDeck } from "./deck.js";
import type { Library } from "./library.js";
import {
  actionFor, adopting, isWritable, linkCandidates, linkOf, listFingerprint, publish, publishText, setLink, statusOf, statusTexts,
  taking, type PSODeck,
} from "./pso.js";
import type { PSOAccount, PSOClient } from "./pso-client.js";
import { dialog, h, keepingFocus, type Child } from "./ui.js";
import { addingName, type Preferences } from "./view-logic.js";

export interface PSOHost {
  library: Library;
  catalog: Catalog;
  pso: PSOClient;
  preferences: Preferences;
  remember: () => void;
  copyList: (deck: Deck) => Promise<boolean>;
  open: (deckID: string) => void;
}

const message = (error: unknown) => (error instanceof Error ? error.message : "Qualcosa non ha funzionato.");
const button = (label: string, focus: string, click: () => void, more: { disabled?: boolean; class?: string; title?: string } = {}) =>
  h("button", { type: "button", "data-focus": focus, click, ...more }, label);
const warning = (text: string) => h("p", { class: "warning", role: "alert" }, text);

/** Gli account collegati sul nostro server, letti all'apertura di una finestra. */
class Accounts {
  /** Assente finché non è stato letto. */
  list: PSOAccount[] | undefined;
  failure = "";
  busy = false;

  constructor(private readonly pso: PSOClient, private readonly redraw: () => void, private readonly loaded: () => void) {}

  /** Esegue un'azione e poi rilegge l'elenco. */
  async run(action: () => Promise<unknown> = async () => {}) {
    if (this.busy) return;
    this.busy = true;
    this.failure = "";
    this.redraw();
    try {
      await action();
      this.list = await this.pso.accounts();
      this.loaded();
    } catch (error) {
      this.failure = message(error);
    }
    this.busy = false;
    this.redraw();
  }

  linkButton(label: string, deckID?: string) {
    return button(label, "link", () => this.run(() => this.pso.startLink(deckID)), { disabled: this.busy });
  }

  /** Collega e scollega, per chi ha già almeno un account. */
  manager(deckID?: string): Child[] {
    return [
      h("ul", { class: "backups" }, ...(this.list ?? []).map(({ id, name }) => h("li", {}, h("span", {}, name),
        h("button", {
          type: "button", "data-focus": `unlink ${id}`, "aria-label": `Scollega l’account ${name}`, disabled: this.busy,
          click: () => this.run(() => this.pso.unlink(id)),
        }, "Scollega")))),
      h("p", { class: "soft" }, "Si collega l’account con cui sei entrato su PSO in questo browser: per un secondo account, prima esci là da quello di adesso."),
      this.linkButton("Collega un account PSO…", deckID),
    ];
  }

  /** Ciò che si vede finché non c'è un account con cui lavorare. */
  waiting(deckID?: string): Child[] {
    if (this.failure && !this.list) return [warning(this.failure), button("Riprova", "retry", () => this.run())];
    if (!this.list) return [h("p", { class: "soft", role: "status" }, "Controllo gli account PSO…")];
    return [
      h("p", { class: "soft" }, "Collega un account PSO per caricare i mazzi con un clic."),
      this.linkButton("Collega account PSO…", deckID), this.failure ? warning(this.failure) : undefined,
    ];
  }
}

/** Una parte che si apre e si chiude, e resta com'è quando il contenuto si ridisegna. */
function foldable(title: string, open = false) {
  const inside = h("div", { class: "pso" });
  const node = h("details", open ? { open: true } : {}, h("summary", { "data-focus": `fold ${title}` }, title), inside) as HTMLDetailsElement;
  return { node, fill: (...children: Child[]) => inside.replaceChildren(...children.filter((child) => child !== undefined)) };
}

/** Il caricamento a mano, con le etichette spuntate da chi carica. */
function manualUpload(deck: Deck, host: PSOHost, copied: boolean, copy: () => void, redraw: () => void): Child[] {
  const { library, catalog, preferences, remember } = host;
  const current = listFingerprint(deck, catalog);
  const saved = (label: string) => (Object.hasOwn(deck.published, label) ? deck.published[label] : undefined);
  const labels = [...new Set([...preferences.labels, ...Object.keys(deck.published)])];
  const keep = (names: readonly string[]) => { preferences.labels = names; remember(); redraw(); };
  const field = h("input", { autocomplete: "off", "aria-label": "Nome dell’etichetta", placeholder: "Per esempio il nome dell’account", "data-focus": "label" }) as HTMLInputElement;
  return [
    h("ol", {}, h("li", {}, "Copia la lista."), h("li", {}, "Su PSO apri Decks, poi Import a deck, e incolla."),
      h("li", {}, "Se usi più account ripeti per ognuno, e spunta quelli fatti.")),
    h("div", { class: "commands" }, button(copied ? "Lista copiata" : "Copia lista", "copy", copy, { class: "primary" }),
      h("a", { href: "https://playsorcery.online/decks", target: "_blank", rel: "noopener noreferrer" }, "Apri PSO")),
    labels.length ? h("ul", { class: "backups" }, ...labels.map((label) => {
      const box = h("input", { type: "checkbox", "data-focus": `label ${label}` }) as HTMLInputElement;
      box.checked = saved(label) === current;
      box.addEventListener("change", () => {
        // Se il browser non riesce a salvare, la spunta torna com'era.
        library.note(deck.id, (d) => publish(d, label, box.checked ? current : undefined)).catch(redraw);
      });
      return h("li", {}, h("label", { class: "check" }, box, h("span", {}, label)),
        h("span", { class: "soft" }, publishText(saved(label), current)),
        saved(label) === undefined ? h("button", {
          type: "button", "aria-label": `Togli l’etichetta ${label}`, "data-focus": `forget ${label}`,
          click: () => keep(preferences.labels.filter((name) => name !== label)),
        }, "Togli") : undefined);
    })) : undefined,
    h("form", {
      class: "commands add-label", submit: (event: Event) => {
        event.preventDefault();
        if (field.value.trim()) keep(addingName(field.value, preferences.labels));
        else field.focus();
      },
    }, field, h("button", { "data-focus": "add label" }, "Aggiungi etichetta")),
  ];
}

/** Apre la finestra; la funzione restituita la aggiorna, e non fa nulla se è chiusa. */
export function openPublish(deckID: string, host: PSOHost): () => void {
  const { library, catalog, pso } = host;
  const box = h("div", { class: "pso" });
  const main = h("div", { class: "pso" });
  const manual = foldable("Caricamento manuale");
  const manage = foldable("Account collegati");
  let shut = () => {};
  let copied: Deck | undefined;
  /** Account → i suoi mazzi su PSO; assente finché non sono stati letti. */
  const remote = new Map<string, PSODeck[]>();
  const failures = new Map<string, string>();
  const busy = new Set<string>();

  const accounts = new Accounts(pso, update, () => {
    if (accounts.list?.length === 0) manual.node.open = true;
    for (const { id } of accounts.list ?? []) if (!remote.has(id)) void run(id);
  });

  /** Esegue l'azione e poi rilegge i mazzi dell'account. */
  async function run(account: string, action: () => Promise<unknown> = async () => {}) {
    if (busy.has(account)) return;
    busy.add(account);
    failures.delete(account);
    update();
    try { await action(); } catch (error) { failures.set(account, message(error)); }
    try {
      remote.set(account, await pso.decks(account));
    } catch (error) {
      remote.delete(account);
      failures.set(account, message(error));
    }
    busy.delete(account);
    update();
  }

  const push = (deck: Deck, account: string, overwrite = false) => run(account, async () => {
    const result = await pso.push(deck, account, catalog, overwrite);
    // Altrimenti si rilegge l'elenco: lo stato dirà cosa fare.
    if (typeof result === "object") await library.note(deck.id, (d) => setLink(d, account, result.link));
  });
  const upload = (deck: Deck, account: string) => run(account, async () => {
    const link = await pso.upload(deck, account, catalog);
    await library.note(deck.id, (d) => setLink(d, account, link));
  });
  const adopt = (deck: Deck, account: string, id: string) => run(account, async () => {
    const found = await pso.deck(id, account);
    await library.note(deck.id, (d) => setLink(d, account, adopting(found, d, catalog)));
  });
  const take = (deck: Deck, account: string) => run(account, async () => {
    const found = await pso.deck(linkOf(deck, account)!.deckID, account);
    await library.edit([deck.id], (d) => taking(found, account, d, catalog));
  });

  function commands(deck: Deck, { id }: PSOAccount): Child[] {
    const decks = remote.get(id);
    if (busy.has(id)) return [h("span", { class: "soft", role: "status" }, "Un momento…")];
    if (!decks) return [button("Riprova", `retry ${id}`, () => run(id))];
    const status = statusOf(deck, id, decks, catalog);
    const buttons: Child[] = [];
    switch (actionFor(status)) {
      case "create": {
        const candidates = status === "notLinked" ? linkCandidates(deck, id, decks, library.decks) : [];
        if (candidates.length) {
          buttons.push(h("select", {
            "aria-label": "Collega a un mazzo che c’è già su PSO", "data-focus": `adopt ${id}`,
            change: (event: Event) => adopt(deck, id, (event.target as HTMLSelectElement).value),
          }, h("option", { value: "" }, "Collega a…"), ...candidates.map(({ id: value, title }) => h("option", { value }, title))));
        }
        buttons.push(button(status === "missing" ? "Carica di nuovo" : "Carica", `push ${id}`, () => upload(deck, id), { class: "primary" }));
        break;
      }
      case "update":
        buttons.push(button("Aggiorna", `push ${id}`, () => push(deck, id), { class: "primary" }));
        break;
      case "ask":
        buttons.push(button("Sovrascrivi PSO", `push ${id}`, () => push(deck, id, true)), button("Porta qui", `take ${id}`, () => take(deck, id),
          { title: "Sostituisce nome e carte con quelli di PSO. Maybeboard, tag e note restano; si può annullare." }));
    }
    if (linkOf(deck, id)) {
      buttons.push(button("Dimentica il collegamento", `unlink deck ${id}`, () => void library.note(deck.id, (d) => setLink(d, id, undefined))
        .catch((error) => { failures.set(id, message(error)); update(); })));
    }
    return buttons;
  }

  function row(deck: Deck, account: PSOAccount) {
    const decks = remote.get(account.id);
    const failure = failures.get(account.id);
    return h("li", { "aria-label": account.name }, h("div", {}, h("strong", {}, account.name),
      h("p", { class: "soft" }, decks ? statusTexts[statusOf(deck, account.id, decks, catalog)] : ""), failure ? warning(failure) : undefined),
    h("div", { class: "commands" }, ...commands(deck, account)));
  }

  function update() {
    if (!box.isConnected) return;
    const deck = library.deck(deckID);
    if (!deck) return shut();
    const list = accounts.list ?? [];
    keepingFocus(box, () => {
      const outdated = list.filter(({ id }) => remote.has(id) && actionFor(statusOf(deck, id, remote.get(id), catalog)) === "update");
      main.replaceChildren(...(list.length === 0 ? accounts.waiting(deckID) : [
        h("ul", { class: "backups" }, ...list.map((account) => row(deck, account))),
        outdated.length > 1 ? h("div", {}, button("Aggiorna tutti", "all", () => outdated.forEach(({ id }) => void push(deck, id)),
          { disabled: busy.size > 0 })) : undefined,
        accounts.failure ? warning(accounts.failure) : undefined,
      ]).filter((child) => child !== undefined));
      manage.node.hidden = list.length === 0;
      manage.fill(...accounts.manager(deckID));
      // Chi sta scrivendo un'etichetta non perde ciò che ha scritto.
      const typed = manual.node.querySelector<HTMLInputElement>(".add-label input")?.value ?? "";
      const added = host.preferences.labels.includes(typed.trim());
      manual.fill(...manualUpload(deck, host, copied?.entries === deck.entries, async () => {
        if (await host.copyList(deck)) { copied = deck; update(); }
      }, update));
      manual.node.querySelector<HTMLInputElement>(".add-label input")!.value = added ? "" : typed;
    });
  }

  dialog("Carica su Play Sorcery Online", (close) => {
    shut = close;
    box.append(main, manual.node, manage.node);
    return [box, h("div", { class: "actions" }, h("button", { type: "button", click: close }, "Chiudi"))];
  }, "wide-dialog");
  void accounts.run();
  return update;
}

/** Porta qui un mazzo da un account collegato. */
export function openPSOImport(host: PSOHost) {
  const { library, catalog, pso } = host;
  const box = h("div", { class: "pso" });
  const main = h("div", { class: "pso" });
  const manage = foldable("Account collegati");
  let shut = () => {};
  let account: string | undefined;
  let decks: PSODeck[] | undefined;
  let failure = "";
  let busy = false;

  const accounts = new Accounts(pso, update, () => {
    const list = accounts.list ?? [];
    if (!list.some(({ id }) => id === account)) void choose(list[0]?.id);
  });

  async function choose(id: string | undefined) {
    account = id;
    decks = undefined;
    failure = "";
    update();
    if (id === undefined) return;
    try {
      const found = await pso.decks(id);
      if (account === id) decks = found;
    } catch (error) {
      if (account === id) failure = message(error);
    }
    update();
  }

  async function take(id: string, from: string) {
    if (busy) return;
    busy = true;
    failure = "";
    update();
    try {
      const found = await pso.deck(id, from);
      const deck = await library.insert(taking(found, from, newDeck(found.title), catalog));
      if (box.isConnected) {
        shut();
        host.open(deck.id);
      }
    } catch (error) {
      failure = message(error);
    }
    busy = false;
    update();
  }

  const row = (item: PSODeck, from: string) => h("li", {},
    h("div", {}, h("span", {}, item.title), isWritable(item) ? undefined : h("p", { class: "soft" }, "Sola lettura")),
    library.decks.some((deck) => linkOf(deck, from)?.deckID === item.id) ? h("span", { class: "soft" }, "Già qui")
      : h("button", {
        type: "button", "data-focus": `take ${item.id}`, "aria-label": `Importa ${item.title}`, disabled: busy, click: () => take(item.id, from),
      }, "Importa"));

  function update() {
    if (!box.isConnected) return;
    const list = accounts.list ?? [];
    keepingFocus(box, () => {
      const from = account;
      main.replaceChildren(...(list.length === 0 || from === undefined ? accounts.waiting() : [
        h("label", {}, "Account", h("select", {
          "data-focus": "account", change: (event: Event) => choose((event.target as HTMLSelectElement).value),
        }, ...list.map(({ id, name }) => h("option", { value: id, selected: id === from }, name)))),
        failure ? warning(failure) : undefined,
        decks === undefined
          ? (failure ? button("Riprova", "retry", () => choose(from)) : h("p", { class: "soft", role: "status" }, "Leggo i mazzi…"))
          : decks.length === 0 ? h("p", { class: "soft" }, "Su questo account non ci sono mazzi.")
          : h("ul", { class: "backups" }, ...decks.map((item) => row(item, from))),
        accounts.failure ? warning(accounts.failure) : undefined,
      ]).filter((child) => child !== undefined));
      manage.node.hidden = list.length === 0;
      manage.fill(...accounts.manager());
    });
  }

  dialog("Importa da Play Sorcery Online", (close) => {
    shut = close;
    box.append(main, manage.node);
    return [box, h("div", { class: "actions" }, h("button", { type: "button", click: close }, "Chiudi"))];
  }, "wide-dialog");
  void accounts.run();
}
