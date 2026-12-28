// Le versioni salvate a mano (vedi `DeckVersion.swift`).

import { entryID, newID, type Deck, type DeckEntry, type DeckVersion } from "./deck.js";

/** L'ordine dei testi in Swift: per caratteri Unicode, non per unità UTF-16 come fa JavaScript. */
export function swiftOrder(a: string, b: string): number {
  const [left, right] = [a, b].map((text) => Array.from(text.normalize("NFC"), (c) => c.codePointAt(0)!));
  for (let i = 0; i < Math.min(left!.length, right!.length); i += 1) {
    if (left![i] !== right![i]) return left![i]! - right![i]!;
  }
  return left!.length - right!.length;
}

/** FNV-1a a 64 bit, in esadecimale: la stessa impronta di `Decklist.hash`. */
export function hash(text: string): string {
  let value = 0xcbf29ce484222325n;
  for (const byte of new TextEncoder().encode(text)) value = BigInt.asUintN(64, (value ^ BigInt(byte)) * 0x100000001b3n);
  return value.toString(16);
}

/** Ciò che una versione ricorda: senza Maybeboard, in un ordine fisso. */
export const content = (entries: readonly DeckEntry[]) =>
  entries.filter((entry) => entry.zone !== "maybeboard").toSorted((a, b) => swiftOrder(entryID(a), entryID(b)));

/** Non dipende dal nome del mazzo né dall'ordine delle carte. */
export const fingerprint = (entries: readonly DeckEntry[]) =>
  hash(content(entries).map((entry) => `${entryID(entry)}/${entry.count}`).join("\n"));

export const newVersion = (deck: Deck, date: number): DeckVersion =>
  ({ id: newID(), deckID: deck.id, createdAt: date, updatedAt: date, entries: content(deck.entries), unknown: {} });

/** Se la lista del mazzo è ancora questa. */
export const matches = (version: DeckVersion, deck: Deck) => fingerprint(version.entries) === fingerprint(deck.entries);

export const newestFirst = (versions: readonly DeckVersion[]) =>
  versions.toSorted((a, b) => b.createdAt - a.createdAt || (a.id < b.id ? 1 : a.id > b.id ? -1 : 0));

/** La versione da scrivere per *Salva versione*; `undefined` se la lista è uguale all'ultima salvata. */
export function saving(versions: readonly DeckVersion[], deck: Deck, date: number): DeckVersion | undefined {
  const last = newestFirst(versions)[0];
  return last && matches(last, deck) ? undefined : newVersion(deck, date);
}

/** La versione da scrivere prima di un ripristino; `undefined` se quella lista è già salvata o è vuota. */
export function preserving(versions: readonly DeckVersion[], deck: Deck, date: number): DeckVersion | undefined {
  const saved = content(deck.entries).length === 0 || versions.some((version) => matches(version, deck));
  return saved ? undefined : newVersion(deck, date);
}

/** La versione salvata prima di questa; `undefined` per la prima. */
export function previous(versions: readonly DeckVersion[], id: string): DeckVersion | undefined {
  const list = newestFirst(versions);
  const index = list.findIndex((version) => version.id === id);
  return index < 0 ? undefined : list[index + 1];
}
