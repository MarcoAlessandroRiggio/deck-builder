// La schermata.

import { AddPane } from "./add-pane.js";
import { details, picture, symbols } from "./card-parts.js";
import type { Catalog } from "./catalog.js";
import type { Cloud } from "./cloud.js";
import { move, removeEntries, room, setFolder } from "./deck-edit.js";
import { exportList, isCuriosaLink, parseList } from "./decklist.js";
import { entryID, total, zoneLabels, zones, type Deck, type Zone } from "./deck.js";
import type { Library } from "./library.js";
import { issues, moveTargets } from "./rules.js";
import { stepEntry } from "./search.js";
import { askText, below, confirmation, dialog, h, openMenu, toast, type Child, type MenuItem } from "./ui.js";
import { avatarGroups, deckGroups, folderMates, folderNames, type Item } from "./view-logic.js";

export interface Services {
  library: Library;
  cloud: Cloud;
  catalog: Catalog;
  signOut: () => Promise<void>;
  /** L'accesso è scaduto: si rifà, senza perdere ciò che c'è nel browser. */
  signIn: () => void;
}

const time = new Intl.DateTimeFormat("it", { hour: "2-digit", minute: "2-digit" });
const dateAndTime = new Intl.DateTimeFormat("it", { dateStyle: "medium", timeStyle: "short" });

/** Mostra i mazzi e li ridisegna quando cambiano. Restituisce la funzione che smette. */
export function start(root: HTMLElement, { library, cloud, catalog, signOut, signIn }: Services): () => void {
  let deckID: string | undefined;
  let deck: Deck | undefined;
  let selected: Item | undefined;
  let position = 0;
  let gallery = false;
  let zone: Zone = "spellbook";
  let previewOpen = false;
  /** La ricerca al posto dell'elenco, con il mazzo a lato. */
  let adding = false;

  const preview = h("aside", { class: "preview", "aria-label": "Carta" });
  const main = h("main");
  const layout = h("div", { class: "layout" }, main, preview);

  function drawPreview(item: Item | undefined) {
    const warnings = deck ? issues(deck, catalog) : [];
    preview.classList.toggle("open", previewOpen);
    preview.replaceChildren(
      h("button", { class: "narrow", click: closePreview }, "Torna al mazzo"),
      ...(item ? [...details(item.card, item.name), entryTools(item)] : []).filter((node) => node !== undefined),
      h("section", { class: "checks" }, h("h3", {}, "Controllo del mazzo"),
        ...(warnings.length ? warnings.map((w) => h("p", { class: "warning" }, w)) : [h("p", {}, "Nessun problema.")])),
    );
  }

  /** Copie, spostamenti e rimozione della carta nell'anteprima. */
  function entryTools(item: Item) {
    const { entry } = item;
    const step = (delta: number, label: string, focus: string, disabled = false) => h("button", {
      "aria-label": `${label} di ${item.name}`, "data-focus": focus, disabled, click: () => stepCopies(item, delta),
    }, delta > 0 ? "+" : "−");
    return h("div", { class: "entry-tools", role: "group", "aria-label": `${item.name}, ${zoneLabels[entry.zone]}` },
      entry.zone === "avatar" ? undefined : h("div", { class: "stepper" },
        step(-1, "Togli una copia", "tool less"), h("strong", {}, String(entry.count)),
        step(1, "Aggiungi una copia", "tool more", full(item)), h("span", { class: "soft" }, zoneLabels[entry.zone])),
      ...moveItems(item).map(({ label, run }) => h("button", { "data-focus": `tool ${label}`, click: run }, label)),
      h("button", { "data-focus": "tool remove", click: () => removeCard(item) }, "Rimuovi dal mazzo"));
  }

  function closePreview() {
    previewOpen = false;
    drawPreview(selected);
    root.querySelector<HTMLElement>('[aria-current="true"].card')?.focus();
  }

  function cardButton(item: Item, className: string, ...children: Child[]) {
    const same = selected?.entry.card === item.entry.card && selected.entry.zone === item.entry.zone;
    return h("button", {
      class: `card ${className}`,
      "data-focus": `card ${item.entry.zone}/${item.entry.card}`,
      "aria-current": same ? "true" : "false",
      contextmenu: context((at) => openMenu(item.name, at, entryItems(item))),
      keydown: (event: KeyboardEvent) => { if (event.key === "Delete") removeCard(item); },
      mouseenter: () => { if (!previewOpen) drawPreview(item); },
      mouseleave: () => { if (!previewOpen) drawPreview(selected); },
      click: (event: MouseEvent) => {
        selected = item;
        previewOpen = matchMedia("(max-width: 820px)").matches;
        root.querySelector('.card[aria-current="true"]')?.setAttribute("aria-current", "false");
        (event.currentTarget as HTMLElement).setAttribute("aria-current", "true");
        drawPreview(item);
        if (previewOpen) preview.querySelector("button")?.focus();
      },
    }, ...children);
  }

  function open(id: string) {
    deckID = id;
    selected = undefined;
    position = 0;
    previewOpen = false;
    adding = false;
    draw();
    scrollTo(0, 0);
  }

  // MARK: Comandi

  /** Esegue una modifica; se il browser non riesce a salvarla lo dice, e il mazzo resta com'era. */
  async function attempt(work: () => Promise<unknown>) {
    try {
      await work();
    } catch (error) {
      toast(error instanceof Error ? error.message : "Modifica non riuscita.");
    }
  }
  const edit = (decks: readonly Deck[], change: (deck: Deck) => Deck) =>
    attempt(() => library.edit(decks.map((d) => d.id), change));
  const opening = (work: () => Promise<Deck>) => attempt(async () => open((await work()).id));

  const create = () => opening(() => library.create());
  const revert = (work: () => Promise<boolean>) => attempt(async () => {
    if (!await work()) toast("Il mazzo è cambiato altrove: non c’è nulla da annullare senza rovinarlo.");
  });
  const undo = () => { if (library.canUndo) void revert(() => library.undo()); };
  const redo = () => { if (library.canRedo) void revert(() => library.redo()); };

  /** Cambia il mazzo aperto; se la regola non lascia fare nulla lo dice. */
  const change = (work: (deck: Deck) => Deck, refused: string) => attempt(async () => {
    if (deckID !== undefined && !await library.edit([deckID], work)) toast(refused);
  });
  const full = ({ card, entry }: Item) => deck !== undefined && card !== undefined && room(deck, card, entry.zone) === 0;
  const limitReached = "Limite di copie raggiunto.";
  const stepCopies = (item: Item, delta: number) => change((d) => stepEntry(d, item.entry, delta, catalog), limitReached);
  function removeCard(item: Item) {
    const id = entryID(item.entry);
    // Dopo si passa alla carta che prende il suo posto, anche se quella scelta era un'altra.
    selected = item;
    if (deck) position = deckGroups(deck, catalog).flatMap((group) => group.items).findIndex((other) => entryID(other.entry) === id);
    return change((d) => removeEntries(d, [id]), "La carta non è più nel mazzo.");
  }
  const moveItems = ({ card, entry }: Item): MenuItem[] => moveTargets(card, entry.zone).map((to) => ({
    label: `Sposta in ${zoneLabels[to]}`,
    run: () => change((d) => move(d, entryID(entry), to, catalog), `Non si può spostare in ${zoneLabels[to]}: ${limitReached.toLowerCase()}`),
  }));
  function entryItems(item: Item): MenuItem[] {
    const moves = moveItems(item);
    return [
      ...(item.entry.zone === "avatar" ? [] : [
        ...(full(item) ? [] : [{ label: "Aggiungi una copia", run: () => stepCopies(item, 1) }]),
        { label: "Togli una copia", run: () => stepCopies(item, -1) },
      ]),
      ...moves.map((move, index) => ({ ...move, separated: index === 0 && item.entry.zone !== "avatar" })),
      { label: "Rimuovi dal mazzo", separated: true, run: () => removeCard(item) },
    ];
  }

  function startAdding() {
    if (!deck) return;
    if (!adding) pane.reset();
    adding = true;
    previewOpen = false;
    draw();
    scrollTo(0, 0);
    pane.focus();
  }
  function stopAdding() {
    adding = false;
    draw();
    scrollTo(0, 0);
    root.querySelector<HTMLElement>('[data-focus="add"]')?.focus();
  }

  async function copyList(current: Deck) {
    const list = exportList(current, catalog);
    if (!list) return toast("Il mazzo non ha carte da copiare.");
    try {
      await navigator.clipboard.writeText(list);
      toast("Lista copiata.");
    } catch {
      // Il browser può negare gli appunti: la lista si copia a mano.
      dialog("Copia lista", (close) => {
        const field = h("textarea", { rows: "12", readonly: true, "aria-label": "Lista" }) as HTMLTextAreaElement;
        field.value = list;
        queueMicrotask(() => field.select());
        return [field, h("div", { class: "actions" }, h("button", { click: close }, "Chiudi"))];
      });
    }
  }

  function importList() {
    dialog("Importa lista", (close) => {
      const name = h("input", { autocomplete: "off" }) as HTMLInputElement;
      const text = h("textarea", { rows: "12", autofocus: true, spellcheck: "false" }) as HTMLTextAreaElement;
      const found = h("p", { class: "soft", role: "status" });
      const problem = h("p", { class: "warning unknown" });
      const action = h("button", { class: "primary" }, "Importa") as HTMLButtonElement;
      name.value = "Mazzo importato";
      let list = parseList("", "", catalog);
      const read = () => {
        list = parseList(text.value, "", catalog);
        const count = list.deck.entries.reduce((sum, entry) => sum + entry.count, 0);
        found.textContent = count === 1 ? "1 carta riconosciuta" : `${count} carte riconosciute`;
        problem.textContent = isCuriosaLink(text.value)
          ? "Il sito non legge i link di Curiosa: incolla qui la lista del mazzo."
          : list.unknown.length ? `Non riconosciuto: ${list.unknown.join(" · ")}` : "";
        action.disabled = list.deck.entries.length === 0;
      };
      text.addEventListener("input", read);
      read();
      const submit = (event: Event) => {
        event.preventDefault();
        if (action.disabled) return;
        close();
        const deck = { ...list.deck, name: name.value.trim() || "Mazzo importato" };
        void opening(() => library.insert(deck));
      };
      return [h("form", { class: "import", submit },
        h("p", { class: "soft" }, "Una carta per riga, per esempio «4 Blaze». «Sideboard» apre la Collection."),
        h("label", {}, "Nome del mazzo", name), h("label", {}, "Lista", text), found, problem,
        h("div", { class: "actions" }, h("button", { type: "button", click: close }, "Annulla"), action))];
    });
  }

  function rename(current: Deck) {
    askText("Rinomina mazzo", { label: "Nome", value: current.name, action: "Rinomina" },
      (name) => edit([current], (d) => ({ ...d, name })));
  }

  function editNotes(current: Deck) {
    askText("Note del mazzo", { label: "Note", value: current.notes, action: "Salva", long: true },
      (notes) => edit([current], (d) => ({ ...d, notes })));
  }

  function remove(current: Deck) {
    confirmation(`Eliminare «${current.name}»?`,
      `${current.shared ? "Il mazzo è condiviso: sparirà anche agli altri. " : "Sparirà anche dagli altri tuoi dispositivi. "}`
        + "In questo browser ne resta una copia in «Recupera mazzo».",
      "Elimina", () => attempt(() => library.trash(current.id)));
  }

  function folderItems(current: Deck): MenuItem[] {
    if (current.folder === undefined) return [];
    const mates = () => folderMates(current, library.decks);
    return [
      {
        label: "Rinomina cartella…", separated: true,
        run: () => askText("Rinomina cartella", { label: "Nome", value: current.folder!, action: "Rinomina" },
          (name) => edit(mates(), (d) => setFolder(d, name))),
      },
      { label: "Sciogli cartella (i mazzi restano)", run: () => edit(mates(), (d) => setFolder(d)) },
    ];
  }

  function folderMenu(current: Deck, at: { x: number; y: number }) {
    openMenu("Cartella", at, [
      { label: "Nessuna cartella", checked: current.folder === undefined, run: () => edit([current], (d) => setFolder(d)) },
      ...folderNames(current, library.decks).map((name) =>
        ({ label: name, checked: current.folder === name, run: () => edit([current], (d) => setFolder(d, name)) })),
      {
        label: "Nuova cartella…", separated: true,
        run: () => askText("Nuova cartella", { label: "Nome, per esempio Torneo", value: "", action: "Crea" },
          (name) => edit([current], (d) => setFolder(d, name))),
      },
      ...folderItems(current),
    ]);
  }

  function deckMenu(current: Deck, at: { x: number; y: number }) {
    openMenu(current.name, at, [
      { label: "Rinomina…", run: () => rename(current) },
      { label: "Copia lista", run: () => copyList(current) },
      { label: "Duplica", run: () => opening(() => library.duplicate(current)) },
      { label: "Cartella…", run: () => folderMenu(current, at) },
      { label: current.shared ? "Rendi personale (sparisce agli altri)" : "Condividi",
        run: () => edit([current], (d) => ({ ...d, shared: !current.shared })) },
      { label: "Elimina…", separated: true, run: () => remove(current) },
    ]);
  }

  /** Tasto destro, e tocco prolungato dove il browser lo traduce così. */
  const context = (show: (at: { x: number; y: number }) => void) => (event: MouseEvent) => {
    event.preventDefault();
    const { left, bottom } = (event.currentTarget as HTMLElement).getBoundingClientRect();
    // Dalla tastiera il punto non c'è.
    show(event.clientX || event.clientY ? { x: event.clientX, y: event.clientY } : { x: left, y: bottom });
  };

  const recover = () => attempt(async () => {
    const backups = await library.backups();
    dialog("Recupera mazzo", (close) => [
      h("p", { class: "soft" }, "Mazzi sostituiti dalla sincronizzazione o eliminati, visti da questo browser. "
        + "Il recupero crea una copia personale."),
      backups.length === 0 ? h("p", {}, "Nessun mazzo da recuperare.") : undefined,
      h("ul", { class: "backups" }, ...backups.map((backup) => h("li", {},
        h("div", {}, h("strong", {}, backup.deck.name), h("p", { class: "soft" },
          `${backup.reason === "deleted" ? "Eliminato" : "Sostituito"} il ${dateAndTime.format(backup.savedAt)}, `
            + `${backup.deck.entries.reduce((sum, entry) => sum + entry.count, 0)} carte`)),
        h("button", {
          "aria-label": `Recupera ${backup.deck.name}`,
          click: () => { close(); void opening(() => library.recover(backup)); },
        }, "Recupera")))),
      h("div", { class: "actions" }, h("button", { autofocus: true, click: close }, "Chiudi")),
    ]);
  });

  function leave() {
    const waiting = library.pending;
    confirmation("Uscire dall’account?",
      `I mazzi e le copie di «Recupera mazzo» si cancellano da questo browser; quelli sincronizzati restano nel tuo account.${
        waiting ? ` Attenzione: ${waiting === 1 ? "una modifica non è ancora sincronizzata e andrà persa"
          : `${waiting} modifiche non sono ancora sincronizzate e andranno perse`}.` : ""}`,
      "Esci", () => attempt(signOut));
  }

  // MARK: Disegno

  function status(): HTMLElement {
    const waiting = library.pending;
    const [text, action, run]: [string, string, () => void] =
      cloud.state === "syncing" ? ["Sincronizzo…", "", () => {}]
      : cloud.state === "login" ? ["Accesso scaduto: le modifiche restano in questo browser.", "Accedi di nuovo", signIn]
      : cloud.state === "error" ? [`Non sincronizzato. ${cloud.message}`, "Riprova", () => cloud.sync()]
      : [waiting ? "Modifiche da sincronizzare" : cloud.lastSync ? `Sincronizzato alle ${time.format(cloud.lastSync)}` : "",
        "Sincronizza", () => cloud.sync()];
    return h("div", { class: "status" },
      h("p", { class: cloud.state === "error" || cloud.state === "login" ? "warning" : "soft" }, text),
      action ? h("button", { "data-focus": "sync", click: run }, action) : undefined);
  }

  function sidebar() {
    const link = (d: Deck) =>
      h("button", {
        class: "deck", "data-focus": `deck ${d.id}`, "aria-current": d === deck ? "true" : "false",
        click: () => open(d.id), contextmenu: context((at) => deckMenu(d, at)),
      }, d.name, d.shared ? h("span", { class: "soft" }, "Condiviso") : undefined);
    return h("nav", { class: "sidebar", "aria-label": "Mazzi" },
      h("button", { class: "primary", "data-focus": "new", click: create }, "Nuovo mazzo"),
      h("button", { "data-focus": "import", click: importList }, "Importa lista…"),
      ...avatarGroups(library.decks, catalog).map((group) => h("section", {}, h("h2", {}, group.title),
        ...group.folders.flatMap((folder) => [
          ...(folder.name === undefined ? [] : [h("h3", {
            contextmenu: context((at) => openMenu(`Cartella ${folder.name}`, at, folderItems(folder.decks[0]!))),
          }, folder.name)]),
          ...folder.decks.map(link),
        ]))),
      h("div", { class: "account" }, status(),
        h("p", { class: "soft" }, `Accesso come ${(library.owner ?? "").replace(/^deckbuilder-/, "")}`),
        h("button", { "data-focus": "recover", click: recover }, "Recupera mazzo…"),
        h("button", { "data-focus": "leave", click: leave }, "Esci")));
  }

  function picker() {
    const select = h("select", { "data-focus": "picker", change: (e: Event) => open((e.target as HTMLSelectElement).value) },
      ...avatarGroups(library.decks, catalog).map((group) => h("optgroup", { label: group.title },
        ...group.folders.flatMap((f) => f.decks).map((d) => h("option", { value: d.id, selected: d === deck }, d.name)))));
    return h("div", { class: "narrow picker" }, h("label", {}, "Mazzo", select),
      h("button", {
        "data-focus": "menu", "aria-haspopup": "menu", click: (event: Event) => openMenu("Menu", below(event), [
          { label: "Nuovo mazzo", run: create }, { label: "Importa lista…", run: importList }, { label: "Recupera mazzo…", run: recover },
          { label: "Esci", separated: true, run: leave },
        ]),
      }, "Menu"), status());
  }

  const history = () => [
    h("button", { "data-focus": "undo", disabled: !library.canUndo, click: undo }, "Annulla"),
    h("button", { "data-focus": "redo", disabled: !library.canRedo, click: redo }, "Ripeti"),
  ];

  const pane = new AddPane({
    catalog, history, change: (work) => change(work, limitReached), close: stopAdding,
    menu: (item, at) => openMenu(item.name, at, [
      { label: "Mostra la carta", run: () => pane.show(item.card, item.name) }, ...entryItems(item),
    ]),
  });

  function body(current: Deck) {
    const groups = deckGroups(current, catalog);
    const present = zones.filter((z) => total(current, z) > 0);
    if (!present.includes(zone)) zone = present.includes("spellbook") ? "spellbook" : (present[0] ?? "spellbook");
    const tab = (label: string, on: boolean, click: () => void) =>
      h("button", { class: "segment", "data-focus": `tab ${label}`, "aria-pressed": String(on), click }, label);
    return [
      h("header", {},
        h("div", { class: "title" }, h("h1", {}, current.name),
          h("p", { class: "soft" }, `Spellbook ${total(current, "spellbook")}, Atlas ${total(current, "atlas")}, `
            + `Collection ${total(current, "collection")}`)),
        h("div", { class: "segments", role: "group", "aria-label": "Vista" },
          tab("Elenco", !gallery, () => { gallery = false; draw(); }),
          tab("Galleria", gallery, () => { gallery = true; draw(); })),
        h("div", { class: "commands" },
          h("button", { class: "primary", "data-focus": "add", click: startAdding }, "Aggiungi carte"), ...history(),
          h("button", { "data-focus": "notes", click: () => editNotes(current) }, "Note"),
          h("button", {
            "data-focus": "more", "aria-haspopup": "menu", click: (event: Event) => deckMenu(current, below(event)),
          }, "Altro"))),
      h("div", { class: "narrow zones", role: "group", "aria-label": "Zona" },
        ...present.map((z) => tab(`${zoneLabels[z]} ${total(current, z)}`, z === zone, () => { zone = z; draw(); }))),
      groups.length ? undefined : h("p", { class: "soft" }, "Questo mazzo non ha ancora carte."),
      h("div", { class: gallery ? "gallery" : "list" }, ...groups.map((group) =>
        h("section", { class: group.zone === zone ? "group" : "group other-zone" },
          h("h2", {}, group.title, h("span", { class: "soft" }, String(group.count))),
          h("div", { class: "cards" }, ...group.items.map((item) => gallery
            ? cardButton(item, "tile", picture(item.card, item.name, true),
              h("span", {}, h("strong", {}, `${item.entry.count}×`), ` ${item.name}`))
            : cardButton(item, "row", h("strong", {}, String(item.entry.count)), h("span", { class: "name" }, item.name),
              item.card && symbols(item.card), h("span", { class: "cost soft" }, String(item.card?.engine.cost ?? "")))))))),
      current.notes.trim() ? h("section", {}, h("h2", {}, "Note"), h("p", { class: "notes" }, current.notes)) : undefined,
    ];
  }

  function draw() {
    // Si ridisegna tutto: chi usa la tastiera deve ritrovarsi dov'era, e l'elenco dei mazzi non deve saltare.
    const focus = root.contains(document.activeElement) ? (document.activeElement as HTMLElement).dataset.focus : undefined;
    const scroll = root.querySelector(".sidebar")?.scrollTop ?? 0;

    deck = library.deck(deckID) ?? library.deck(avatarGroups(library.decks, catalog)[0]?.folders[0]?.decks[0]?.id);
    deckID = deck?.id;
    const items = deck ? deckGroups(deck, catalog).flatMap((group) => group.items) : [];
    const { card, zone: from } = selected?.entry ?? {};
    const found = items.findIndex(({ entry }) => entry.card === card && entry.zone === from);
    if (found < 0) previewOpen = false;
    // Tolta una carta si passa a quella che ne ha preso il posto.
    position = found < 0 ? Math.max(0, Math.min(position, items.length - 1)) : found;
    selected = items[position];

    if (!layout.isConnected) root.replaceChildren(layout);
    const { unreadable } = library;
    layout.querySelector(".sidebar")?.remove();
    layout.prepend(sidebar());
    layout.classList.toggle("adding", adding && deck !== undefined);
    if (adding && deck) {
      // Il campo di ricerca non si stacca mai dalla pagina, o chi scrive perderebbe il cursore.
      if (pane.node.parentElement !== main) main.replaceChildren(pane.node);
      pane.update(deck);
      const top = preview.scrollTop;
      preview.classList.remove("open");
      preview.setAttribute("aria-label", "Carte del mazzo");
      preview.replaceChildren(...pane.deckList(deck));
      preview.scrollTop = top;
      pane.reveal(preview);
    } else {
      adding = false;
      main.replaceChildren(...[picker(),
        unreadable ? h("p", { class: "warning" }, unreadable === 1
          ? "Un mazzo non si legge: forse è stato salvato da una versione più recente."
          : `${unreadable} mazzi non si leggono: forse sono stati salvati da una versione più recente.`) : undefined,
        ...(deck ? body(deck) : [
          h("p", {}, "Non ci sono ancora mazzi."),
          h("div", { class: "commands" }, h("button", { class: "primary", click: create }, "Nuovo mazzo"),
            h("button", { click: importList }, "Importa lista…")),
        ])].filter((node) => node !== undefined));
      preview.setAttribute("aria-label", "Carta");
      drawPreview(selected);
    }
    layout.querySelector(".sidebar")!.scrollTop = scroll;
    if (focus !== undefined && !(document.activeElement as HTMLElement | null)?.dataset.focus) refocus(focus);
  }

  /** Ritrova il pulsante di prima; se non c'è più o è spento, quello accanto. */
  function refocus(key: string) {
    const find = (name: string) => root.querySelector<HTMLButtonElement>(`[data-focus="${CSS.escape(name)}"]`);
    const same = find(key) ?? (key.startsWith("less ") ? find(key.replace("less", "more")) : undefined)
      ?? (key.startsWith("card ") ? root.querySelector<HTMLButtonElement>('.card[aria-current="true"]') : undefined)
      ?? (adding ? find("search") : undefined);
    if (same?.disabled) same.parentElement?.querySelector<HTMLElement>("button:not(:disabled)")?.focus();
    else same?.focus();
  }

  // Nei campi di testo Ctrl+Z annulla ciò che si scrive, non le modifiche al mazzo.
  function shortcut(event: KeyboardEvent) {
    const key = event.key.toLowerCase();
    if (!(event.ctrlKey || event.metaKey) || event.altKey || !["z", "y", "f"].includes(key)) return;
    if (document.querySelector("dialog[open]") || (event.target as Element).matches("input, textarea")) return;
    if (key === "f") {
      if (!deck || event.shiftKey) return;
      event.preventDefault();
      return startAdding();
    }
    event.preventDefault();
    if (key === "y" || event.shiftKey) redo();
    else undo();
  }

  document.addEventListener("keydown", shortcut);
  library.onChange = (edited) => {
    draw();
    if (edited) cloud.schedule();
  };
  cloud.onChange = draw;
  draw();
  return () => {
    document.removeEventListener("keydown", shortcut);
    library.onChange = cloud.onChange = () => {};
  };
}
