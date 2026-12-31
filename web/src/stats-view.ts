// Le statistiche di una lista (vedi `AnalyticsView.swift` e `ThresholdOddsView.swift`): in Analytics e, due per volta,
// nel Confronto. I calcoli lenti arrivano dal worker; finché mancano restano quelli di prima, attenuati.

import { material, type Answers, type Job, type Material, type Odds } from "./analysis.js";
import { atlasComposition } from "./atlas.js";
import { analyse } from "./analysis-client.js";
import { elementIcon } from "./card-parts.js";
import { elementLabels, elements, type Catalog, type Element as SpellElement } from "./catalog.js";
import { total, type DeckEntry } from "./deck.js";
import { columnChart } from "./chart.js";
import { courtIcon, merlinIcon } from "./index-icons.js";
import { goodAccess, merlinLabels, merlinShare, merlinSites, type Choice, type MerlinIndex } from "./merlin.js";
import {
  maxCost, maxMulligan, maxThreshold, modelSummary, mulliganLabel, noRequirement, requirementLabel, requirementOf, siteColumns,
  sitesInPlay, spellbookCards, textSites, weakness, type Requirement, type Row, type Table,
} from "./odds.js";
import { issues } from "./rules.js";
import { courtIndex, courtLabels, curveTop, deckStats, lastCost, type DeckStats, type Verdict } from "./stats.js";
import { h, keepingFocus, type Child } from "./ui.js";
import { chartTypes, decimal, percent, tablePercent, ticks, type Preferences } from "./view-logic.js";

export interface StatsHost {
  catalog: Catalog;
  /** I siti e la quota scelti per l'indice di Merlino valgono per tutte le viste. */
  preferences: Pick<Preferences, "merlinSites" | "merlinShare">;
  /** Una di quelle scelte è cambiata: si salva e si ridisegna. */
  changed: () => void;
}

const marks: Record<Verdict, string> = { good: "✓", borderline: "!", bad: "✕" };
const mark = (verdict: Verdict, label: string) =>
  h("span", { class: `mark ${verdict}`, role: "img", "aria-label": label }, marks[verdict]);
const capital = (text: string) => text[0]!.toUpperCase() + text.slice(1);
const nameOf = (element: SpellElement) => capital(elementLabels[element]);
const definite = (children: Child[]) => children.filter((child) => child !== undefined);
const siteCount = (count: number) => (count === 1 ? "1 sito" : `${count} siti`);

export class StatsView {
  readonly node: HTMLElement;
  private readonly summary = h("section", { class: "box summary" });
  private readonly curve = h("section", { class: "box curve" });
  private readonly elements = h("section", { class: "box elements" });
  private readonly composition = h("section", { class: "box atlas" });
  private readonly calculator = h("div", { class: "calculator" });
  private readonly table = h("div", { class: "odds-table" });
  private readonly merlin = h("section", { class: "box index", hidden: true });
  private readonly courts = h("section", { class: "box index" });
  private readonly fold: HTMLElement;
  private readonly mulligans: HTMLElement[];

  private entries: readonly DeckEntry[] = [];
  private deck: Material = { entries: [], cards: [] };
  private stats!: DeckStats;
  private atlas = 0;
  private top = 0;
  private open = false;
  private mulligan = 0;
  private requirement = noRequirement;
  private sites = 3;
  private shownDeck = "";
  private shownMerlin = "";
  /** L'ultima richiesta di ogni tipo: le risposte alle altre non servono più. */
  private readonly asked: Partial<Record<Job["kind"], number>> = {};

  /** `id` distingue i comandi di due viste nella stessa pagina. */
  constructor(private readonly host: StatsHost, private readonly id = "") {
    this.fold = h("button", {
      class: "fold", "aria-expanded": "false", "data-focus": this.key("calculator"), click: () => { this.open = !this.open; this.drawCalculator(); },
    }, "Calcolatore e grafico");
    this.mulligans = Array.from({ length: maxMulligan + 1 }, (_, count) => h("button", {
      class: "segment", "aria-pressed": String(count === 0), "data-focus": this.key(`mulligan ${count}`),
      click: () => {
        this.mulligan = count;
        this.mulligans.forEach((button, index) => button.setAttribute("aria-pressed", String(index === count)));
        this.askTable();
        this.askOdds();
      },
    }, mulliganLabel(count)));
    this.node = h("div", { class: "stats" }, h("div", { class: "stats-grid" }, this.summary, this.curve, this.elements, this.composition,
      h("section", { class: "box odds" }, h("div", { class: "box-head" }, h("h2", {}, "Probabilità di soglia"),
        h("div", { class: "segments", role: "group", "aria-label": "Mulligan", title: "Siti della mano iniziale cambiati al più al mulligan: solo quelli che non servono" },
          ...this.mulligans)), this.fold, this.calculator, this.table),
      this.merlin, this.courts));
  }

  private key(name: string) { return `stats ${this.id} ${name}`; }

  /** `top` è il costo con più carte fra le liste affiancate: con la stessa scala le curve si confrontano a occhio. */
  update(entries: readonly DeckEntry[], top = 0) {
    const { preferences, catalog } = this.host;
    if (top !== this.top) this.shownDeck = "";
    this.top = top;
    const deck = JSON.stringify(entries.map(({ card, zone, count }) => [card, zone, count]));
    const same = deck === this.shownDeck;
    if (!same) {
      this.shownDeck = deck;
      this.entries = entries;
      this.deck = material(entries, catalog);
      this.stats = deckStats({ entries }, catalog);
      this.atlas = entries.reduce((sum, { zone, count }) => (zone === "atlas" ? sum + Math.max(0, count) : sum), 0);
      this.drawSummary();
      this.drawCurve();
      this.drawElements();
      this.drawAtlas();
      this.drawCourts();
      this.drawCalculator();
      this.askTable();
    }
    const merlin = `${preferences.merlinSites} ${preferences.merlinShare}`;
    if (!same || merlin !== this.shownMerlin) {
      this.shownMerlin = merlin;
      this.ask(this.merlin, { kind: "merlin", sites: preferences.merlinSites, share: preferences.merlinShare }, (index) => this.drawMerlin(index));
    }
  }

  /** Chiede un calcolo e lo disegna in `place`, se intanto non ne è stato chiesto un altro. */
  private async ask<Kind extends Job["kind"]>(
    place: HTMLElement, job: Extract<Job, { kind: Kind }>, draw: (result: Answers[Kind]) => void,
  ) {
    const number = this.asked[job.kind] = (this.asked[job.kind] ?? 0) + 1;
    place.setAttribute("aria-busy", "true");
    try {
      const result: Answers[Kind] = await analyse<Kind>(this.deck, job);
      if (number === this.asked[job.kind]) keepingFocus(place, () => draw(result));
    } catch (error) {
      if (number !== this.asked[job.kind]) return;
      place.hidden = false;
      place.replaceChildren(h("p", { class: "warning" }, `${error instanceof Error ? error.message : ""} Ricarica la pagina.`));
    }
    if (number === this.asked[job.kind]) place.removeAttribute("aria-busy");
  }

  private stepper(name: string, label: string, value: number, [least, most, step]: [number, number, number], set: (value: number, change: number) => void) {
    const button = (delta: number, text: string, verb: string) => h("button", {
      "aria-label": `${verb}: ${label}`, "data-focus": this.key(`${name} ${verb}`),
      disabled: delta < 0 ? value <= least : value >= most, click: () => set(value + delta, delta),
    }, text);
    return h("span", { class: "stepper", role: "group", "aria-label": label },
      button(-step, "−", "Diminuisci"), h("strong", {}, String(value)), button(step, "+", "Aumenta"));
  }

  // MARK: Controlli, curva e corti

  /** I numeri del mazzo e, sotto, ciò che manca per il Constructed. */
  private drawSummary() {
    const deck = { entries: [...this.entries] };
    const found = issues(deck, this.host.catalog);
    const figure = (name: string, value: Child) => h("div", {}, h("span", { class: "soft" }, name), h("strong", {}, value));
    const verdict = found.length ? "borderline" : "good";
    this.summary.replaceChildren(h("div", { class: "figures" },
      figure("Spellbook", String(total(deck, "spellbook"))), figure("Atlas", String(total(deck, "atlas"))),
      figure("Costo medio", decimal(this.stats.averageCost, 1)),
      figure("Constructed", h("span", { class: `verdict ${verdict}` }, mark(verdict, ""),
        found.length === 0 ? "In regola" : found.length === 1 ? "1 avviso" : `${found.length} avvisi`))),
    ...(found.length ? [h("ul", { class: "issues" }, ...found.map((text) => h("li", {}, text)))] : []));
  }

  private drawElements() {
    this.elements.replaceChildren(h("h2", {}, "Elementi"), h("table", {},
      h("thead", {}, h("tr", {}, h("th", { scope: "col", "aria-label": "Elemento" }),
        ...["Carte", "Soglia max", "Dai siti"].map((name) => h("th", { scope: "col" }, name)))),
      h("tbody", {}, ...elements.map((element) => {
        const { cards, highest, sites } = this.stats.elements[element];
        return h("tr", { class: cards || sites ? "" : "none" }, h("th", { scope: "row" }, elementIcon(element), nameOf(element)),
          ...[cards, highest, sites].map((value) => h("td", {}, String(value))));
      }))));
  }

  private drawAtlas() {
    const deck = { entries: this.entries };
    const { total: all, rows, multiple, none, fromText } = atlasComposition(deck, this.host.catalog);
    const title = h("h2", {}, "Atlas");
    if (all === 0) return this.composition.replaceChildren(title, h("p", { class: "soft" }, "L’Atlas è vuoto."));
    const share = (count: number) => h("td", { class: "soft" }, percent(count / all, 0));
    const texts = textSites(deck, this.host.catalog).map((card) => card.name);
    const extra = (name: string, count: number) => h("tr", {}, h("th", { scope: "row" }, name), h("td", {}, String(count)), share(count),
      h("td", {}), h("td", {}), h("td", {}));
    this.composition.replaceChildren(title, h("div", { class: "scroll" }, h("table", {},
      h("thead", {}, h("tr", {}, h("th", { scope: "col" }, siteCount(all)),
        ...["Siti", "Dell’Atlas", "Soglia chiesta", "Soglia data"].map((name) => h("th", { scope: "col" }, name)),
        h("th", { scope: "col", "aria-label": "Avviso" }))),
      h("tbody", {}, ...rows.map(({ element, sites, asked, askedShare, givenShare, short }) =>
        h("tr", { class: sites || asked ? "" : "none" }, h("th", { scope: "row" }, elementIcon(element), nameOf(element)),
          h("td", {}, String(sites)), share(sites), h("td", {}, percent(askedShare, 0)), h("td", {}, percent(givenShare, 0)),
          h("td", { class: "warn" }, ...(short ? [h("span", { class: "verdict borderline" }, mark("borderline", "Pochi siti"), h("span", { class: "words", "aria-hidden": "true" }, "Pochi siti"))] : []))))),
      h("tbody", {}, extra("Più di un elemento", multiple), extra("Nessuna soglia", none),
        ...(fromText ? [extra("Soglia dal testo", fromText)] : [])))),
    h("p", { class: "soft note" }, "Soglia chiesta dallo Spellbook e data dai siti, in quota fra gli elementi. «!», pochi siti: la quota data è almeno "
      + "10 punti sotto a quella chiesta, o nessun sito dà l’elemento."
      + (texts.length ? ` Dal testo, fuori dalle quote: ${texts.join(", ")}.` : "")));
  }

  private drawCurve() {
    const { curve, types } = this.stats;
    const title = h("h2", {}, "Curva di mana");
    const shown = chartTypes(types.map(([type]) => type));
    const costs = Array.from({ length: lastCost + 1 }, (_, cost) => cost);
    const label = (cost: number) => (cost === lastCost ? `${cost}+` : String(cost));
    const count = (cost: number, type: string) => curve.get(cost)?.get(type) ?? 0;
    const all = (cost: number) => shown.reduce((sum, { type }) => sum + count(cost, type), 0);
    if (shown.length === 0) return this.curve.replaceChildren(title, h("p", { class: "soft" }, "Lo Spellbook è vuoto."));
    const steps = ticks(Math.max(this.top, curveTop(this.stats)));
    this.curve.replaceChildren(
      h("div", { class: "box-head" }, title,
        h("ul", { class: "legend" }, ...shown.map(({ type, color }) => h("li", {},
          h("span", { class: `swatch ${color}` }), type, h("span", { class: "soft" }, String(types.find(([name]) => name === type)![1])))))),
      columnChart({
        label: "Carte dello Spellbook per costo", axis: "Costo", ticks: steps.map((value) => [value, ""]),
        columns: costs.map((cost) => ({
          name: label(cost), cap: all(cost) ? String(all(cost)) : "",
          parts: shown.map(({ type, color }) => ({ value: count(cost, type), color })),
          tip: [`Costo ${label(cost)}`, ...shown.filter(({ type }) => count(cost, type)).map(({ type }) => `${count(cost, type)} ${type}`)],
        })),
      }),
      h("details", {}, h("summary", { "data-focus": this.key("curve table") }, "Mostra come tabella"), h("table", {},
        h("thead", {}, h("tr", {}, h("th", { scope: "col" }, "Costo"), ...costs.map((cost) => h("th", { scope: "col" }, label(cost))))),
        h("tbody", {}, ...shown.map(({ type }) =>
          h("tr", {}, h("th", { scope: "row" }, type), ...costs.map((cost) => h("td", {}, String(count(cost, type))))))))));
  }

  private indexCard(title: string, icon: Element, score: number, verdict: Verdict, label: string, rows: Child[], note: string): Child[] {
    const bar = h("span", { class: `bar ${verdict}`, "aria-hidden": "true" }, h("span"));
    (bar.firstChild as HTMLElement).style.width = `${score}%`;
    return [
      h("div", { class: "index-head" }, h("span", { class: "emblem" }, icon),
        h("div", {}, h("h2", {}, title), h("p", { class: "score" }, h("strong", {}, String(score)), h("span", { class: "soft" }, "su 100"))),
        h("span", { class: `verdict pill ${verdict}` }, mark(verdict, ""), label)),
      bar, h("div", {}, ...rows), h("p", { class: "soft note" }, note)];
  }

  private drawCourts() {
    const index = courtIndex({ entries: this.entries }, this.host.catalog);
    this.courts.hidden = !index;
    if (!index) return this.courts.replaceChildren();
    const row = (name: string, count: number, tax: number) => h("div", { class: "index-row" },
      h("span", {}, name), h("strong", {}, String(count)), h("span", { class: "soft" }, `+${tax} ciascuna`));
    this.courts.replaceChildren(...definite(this.indexCard("Indice delle corti", courtIcon(), index.score, index.verdict, courtLabels[index.verdict],
      [row("Unique nello Spellbook", index.uniques, 2), row("Elite nello Spellbook", index.elites, 1)],
      `In media ${decimal(index.tax, 2)} in più per magia: mana con Court of Equity, vite con Mobbed Court. `
        + `Contano le ${index.spells} carte dello Spellbook.`)));
  }

  // MARK: Merlino

  private drawMerlin(index: MerlinIndex | undefined) {
    this.merlin.hidden = !index;
    if (!index) return this.merlin.replaceChildren();
    const { preferences, changed } = this.host;
    const row = (
      text: string, value: number, verdict: Verdict, good: number, setting: (good: string) => string, field: "merlinSites" | "merlinShare", { least, most, step }: Choice, label: string,
    ) => h("div", { class: "index-row" }, h("span", {}, text),
      h("strong", {}, percent(value, 0), mark(verdict, merlinLabels[verdict])), h("span", { class: "soft" }, setting(percent(good, 0))),
      this.stepper(field, label, preferences[field], [least, most, step], (_, change) => {
        // Con clic veloci il numero scritto può essere ancora quello di prima.
        preferences[field] = Math.min(Math.max(preferences[field] + change, least), most);
        changed();
      }));
    this.merlin.replaceChildren(...definite(this.indexCard("Indice di Merlino", merlinIcon(), index.score, index.verdict, merlinLabels[index.verdict], [
      row("Lanciare Merlin", index.access, index.accessVerdict, goodAccess, (good) => `Siti in gioco; bene da ${good}`, "merlinSites", merlinSites, "Siti in gioco"),
      row("La prossima magia è una magic lanciabile", index.share, index.shareVerdict, index.goodShare, () => "Quota che va bene, in %", "merlinShare", merlinShare,
        "Soglia delle magic per «Giocabile», in percentuale"),
    ], `Magic nello Spellbook: ${index.magics} su ${index.spells}`
      + `${index.inDeck ? " (Merlin escluso). " : ". Merlin non è nel mazzo: la stima è per se lo aggiungi. "}`
      + "Vale la condizione più debole. Senza mulligan.")));
  }

  // MARK: Soglie

  private pips({ threshold }: Requirement) {
    const box = h("span", { class: "symbols", "aria-hidden": "true" });
    elements.forEach((element, i) => { for (let n = 0; n < threshold[i]!; n += 1) box.append(elementIcon(element)); });
    return box;
  }

  private askTable() { void this.ask(this.table, { kind: "table", mulligan: this.mulligan }, (table) => this.drawTable(table)); }

  private drawTable({ sites, rows }: Table) {
    if (rows.length === 0) {
      return this.table.replaceChildren(h("p", { class: "soft" }, sites.length ? "Lo Spellbook è vuoto." : "L’Atlas è vuoto."));
    }
    const title = ({ kind, requirement }: Row, index: number) => {
      if (kind === "castAtCost") {
        return [h("strong", {}, "Si lanciano al loro costo?"), h("span", { class: "soft" }, "Carte che costano quanto i siti in gioco, pesate per copie")];
      }
      const content = kind === "threshold" ? [this.pips(requirement), requirementLabel(requirement)]
        : [h("strong", {}, "Tutte le soglie insieme"), h("span", { class: "soft" }, this.pips(requirement), " la più alta di ogni elemento")];
      return [h("button", {
        class: kind, title: "Usa questa soglia nel calcolatore", "data-focus": this.key(`row ${index}`),
        ...(kind === "threshold" ? {} : { "aria-label": `Tutte le soglie insieme: ${requirementLabel(requirement)}` }),
        click: () => { this.open = true; this.setRequirement(requirement); this.fold.scrollIntoView({ block: "nearest" }); },
      }, ...content)];
    };
    const cell = (value: number | null) => {
      const node = h("td", { class: value ? "" : "none" }, value === null ? "—" : tablePercent(value));
      const weak = value ? weakness(value) : 0;
      if (weak > 0) node.classList.add("weak");
      node.style.setProperty("--tint", `${8 + 30 * weak}%`);
      return node;
    };
    this.table.replaceChildren(h("table", {},
      h("caption", { class: "soft" }, "In arancio le probabilità sotto il 75%, più intenso dove sono più basse. Un clic su una soglia la porta nel calcolatore."),
      h("thead", {}, h("tr", {}, h("th", { scope: "col" }, "Siti in gioco"),
        ...sites.map((count) => h("th", { scope: "col", "aria-label": siteCount(count) }, String(count))))),
      h("tbody", {}, ...rows.map((row, index) =>
        h("tr", { class: row.kind }, h("th", { scope: "row" }, ...title(row, index)), ...row.values.map(cell))))));
  }

  private setRequirement(requirement: Requirement) {
    this.requirement = requirement;
    this.drawCalculator();
  }

  private readonly editor = h("div", { class: "editor" });
  private readonly result = h("div", { class: "result-odds" });

  private drawCalculator() {
    this.fold.setAttribute("aria-expanded", String(this.open));
    this.calculator.hidden = !this.open;
    if (!this.open) return;
    keepingFocus(this.calculator, () => {
      const { catalog } = this.host;
      const deck = { entries: [...this.entries] };
      const { threshold, cost } = this.requirement;
      const cards = spellbookCards(deck, catalog);
      const choose = h("select", {
        "aria-label": "Soglia da una carta", "data-focus": this.key("from card"), disabled: cards.length === 0, change: (event: Event) => {
          const card = catalog.get((event.target as HTMLSelectElement).value);
          if (card) this.setRequirement(requirementOf(card));
        },
      }, h("option", { value: "" }, "Da una carta…"), ...cards.map((card) => h("option", { value: card.slug }, card.name)));
      this.editor.replaceChildren(
        h("div", { class: "commands" }, choose, h("button", {
          "data-focus": this.key("clear"), disabled: threshold.every((value) => value === 0) && cost === 0, click: () => this.setRequirement(noRequirement),
        }, "Azzera")),
        ...elements.map((element, i) => h("div", { class: "need" }, h("span", {}, elementIcon(element), nameOf(element)),
          this.stepper(element, `Soglia ${elementLabels[element]}`, threshold[i]!, [0, maxThreshold, 1], (value) =>
            this.setRequirement({ threshold: threshold.map((old, j) => (i === j ? value : old)), cost })))),
        h("div", { class: "need" }, h("span", {}, "Costo"),
          this.stepper("cost", "Costo", cost, [0, maxCost, 1], (value) => this.setRequirement({ threshold, cost: value }))),
        h("div", { class: "need" }, h("span", {}, "Siti in gioco"),
          this.stepper("sites", "Siti in gioco", sitesInPlay(this.sites, this.atlas), [1, Math.max(this.atlas, 1), 1], (value) => {
            this.sites = value;
            this.drawCalculator();
          })));
      this.calculator.replaceChildren(
        h("p", { class: "soft" }, modelSummary(textSites(deck, catalog).map((card) => card.name))),
        h("div", { class: "calculation" }, this.editor, this.result));
    });
    this.askOdds();
  }

  private askOdds() {
    if (!this.open) return;
    const job = { kind: "odds", requirement: this.requirement, sites: this.sites, mulligan: this.mulligan } as const;
    void this.ask(this.result, job, (odds) => this.drawOdds(odds, job.mulligan));
  }

  private drawOdds({ sites, byMulligan, chart }: Odds, mulligan: number) {
    if (this.atlas === 0) return this.result.replaceChildren(h("p", { class: "soft" }, "L’Atlas è vuoto."));
    this.result.replaceChildren(
      h("p", { class: "odds-value", role: "status" }, h("strong", {}, percent(byMulligan[mulligan]!, 1)),
        h("span", { class: "soft" }, ` di avere soglia e mana con ${siteCount(sites)} in gioco`)),
      h("p", { class: "soft" }, byMulligan.map((value, count) => `${count === 0 ? "Senza mulligan" : mulliganLabel(count)} ${percent(value, 1)}`).join(" · ")),
      columnChart({
        label: "Probabilità per siti in gioco", axis: "Siti in gioco", ticks: [0, 0.25, 0.5, 0.75, 1].map((value) => [value, percent(value, 0)]),
        columns: siteColumns(this.atlas, 12).map((count, i) => ({
          name: String(count), cap: count === sites ? percent(chart[i]!, 0) : "", tip: [siteCount(count), percent(chart[i]!, 1)],
          parts: [{ value: chart[i]!, color: count === sites ? "current" : "other" }],
        })),
      }));
  }
}
