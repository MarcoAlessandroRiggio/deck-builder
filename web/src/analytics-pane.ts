// La schermata Analytics: un mazzo e le sue statistiche. Come il Confronto, resta la stessa fra un ridisegno e l'altro.

import { alphabetical } from "./comparison.js";
import type { Library } from "./library.js";
import { StatsView, type StatsHost } from "./stats-view.js";
import { h } from "./ui.js";

interface Host extends StatsHost {
  library: Library;
  choose: (deckID: string) => void;
  close: () => void;
}

export class AnalyticsPane {
  readonly node: HTMLElement;
  private readonly stats: StatsView;
  private readonly select = h("select", {
    "aria-label": "Mazzo da analizzare", "data-focus": "analytics deck", change: () => this.host.choose(this.select.value),
  }) as HTMLSelectElement;
  private readonly empty = h("p", { class: "soft" }, "Crea o importa un mazzo per analizzarlo.");
  private shown = "";

  constructor(private readonly host: Host) {
    this.stats = new StatsView(host);
    this.node = h("div", { class: "analytics" },
      h("header", {}, h("div", { class: "title" }, h("h1", {}, "Analytics")),
        h("div", { class: "commands" }, this.select,
          h("button", { class: "primary", "data-focus": "analytics done", click: host.close }, "Fatto"))),
      this.empty, this.stats.node);
  }

  focus() { this.select.focus(); }

  update(deckID: string | undefined) {
    const decks = this.host.library.decks.toSorted((a, b) => alphabetical.compare(a.name, b.name));
    const key = JSON.stringify(decks.map(({ id, name }) => [id, name]));
    if (key !== this.shown) this.select.replaceChildren(...decks.map(({ id, name }) => h("option", { value: id }, name)));
    this.shown = key;
    const deck = decks.find(({ id }) => id === deckID);
    this.select.hidden = this.stats.node.hidden = !deck;
    this.empty.hidden = deck !== undefined;
    if (!deck) return;
    this.select.value = deck.id;
    this.stats.update(deck.entries);
  }
}
