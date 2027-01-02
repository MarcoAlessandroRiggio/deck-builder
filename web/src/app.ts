// La schermata.

import { isShared, sharedWith, shareChoices, shareWith } from "./teams.js";
import { AddPane } from "./add-pane.js";
import { AnalyticsPane } from "./analytics-pane.js";
import { ComparePane } from "./compare-pane.js";
import type { Comparison } from "./comparison.js";
import { details, pile, symbols } from "./card-parts.js";
import type { Catalog } from "./catalog.js";
import type { Cloud } from "./cloud.js";
import {
  canDrag, deleteTag, drag, mainZone, move, removeEntries, renameTag, retag, room, setFolder, setTag,
} from "./deck-edit.js";
import { exportList, isCuriosaLink, parseList } from "./decklist.js";
import { entryID, total, zoneLabels, zones, type Deck, type Zone } from "./deck.js";
import { afterDrag, allCopies, draggable, droppable, isDragging, keepsTag, type Dragged } from "./drag.js";
import {
  count, gallerySections, groupings, isGrouping, mainGroups, sideGroups, tagDestination, tagSuggestions, type Group, type Item,
} from "./grouping.js";
import type { Library } from "./library.js";
import type { PSOClient } from "./pso-client.js";
import { openPSOImport, openPublish, type PSOHost } from "./pso-dialogs.js";
import { keepStorage } from "./offline.js";
import { issues, moveTargets } from "./rules.js";
import { openSampleHand } from "./sample-hand.js";
import { stepEntry } from "./search.js";
import { extended, nothing, only, pruned, toggled, type Selection } from "./selection.js";
import { askText, below, confirmation, dateAndTime, dialog, divider, h, openMenu, pressable, toast, type Child, type MenuItem } from "./ui.js";
import {
  avatarGroups, avatarOf, canFile, defaultColumns, flip, folderID, folderMates, folderNames, isClosed, preferences, resized, reveal,
  sideWidth, sideWidthWithin,
} from "./view-logic.js";
import { openVersions } from "./versions-dialog.js";

export interface Services {
  library: Library;
  cloud: Cloud;
  catalog: Catalog;
  pso: PSOClient;
  /** Si torna ora da PSO: la query dell'indirizzo, che completa il collegamento. */
  linking?: URLSearchParams | undefined;
  signOut: () => Promise<void>;
  /** L'accesso è scaduto: si rifà, senza perdere ciò che c'è nel browser. */
  signIn: () => void;
}

const time = new Intl.DateTimeFormat("it", { hour: "2-digit", minute: "2-digit" });

/** Mostra i mazzi e li ridisegna quando cambiano. Restituisce la funzione che smette. */
export function start(root: HTMLElement, { library, cloud, catalog, pso, linking, signOut, signIn }: Services): () => void {
  let deckID: string | undefined;
  let deck: Deck | undefined;
  /** Le carte dell'elenco, nell'ordine in cui si vedono. */
  let items: Item[] = [];
  let selection: Selection = nothing;
  /** La carta sotto il mouse o con il fuoco: si vede finché non se ne sceglie una. */
  let hovered: string | undefined;
  /** Ogni clic aggiunge o toglie una carta dalla scelta, per chi non ha Ctrl. */
  let choosing = false;
  let zone: Zone = "spellbook";
  let previewOpen = false;
  /**
   * Ciò che c'è al posto dell'elenco: la ricerca, con il mazzo a lato; il confronto, con la carta indicata a lato; le
   * statistiche.
   */
  let mode: "deck" | "adding" | "comparing" | "analytics" = "deck";
  let compared: string | undefined;
  let updateVersions = () => {};
  let updatePublish = () => {};
  /** Gruppi della barra in uno stato diverso da quello di partenza, e il mazzo per cui si sono aperti. */
  let flipped: ReadonlySet<string> = new Set();
  let revealed = "";

  const prefsKey = "deck-builder-view";
  const prefs = preferences(localStorage.getItem(prefsKey));
  function remember() {
    // Senza spazio nel browser la scelta vale solo per questa visita.
    try { localStorage.setItem(prefsKey, JSON.stringify(prefs)); } catch { /* non è grave */ }
  }

  const preview = h("aside", { class: "preview", "aria-label": "Carta" });
  const main = h("main");
  const setSide = (width: number) => {
    prefs.side = sideWidthWithin(width);
    layout.style.setProperty("--side", `${prefs.side}px`);
  };
  const sideLine = divider("Larghezza del riquadro laterale", (pixels) => setSide(preview.getBoundingClientRect().width - pixels),
    remember, () => { setSide(sideWidth.standard); remember(); });
  const layout = h("div", { class: "layout" }, main, sideLine, preview);
  setSide(prefs.side);

  const itemWith = (id: string | undefined) => items.find((item) => item.id === id);
  const chosen = () => items.filter((item) => selection.ids.has(item.id));
  const isNarrow = () => matchMedia("(max-width: 820px)").matches;

  function drawPreview() {
    const pinned = itemWith(selection.pinned);
    const item = pinned ?? itemWith(hovered) ?? items[0];
    const warnings = deck ? issues(deck, catalog) : [];
    preview.classList.toggle("open", previewOpen);
    preview.replaceChildren(
      h("button", { class: "narrow", click: closePreview }, "Torna al mazzo"),
      ...(pinned ? [h("div", { class: "pinned" }, h("span", { class: "soft" }, "Carta bloccata"),
        h("button", { "data-focus": "unpin", title: "L’anteprima torna a seguire il mouse (Esc)", click: () => choose(nothing) }, "Sblocca"))] : []),
      ...(item ? details(item.card, item.name) : []).filter((node) => node !== undefined),
      ...(pinned && selection.ids.size === 1 ? [entryTools(pinned)] : []),
      ...(item && !pinned ? [h("p", { class: "soft" }, "Fai clic su una carta per bloccarla qui e modificarla.")] : []),
      h("section", { class: "checks" }, h("h3", {}, "Controllo del mazzo"),
        ...(warnings.length ? warnings.map((w) => h("p", { class: "warning" }, w)) : [h("p", {}, "Nessun problema.")])),
    );
  }

  function drawCompared() {
    const card = compared === undefined ? undefined : catalog.get(compared);
    preview.classList.toggle("open", previewOpen);
    preview.replaceChildren(
      h("button", { class: "narrow", click: closePreview }, "Torna al confronto"),
      ...(compared === undefined ? [h("p", { class: "soft" }, "Passa su una carta per vederla qui.")]
        : details(card, card?.name ?? compared)).filter((node) => node !== undefined));
  }

  /** Cambia la scelta senza ridisegnare l'elenco, così si può ancora trascinare e fare doppio clic. */
  function choose(next: Selection) {
    selection = next;
    if (next.pinned === undefined) previewOpen = false;
    for (const row of root.querySelectorAll<HTMLElement>(".card")) {
      row.setAttribute("aria-pressed", String(selection.ids.has(row.dataset.id!)));
    }
    drawPreview();
    drawBar();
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
      ...moveItems([item]).map(({ label, run }) => h("button", { "data-focus": `tool ${label}`, click: run }, label)),
      h("button", {
        "data-focus": "tool tags", "aria-haspopup": "menu", click: (event: Event) => tagMenu([item], below(event)),
      }, "Tag…"),
      h("button", { "data-focus": "tool remove", click: () => removeCards([item]) }, "Rimuovi dal mazzo"));
  }

  function closePreview() {
    if (mode === "comparing") {
      previewOpen = false;
      preview.classList.remove("open");
      return main.querySelector<HTMLElement>(`.row[data-focus$="/${CSS.escape(compared ?? "")}"]`)?.focus();
    }
    const id = selection.pinned;
    choose(nothing);
    [...root.querySelectorAll<HTMLElement>(".card")].find((row) => row.dataset.id === id)?.focus();
  }

  /** Una carta dell'elenco o della galleria: si sceglie, si trascina, e ha il suo menu. */
  function cardButton(item: Item, className: string, tag: string | undefined, ...children: Child[]) {
    const show = () => {
      hovered = item.id;
      if (!previewOpen && selection.pinned === undefined) drawPreview();
    };
    // Il menu e il trascinamento valgono per tutte le carte scelte, se questa è fra loro.
    const group = () => (selection.ids.has(item.id) ? chosen() : [item]);
    const node = pressable({
      class: `card ${className}`, "data-id": item.id, "data-focus": `card ${item.id}`, "aria-pressed": String(selection.ids.has(item.id)),
      contextmenu: context((at) => cardMenu(group(), at)),
      mouseenter: show, focus: show,
      keydown: (event: KeyboardEvent) => moveFocus(event, item),
      click: (event: MouseEvent) => {
        const order = items.map(({ id }) => id);
        if (event.shiftKey) choose(extended(selection, item.id, order));
        else if (event.ctrlKey || event.metaKey || choosing) choose(toggled(selection, item.id));
        else {
          previewOpen = isNarrow();
          choose(only(item.id));
          if (previewOpen) preview.querySelector("button")?.focus();
        }
      },
    }, ...children);
    return draggable(node, item.name, () =>
      ({ kind: "cards", ids: [...new Set(group().map(({ entry }) => entryID(entry)))], ...(tag === undefined ? {} : { tag }) }));
  }

  function tile(item: Item, tag: string | undefined) {
    const { card, name, entry: { count: copies } } = item;
    const node = cardButton(item, "tile", tag, pile(card, name, copies), h("span", { class: "tile-name soft" }, name));
    node.title = name;
    node.setAttribute("aria-label", `${name}, ${copies === 1 ? "1 copia" : `${copies} copie`}`);
    return node;
  }

  /** Frecce per passare da una carta all'altra (con Maiusc si allarga la scelta), Ctrl+A per tutte, Canc per togliere. */
  function moveFocus(event: KeyboardEvent, item: Item) {
    const order = items.map(({ id }) => id);
    if (event.key === "Delete") return void removeCards(selection.ids.has(item.id) ? chosen() : [item]);
    if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === "a") {
      event.preventDefault();
      return choose({ ...selection, ids: new Set(order), pinned: selection.pinned ?? item.id });
    }
    const step = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 }[event.key];
    if (step === undefined || event.altKey || event.ctrlKey || event.metaKey) return;
    event.preventDefault();
    const rows = [...root.querySelectorAll<HTMLElement>(".card")].filter((row) => row.checkVisibility());
    const next = rows[rows.indexOf(event.currentTarget as HTMLElement) + step];
    if (!next) return;
    if (event.shiftKey) choose(extended(selection.anchor === undefined ? only(item.id) : selection, next.dataset.id!, order));
    next.focus();
  }

  function open(id: string) {
    deckID = id;
    selection = nothing;
    hovered = undefined;
    choosing = false;
    previewOpen = false;
    mode = "deck";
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
  /** Le voci del mazzo: raggruppando per tag una carta può comparire più volte. */
  const entriesOf = (list: readonly Item[]) => [...new Map(list.map(({ entry }) => [entryID(entry), entry])).values()];
  const removeCards = (list: readonly Item[]) =>
    change((d) => removeEntries(d, entriesOf(list).map(entryID)), "La carta non è più nel mazzo.");

  /** Le zone in cui possono stare tutte, tranne quella in cui sono già. */
  function moveItems(list: readonly Item[]): MenuItem[] {
    const entries = entriesOf(list);
    const targets = zones.filter((to) => to !== "avatar" && list.some(({ entry }) => entry.zone !== to)
      && list.every(({ card, entry }) => (entry.zone === to && card !== undefined) || moveTargets(card, entry.zone).includes(to)));
    return targets.map((to) => ({
      label: `Sposta in ${zoneLabels[to]}`,
      run: () => change((d) => entries.reduce((next, entry) => move(next, entryID(entry), to, catalog), d),
        `Non si può spostare in ${zoneLabels[to]}: ${limitReached.toLowerCase()}`),
    }));
  }

  function tagMenu(list: readonly Item[], at: { x: number; y: number }) {
    if (!deck) return;
    const current = deck;
    const cards = [...new Set(list.map(({ entry }) => entry.card))];
    const set = (tag: string, on: boolean) => change((d) => setTag(d, tag, cards, on), "I tag erano già così.");
    const known = tagSuggestions(current, library.decks);
    openMenu("Tag", at, [
      ...known.map((tag) => {
        const key = tag.normalize("NFC");
        const checked = cards.every((card) =>
          Object.hasOwn(current.cardTags, card) && current.cardTags[card]!.some((own) => own.normalize("NFC") === key));
        return { label: tag, checked, many: true, run: () => set(tag, !checked) };
      }),
      {
        label: "Nuovo tag…", separated: known.length > 0,
        run: () => askText("Nuovo tag", { label: "Nome, per esempio Rimozioni", value: "", action: "Aggiungi" }, (tag) => set(tag, true)),
      },
    ]);
  }

  /** Il menu del titolo di un tag. */
  const tagTitleMenu = (tag: string, at: { x: number; y: number }) => openMenu(`Tag ${tag}`, at, [
    {
      label: "Rinomina tag…",
      run: () => askText("Rinomina tag", { label: "Nome", value: tag, action: "Rinomina" },
        (name) => change((d) => renameTag(d, tag, name), "Il nome era già questo.")),
    },
    { label: "Elimina tag (le carte restano)", run: () => change((d) => deleteTag(d, tag), "Il tag non c’è più.") },
  ]);

  function entryItems(list: readonly Item[], at: { x: number; y: number }): MenuItem[] {
    const [item] = list;
    const steps: MenuItem[] = !item || list.length > 1 || item.entry.zone === "avatar" ? [] : [
      ...(full(item) ? [] : [{ label: "Aggiungi una copia", run: () => stepCopies(item, 1) }]),
      { label: "Togli una copia", run: () => stepCopies(item, -1) },
    ];
    return [
      ...steps,
      ...[...moveItems(list), { label: "Tag…", run: () => tagMenu(list, at) }]
        .map((entry, index) => ({ ...entry, separated: index === 0 && steps.length > 0 })),
      { label: "Rimuovi dal mazzo", separated: true, run: () => removeCards(list) },
    ];
  }
  const cardMenu = (list: readonly Item[], at: { x: number; y: number }) =>
    openMenu(list.length === 1 ? list[0]!.name : `${list.length} carte`, at, entryItems(list, at));

  // MARK: Trascinamento

  /** Una copia per carta, o tutte con Ctrl. Senza `zone`, Spellbook o Atlas secondo la carta. */
  function dropZone(node: HTMLElement, zone?: Zone) {
    const to = (d: Deck, id: string) => zone ?? mainZone(d, id, catalog);
    const can = (d: Deck, id: string) => {
      const target = to(d, id);
      return target !== undefined && canDrag(d, id, target, catalog);
    };
    return droppable(node, (what) => what.kind === "cards" && deck !== undefined && what.ids.some((id) => can(deck!, id)),
      (what, event) => {
        if (what.kind !== "cards") return;
        const copies = allCopies(event) ? undefined : 1;
        void change((d) => what.ids.reduce((next, id) => (can(next, id) ? drag(next, id, to(next, id)!, catalog, copies) : next), d),
          limitReached);
      });
  }

  function dropTag(node: HTMLElement, tag: string | undefined) {
    const accepts = (what: Dragged) => what.kind === "cards" && !(what.tag !== undefined && what.tag === tag);
    return droppable(node, accepts, (what, event) => {
      if (what.kind !== "cards") return;
      const keep = keepsTag(event);
      void change((d) => {
        const cards = d.entries.filter((entry) => what.ids.includes(entryID(entry))).map((entry) => entry.card);
        return cards.length ? retag(d, cards, what.tag, tag, keep) : d;
      }, "I tag erano già così.");
    });
  }

  /** Riceve un mazzo dello stesso Avatar nella cartella `folder`, o fuori dalle cartelle. */
  const dropFolder = (node: HTMLElement, avatar: string, folder: string | undefined) => {
    const dragged = (what: Dragged) => (what.kind === "deck" ? library.deck(what.id) : undefined);
    return droppable(node, (what) => {
      const moved = dragged(what);
      return moved !== undefined && canFile(moved, avatar, folder);
    }, (what) => {
      const moved = dragged(what);
      if (moved) void edit([moved], (d) => setFolder(d, folder));
    });
  };

  function startAdding() {
    if (!deck) return;
    if (mode !== "adding") pane.reset();
    mode = "adding";
    previewOpen = false;
    draw();
    scrollTo(0, 0);
    pane.focus();
  }
  /** Torna al mazzo, sul comando `focus`. */
  function back(focus: string) {
    mode = "deck";
    previewOpen = false;
    draw();
    scrollTo(0, 0);
    root.querySelector<HTMLElement>(`[data-focus="${focus}"]`)?.focus();
  }
  const stopAdding = () => back("add");
  const stopOther = () => back("more");

  function startComparing(id: string | undefined, start?: Pick<Comparison, "from" | "to">) {
    comparePane.begin(id, start);
    mode = "comparing";
    previewOpen = false;
    compared = undefined;
    draw();
    scrollTo(0, 0);
    comparePane.focus();
  }

  function startAnalytics(id: string | undefined) {
    deckID = id;
    mode = "analytics";
    previewOpen = false;
    draw();
    scrollTo(0, 0);
    analyticsPane.focus();
  }

  const showVersions = (current: Deck) => { updateVersions = openVersions(current.id, { library, attempt, compare: startComparing }); };

  const psoHost: PSOHost = { library, catalog, pso, preferences: prefs, remember, open, copyList };
  const showPublish = (id: string) => { updatePublish = openPublish(id, psoHost); };
  const importPSO = () => openPSOImport(psoHost);

  /** Tornati da PSO, si completa il collegamento e si riapre la finestra da cui si era partiti. */
  async function finishLinking(query: URLSearchParams) {
    try {
      const { account, deckID: from } = await pso.finishLink(query);
      const origin = library.deck(from);
      if (origin) {
        open(origin.id);
        showPublish(origin.id);
      } else importPSO();
      toast(`Account PSO «${account.name}» collegato.`);
    } catch (error) {
      dialog("Account PSO non collegato", (close) => [h("p", {}, error instanceof Error ? error.message : "Riprova."),
        h("div", { class: "actions" }, h("button", { click: close }, "Chiudi"))]);
    }
  }

  async function copyList(current: Deck): Promise<boolean> {
    const list = exportList(current, catalog);
    if (!list) {
      toast("Il mazzo non ha carte da copiare.");
      return false;
    }
    try {
      await navigator.clipboard.writeText(list);
      toast("Lista copiata.");
      return true;
    } catch {
      // Il browser può negare gli appunti: la lista si copia a mano.
      dialog("Copia lista", (close) => {
        const field = h("textarea", { rows: "12", readonly: true, "aria-label": "Lista" }) as HTMLTextAreaElement;
        field.value = list;
        queueMicrotask(() => field.select());
        return [field, h("div", { class: "actions" }, h("button", { click: close }, "Chiudi"))];
      });
      return false;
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
      `${isShared(current) ? `Il mazzo è condiviso (${sharedWith(current, library.teams)}): sparirà anche agli altri. ` : "Sparirà anche dagli altri tuoi dispositivi. "}`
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

  function shareMenu(current: Deck, at: { x: number; y: number }) {
    openMenu("Condividi con", at, shareChoices(current, library.teams).map((choice) => ({
      label: choice.label, checked: choice.current,
      run: () => { if (!choice.current) edit([current], (d) => shareWith(d, choice)); },
    })));
  }

  function deckMenu(current: Deck, at: { x: number; y: number }) {
    openMenu(current.name, at, [
      { label: "Rinomina…", run: () => rename(current) },
      { label: "Copia lista", run: () => void copyList(current) },
      { label: "Carica su PSO…", run: () => showPublish(current.id) },
      { label: "Versioni…", run: () => showVersions(current) },
      { label: "Confronta…", run: () => startComparing(current.id) },
      { label: "Analytics", run: () => startAnalytics(current.id) },
      { label: "Mano di prova…", run: () => openSampleHand(current, catalog) },
      { label: "Duplica", run: () => opening(() => library.duplicate(current)) },
      { label: "Cartella…", run: () => folderMenu(current, at) },
      ...(shareChoices(current, library.teams).length > 0
        ? [{ label: "Condividi con…", run: () => shareMenu(current, at) }] : []),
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
      : cloud.state === "offline" ? ["Senza connessione: le modifiche restano in questo browser e si sincronizzano dopo.", "Riprova", () => cloud.sync()]
      : cloud.state === "error" ? [`Non sincronizzato. ${cloud.message}`, "Riprova", () => cloud.sync()]
      : [waiting ? "Modifiche da sincronizzare" : cloud.lastSync ? `Sincronizzato alle ${time.format(cloud.lastSync)}${
        cloud.live ? " · in tempo reale" : ""}` : "",
        "Sincronizza", () => cloud.sync()];
    return h("div", { class: "status" },
      h("p", { class: cloud.state === "error" || cloud.state === "login" ? "warning" : "soft" }, text),
      action ? h("button", { "data-focus": "sync", click: run }, action) : undefined);
  }

  function sidebar() {
    const link = (d: Deck, avatar: string, filed: boolean) => {
      const node = pressable({
        class: filed ? "deck filed" : "deck", "data-focus": `deck ${d.id}`, ...(d === deck ? { "aria-current": "true" } : {}),
        click: () => open(d.id), contextmenu: context((at) => deckMenu(d, at)),
      }, d.name, isShared(d) ? h("span", { class: "soft" }, `Condiviso: ${sharedWith(d, library.teams)}`) : undefined);
      // Rilasciare su un mazzo vale come rilasciare nella sua cartella.
      return dropFolder(draggable(node, d.name, () => ({ kind: "deck", id: d.id })), avatar, d.folder);
    };
    const toggle = (id: string, label: string, menu?: (at: { x: number; y: number }) => void) => h("button", {
      class: "fold", "data-focus": `fold ${id}`, "aria-expanded": String(!isClosed(flipped, id)),
      click: () => { flipped = flip(flipped, id); draw(); }, ...(menu ? { contextmenu: context(menu) } : {}),
    }, label);
    return h("nav", { class: "sidebar", "aria-label": "Mazzi" },
      h("button", { class: "primary", "data-focus": "new", click: create }, "Nuovo mazzo"),
      h("div", { class: "tools" }, h("button", { "data-focus": "import", click: importList }, "Importa lista…"),
      h("button", { "data-focus": "import pso", click: importPSO }, "Importa da PSO…"),
      h("button", { "data-focus": "compare", "aria-pressed": String(mode === "comparing"), click: () => startComparing(deckID) }, "Confronto"),
      h("button", { "data-focus": "analytics", "aria-pressed": String(mode === "analytics"), click: () => startAnalytics(deckID) }, "Analytics")),
      ...avatarGroups(library.decks, catalog).map(({ id, title, folders }) => h("section", {},
        // Rilasciare sull'Avatar toglie il mazzo dalla cartella.
        dropFolder(h("h2", {}, toggle(id, title)), id, undefined),
        ...(isClosed(flipped, id) ? [] : folders.flatMap(({ name, decks }) => {
          if (name === undefined) return decks.map((d) => link(d, id, false));
          const folder = folderID(id, name);
          const header = h("h3", {}, toggle(folder, name, (at) => openMenu(`Cartella ${name}`, at, folderItems(decks[0]!))));
          return [dropFolder(header, id, name), ...(isClosed(flipped, folder) ? [] : decks.map((d) => link(d, id, true)))];
        })))),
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
          { label: "Nuovo mazzo", run: create }, { label: "Importa lista…", run: importList },
          { label: "Importa da PSO…", run: importPSO }, { label: "Confronto", run: () => startComparing(deckID) },
          { label: "Analytics", run: () => startAnalytics(deckID) },
          { label: "Recupera mazzo…", run: recover },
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
      { label: "Mostra la carta", run: () => pane.show(item.card, item.name) }, ...entryItems([item], at),
    ]),
    dragCard: (node, item) => draggable(node, item.name, () => ({ kind: "cards", ids: [entryID(item.entry)] })),
    dropZone,
  });

  const statistics = { library, catalog, preferences: prefs, changed: () => { remember(); draw(); }, close: stopOther };
  const analyticsPane = new AnalyticsPane({
    ...statistics, choose: (id) => { deckID = id; selection = nothing; hovered = undefined; draw(); },
  });
  const comparePane = new ComparePane({
    ...statistics, redraw: () => draw(),
    show: (card, opened) => {
      compared = card;
      if (opened && isNarrow()) previewOpen = true;
      drawCompared();
      if (previewOpen) preview.querySelector("button")?.focus();
    },
  });

  /** I comandi per le carte scelte, in fondo all'elenco. */
  const bar = h("div", { class: "selection-bar", role: "group", "aria-label": "Carte scelte" });
  function drawBar() {
    const list = chosen();
    bar.hidden = !choosing && list.length < 2;
    if (bar.hidden) return;
    const entries = entriesOf(list);
    const moves = moveItems(list);
    bar.replaceChildren(
      h("p", { role: "status" }, entries.length === 1 ? "1 carta scelta" : `${entries.length} carte scelte`),
      h("button", {
        "data-focus": "bar move", disabled: moves.length === 0, "aria-haspopup": "menu",
        click: (event: Event) => openMenu("Sposta", below(event), moves),
      }, "Sposta…"),
      h("button", {
        "data-focus": "bar tags", disabled: list.length === 0, "aria-haspopup": "menu", click: (event: Event) => tagMenu(list, below(event)),
      }, "Tag…"),
      h("button", { "data-focus": "bar remove", disabled: list.length === 0, click: () => removeCards(list) }, "Rimuovi"),
      h("button", { "data-focus": "bar done", click: () => { choosing = false; selection = nothing; previewOpen = false; draw(); } }, "Fine"));
  }

  /** Le etichette della carta, dove il raggruppamento non le mostra già. */
  const labels = (current: Deck, { entry }: Item) =>
    (prefs.grouping === "tag" && entry.zone === "spellbook") || !Object.hasOwn(current.cardTags, entry.card) ? []
      : current.cardTags[entry.card]!.map((tag) => h("span", { class: "tag" }, tag));

  function groupSection(current: Deck, group: Group, title: string | undefined, className = "group") {
    const destination = tagDestination(current, group, prefs.grouping);
    const tag = destination?.name;
    const section = h("section", { class: className },
      title === undefined ? undefined : h("h2", tag === undefined ? {} : { contextmenu: context((at) => tagTitleMenu(tag, at)) },
        h("span", { class: "group-title" }, title), tag === undefined ? undefined : h("button", {
          class: "title-menu", "aria-label": `Comandi del tag ${tag}`, "aria-haspopup": "menu", "data-focus": `title ${tag}`,
          click: (event: Event) => tagTitleMenu(tag, below(event)),
        }, "⋯"), h("span", { class: "soft" }, String(count(group)))),
      h("div", { class: "cards" }, ...group.items.map((item) => prefs.gallery
        ? tile(item, tag)
        : cardButton(item, "row", tag, h("strong", {}, String(item.entry.count)), h("span", { class: "name" }, item.name),
          ...labels(current, item), item.card && symbols(item.card),
          h("span", { class: "cost soft" }, String(item.card?.engine.cost ?? ""))))),
      group.items.length ? undefined : h("p", { class: "empty soft" }, "Trascina qui"));
    return destination ? dropTag(section, tag) : section;
  }

  /** Spellbook, Atlas, e Collection sopra Maybeboard; dove non c'è posto le ultime due colonne si uniscono. */
  function listView(current: Deck) {
    const where = (z: Zone, className: string) => (z === zone ? className : `${className} other-zone`);
    const side = (z: Zone) => {
      const groups = sideGroups(current, z, prefs.grouping, catalog);
      const total_ = total(current, z);
      return dropZone(h("section", { class: where(z, "zone") },
        h("h2", { class: "zone-title" }, zoneLabels[z], h("span", { class: "soft" }, z === "collection" ? `${total_}/10` : String(total_))),
        ...groups.map((group) => groupSection(current, group, group.title === zoneLabels[z] ? undefined : group.title)),
        groups.length ? undefined : h("p", { class: "empty soft" }, "Trascina qui")), z);
    };
    const box = h("div", { class: "columns" });
    const apply = () => prefs.columns.forEach((width, index) => box.style.setProperty(`--c${index}`, `${width}fr`));
    const line = (index: number) => divider(`Larghezza della colonna ${index + 1}`, (pixels) => {
      const all = prefs.columns.reduce((sum, width) => sum + width, 0);
      prefs.columns = resized(prefs.columns, index, (pixels / box.clientWidth) * all);
      apply();
    }, remember, () => { prefs.columns = defaultColumns; apply(); remember(); });
    apply();
    box.append(
      dropZone(h("div", { class: "column" }, ...mainGroups(current, prefs.grouping, catalog).map((group) =>
        groupSection(current, group, group.title, where(group.items[0]?.entry.zone ?? "spellbook", "group"))),
        total(current, "spellbook") ? undefined : h("p", { class: where("spellbook", "empty soft") }, "Trascina qui le carte dello Spellbook")),
        "spellbook"),
      line(0), h("div", { class: "column" }, side("atlas")), line(1), h("div", { class: "column" }, side("collection"), side("maybeboard")));
    return h("div", { class: "list" }, box);
  }

  const galleryView = (current: Deck) => h("div", { class: "gallery" },
    ...gallerySections(current, prefs.grouping, catalog).map(({ title, group, zone: z }) =>
      dropZone(groupSection(current, group, title, z === zone ? "group" : "group other-zone"), z)));

  function body(current: Deck) {
    const present = zones.filter((z) => total(current, z) > 0);
    if (!present.includes(zone)) zone = present.includes("spellbook") ? "spellbook" : (present[0] ?? "spellbook");
    const tab = (label: string, on: boolean, click: () => void) =>
      h("button", { class: "segment", "data-focus": `tab ${label}`, "aria-pressed": String(on), click }, label);
    const view = (gallery: boolean) => () => { prefs.gallery = gallery; remember(); draw(); };
    const empty = current.entries.length === 0;
    return [
      h("header", {},
        h("div", { class: "title" }, h("h1", { title: current.name }, current.name),
          h("p", { class: "soft" }, `Spellbook ${total(current, "spellbook")}, Atlas ${total(current, "atlas")}, `
            + `Collection ${total(current, "collection")}`)),
        h("div", { class: "commands" },
          h("button", { class: "primary", "data-focus": "add", click: startAdding }, "Aggiungi carte"), ...history(),
          h("button", { "data-focus": "notes", click: () => editNotes(current) }, "Note"),
          h("button", {
            "data-focus": "more", "aria-haspopup": "menu", click: (event: Event) => deckMenu(current, below(event)),
          }, "Altro")),
        empty ? undefined : h("div", { class: "commands view" },
          h("div", { class: "segments", role: "group", "aria-label": "Vista" },
            tab("Elenco", !prefs.gallery, view(false)), tab("Galleria", prefs.gallery, view(true))),
          h("select", {
            "aria-label": "Raggruppa le carte", "data-focus": "grouping", change: (event: Event) => {
              const { value } = event.target as HTMLSelectElement;
              if (isGrouping(value)) prefs.grouping = value;
              remember();
              draw();
            },
          }, ...Object.entries(groupings).map(([key, label]) =>
            h("option", { value: key, selected: key === prefs.grouping }, `Per ${label.toLowerCase()}`))),
          h("button", {
            "data-focus": "choose", "aria-pressed": String(choosing), title: "Anche con Ctrl+clic e Maiusc+clic",
            click: () => { choosing = !choosing; if (!choosing) selection = nothing; draw(); },
          }, "Scegli"),
          h("button", {
            class: "wide", "data-focus": "preview", "aria-pressed": String(prefs.preview), title: "Mostra o nasconde la carta a lato",
            click: () => { prefs.preview = !prefs.preview; remember(); draw(); },
          }, "Anteprima"))),
      h("div", { class: "narrow zones", role: "group", "aria-label": "Zona" },
        ...present.map((z) => tab(`${zoneLabels[z]} ${total(current, z)}`, z === zone, () => { zone = z; draw(); }))),
      empty ? h("p", { class: "soft" }, "Questo mazzo non ha ancora carte.") : prefs.gallery ? galleryView(current) : listView(current),
      current.notes.trim() ? h("section", {}, h("h2", {}, "Note"), h("p", { class: "notes" }, current.notes)) : undefined,
      bar,
    ];
  }

  function draw() {
    if (isDragging()) return afterDrag(draw);
    updateVersions();
    updatePublish();
    // Si ridisegna tutto: chi usa la tastiera deve ritrovarsi dov'era, e l'elenco dei mazzi non deve saltare.
    const focus = root.contains(document.activeElement) ? (document.activeElement as HTMLElement).dataset.focus : undefined;
    const scroll = root.querySelector(".sidebar")?.scrollTop ?? 0;

    // All’inizio si riapre l’ultimo mazzo visto. Finché i mazzi non ci sono, quello ricordato non si tocca.
    deck = library.deck(deckID ?? prefs.deck) ?? library.deck(avatarGroups(library.decks, catalog)[0]?.folders[0]?.decks[0]?.id);
    deckID = deck?.id;
    if (deckID !== undefined && deckID !== prefs.deck) {
      prefs.deck = deckID;
      remember();
    }
    // Se la carta con il fuoco sparisce, si passa a quella che ne prende il posto.
    const place = items.findIndex((item) => `card ${item.id}` === focus);
    items = !deck ? [] : prefs.gallery
      ? gallerySections(deck, prefs.grouping, catalog).flatMap(({ group }) => group.items)
      : [mainGroups(deck, prefs.grouping, catalog),
        ...(["atlas", "collection", "maybeboard"] as const).map((z) => sideGroups(deck!, z, prefs.grouping, catalog))]
        .flat().flatMap((group) => group.items);
    selection = pruned(selection, items.map(({ id }) => id));
    if (selection.pinned === undefined) previewOpen = false;

    const shown = deck ? `${deck.id} ${avatarOf(deck)} ${deck.folder ?? ""}` : "";
    if (deck && shown !== revealed) flipped = reveal(flipped, deck);
    revealed = shown;

    if (!layout.isConnected) root.replaceChildren(layout);
    const { unreadable } = library;
    layout.querySelector(".sidebar")?.remove();
    layout.prepend(sidebar());
    if (!deck && mode === "adding") mode = "deck";
    layout.classList.toggle("adding", mode === "adding");
    if (mode === "adding" && deck) {
      // Il campo di ricerca non si stacca mai dalla pagina, o chi scrive perderebbe il cursore.
      if (pane.node.parentElement !== main) main.replaceChildren(pane.node);
      pane.update(deck);
      const top = preview.scrollTop;
      preview.classList.remove("open");
      preview.setAttribute("aria-label", "Carte del mazzo");
      preview.replaceChildren(...pane.deckList(deck));
      preview.scrollTop = top;
      pane.reveal(preview);
    } else if (mode === "analytics") {
      if (analyticsPane.node.parentElement !== main) main.replaceChildren(analyticsPane.node);
      analyticsPane.update(deckID);
    } else if (mode === "comparing") {
      if (comparePane.node.parentElement !== main) main.replaceChildren(comparePane.node);
      comparePane.update();
      preview.setAttribute("aria-label", "Carta");
      drawCompared();
    } else {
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
      drawPreview();
      drawBar();
    }
    layout.classList.toggle("no-side", mode === "deck" ? !prefs.preview : mode === "analytics" || (mode === "comparing" && comparePane.wide));
    layout.querySelector(".sidebar")!.scrollTop = scroll;
    if (focus !== undefined && !(document.activeElement as HTMLElement | null)?.dataset.focus) refocus(focus, place);
  }

  /** Ritrova il pulsante di prima; se non c'è più o è spento, quello accanto. */
  function refocus(key: string, place: number) {
    const find = (name: string) => root.querySelector<HTMLButtonElement>(`[data-focus="${CSS.escape(name)}"]`);
    const same = find(key) ?? (key.startsWith("less ") ? find(key.replace("less", "more")) : undefined)
      ?? (place >= 0 ? find(`card ${items[Math.min(place, items.length - 1)]?.id}`) : undefined)
      ?? (mode === "adding" ? find("search") : undefined);
    if (same?.disabled) same.parentElement?.querySelector<HTMLElement>("button:not(:disabled)")?.focus();
    else same?.focus();
  }

  // Nei campi di testo Ctrl+Z annulla ciò che si scrive, non le modifiche al mazzo.
  function shortcut(event: KeyboardEvent) {
    if (event.key === "Escape") return escape(event);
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

  /** Esc: chiude la ricerca, oppure toglie la scelta. Finestre, menu e campo di ricerca pieno pensano a sé. */
  function escape(event: KeyboardEvent) {
    if (event.defaultPrevented || document.querySelector("dialog[open], .menu")) return;
    if (mode === "adding") {
      if ((event.target as HTMLInputElement).type !== "search" || !(event.target as HTMLInputElement).value) stopAdding();
    } else if (previewOpen) closePreview();
    else if (mode !== "deck") {
      if (!(event.target as Element).matches("textarea, select")) stopOther();
    }
    else if (selection.ids.size) choose(nothing);
  }

  document.addEventListener("keydown", shortcut);
  library.onChange = (edited) => {
    draw();
    if (!edited) return;
    cloud.schedule();
    void keepStorage(navigator.storage, localStorage, Date.now());
  };
  cloud.onChange = draw;
  draw();
  if (linking) void finishLinking(linking);
  return () => {
    document.removeEventListener("keydown", shortcut);
    library.onChange = cloud.onChange = () => {};
  };
}
