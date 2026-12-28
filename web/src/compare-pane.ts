// La schermata Confronto (vedi `CompareView.swift`). I campi restano sempre gli stessi elementi: un ridisegno (per
// esempio dopo una sincronizzazione) non chiude una scelta aperta e non sposta il cursore.

import type { Catalog } from "./catalog.js";
import { candidates, changes, delta, diff, lists, unknownLines, visibleSections, type Comparison } from "./comparison.js";
import { zoneLabels } from "./deck.js";
import { isCuriosaLink } from "./decklist.js";
import type { Library } from "./library.js";
import { h, versionTitle } from "./ui.js";

interface Host {
  library: Library;
  catalog: Catalog;
  /** Una carta indicata col mouse o con la tastiera; `open` se l'ha scelta apposta. */
  show: (card: string, open: boolean) => void;
  /** Le scelte sono cambiate. */
  redraw: () => void;
  close: () => void;
}
type Options = [value: string, label: string][];

export class ComparePane {
  readonly node: HTMLElement;
  private comparison: Comparison = { source: "deck", text: "" };
  private readonly mine = this.choice("Il mio mazzo", "deckID");
  private readonly other = this.choice("Altro mazzo", "otherID");
  private readonly from = this.choice("Da", "from");
  private readonly to = this.choice("A", "to");
  private readonly text = h("textarea", {
    rows: "6", spellcheck: "false", "data-focus": "compare text",
    input: () => { this.comparison.text = this.text.value; this.host.redraw(); },
  }) as HTMLTextAreaElement;
  private readonly equal = h("input", {
    type: "checkbox", "data-focus": "compare equal", change: () => this.host.redraw(),
  }) as HTMLInputElement;
  private readonly sources = ([["deck", "Un mio mazzo"], ["text", "Una lista"], ["version", "Due versioni"]] as const)
    .map(([source, label]) => ({
      source, button: h("button", {
        class: "segment", "data-focus": `compare ${source}`, click: () => { this.comparison.source = source; this.host.redraw(); },
      }, label),
    }));
  private readonly paste = h("label", {}, "Lista da confrontare", this.text);
  private readonly problem = h("p", { class: "warning unknown" });
  private readonly summary = h("p", { class: "compare-summary", role: "status" });
  private readonly equalLabel = h("label", { class: "check" }, this.equal, "Mostra le carte uguali");
  private readonly result = h("div", { class: "compare-result" });

  constructor(private readonly host: Host) {
    this.node = h("div", { class: "compare" },
      h("header", {}, h("div", { class: "title" }, h("h1", {}, "Confronto")),
        h("div", { class: "commands" }, h("button", { class: "primary", "data-focus": "compare done", click: host.close }, "Fatto"))),
      h("div", { class: "compare-lists" },
        h("div", {}, h("h2", {}, "Il mio mazzo"), this.mine.label),
        h("div", {}, h("h2", {}, "L’altra lista"),
          h("div", { class: "segments", role: "group", "aria-label": "L’altra lista" }, ...this.sources.map(({ button }) => button)),
          this.other.label, this.paste, this.from.label, this.to.label, this.problem)),
      h("div", { class: "compare-head" }, this.summary, this.equalLabel), this.result);
  }

  /** Senza `start` si confronta il mazzo `deckID` con un altro; con `start` due sue liste. */
  begin(deckID: string | undefined, start?: Pick<Comparison, "from" | "to">) {
    const single = this.host.library.decks.length < 2;
    this.comparison = {
      ...(deckID === undefined ? {} : { deckID }), ...start, text: this.comparison.text,
      source: start ? "version" : single ? "text" : "deck",
    };
  }

  focus() { this.mine.select.focus(); }

  private choice(name: string, field: "deckID" | "otherID" | "from" | "to") {
    const select = h("select", {
      "data-focus": `compare ${field}`, "aria-label": name,
      change: () => {
        const { [field]: _, ...rest } = this.comparison;
        this.comparison = { ...rest, ...(select.value ? { [field]: select.value } : {}) };
        this.host.redraw();
      },
    }) as HTMLSelectElement;
    let shown = "";
    /** Rifà le voci solo se sono cambiate. Un valore sparito torna alla prima. */
    const update = (options: Options, value: string | undefined) => {
      const key = JSON.stringify(options);
      if (key !== shown) select.replaceChildren(...options.map(([id, label]) => h("option", { value: id }, label)));
      shown = key;
      select.value = options.some(([id]) => id === value) ? value! : "";
    };
    // I due mazzi hanno già il titolo sopra.
    return { select, update, label: h("label", {}, field === "from" || field === "to" ? name : undefined, select) };
  }

  update() {
    const { library, catalog, show } = this.host;
    const { comparison } = this;
    const { source, deckID } = comparison;
    const versions = deckID === undefined ? [] : library.versions(deckID);
    const decks = library.decks;
    const names = (list: typeof decks): Options => [["", "Scegli un mazzo…"], ...list.map(({ id, name }): [string, string] => [id, name])];
    this.mine.update(names(candidates({ source, text: "" }, decks)), deckID);
    this.other.update(names(candidates(comparison, decks)), comparison.otherID);
    const saved: Options = [["", "Lista attuale"], ...versions.map((version): [string, string] => [version.id, versionTitle(version)])];
    this.from.update(saved, comparison.from);
    this.to.update(saved, comparison.to);

    for (const { source: name, button } of this.sources) button.setAttribute("aria-pressed", String(name === source));
    this.other.label.hidden = source !== "deck";
    this.paste.hidden = source !== "text";
    this.from.label.hidden = this.to.label.hidden = source !== "version" || versions.length === 0;
    const unknown = unknownLines(comparison, catalog);
    this.problem.textContent = source === "version" && deckID !== undefined && versions.length === 0
      ? "Questo mazzo non ha versioni salvate."
      : source === "text" && isCuriosaLink(comparison.text) ? "Il sito non legge i link di Curiosa: incolla qui la lista del mazzo."
      : unknown.length ? `Non riconosciuto, quindi escluso dal confronto: ${unknown.join(" · ")}` : "";

    const { base, other } = lists(comparison, decks, versions, catalog);
    this.equalLabel.hidden = !base || !other;
    if (!base || !other) {
      this.summary.textContent = "Scegli le due liste da confrontare.";
      this.result.replaceChildren();
      return;
    }
    const sections = diff(base, other, catalog);
    const { added, removed } = changes(sections);
    this.summary.textContent = added + removed === 0 ? "Le due liste sono uguali."
      : `Nella seconda lista: ${added} in più, ${removed} in meno.`;
    const [left, right] = source === "version" ? ["Da", "A"] : ["Qui", "Altra"];
    this.result.replaceChildren(
      ...visibleSections(sections, this.equal.checked).map(({ zone, rows }) => h("table", {},
        h("thead", {}, h("tr", {}, h("th", { scope: "col" }, zoneLabels[zone]), h("th", { scope: "col" }, left!),
          h("th", { scope: "col" }, right!), h("th", { scope: "col" }, "Diff."))),
        h("tbody", {}, ...rows.map((row) => {
          const change = delta(row);
          const see = () => show(row.card, false);
          return h("tr", { mouseenter: see },
            h("th", { scope: "row" }, h("button", {
              class: "row", "data-focus": `compare ${zone}/${row.card}`, focus: see, click: () => show(row.card, true),
            }, row.name)),
            h("td", {}, String(row.mine)), h("td", {}, String(row.theirs)),
            h("td", { class: change > 0 ? "more" : "less" }, change === 0 ? "" : change > 0 ? `+${change}` : `−${-change}`));
        })))),
      h("p", { class: "soft" }, "Il Maybeboard non si confronta."));
  }
}
