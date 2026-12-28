// Le decisioni della schermata, senza DOM: raggruppamenti, elenco dei mazzi.

import type { Card, Catalog } from "./catalog.js";
import { zoneLabels, zones, type Deck, type DeckEntry, type Zone } from "./deck.js";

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

/** I mazzi nella stessa cartella: stesso Avatar e stesso nome. Vuoto se il mazzo è fuori dalle cartelle. */
export const folderMates = (deck: Deck, decks: readonly Deck[]) =>
  deck.folder === undefined ? [] : decks.filter((d) => avatarOf(d) === avatarOf(deck) && d.folder === deck.folder);

/** Le cartelle già usate per i mazzi con lo stesso Avatar. */
export const folderNames = (deck: Deck, decks: readonly Deck[]) =>
  [...new Set(decks.filter((d) => avatarOf(d) === avatarOf(deck)).flatMap((d) => d.folder ?? []))].sort(compare);
