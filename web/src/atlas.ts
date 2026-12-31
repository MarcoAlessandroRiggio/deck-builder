// La composizione dell'Atlas (vedi `AtlasComposition.swift`): gli elementi dati dai siti e se bastano per lo Spellbook.

import { elements, type Catalog, type Element } from "./catalog.js";
import { textKinds } from "./odds.js";
import type { Entries } from "./stats.js";

export interface AtlasRow {
  element: Element;
  /** Siti che danno l'elemento, anche insieme ad altri. */
  sites: number;
  /** Soglia stampata sullo Spellbook e sui siti, sommando le copie, e la sua quota su tutti gli elementi. */
  asked: number;
  given: number;
  askedShare: number;
  givenShare: number;
  /** I siti ne danno poco rispetto a quanto lo Spellbook ne chiede. */
  short: boolean;
}

export interface AtlasComposition {
  rows: AtlasRow[];
  total: number;
  /** Siti che danno più di un elemento, nessuna soglia, o soglia per effetto del testo. */
  multiple: number;
  none: number;
  fromText: number;
}

/** Un elemento è scoperto se la quota data è sotto a quella chiesta di almeno un decimo del totale. */
const tolerance = 10;

export function atlasComposition({ entries }: Entries, catalog: Catalog): AtlasComposition {
  const sites = elements.map(() => 0);
  const asked = elements.map(() => 0);
  const given = elements.map(() => 0);
  let [total, multiple, none, fromText] = [0, 0, 0, 0];
  for (const { card, zone, count } of entries) {
    if (count <= 0 || (zone !== "spellbook" && zone !== "atlas")) continue;
    const engine = catalog.get(card)?.engine;
    const threshold = elements.map((element) => engine?.[element] ?? 0);
    if (zone === "spellbook") {
      threshold.forEach((value, i) => { asked[i]! += value * count; });
      continue;
    }
    total += count;
    if (textKinds.has(card)) {
      fromText += count;
      continue;
    }
    threshold.forEach((value, i) => {
      if (value <= 0) return;
      sites[i]! += count;
      given[i]! += value * count;
    });
    const different = threshold.filter((value) => value > 0).length;
    if (different === 0) none += count;
    else if (different > 1) multiple += count;
  }
  const sum = (values: number[]) => values.reduce((all, value) => all + value, 0);
  const [allAsked, allGiven] = [sum(asked), sum(given)];
  return {
    total, multiple, none, fromText,
    rows: elements.map((element, i) => {
      const [a, g] = [asked[i]!, given[i]!];
      return {
        element, sites: sites[i]!, asked: a, given: g,
        askedShare: allAsked === 0 ? 0 : a / allAsked, givenShare: allGiven === 0 ? 0 : g / allGiven,
        // Con gli interi il confronto al limite è esatto.
        short: total > 0 && a > 0 && (g === 0 || tolerance * (a * allGiven - g * allAsked) >= allAsked * allGiven),
      };
    }),
  };
}
