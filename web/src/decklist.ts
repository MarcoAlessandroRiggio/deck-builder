// La lista testuale «quantità nome», quella che accetta anche Play Sorcery Online (vedi `Decklist.swift`).

import type { Catalog } from "./catalog.js";
import { add } from "./deck-edit.js";
import { newDeck, type Deck, type Zone } from "./deck.js";
import { naturalZone } from "./rules.js";
import { cardNamed, normalize } from "./search.js";
import { swiftOrder } from "./versions.js";

/** Avatar, Spellbook e Atlas, poi la Collection sotto «Sideboard»; il Maybeboard resta fuori. */
export function exportList(deck: Deck, catalog: Catalog): string {
  const lines = (zone: Zone) =>
    deck.entries.filter((entry) => entry.zone === zone)
      .map((entry) => ({ name: catalog.get(entry.card)?.name ?? entry.card, count: entry.count }))
      .sort((a, b) => swiftOrder(a.name, b.name))
      .map(({ name, count }) => `${count} ${name}`);
  const main = [...lines("avatar"), ...lines("spellbook"), ...lines("atlas")];
  const side = lines("collection");
  return [main, side.length ? ["Sideboard", ...side] : []].filter((block) => block.length)
    .map((block) => block.join("\n")).join("\n\n");
}

/** `null`: si torna al mazzo principale, dove la zona la decide la carta. */
const headers: Record<string, Zone | null> = {
  sideboard: "collection", collection: "collection", maybeboard: "maybeboard", maybe: "maybeboard",
  ...Object.fromEntries(["avatar", "spellbook", "atlas", "sites", "site", "deck", "main", "main deck", "mainboard",
    "minion", "minions", "magic", "magics", "aura", "auras", "artifact", "artifacts"].map((title) => [title, null])),
};

/** Le carte riconosciute, senza correggere i limiti, e le righe che non si capiscono. */
export function parseList(text: string, name: string, catalog: Catalog): { deck: Deck; unknown: string[] } {
  let deck = newDeck(name);
  const unknown: string[] = [];
  let section: Zone | null = null;
  for (const raw of text.split(/[\n\r\v\f\u0085\u2028\u2029]/)) {
    const line = raw.replace(/^[\p{Zs}\t]+|[\p{Zs}\t]+$/gu, "");
    if (!line || line.startsWith("#") || line.startsWith("//")) continue;
    const match = /^(\d{1,3})\s*[xX]?\s+(.+)$/.exec(line);
    const count = match ? Number(match[1]) : 1;
    const card = cardNamed(catalog, match?.[2] ?? line);
    const title = match ? "" : normalize(line.replace(/\(\d+\)/g, ""));
    if (card) {
      if (count > 0) deck = add(deck, card, section ?? naturalZone(card), count);
    } else if (Object.hasOwn(headers, title)) section = headers[title]!;
    else unknown.push(line);
  }
  return { deck, unknown };
}

/** Un link di Curiosa: il sito non può leggerlo, e conviene dirlo. */
export const isCuriosaLink = (text: string) => /^\s*(https?:\/\/)?(www\.)?(curiosa\.io|sorcerytcg\.com)\/\S*\s*$/i.test(text);
