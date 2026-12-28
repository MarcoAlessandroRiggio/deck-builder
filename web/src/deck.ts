// Il mazzo come lo salvano le app (vedi `Deck.swift`). Qui si legge soltanto.

export const zones = ["avatar", "spellbook", "atlas", "collection", "maybeboard"] as const;
export type Zone = (typeof zones)[number];

export const zoneLabels: Record<Zone, string> = {
  avatar: "Avatar",
  spellbook: "Spellbook",
  atlas: "Atlas",
  collection: "Collection",
  maybeboard: "Maybeboard",
};

export interface DeckEntry {
  card: string;
  zone: Zone;
  count: number;
}

export interface Deck {
  id: string;
  name: string;
  notes: string;
  entries: DeckEntry[];
  folder?: string;
  shared: boolean;
}

/** Il mazzo contenuto in `body`; `undefined` se non si legge (per esempio scritto da un'app più recente). */
export function parseDeck(body: string, id: string, shared: boolean): Deck | undefined {
  let value: any;
  try {
    value = JSON.parse(body);
  } catch {
    return undefined;
  }
  if (typeof value?.id !== "string" || value.id.toUpperCase() !== id.toUpperCase()) return undefined;
  if (typeof value.name !== "string" || typeof value.notes !== "string" || !Array.isArray(value.entries)) {
    return undefined;
  }
  const entries: DeckEntry[] = [];
  for (const entry of value.entries) {
    if (typeof entry?.card !== "string" || !zones.includes(entry.zone) || !Number.isInteger(entry.count)) {
      return undefined;
    }
    entries.push({ card: entry.card, zone: entry.zone, count: entry.count });
  }
  return {
    id,
    name: value.name,
    notes: value.notes,
    entries,
    shared,
    ...(typeof value.folder === "string" ? { folder: value.folder } : {}),
  };
}

export function total(deck: Deck, zone: Zone): number {
  return deck.entries.reduce((sum, entry) => sum + (entry.zone === zone ? entry.count : 0), 0);
}
