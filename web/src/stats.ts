// Le statistiche del mazzo (vedi `DeckStats` in `Stats.swift`), l'indice delle corti (`CourtIndex.swift`) e la mano di prova.

import { elements, type Catalog, type Element } from "./catalog.js";
import type { Deck, DeckEntry, Zone } from "./deck.js";
import { swiftOrder } from "./versions.js";

export type Entries = Pick<Deck, "entries">;
/** Il giudizio di un indice; le parole cambiano da un indice all'altro. */
export type Verdict = "good" | "borderline" | "bad";

export interface DeckStats {
  /** Costo (7 = 7 o più) → tipo → carte dello Spellbook. */
  curve: Map<number, Map<string, number>>;
  /** Tipo → carte dello Spellbook, in ordine alfabetico. */
  types: [type: string, count: number][];
  averageCost: number;
  /** Per elemento: carte dello Spellbook che lo chiedono, soglia più alta e soglia data dai siti. */
  elements: Record<Element, { cards: number; highest: number; sites: number }>;
}

/** L'ultima colonna della curva: 7 o più. */
export const lastCost = 7;

export function deckStats({ entries }: Entries, catalog: Catalog): DeckStats {
  const curve: DeckStats["curve"] = new Map();
  const types = new Map<string, number>();
  const byElement = Object.fromEntries(elements.map((e) => [e, { cards: 0, highest: 0, sites: 0 }])) as DeckStats["elements"];
  let [sum, counted] = [0, 0];
  for (const { card: slug, zone, count } of entries) {
    const card = catalog.get(slug);
    if (!card) continue;
    if (zone === "atlas") for (const e of elements) byElement[e].sites += card.engine[e] * count;
    if (zone !== "spellbook") continue;
    const { type, cost } = card.engine;
    types.set(type, (types.get(type) ?? 0) + count);
    if (cost !== null) {
      const column = Math.min(cost, lastCost);
      const slices = curve.get(column) ?? new Map<string, number>();
      curve.set(column, slices.set(type, (slices.get(type) ?? 0) + count));
      sum += cost * count;
      counted += count;
    }
    for (const e of elements) {
      if (card.engine[e] <= 0) continue;
      byElement[e].cards += count;
      byElement[e].highest = Math.max(byElement[e].highest, card.engine[e]);
    }
  }
  return {
    curve, types: [...types].sort(([a], [b]) => swiftOrder(a, b)), averageCost: counted === 0 ? 0 : sum / counted, elements: byElement,
  };
}

/** Le carte del costo che ne ha di più. */
export const curveTop = ({ curve }: DeckStats) =>
  Math.max(0, ...[...curve.values()].map((slices) => [...slices.values()].reduce((sum, count) => sum + count, 0)));

// MARK: Indice delle corti

export interface CourtIndex {
  elites: number;
  uniques: number;
  spells: number;
  /** Mana (Court of Equity) o vite (Mobbed Court) in più per ogni magia lanciata, in media. */
  tax: number;
  /** Da 0 a 100: ogni centesimo di tassa toglie un punto. */
  score: number;
  verdict: Verdict;
}
export const courtLabels: Record<Verdict, string> = { good: "Sostenibile", borderline: "Al limite", bad: "Insostenibile" };

/** Quanto lo Spellbook regge le corti, che tassano di 1 le Elite e di 2 le Unique; manca se è vuoto. */
export function courtIndex({ entries }: Entries, catalog: Catalog): CourtIndex | undefined {
  let [elites, uniques, spells] = [0, 0, 0];
  for (const { card, zone, count } of entries) {
    if (zone !== "spellbook") continue;
    spells += count;
    const rarity = catalog.get(card)?.engine.rarity;
    if (rarity === "Elite") elites += count;
    else if (rarity === "Unique") uniques += count;
  }
  if (spells <= 0) return undefined;
  const tax = (elites + 2 * uniques) / spells;
  return {
    elites, uniques, spells, tax, score: Math.floor(Math.max(0, 1 - tax) * 100 + 1e-9),
    verdict: tax <= 0.25 + 1e-9 ? "good" : tax <= 0.5 + 1e-9 ? "borderline" : "bad",
  };
}

// MARK: Mano di prova

type Pile = Extract<Zone, "atlas" | "spellbook">;

/** Una carta in mano: le copie uguali restano distinte, ognuna con il suo numero. */
export interface Held { readonly id: number; readonly card: string; readonly zone: Pile }

/** Dove può stare una carta pescata, con il nome e il comando che ci porta una carta (`SampleHand.Place`). */
export const places = {
  hand: { label: "Mano", command: "Riprendi in mano" },
  cemetery: { label: "Cimitero", command: "Metti nel cimitero" },
  banished: { label: "Esilio", command: "Metti in esilio" },
} as const;
export type Place = keyof typeof places;
export const allPlaces = Object.keys(places) as Place[];

/** Quante carte si possono cambiare con il mulligan. */
export const mulliganLimit = 3;

/** Tre siti e tre incantesimi, un mulligan facoltativo, poi si pesca e si spostano le carte (`SampleHand` in `DeckCore`). */
export class SampleHand {
  /** Le carte in mano. */
  readonly cards: Held[] = [];
  private readonly away: Record<Exclude<Place, "hand">, Held[]> = { cemetery: [], banished: [] };
  /** Le carte arrivate con l'ultima pescata o con il mulligan; nessuna nella mano iniziale. */
  latest: ReadonlySet<number> = new Set();
  /** Si cambia una volta sola, prima di pescare o di spostare carte. */
  canMulligan: boolean;
  /** In cima c'è l'ultima carta dell'elenco. */
  private readonly piles: Record<Pile, string[]>;
  private nextID = 0;

  /** Da due mazzi già in ordine, con la prima carta in cima. */
  constructor(atlas: readonly string[], spellbook: readonly string[]) {
    this.piles = { atlas: [...atlas].reverse(), spellbook: [...spellbook].reverse() };
    for (const zone of ["atlas", "spellbook"] as const) {
      for (let i = 0; i < 3; i += 1) {
        const card = this.take(zone);
        if (card) this.cards.push(card);
      }
    }
    this.canMulligan = this.cards.length > 0;
  }

  static deal(entries: readonly DeckEntry[], random: () => number = Math.random) {
    const pile = (zone: Pile) => {
      const cards = entries.filter((entry) => entry.zone === zone).flatMap(({ card, count }) => Array<string>(count).fill(card));
      for (let i = cards.length - 1; i > 0; i -= 1) {
        const j = Math.floor(random() * (i + 1));
        [cards[i], cards[j]] = [cards[j]!, cards[i]!];
      }
      return cards;
    };
    return new SampleHand(pile("atlas"), pile("spellbook"));
  }

  remaining(zone: Pile) { return this.piles[zone].length; }

  from(zone: Pile) { return this.cards.filter((held) => held.zone === zone); }

  /** Le carte di un posto, nell'ordine in cui ci sono arrivate. */
  at(place: Place): readonly Held[] { return this.list(place); }

  placeOf(id: number) { return allPlaces.find((place) => this.list(place).some((held) => held.id === id)); }

  /** Il mazzo ha dato almeno una carta di questa zona, dovunque sia adesso. */
  hasDrawn(zone: Pile) { return allPlaces.some((place) => this.list(place).some((held) => held.zone === zone)); }

  /** Sposta una carta in fondo a un altro posto; se c'è già, o non esiste, non fa nulla. */
  move(id: number, place: Place) {
    const old = this.placeOf(id);
    if (old === undefined || old === place) return;
    const from = this.list(old);
    this.list(place).push(...from.splice(from.findIndex((held) => held.id === id), 1));
    this.latest = new Set([...this.latest].filter((other) => other !== id));
    this.canMulligan = false;
  }

  private list(place: Place) { return place === "hand" ? this.cards : this.away[place]; }

  draw(zone: Pile) {
    const card = this.take(zone);
    if (!card) return;
    this.cards.push(card);
    this.latest = new Set([card.id]);
    this.canMulligan = false;
  }

  /** Le carte scelte vanno in fondo al loro mazzo e altrettante ne prendono il posto; se non si può, non fa nulla. */
  mulligan(chosen: ReadonlySet<number>) {
    const places = [...this.cards.keys()].filter((index) => chosen.has(this.cards[index]!.id));
    if (!this.canMulligan || places.length === 0 || places.length > mulliganLimit) return;
    for (const index of places) this.piles[this.cards[index]!.zone].unshift(this.cards[index]!.card);
    const latest = new Set<number>();
    for (const index of places) {
      const card = this.take(this.cards[index]!.zone);
      if (!card) continue;
      this.cards[index] = card;
      latest.add(card.id);
    }
    this.latest = latest;
    this.canMulligan = false;
  }

  private take(zone: Pile): Held | undefined {
    const card = this.piles[zone].pop();
    return card === undefined ? undefined : { id: this.nextID++, card, zone };
  }
}

/** La scelta delle carte da cambiare dopo un clic su una di esse: oltre il limite non se ne aggiungono. */
export function toggling(id: number, chosen: ReadonlySet<number>): ReadonlySet<number> {
  if (chosen.has(id)) return new Set([...chosen].filter((other) => other !== id));
  return chosen.size < mulliganLimit ? new Set([...chosen, id]) : chosen;
}
