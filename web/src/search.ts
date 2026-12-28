// La ricerca delle carte (vedi `CardFilter` e `CardCatalog` in `CardCatalog.swift`).

import { cardElements, typeline, type Card, type Catalog, type Element } from "./catalog.js";
import { add, adjust, room } from "./deck-edit.js";
import type { Deck, DeckEntry, Zone } from "./deck.js";
import { naturalZone } from "./rules.js";

export interface Filter {
  text: string;
  elements: readonly Element[];
  type?: string;
  rarity?: string;
  set?: string;
  /** 7 significa «7 o più», qui e in `power`. */
  cost?: number;
  /** Forza dei minion: basta l'attacco o la difesa. */
  power?: number;
}
export const noFilter: Filter = { text: "", elements: [] };

/** Senza maiuscole, accenti e punteggiatura; gli apostrofi non separano le parole. */
export const normalize = (text: string) =>
  text.normalize("NFD").replace(/\p{Mn}/gu, "").toLowerCase().replaceAll("ß", "ss").replace(/['’]/g, "")
    .split(/[^\p{Alphabetic}\p{N}]+/u).filter(Boolean).join(" ");

/** Le carte non cambiano: il testo in cui cercare si prepara una volta sola, non a ogni tasto. */
const haystacks = new WeakMap<Card, string>();
function haystack(card: Card): string {
  let text = haystacks.get(card);
  if (text === undefined) {
    const { rules, subtypes, keywords } = card.engine;
    haystacks.set(card, text = normalize([card.name, rules ?? "", typeline(card), ...subtypes, ...keywords].join(" ")));
  }
  return text;
}

const reaches = (value: number | null | undefined, wanted: number) =>
  typeof value === "number" && (wanted >= 7 ? value >= 7 : value === wanted);

export function matches(filter: Filter, card: Card, words = normalize(filter.text).split(" ")): boolean {
  const { type, rarity, cost, attack, defense } = card.engine;
  if (filter.type !== undefined && type !== filter.type) return false;
  if (filter.rarity !== undefined && rarity !== filter.rarity) return false;
  if (filter.set !== undefined && !card.printings.some((printing) => printing.set.name === filter.set)) return false;
  if (filter.cost !== undefined && !reaches(cost, filter.cost)) return false;
  if (filter.power !== undefined
    && !(type === "Minion" && (reaches(attack, filter.power) || reaches(defense, filter.power)))) return false;
  if (filter.elements.length > 0 && !cardElements(card).some((element) => filter.elements.includes(element))) return false;
  return words.every((word) => haystack(card).includes(word));
}

const byName = new Intl.Collator("it", { numeric: true });
const sorted = new WeakMap<Catalog, Card[]>();
/** Tutte le carte per nome. */
export function cardsByName(catalog: Catalog): Card[] {
  let cards = sorted.get(catalog);
  if (!cards) sorted.set(catalog, cards = [...catalog.values()].sort((a, b) => byName.compare(a.name, b.name)));
  return cards;
}

export function search(catalog: Catalog, filter: Filter): Card[] {
  const words = normalize(filter.text).split(" ");
  return cardsByName(catalog).filter((card) => matches(filter, card, words));
}

/** La carta che Invio aggiunge: nome esatto, poi nome che comincia così, poi la prima; nessuna senza testo. */
export function best(results: readonly Card[], text: string): Card | undefined {
  const query = normalize(text);
  if (!query) return undefined;
  return results.find((card) => normalize(card.name) === query)
    ?? results.find((card) => normalize(card.name).startsWith(query)) ?? results[0];
}

const names = new WeakMap<Catalog, Map<string, Card>>();
/** Per nome, tollerante a maiuscole, accenti e punteggiatura. */
export function cardNamed(catalog: Catalog, name: string): Card | undefined {
  let index = names.get(catalog);
  if (!index) {
    names.set(catalog, index = new Map());
    for (const card of cardsByName(catalog)) if (!index.has(normalize(card.name))) index.set(normalize(card.name), card);
  }
  return index.get(normalize(name));
}

export const cardTypes = (catalog: Catalog) => [...new Set([...catalog.values()].map((card) => card.engine.type))].sort();
export const cardSets = (catalog: Catalog) =>
  [...new Set([...catalog.values()].flatMap((card) => card.printings.map((printing) => printing.set.name)))].sort();

// MARK: Modifiche dalla ricerca

export const destinations = { deck: "Mazzo", collection: "Collection", maybeboard: "Maybeboard" } as const;
export type Destination = keyof typeof destinations;

export const destinationZone = (destination: Destination, card: Card): Zone =>
  destination === "deck" ? naturalZone(card) : destination;

/** Aggiunge solo se il limite lo consente; un Avatar nuovo sostituisce il precedente. */
export function searchAdjust(deck: Deck, card: Card, zone: Zone, delta: number): Deck {
  if (delta <= 0) return adjust(deck, card.slug, zone, delta);
  return room(deck, card, zone) === 0 ? deck : add(deck, card, zone);
}

/** Lo stesso per una voce del mazzo; una carta fuori dal catalogo non ha limiti noti. */
export function stepEntry(deck: Deck, entry: DeckEntry, delta: number, catalog: Catalog): Deck {
  const card = catalog.get(entry.card);
  return card ? searchAdjust(deck, card, entry.zone, delta) : adjust(deck, entry.card, entry.zone, delta);
}
