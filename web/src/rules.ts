// Le regole del Constructed (vedi `DeckRules` in `Stats.swift` e `Zone` in `Deck.swift`).

import type { Card, Catalog } from "./catalog.js";
import { total, zones, type Deck, type Zone } from "./deck.js";

const copyLimits: Record<string, number> = { Ordinary: 4, Exceptional: 3, Elite: 2, Unique: 1 };

/** Copie consentite fuori dal Maybeboard; `undefined` se non c'è limite (alcune carte lo tolgono nel testo). */
export function copyLimit(card: Card): number | undefined {
  if (card.engine.rules?.toLowerCase().includes("may include any number of")) return undefined;
  const rarity = card.engine.rarity ?? "";
  return Object.hasOwn(copyLimits, rarity) ? copyLimits[rarity] : undefined;
}

/** La zona in cui la carta va da sé. */
export function naturalZone(card: Card): Zone {
  if (card.engine.category === "Avatar") return "avatar";
  return card.engine.category === "Site" ? "atlas" : "spellbook";
}

/** Zone di «Sposta in»: dove la carta può stare, tranne dov'è e l'Avatar (si cambia aggiungendone un altro). */
export const moveTargets = (card: Card | undefined, from: Zone): Zone[] =>
  zones.filter((zone) => card !== undefined && zone !== from && zone !== "avatar"
    && [naturalZone(card), "collection", "maybeboard"].includes(zone));

/** Gli stessi avvisi di `DeckRules.issues`. */
export function issues(deck: Pick<Deck, "entries">, catalog: Catalog): string[] {
  const found: string[] = [];
  if (total(deck, "avatar") !== 1) found.push("Serve un Avatar.");
  const spells = total(deck, "spellbook");
  if (spells < 60) found.push(`Spellbook: ${spells} carte, minimo 60.`);
  const sites = total(deck, "atlas");
  if (sites < 30) found.push(`Atlas: ${sites} siti, minimo 30.`);
  const collection = total(deck, "collection");
  if (collection > 10) found.push(`Collection: ${collection} carte, massimo 10.`);

  const copies = new Map<string, number>();
  for (const { card, zone, count } of deck.entries) {
    if (zone !== "maybeboard") copies.set(card, (copies.get(card) ?? 0) + count);
  }
  for (const [slug, count] of [...copies].sort(([a], [b]) => (a < b ? -1 : 1))) {
    const card = catalog.get(slug);
    if (!card) {
      found.push(`Carta non presente nel catalogo: ${slug}.`);
      continue;
    }
    const limit = copyLimit(card);
    if (limit !== undefined && count > limit) {
      found.push(`${card.name}: ${count} copie, massimo ${limit} (${card.engine.rarity}).`);
    }
  }
  return found;
}
