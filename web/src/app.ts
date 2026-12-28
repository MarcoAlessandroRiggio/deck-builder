// La schermata.

import { elements, imageURLs, thresholdText, typeline, type Card, type Catalog } from "./catalog.js";
import type { Cloud } from "./cloud.js";
import { setFolder } from "./deck-edit.js";
import { total, zoneLabels, zones, type Deck, type Zone } from "./deck.js";
import type { Library } from "./library.js";
import { copyLimit, issues } from "./rules.js";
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

const paths = {
  fire: "M1 12 L13 12 L7 1 Z",
  air: "M1 12 L13 12 L7 1 Z M2.5 6.2 L11.5 6.2",
  water: "M1 1 L13 1 L7 12 Z",
  earth: "M1 1 L13 1 L7 12 Z M2.5 6.8 L11.5 6.8",
};

function symbols(card: Card): HTMLElement {
  const box = h("span", { class: "symbols" });
  const label = thresholdText(card);
  if (!label) return box;
  box.setAttribute("role", "img");
  box.setAttribute("aria-label", label);
  for (const element of elements) {
    for (let i = 0; i < card.engine[element]; i += 1) {
      const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
      svg.setAttribute("viewBox", "0 0 14 13");
      const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
      path.setAttribute("d", paths[element]);
      svg.append(path);
      box.append(svg);
    }
  }
  return box;
}

/** L'immagine della carta; se una stampa manca prova le altre, e senza immagini resta il nome. */
function picture(card: Card | undefined, name: string, lazy: boolean): HTMLElement {
  const box = h("span", { class: "picture" }, h("span", { class: "missing" }, name));
  const urls = card ? imageURLs(card) : [];
  const next = () => {
    const url = urls.shift();
    if (!url) return;
    const image = h("img", { alt: "", src: url, ...(lazy ? { loading: "lazy" } : {}) });
    image.addEventListener("error", () => { image.remove(); next(); });
    box.append(image);
  };
  next();
  return box;
}

const time = new Intl.DateTimeFormat("it", { hour: "2-digit", minute: "2-digit" });
const dateAndTime = new Intl.DateTimeFormat("it", { dateStyle: "medium", timeStyle: "short" });

/** Mostra i mazzi e li ridisegna quando cambiano. Restituisce la funzione che smette. */
export function start(root: HTMLElement, { library, cloud, catalog, signOut, signIn }: Services): () => void {
  let deckID: string | undefined;
  let deck: Deck | undefined;
  let selected: Item | undefined;
  let gallery = false;
  let zone: Zone = "spellbook";
  let previewOpen = false;

  const preview = h("aside", { class: "preview", "aria-label": "Carta" });

  function drawPreview(item: Item | undefined) {
    const { card, name } = item ?? {};
    const limit = card && copyLimit(card);
    const facts = card && [card.engine.type, card.engine.rarity, card.engine.cost !== null && `costo ${card.engine.cost}`];
    const warnings = deck ? issues(deck, catalog) : [];
    preview.classList.toggle("open", previewOpen);
    preview.replaceChildren(
      h("button", { class: "narrow", click: closePreview }, "Torna al mazzo"),
      ...(item && name
        ? [
            picture(card, name, false),
            h("div", {},
              h("h2", { class: "card-name" }, name),
              card && h("p", { class: "soft" }, typeline(card)),
              h("p", {}, card ? facts!.filter(Boolean).join(", ") : "Carta non presente nel catalogo."),
              card && thresholdText(card) ? h("p", {}, thresholdText(card)) : undefined),
            card?.engine.rules ? h("p", { class: "rules" }, card.engine.rules) : undefined,
            limit !== undefined ? h("p", { class: "soft" }, `Massimo ${limit} nel mazzo.`) : undefined,
          ]
        : []).filter((node) => node !== undefined),
      h("section", { class: "checks" }, h("h3", {}, "Controllo del mazzo"),
        ...(warnings.length ? warnings.map((w) => h("p", { class: "warning" }, w)) : [h("p", {}, "Nessun problema.")])),
    );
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
    previewOpen = false;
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
  const adding = (work: () => Promise<Deck>) => attempt(async () => open((await work()).id));

  const create = () => adding(() => library.create());
  const revert = (work: () => Promise<boolean>) => attempt(async () => {
    if (!await work()) toast("Il mazzo è cambiato altrove: non c’è nulla da annullare senza rovinarlo.");
  });
  const undo = () => { if (library.canUndo) void revert(() => library.undo()); };
  const redo = () => { if (library.canRedo) void revert(() => library.redo()); };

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
      { label: "Duplica", run: () => adding(() => library.duplicate(current)) },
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
          click: () => { close(); void adding(() => library.recover(backup)); },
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
          { label: "Nuovo mazzo", run: create }, { label: "Recupera mazzo…", run: recover },
          { label: "Esci", separated: true, run: leave },
        ]),
      }, "Menu"), status());
  }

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
          h("button", { "data-focus": "undo", disabled: !library.canUndo, click: undo }, "Annulla"),
          h("button", { "data-focus": "redo", disabled: !library.canRedo, click: redo }, "Ripeti"),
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
    selected = items.find(({ entry }) => entry.card === card && entry.zone === from) ?? items[0];

    const { unreadable } = library;
    root.replaceChildren(h("div", { class: "layout" }, sidebar(),
      h("main", {}, picker(),
        unreadable ? h("p", { class: "warning" }, unreadable === 1
          ? "Un mazzo non si legge: forse è stato salvato da una versione più recente."
          : `${unreadable} mazzi non si leggono: forse sono stati salvati da una versione più recente.`) : undefined,
        ...(deck ? body(deck) : [
          h("p", {}, "Non ci sono ancora mazzi."),
          h("div", {}, h("button", { class: "primary", click: create }, "Nuovo mazzo")),
        ])),
      preview));
    drawPreview(selected);
    root.querySelector(".sidebar")!.scrollTop = scroll;
    if (focus !== undefined) root.querySelector<HTMLElement>(`[data-focus="${CSS.escape(focus)}"]`)?.focus();
  }

  // Nei campi di testo Ctrl+Z annulla ciò che si scrive, non le modifiche al mazzo.
  function shortcut(event: KeyboardEvent) {
    const key = event.key.toLowerCase();
    if (!(event.ctrlKey || event.metaKey) || event.altKey || (key !== "z" && key !== "y")) return;
    if (document.querySelector("dialog[open]") || (event.target as Element).matches("input, textarea")) return;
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
