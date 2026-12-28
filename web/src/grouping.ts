// Come si dividono le carte di un mazzo (vedi `Grouping.swift` e le sezioni in `ViewLogic.swift`).

import { cardElements, elementLabels, elements, type Card, type Catalog } from "./catalog.js";
import { entryID, total, zoneLabels, zones, type Deck, type DeckEntry, type Zone } from "./deck.js";
import { naturalZone } from "./rules.js";
import { swiftOrder } from "./versions.js";

export const groupings = {
  zone: "Zona", tag: "Tag", type: "Tipo", cost: "Costo", element: "Elemento", rarity: "Rarità",
} as const;
export type Grouping = keyof typeof groupings;
export const isGrouping = (value: unknown): value is Grouping => typeof value === "string" && Object.hasOwn(groupings, value);

export interface Item {
  /** Unico anche quando la stessa carta compare in più gruppi (più tag). */
  id: string;
  entry: DeckEntry;
  card?: Card;
  name: string;
}
export interface Group {
  title: string;
  items: Item[];
}
export const count = (group: Group) => group.items.reduce((sum, item) => sum + item.entry.count, 0);

const untagged = "Senza tag";
const rarities = ["Unique", "Elite", "Exceptional", "Ordinary"];
const orderIn = (list: readonly string[], value: string, missing: number) => {
  const index = list.indexOf(value);
  return index < 0 ? missing : index;
};

/** I titoli dei gruppi in cui va una carta, ciascuno con il suo posto nell'ordine. */
function keys(deck: Deck, entry: DeckEntry, card: Card | undefined, grouping: Grouping): [string, number][] {
  // Raggruppando per altro che la zona, le carte fuori dal mazzo restano separate.
  const outside = entry.zone === "collection" || entry.zone === "maybeboard";
  if (grouping === "zone" || outside) {
    return [[zoneLabels[entry.zone], zones.indexOf(entry.zone) + (grouping === "zone" ? 0 : 10_000)]];
  }
  switch (grouping) {
    case "tag": {
      const own = Object.hasOwn(deck.cardTags, entry.card) ? deck.cardTags[entry.card]! : [];
      const tags = deck.tags.map((tag) => tag.normalize("NFC"));
      return own.length ? own.map((tag) => [tag, orderIn(tags, tag.normalize("NFC"), 9_998)]) : [[untagged, 9_999]];
    }
    case "type": return [[card?.engine.type ?? "Sconosciuto", 0]];
    case "cost": {
      const cost = card?.engine.cost ?? undefined;
      return [cost === undefined ? ["Senza costo", 9_999] : [`Costo ${cost}`, cost]];
    }
    case "element": {
      const own = card ? cardElements(card) : [];
      if (own.length > 1) return [["Multi-elemento", 10]];
      const label = own[0] && elementLabels[own[0]];
      return [label ? [label[0]!.toUpperCase() + label.slice(1), elements.indexOf(own[0]!)] : ["Neutre", 11]];
    }
    case "rarity": {
      const rarity = card?.engine.rarity ?? "Senza rarità";
      return [[rarity, orderIn(rarities, rarity, 9_999)]];
    }
  }
}

/** I gruppi delle sole voci che stanno nelle zone indicate; dentro, per costo e nome. */
export function groupsIn(deck: Deck, where: readonly Zone[], grouping: Grouping, catalog: Catalog): Group[] {
  const buckets = new Map<string, { title: string; order: number; items: Item[] }>();
  const bucket = (title: string, order: number) => {
    const key = title.normalize("NFC");
    let found = buckets.get(key);
    if (!found) buckets.set(key, found = { title, order, items: [] });
    return found;
  };
  for (const entry of deck.entries.filter((entry) => where.includes(entry.zone))) {
    const card = catalog.get(entry.card);
    for (const [title, order] of keys(deck, entry, card, grouping)) {
      bucket(title, order).items.push(
        { id: `${title}|${entryID(entry)}`, entry, name: card?.name ?? entry.card, ...(card ? { card } : {}) });
    }
  }
  // Un tag senza carte resta una sezione vuota: ci si può comunque trascinare dentro.
  if (grouping === "tag") deck.tags.forEach((tag, order) => bucket(tag, order));
  const cost = (item: Item) => item.card?.engine.cost ?? -1;
  return [...buckets.values()]
    .sort((a, b) => a.order - b.order || swiftOrder(a.title, b.title))
    .map(({ title, items }) => ({ title, items: items.sort((a, b) => cost(a) - cost(b) || swiftOrder(a.name, b.name)) }));
}

const sideGrouping = (grouping: Grouping): Grouping => (grouping === "tag" ? "zone" : grouping);

/** L'Avatar in cima con qualsiasi raggruppamento, poi lo Spellbook. */
export const mainGroups = (deck: Deck, grouping: Grouping, catalog: Catalog): Group[] =>
  [...groupsIn(deck, ["avatar"], "zone", catalog), ...groupsIn(deck, ["spellbook"], grouping, catalog)];

const isSite = ({ card }: Item) => card !== undefined && naturalZone(card) === "atlas";
const nonEmpty = (groups: Group[]) => groups.filter((group) => group.items.length > 0);

/** I gruppi di Atlas, Collection o Maybeboard; quest'ultimo, che raccoglie di tutto, divide le spell dai siti. */
export function sideGroups(deck: Deck, zone: Zone, grouping: Grouping, catalog: Catalog): Group[] {
  const groups = groupsIn(deck, [zone], sideGrouping(grouping), catalog);
  if (zone !== "maybeboard") return groups;
  const items = groups.flatMap((group) => group.items);
  return nonEmpty([
    { title: "Spell", items: items.filter((item) => !isSite(item)) }, { title: "Site", items: items.filter(isSite) },
  ]);
}

/** Il «Mazzo» accanto alla ricerca: Avatar, Spellbook per tipo e Atlas. */
export const typeSections = (deck: Deck, catalog: Catalog): Group[] =>
  [...mainGroups(deck, "type", catalog), ...groupsIn(deck, ["atlas"], "zone", catalog)];

export interface GallerySection {
  title: string;
  group: Group;
  /** Dove vanno le carte rilasciate qui. */
  zone: Zone;
}

/** Una sotto l'altra: le sezioni del mazzo, poi le zone vuote, che restano visibili per trascinarvi. */
export function gallerySections(deck: Deck, grouping: Grouping, catalog: Catalog): GallerySection[] {
  const zoneOf = (group: Group, missing: Zone) => group.items[0]?.entry.zone ?? missing;
  const side = groupsIn(deck, ["atlas", "collection", "maybeboard"], sideGrouping(grouping), catalog);
  return [
    ...mainGroups(deck, grouping, catalog).map((group) => ({ title: group.title, group, zone: zoneOf(group, "spellbook") })),
    ...side.map((group) => {
      // «Fuoco» dell'Atlas va distinto da «Fuoco» dello Spellbook.
      const prefix = grouping !== "zone" && grouping !== "tag" && group.items.every((item) => item.entry.zone === "atlas");
      return { title: prefix ? `Atlas · ${group.title}` : group.title, group, zone: zoneOf(group, "atlas") };
    }),
    ...(["spellbook", "atlas", "collection", "maybeboard"] as const).filter((zone) => total(deck, zone) === 0)
      .map((zone) => ({ title: zoneLabels[zone], group: { title: zoneLabels[zone], items: [] }, zone })),
  ];
}

// MARK: Tag

/**
 * Il tag su cui si rilascia una carta portandola su `group` (`name` assente = «Senza tag»); `undefined` se la sezione
 * non è di un tag: vale solo raggruppando per tag, e solo nello Spellbook.
 */
export function tagDestination(deck: Deck, group: Group, grouping: Grouping): { name?: string } | undefined {
  if (grouping !== "tag" || group.items.some((item) => item.entry.zone !== "spellbook")) return undefined;
  const title = group.title.normalize("NFC");
  if (deck.tags.some((tag) => tag.normalize("NFC") === title)) return { name: group.title };
  return group.title === untagged ? {} : undefined;
}

/** Prima i tag del mazzo, poi quelli già usati negli altri mazzi, per riusarli. */
export function tagSuggestions(deck: Deck, decks: readonly Deck[]): string[] {
  const own = new Set(deck.tags.map((tag) => tag.normalize("NFC")));
  const others = new Map(decks.flatMap((d) => d.tags).toReversed().map((tag) => [tag.normalize("NFC"), tag]));
  return [...deck.tags, ...[...others].filter(([key]) => !own.has(key)).map(([, tag]) => tag).sort(swiftOrder)];
}
