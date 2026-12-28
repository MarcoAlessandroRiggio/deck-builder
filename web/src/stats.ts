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

/** Tre siti e tre incantesimi, poi si pesca da dove si vuole. */
export class SampleHand {
  readonly hand: string[] = [];
  private readonly piles: Record<Pile, string[]>;

  constructor(entries: readonly DeckEntry[], random: () => number = Math.random) {
    const pile = (zone: Pile) => {
      const cards = entries.filter((entry) => entry.zone === zone).flatMap(({ card, count }) => Array<string>(count).fill(card));
      for (let i = cards.length - 1; i > 0; i -= 1) {
        const j = Math.floor(random() * (i + 1));
        [cards[i], cards[j]] = [cards[j]!, cards[i]!];
      }
      return cards;
    };
    this.piles = { atlas: pile("atlas"), spellbook: pile("spellbook") };
    for (const zone of ["atlas", "spellbook"] as const) for (let i = 0; i < 3; i += 1) this.draw(zone);
  }

  remaining(zone: Pile) { return this.piles[zone].length; }

  draw(zone: Pile) {
    const card = this.piles[zone].pop();
    if (card !== undefined) this.hand.push(card);
  }
}
