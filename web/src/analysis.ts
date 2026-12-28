// I calcoli lenti di Analytics: li esegue `analysis-worker.ts`, fuori dalla pagina, che così resta pronta.

import type { Card, Catalog } from "./catalog.js";
import type { DeckEntry } from "./deck.js";
import { merlinIndex, merlinSlug, type MerlinIndex } from "./merlin.js";
import {
  atlasProfile, maxMulligan, probabilities, siteColumns, sitesInPlay, thresholdTable, type Requirement, type Table,
} from "./odds.js";

/** Il mazzo con le sole carte che servono: il catalogo intero sarebbe lento da passare. */
export interface Material {
  entries: DeckEntry[];
  cards: Card[];
}
export type Job =
  | { kind: "table"; mulligan: number }
  | { kind: "odds"; requirement: Requirement; sites: number; mulligan: number }
  | { kind: "merlin"; share: number; sites: number };

export interface Odds {
  /** I siti in gioco, riportati fra quelli dell'Atlas. */
  sites: number;
  /** La stessa probabilità cambiando al più 0, 1, 2 e 3 siti. */
  byMulligan: number[];
  /** Con 1, 2, 3… siti in gioco. */
  chart: number[];
}
export interface Answers {
  table: Table;
  odds: Odds;
  merlin: MerlinIndex | undefined;
}

export const material = (entries: readonly DeckEntry[], catalog: Catalog): Material => ({
  entries: entries.map(({ card, zone, count }) => ({ card, zone, count })),
  cards: [...new Set([...entries.map((entry) => entry.card), merlinSlug])].flatMap((slug) => catalog.get(slug) ?? []),
});

export function answer(deck: Material, job: Job): Answers[Job["kind"]] {
  const catalog: Catalog = new Map(deck.cards.map((card) => [card.slug, card]));
  if (job.kind === "table") return thresholdTable(deck, catalog, job.mulligan);
  if (job.kind === "merlin") return merlinIndex(deck, catalog, job.share, job.sites);
  const profile = atlasProfile(deck, catalog);
  const sites = sitesInPlay(job.sites, profile.total);
  return {
    sites, byMulligan: Array.from({ length: maxMulligan + 1 }, (_, count) => probabilities(job.requirement, [sites], profile, count)[0]!),
    chart: probabilities(job.requirement, siteColumns(profile.total, 12), profile, job.mulligan),
  };
}
