// Le modifiche a un mazzo, con le regole delle app (vedi `Deck.swift`). Ogni funzione restituisce un mazzo nuovo e
// lascia com'è quello ricevuto; se non c'è nulla da cambiare restituisce lo stesso. `updatedAt` lo mette chi salva.

import type { Card, Catalog } from "./catalog.js";
import { entryID, type Deck, type DeckEntry, type DeckVersion, type Zone } from "./deck.js";
import { copyLimit, naturalZone } from "./rules.js";

/** Il testo come lo confronta Swift, per cui «à» è la stessa lettera anche se scritta con l'accento separato. */
const canonical = (text: string) => text.normalize("NFC");

// MARK: Carte

/**
 * Copie che si possono ancora mettere nella zona; `undefined` se non c'è limite. Spellbook, Atlas e Collection si
 * contano insieme, il Maybeboard a parte.
 */
export function room(deck: Deck, card: Card, zone: Zone): number | undefined {
  const limit = copyLimit(card);
  if (limit === undefined) return undefined;
  const outside = zone === "maybeboard";
  const used = deck.entries
    .filter((entry) => entry.card === card.slug && (entry.zone === "maybeboard") === outside)
    .reduce((sum, entry) => sum + entry.count, 0);
  return Math.max(0, limit - used);
}

/** Quante delle `copies` possono cambiare zona. Fra zone del mazzo il totale non cambia. */
function movable(deck: Deck, copies: number, slug: string, from: Zone, to: Zone, catalog: Catalog): number {
  const card = catalog.get(slug);
  if ((from === "maybeboard") === (to === "maybeboard") || !card) return copies;
  return Math.min(copies, room(deck, card, to) ?? copies);
}

/** Aggiunge (o toglie, con `delta` negativo) copie, senza controllare i limiti; a zero la voce sparisce. */
export function adjust(deck: Deck, card: string, zone: Zone, delta: number): Deck {
  const index = deck.entries.findIndex((entry) => entry.card === card && entry.zone === zone);
  const found = deck.entries[index];
  if (!found) return delta > 0 ? { ...deck, entries: [...deck.entries, { card, zone, count: delta }] } : deck;
  const count = found.count + delta;
  return { ...deck, entries: deck.entries.toSpliced(index, 1, ...(count > 0 ? [{ ...found, count }] : [])) };
}

/** Senza `zone` la carta va nella sua. L'Avatar è uno solo: il nuovo sostituisce il precedente. */
export function add(deck: Deck, card: Card, zone: Zone = naturalZone(card), count = 1): Deck {
  if (zone !== "avatar") return adjust(deck, card.slug, zone, count);
  const others = deck.entries.filter((entry) => entry.zone !== "avatar");
  const same = deck.entries.find((entry) => entry.zone === zone && entry.card === card.slug);
  return { ...deck, entries: [...others, { ...same, card: card.slug, zone, count: 1 }] };
}

/**
 * I campi che non conosciamo seguono la carta solo se si spostano tutte le copie: di una parte non si sa se valgano.
 * Dove la carta c'è già, vincono i campi di là.
 */
function transfer(deck: Deck, entry: DeckEntry, zone: Zone, copies: number, catalog: Catalog): Deck {
  const moved = movable(deck, copies, entry.card, entry.zone, zone, catalog);
  if (moved <= 0) return deck;
  const next = adjust(adjust(deck, entry.card, entry.zone, -moved), entry.card, zone, moved);
  if (moved !== entry.count) return next;
  const index = next.entries.findIndex((other) => other.card === entry.card && other.zone === zone);
  return { ...next, entries: next.entries.with(index, { ...entry, ...next.entries[index]! }) };
}

const find = (deck: Deck, id: string) => deck.entries.find((entry) => entryID(entry) === id);

/** Sposta tutte le copie; da e verso il Maybeboard solo quelle che il limite consente. */
export function move(deck: Deck, id: string, zone: Zone, catalog: Catalog): Deck {
  const entry = find(deck, id);
  return entry && entry.zone !== zone ? transfer(deck, entry, zone, entry.count, catalog) : deck;
}

/** In Spellbook e Atlas entrano solo le carte di quel tipo; l'Avatar non si trascina. */
export function canDrag(deck: Deck, id: string, zone: Zone, catalog: Catalog): boolean {
  const entry = find(deck, id);
  if (!entry || entry.zone === zone || entry.zone === "avatar" || zone === "avatar") return false;
  if (movable(deck, 1, entry.card, entry.zone, zone, catalog) <= 0) return false;
  const card = catalog.get(entry.card);
  return zone === "collection" || zone === "maybeboard" || (card !== undefined && naturalZone(card) === zone);
}

/** Sposta per trascinamento: `copies` copie, o tutte. Se non si può, il mazzo resta lo stesso. */
export function drag(deck: Deck, id: string, zone: Zone, catalog: Catalog, copies?: number): Deck {
  const entry = find(deck, id);
  if (!entry || !canDrag(deck, id, zone, catalog)) return deck;
  return transfer(deck, entry, zone, Math.max(0, Math.min(copies ?? entry.count, entry.count)), catalog);
}

/** Spellbook o Atlas, per chi rilascia sul «Mazzo»; `undefined` per l'Avatar e le carte sconosciute. */
export function mainZone(deck: Deck, id: string, catalog: Catalog): Zone | undefined {
  const card = catalog.get(find(deck, id)?.card ?? "");
  const zone = card && naturalZone(card);
  return zone === "avatar" ? undefined : zone;
}

/** Toglie del tutto alcune voci. */
export function removeEntries(deck: Deck, ids: readonly string[]): Deck {
  const entries = deck.entries.filter((entry) => !ids.includes(entryID(entry)));
  return entries.length === deck.entries.length ? deck : { ...deck, entries };
}

/** Riporta la lista a quella della versione; Maybeboard e il resto non cambiano. */
export function restoreList(deck: Deck, version: Pick<DeckVersion, "entries">): Deck {
  return { ...deck, entries: [...version.entries, ...deck.entries.filter((entry) => entry.zone === "maybeboard")] };
}

// MARK: Cartella e tag

/** Un nome vuoto (o assente) toglie il mazzo dalla cartella. */
export function setFolder(deck: Deck, name?: string): Deck {
  const { folder: _, ...rest } = deck;
  const folder = name?.trim();
  return folder ? { ...rest, folder } : rest;
}

const has = (tags: readonly string[], tag: string) => tags.some((other) => canonical(other) === canonical(tag));
const tagsOf = (deck: Deck, card: string) => (Object.hasOwn(deck.cardTags, card) ? deck.cardTags[card]! : []);

/** Cambia i tag di alcune carte. Una carta senza tag non resta nell'elenco; l'ordine è quello dei tag del mazzo. */
function assign(deck: Deck, cards: readonly string[], change: (tags: readonly string[]) => readonly string[]): Deck {
  const next = new Map(Object.entries(deck.cardTags));
  for (const card of cards) {
    const wanted = change(next.get(card) ?? []);
    if (wanted.length === 0) next.delete(card);
    else next.set(card, deck.tags.filter((tag) => has(wanted, tag)));
  }
  return { ...deck, cardTags: Object.fromEntries(next) };
}

export function addTag(deck: Deck, name: string): Deck {
  const tag = name.trim();
  return tag === "" || has(deck.tags, tag) ? deck : { ...deck, tags: [...deck.tags, tag] };
}

export function setTag(deck: Deck, tag: string, cards: readonly string[], on: boolean): Deck {
  return assign(on ? addTag(deck, tag) : deck, cards, (tags) =>
    on ? [...tags, tag] : tags.filter((other) => canonical(other) !== canonical(tag)));
}

/**
 * Sposta carte dal tag `from` al tag `to` (assente = senza tag); con `keep` quello d'origine resta. Senza nessuno
 * dei due si tolgono tutti i tag.
 */
export function retag(deck: Deck, cards: readonly string[], from?: string, to?: string, keep = false): Deck {
  const next = to === undefined ? deck : setTag(deck, to, cards, true);
  if (keep) return next;
  if (from !== undefined) {
    return to !== undefined && canonical(from) === canonical(to) ? next : setTag(next, from, cards, false);
  }
  return to === undefined ? next.tags.reduce((deck, tag) => setTag(deck, tag, cards, false), next) : next;
}

/** Con il nome di un tag che c'è già, i due si uniscono. */
export function renameTag(deck: Deck, old: string, name: string): Deck {
  const tag = name.trim();
  const index = deck.tags.findIndex((other) => canonical(other) === canonical(old));
  if (tag === "" || canonical(tag) === canonical(old) || index < 0) return deck;
  const tags = deck.tags.toSpliced(index, 1, ...(has(deck.tags, tag) ? [] : [tag]));
  const cards = Object.keys(deck.cardTags).filter((card) => has(tagsOf(deck, card), old));
  return assign({ ...deck, tags }, cards, (own) => own.map((t) => (canonical(t) === canonical(old) ? tag : t)));
}

export function deleteTag(deck: Deck, tag: string): Deck {
  const next = setTag(deck, tag, Object.keys(deck.cardTags), false);
  return { ...next, tags: next.tags.filter((other) => canonical(other) !== canonical(tag)) };
}

// MARK: Annulla

/** Uguaglianza fra valori JSON: conta l'ordine degli elenchi, non quello dei campi. */
export function equal(a: unknown, b: unknown): boolean {
  if (a === b) return true;
  if (typeof a !== "object" || typeof b !== "object" || a === null || b === null) return false;
  if (Array.isArray(a) !== Array.isArray(b)) return false;
  const keys = Object.keys(a);
  return keys.length === Object.keys(b).length
    && keys.every((key) => Object.hasOwn(b, key) && equal((a as any)[key], (b as any)[key]));
}

const undoable = ["name", "notes", "entries", "tags", "cardTags", "published", "folder"] as const;

/**
 * Il mazzo che si ottiene annullando `before` → `after` da `current`. Tornano indietro solo i campi toccati da quel
 * passaggio; se uno è cambiato ancora (per esempio con la sincronizzazione) non si annulla nulla.
 */
export function restoring(before: Deck, after: Deck, current: Deck): Deck {
  const restored: Record<string, unknown> = { ...current };
  const put = (field: keyof Deck) => {
    if (before[field] === undefined) delete restored[field];
    else restored[field] = before[field];
  };
  for (const field of undoable) {
    if (equal(before[field], after[field])) continue;
    if (!equal(current[field], after[field])) return current;
    put(field);
  }
  // Con chi è condiviso sta in due campi, ma è una scelta sola.
  const differs = (a: Deck, b: Deck) => a.shared !== b.shared || a.team !== b.team;
  if (differs(before, after)) {
    if (differs(current, after)) return current;
    put("shared");
    put("team");
  }
  // Un caricamento su PSO fatto nel frattempo non si dimentica, e non impedisce di annullare.
  if (!equal(before.pso, after.pso) && equal(current.pso, after.pso)) put("pso");
  return restored as unknown as Deck;
}
