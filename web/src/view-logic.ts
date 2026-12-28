// Le decisioni della schermata, senza DOM: raggruppamenti, elenco dei mazzi e controlli.

import type { Card, Catalog } from "./catalog.js";
import { total, zoneLabels, zones, type Deck, type DeckEntry, type Zone } from "./deck.js";

export interface Item {
  entry: DeckEntry;
  card?: Card;
  name: string;
}
export interface Group {
  title: string;
  zone: Zone;
  count: number;
  items: Item[];
}

const compare = (a: string, b: string) => a.localeCompare(b, "it", { numeric: true, sensitivity: "base" });

/** Avatar, Spellbook diviso per tipo, poi le altre zone; dentro ogni gruppo per costo e nome. */
export function deckGroups(deck: Deck, catalog: Catalog): Group[] {
  const groups = new Map<string, Group>();
  for (const entry of deck.entries) {
    const card = catalog.get(entry.card);
    const title =
      entry.zone === "spellbook" ? `Spellbook: ${card?.engine.type ?? "Sconosciuto"}` : zoneLabels[entry.zone];
    const group = groups.get(title) ?? { title, zone: entry.zone, count: 0, items: [] };
    group.count += entry.count;
    group.items.push({ entry, name: card?.name ?? entry.card, ...(card ? { card } : {}) });
    groups.set(title, group);
  }
  const cost = (item: Item) => item.card?.engine.cost ?? -1;
  for (const group of groups.values()) group.items.sort((a, b) => cost(a) - cost(b) || compare(a.name, b.name));
  return [...groups.values()].sort(
    (a, b) => zones.indexOf(a.zone) - zones.indexOf(b.zone) || compare(a.title, b.title),
  );
}

export interface AvatarGroup {
  title: string;
  /** Prima le cartelle, poi i mazzi fuori (`name` assente). */
  folders: { name?: string; decks: Deck[] }[];
}

/** I mazzi per Avatar in ordine alfabetico, con quelli senza Avatar in fondo. */
export function avatarGroups(decks: Deck[], catalog: Catalog): AvatarGroup[] {
  const byAvatar = new Map<string, Deck[]>();
  for (const deck of decks) byAvatar.set(avatarOf(deck), [...(byAvatar.get(avatarOf(deck)) ?? []), deck]);
  return [...byAvatar]
    .map(([slug, list]) => ({ slug, title: slug ? (catalog.get(slug)?.name ?? slug) : "Senza Avatar", list }))
    .sort((a, b) => Number(!a.slug) - Number(!b.slug) || compare(a.title, b.title))
    .map(({ title, list }) => {
      const sorted = list.toSorted((a, b) => compare(a.name, b.name));
      const names = [...new Set(sorted.flatMap((d) => d.folder ?? []))].sort(compare);
      const loose = sorted.filter((d) => d.folder === undefined);
      return {
        title,
        folders: [
          ...names.map((name) => ({ name, decks: sorted.filter((d) => d.folder === name) })),
          ...(loose.length ? [{ decks: loose }] : []),
        ],
      };
    });
}

const avatarOf = (deck: Deck) => deck.entries.find((entry) => entry.zone === "avatar")?.card ?? "";

const copyLimits: Record<string, number> = { Ordinary: 4, Exceptional: 3, Elite: 2, Unique: 1 };

/** Copie consentite fuori dal Maybeboard; `undefined` se non c'è limite (alcune carte lo tolgono nel testo). */
export function copyLimit(card: Card): number | undefined {
  if (card.engine.rules?.toLowerCase().includes("may include any number of")) return undefined;
  return card.engine.rarity ? copyLimits[card.engine.rarity] : undefined;
}

/** Gli stessi avvisi di `DeckRules.issues`. */
export function issues(deck: Deck, catalog: Catalog): string[] {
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
