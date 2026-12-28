// L'aggiunta di carte dentro la schermata del mazzo: la ricerca al centro e il mazzo a lato (vedi `AddCardsPane.swift`).

import { details, elementIcon, picture } from "./card-parts.js";
import { elementLabels, elements, type Card, type Catalog } from "./catalog.js";
import { room } from "./deck-edit.js";
import { entryID, total, zoneLabels, type Deck, type Zone } from "./deck.js";
import {
  best, cardSets, cardTypes, destinations, destinationZone, noFilter, search, searchAdjust, stepEntry,
  type Destination, type Filter,
} from "./search.js";
import { count as countOf, groupsIn, typeSections, type Group, type Item } from "./grouping.js";
import { dialog, h, pressable } from "./ui.js";

interface Host {
  catalog: Catalog;
  /** Annulla e Ripeti. */
  history: () => HTMLElement[];
  change: (work: (deck: Deck) => Deck) => Promise<void>;
  menu: (item: Item, at: { x: number; y: number }) => void;
  /** Rende la riga trascinabile, e un riquadro capace di ricevere: senza zona, Spellbook o Atlas secondo la carta. */
  dragCard: (node: HTMLElement, item: Item) => HTMLElement;
  dropZone: (node: HTMLElement, zone?: Zone) => HTMLElement;
  close: () => void;
}

/** Le immagini si chiedono solo per ciò che si guarda: i risultati arrivano a pagine. */
const page = 60;
const rarities = ["Ordinary", "Exceptional", "Elite", "Unique"];
const numbers = [0, 1, 2, 3, 4, 5, 6, 7];

export class AddPane {
  readonly node: HTMLElement;
  private filter: Filter = noFilter;
  private destination: Destination = "deck";
  private results: Card[] = [];
  private shown = page;
  private deck?: Deck;
  /** L'ultima voce aggiunta da qui: si evidenzia, e la prima volta si porta in vista. */
  private latest?: string;
  private unseen = false;

  private readonly head = h("header");
  private readonly tools = h("div", { class: "search-tools" });
  private readonly grid = h("div", { class: "results" });
  /** Sempre in fondo allo schermo, così «Mostra altre» non cambia posto. */
  private readonly shownCount = h("span", { class: "soft" });
  private readonly foot = h("div", { class: "more-bar", hidden: true }, this.shownCount,
    h("button", { "data-focus": "show more", click: () => this.more() }, "Mostra altre"));
  private readonly info = h("p", { class: "soft", role: "status" });
  private field = h("input") as HTMLInputElement;
  private cells = new Map<string, HTMLElement>();

  constructor(private readonly host: Host) {
    this.node = h("div", { class: "search" }, h("div", { class: "search-top" }, this.head, this.tools), this.grid, this.foot);
  }

  /** Si riparte senza filtri. */
  reset() {
    this.filter = noFilter;
    this.destination = "deck";
    this.latest = undefined;
    this.drawTools();
    this.find();
  }

  focus() { this.field.focus(); }

  // MARK: Ricerca

  private drawTools() {
    this.field = h("input", {
      type: "search", "aria-label": "Cerca carta", placeholder: "Cerca carta, testo, sottotipo", autocomplete: "off",
      spellcheck: "false", "data-focus": "search", enterkeyhint: "done",
      input: () => this.set({ text: this.field.value }),
      // Invio aggiunge il risultato migliore, per inserire le carte dalla tastiera.
      keydown: (event: KeyboardEvent) => {
        if (event.key !== "Enter" || event.isComposing) return;
        event.preventDefault();
        const card = best(this.results, this.filter.text);
        if (card) void this.adjust(card, 1);
      },
    }) as HTMLInputElement;
    this.field.value = this.filter.text;

    type Key = "type" | "rarity" | "cost" | "power" | "set";
    const choice = (label: string, key: Key, values: readonly (string | number)[]) => h("select", {
      "aria-label": label, "data-focus": `filter ${key}`, class: this.filter[key] === undefined ? "" : "on",
      change: (event: Event) => {
        const { value } = event.target as HTMLSelectElement;
        this.set({ [key]: value === "" ? undefined : typeof values[0] === "number" ? Number(value) : value });
        this.redrawTools(`filter ${key}`);
      },
    }, h("option", { value: "" }, label), ...values.map((value) =>
      h("option", { value: String(value), selected: this.filter[key] === value },
        typeof value === "number" ? `${label} ${value === 7 ? "7+" : value}` : value)));

    const { catalog } = this.host;
    const filtered = Object.entries(this.filter).some(([key, value]) =>
      key !== "text" && value !== undefined && !(Array.isArray(value) && value.length === 0));
    this.tools.replaceChildren(
      this.field,
      h("div", { class: "filters", role: "group", "aria-label": "Filtri" },
        ...elements.map((element) => {
          const on = this.filter.elements.includes(element);
          return h("button", {
            class: "element", title: elementLabels[element], "aria-label": elementLabels[element], "aria-pressed": String(on),
            "data-focus": `element ${element}`,
            click: () => {
              this.set({ elements: elements.filter((e) => (e === element ? !on : this.filter.elements.includes(e))) });
              this.redrawTools(`element ${element}`);
            },
          }, elementIcon(element));
        }),
        choice("Tipo", "type", cardTypes(catalog)), choice("Rarità", "rarity", rarities), choice("Costo", "cost", numbers),
        choice("Forza", "power", numbers), choice("Set", "set", cardSets(catalog))),
      h("div", { class: "filters" },
        h("div", { class: "segments", role: "group", "aria-label": "Aggiungi a" },
          ...Object.entries(destinations).map(([key, label]) => h("button", {
            class: "segment", "aria-pressed": String(key === this.destination), "data-focus": `to ${key}`,
            click: () => {
              this.destination = key as Destination;
              this.drawCells();
              this.redrawTools(`to ${key}`);
            },
          }, label))), this.info,
        filtered ? h("button", {
          click: () => {
            this.filter = { ...noFilter, text: this.filter.text };
            this.find();
            this.redrawTools("search");
          },
        }, "Azzera filtri") : undefined));
  }

  private redrawTools(focus: string) {
    this.drawTools();
    this.tools.querySelector<HTMLElement>(`[data-focus="${focus}"]`)?.focus();
  }

  private set(change: Partial<Record<keyof Filter, unknown>>) {
    this.filter = { ...this.filter, ...change } as Filter;
    this.find();
  }

  private find() {
    this.results = search(this.host.catalog, this.filter);
    this.shown = page;
    this.info.textContent = this.results.length === 1 ? "1 carta" : `${this.results.length} carte`;
    this.cells = new Map();
    this.grid.replaceChildren(...this.cards(0));
    this.drawFoot();
    this.drawCells();
  }

  /** I risultati da `from` in poi, fin dove si è arrivati. */
  private cards(from: number) {
    return this.results.slice(from, this.shown).map((card) => {
      const cell = h("div", { class: "copies" });
      this.cells.set(card.slug, cell);
      return h("div", { class: "result" },
        h("button", { class: "show", "aria-label": `Mostra ${card.name}`, click: () => this.show(card, card.name) },
          picture(card, card.name, true), h("span", {}, card.name)), cell);
    });
  }

  /** Le carte già in pagina non si toccano, e chi guarda resta dov'è. */
  private more() {
    const from = this.shown;
    this.shown += page;
    const cards = this.cards(from);
    this.grid.append(...cards);
    this.drawFoot();
    this.drawCells();
    if (this.foot.hidden) cards[0]?.querySelector<HTMLElement>(".show")?.focus({ preventScroll: true });
  }

  private drawFoot() {
    const total = this.results.length;
    this.foot.hidden = this.shown >= total;
    this.shownCount.textContent = `${this.shown} di ${total}`;
  }

  /** Solo le copie: le immagini restano dove sono. */
  private drawCells() {
    for (const card of this.results.slice(0, this.shown)) this.cells.get(card.slug)?.replaceChildren(this.copies(card));
  }

  private copies(card: Card): HTMLElement {
    const zone = destinationZone(this.destination, card);
    const count = this.count(card, zone);
    const isFull = this.deck !== undefined && room(this.deck, card, zone) === 0;
    const button = (delta: number, label: string, text: string, disabled = false) => h("button", {
      "aria-label": `${label} ${card.name}`, "data-focus": `${delta > 0 ? "more" : "less"} result ${card.slug}`, disabled,
      click: () => this.adjust(card, delta),
    }, text);
    if (count > 0 && zone === "avatar") return h("p", { class: "soft" }, "Avatar scelto");
    // Le copie consentite possono essere già in un'altra zona.
    if (count === 0) return button(1, isFull ? "Limite raggiunto:" : "Aggiungi", isFull ? "Limite raggiunto" : "Aggiungi", isFull);
    return h("div", { class: "stepper" }, button(-1, "Togli una copia di", "−"), h("strong", {}, String(count)),
      button(1, "Aggiungi una copia di", "+", isFull));
  }

  private count = (card: Card, zone: Zone) =>
    this.deck?.entries.find((entry) => entry.card === card.slug && entry.zone === zone)?.count ?? 0;

  private async adjust(card: Card, delta: number) {
    const zone = destinationZone(this.destination, card);
    const before = this.count(card, zone);
    const id = entryID({ card: card.slug, zone, count: 1 });
    if (delta > 0) this.mark(id);
    await this.host.change((deck) => searchAdjust(deck, card, zone, delta));
    const count = this.count(card, zone);
    if (count !== before) this.info.textContent = `${card.name}: ${count} in ${zoneLabels[zone]}`;
    else if (this.latest === id) this.latest = undefined;
  }

  private mark(id: string) {
    this.latest = id;
    this.unseen = true;
  }

  show(card: Card | undefined, name: string) {
    dialog(name, (close) => [
      h("div", { class: "details" }, ...details(card, name, "")),
      h("div", { class: "actions" }, h("button", { autofocus: true, click: close }, "Chiudi")),
    ]);
  }

  // MARK: Il mazzo

  update(deck: Deck) {
    this.deck = deck;
    this.head.replaceChildren(
      h("div", { class: "title" }, h("h1", { title: deck.name }, deck.name), h("p", { class: "soft" }, this.totals(deck))),
      h("div", { class: "commands" }, ...this.host.history(),
        h("button", { class: "primary", "data-focus": "done", click: this.host.close }, "Fatto")));
    this.drawCells();
  }

  private totals = (deck: Deck) =>
    (["spellbook", "atlas", "collection"] as const).map((zone) => `${zoneLabels[zone]} ${total(deck, zone)}`).join(", ");

  deckList(deck: Deck): HTMLElement[] {
    const { catalog, dropZone } = this.host;
    const section = (title: string, total: string, group: Group | undefined) => h("section", { class: "group" },
      h("h2", {}, title, h("span", { class: "soft" }, total)),
      ...(group?.items ?? []).map((item) => this.row(item, deck)),
      group?.items.length ? undefined : h("p", { class: "empty soft" }, "Trascina qui"));
    const [collection] = groupsIn(deck, ["collection"], "zone", catalog);
    const [maybeboard] = groupsIn(deck, ["maybeboard"], "zone", catalog);
    const main = typeSections(deck, catalog);
    return [
      h("p", { class: "deck-title soft" }, this.totals(deck)),
      dropZone(h("div", {}, ...(main.length ? main.map((group) => section(group.title, String(countOf(group)), group))
        : [h("p", { class: "deck-title" }, "Le carte aggiunte compaiono qui.")]))),
      dropZone(section(zoneLabels.collection, `${total(deck, "collection")}/10`, collection), "collection"),
      dropZone(section(zoneLabels.maybeboard, String(total(deck, "maybeboard")), maybeboard), "maybeboard"),
    ];
  }

  private row(item: Item, deck: Deck) {
    const { entry, card, name } = item;
    const id = entryID(entry);
    const step = (delta: number) => {
      if (delta > 0) this.mark(id);
      void this.host.change((d) => stepEntry(d, entry, delta, this.host.catalog));
    };
    const open = (event: MouseEvent) => {
      event.preventDefault();
      const { left, bottom } = (event.currentTarget as HTMLElement).getBoundingClientRect();
      this.host.menu(item, event.type === "contextmenu" && event.clientX ? { x: event.clientX, y: event.clientY } : { x: left, y: bottom });
    };
    return h("div", { class: id === this.latest ? "entry latest" : "entry" },
      this.host.dragCard(pressable(
        { class: "row", title: name, "data-focus": `entry ${id}`, "aria-haspopup": "menu", click: open, contextmenu: open },
        h("strong", {}, String(entry.count)), h("span", { class: "name" }, name)), item),
      ...(entry.zone === "avatar" ? [] : [
        h("button", { "aria-label": `Togli una copia di ${name}`, "data-focus": `less entry ${id}`, click: () => step(-1) }, "−"),
        h("button", {
          "aria-label": `Aggiungi una copia di ${name}`, "data-focus": `more entry ${id}`,
          disabled: card !== undefined && room(deck, card, entry.zone) === 0, click: () => step(1),
        }, "+"),
      ]));
  }

  /** Porta in vista la carta appena aggiunta, muovendo solo il riquadro del mazzo. */
  reveal(box: HTMLElement) {
    const row = box.querySelector<HTMLElement>(".latest");
    if (!this.unseen || !row) return;
    this.unseen = false;
    const [outer, inner] = [box.getBoundingClientRect(), row.getBoundingClientRect()];
    if (inner.top < outer.top || inner.bottom > outer.bottom) {
      box.scrollTop += inner.top - outer.top - outer.height / 2;
    }
  }
}
