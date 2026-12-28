// Il confronto fra due liste, zona per zona, e la scelta di quali (vedi `DeckDiff.swift` e `Comparison.swift`).
// Il Maybeboard non fa parte della lista. Una carta passata da una zona all'altra compare in tutte e due.

import type { Catalog } from "./catalog.js";
import type { Deck, DeckEntry, DeckVersion, Zone } from "./deck.js";
import { isCuriosaLink, parseList } from "./decklist.js";
import { swiftOrder } from "./versions.js";

export interface DiffRow {
  /** Slug. */
  card: string;
  name: string;
  mine: number;
  theirs: number;
}
export interface DiffSection {
  zone: Zone;
  rows: DiffRow[];
}
/** Positivo se l'altra lista ha più copie. */
export const delta = (row: DiffRow) => row.theirs - row.mine;

/** Le zone con almeno una carta in una delle due liste, con tutte le carte (anche quelle uguali). */
export function diff(mine: readonly DeckEntry[], theirs: readonly DeckEntry[], catalog: Catalog): DiffSection[] {
  return (["avatar", "spellbook", "atlas", "collection"] as const).flatMap((zone) => {
    const copies = (entries: readonly DeckEntry[]) => {
      const counts = new Map<string, number>();
      for (const { card, count, ...entry } of entries) {
        if (entry.zone === zone) counts.set(card, (counts.get(card) ?? 0) + count);
      }
      return counts;
    };
    const [a, b] = [copies(mine), copies(theirs)];
    const rows = [...new Set([...a.keys(), ...b.keys()])]
      .map((card) => ({ card, name: catalog.get(card)?.name ?? card, mine: a.get(card) ?? 0, theirs: b.get(card) ?? 0 }))
      .sort((x, y) => swiftOrder(x.name, y.name) || swiftOrder(x.card, y.card));
    return rows.length ? [{ zone, rows }] : [];
  });
}

/** Copie che l'altra lista ha in più e in meno. */
export function changes(sections: readonly DiffSection[]): { added: number; removed: number } {
  const deltas = sections.flatMap((section) => section.rows).map(delta);
  const sum = (values: number[]) => values.reduce((total, value) => total + value, 0);
  return { added: sum(deltas.filter((d) => d > 0)), removed: -sum(deltas.filter((d) => d < 0)) || 0 };
}

/** Di norma solo le differenze, senza le zone uguali. */
export const visibleSections = (sections: readonly DiffSection[], includingEqual: boolean): DiffSection[] =>
  includingEqual ? [...sections] : sections
    .map(({ zone, rows }) => ({ zone, rows: rows.filter((row) => delta(row) !== 0) }))
    .filter(({ rows }) => rows.length > 0);

// MARK: Quali liste

export interface Comparison {
  /** Il mazzo di partenza. */
  deckID?: string;
  source: "deck" | "text" | "version";
  /** L'altro mazzo, con `source` = deck. */
  otherID?: string;
  /** Due liste del mazzo di partenza, con `source` = version: senza valore è quella attuale. */
  from?: string;
  to?: string;
  /** Lista incollata, con `source` = text. */
  text: string;
}

export const alphabetical = new Intl.Collator("it", { numeric: true });
/** I mazzi scelti come altra lista: tutti tranne quello di partenza. */
export const candidates = ({ deckID }: Comparison, decks: readonly Deck[]) =>
  decks.filter((deck) => deck.id !== deckID).sort((a, b) => alphabetical.compare(a.name, b.name));

/** Le righe che non si riconoscono e restano fuori. Un link non è una lista: il sito non legge Curiosa. */
export const unknownLines = ({ source, text }: Comparison, catalog: Catalog) =>
  source === "text" && !isCuriosaLink(text) ? parseList(text, "", catalog).unknown : [];

/** Le due liste da confrontare; `other` manca finché non c'è nulla di utile. `versions` sono di tutti i mazzi. */
export function lists(
  comparison: Comparison, decks: readonly Deck[], versions: readonly DeckVersion[], catalog: Catalog,
): { base?: readonly DeckEntry[]; other?: readonly DeckEntry[] } {
  const { deckID, source, otherID, text } = comparison;
  const mine = decks.find((deck) => deck.id === deckID)?.entries;
  const version = (id: string | undefined) => versions.find((v) => v.id === id && v.deckID === deckID);
  const [from, to] = source === "version" ? [version(comparison.from), version(comparison.to)] : [];
  let other: readonly DeckEntry[] | undefined;
  if (source === "deck") other = candidates(comparison, decks).find((deck) => deck.id === otherID)?.entries;
  else if (source === "text") {
    const { entries } = parseList(text, "", catalog).deck;
    other = entries.length && !isCuriosaLink(text) ? entries : undefined;
  } else {
    // Una versione che non c'è più vale come la lista attuale; due volte la stessa non dice nulla.
    other = from?.id === to?.id ? undefined : to?.entries ?? mine;
  }
  const base = mine && (from?.entries ?? mine);
  return { ...(base ? { base } : {}), ...(other ? { other } : {}) };
}
