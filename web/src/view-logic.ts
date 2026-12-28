// Le decisioni della schermata, senza DOM: elenco dei mazzi, cartelle, larghezze.

import type { Catalog } from "./catalog.js";
import type { Deck } from "./deck.js";
import { isGrouping, type Grouping } from "./grouping.js";

const compare = (a: string, b: string) => a.localeCompare(b, "it", { numeric: true, sensitivity: "base" });

export interface AvatarGroup {
  /** Slug dell'Avatar; vuoto per i mazzi che non ne hanno. */
  id: string;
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
    .map(({ slug, title, list }) => {
      const sorted = list.toSorted((a, b) => compare(a.name, b.name));
      const names = [...new Set(sorted.flatMap((d) => d.folder ?? []))].sort(compare);
      const loose = sorted.filter((d) => d.folder === undefined);
      return {
        id: slug, title,
        folders: [
          ...names.map((name) => ({ name, decks: sorted.filter((d) => d.folder === name) })),
          ...(loose.length ? [{ decks: loose }] : []),
        ],
      };
    });
}

export const avatarOf = (deck: Deck) => deck.entries.find((entry) => entry.zone === "avatar")?.card ?? "";

/** I mazzi nella stessa cartella: stesso Avatar e stesso nome. Vuoto se il mazzo è fuori dalle cartelle. */
export const folderMates = (deck: Deck, decks: readonly Deck[]) =>
  deck.folder === undefined ? [] : decks.filter((d) => avatarOf(d) === avatarOf(deck) && d.folder === deck.folder);

/** Le cartelle già usate per i mazzi con lo stesso Avatar. */
export const folderNames = (deck: Deck, decks: readonly Deck[]) =>
  [...new Set(decks.filter((d) => avatarOf(d) === avatarOf(deck)).flatMap((d) => d.folder ?? []))].sort(compare);

/** Se rilasciare `deck` nella cartella `folder` (assente = fuori) di un Avatar cambia qualcosa: non si passa da un Avatar all'altro. */
export const canFile = (deck: Deck, avatar: string, folder: string | undefined) =>
  avatarOf(deck) === avatar && deck.folder !== folder;

// MARK: Barra laterale

export const folderID = (avatar: string, name: string) => `folder:${avatar}/${name}`;

/**
 * I gruppi chiusi (vedi `CollapsedGroups`). Le cartelle partono chiuse, gli Avatar aperti: `flipped` tiene solo quelli
 * portati nello stato opposto.
 */
export const isClosed = (flipped: ReadonlySet<string>, id: string) => flipped.has(id) !== id.startsWith("folder:");

export function flip(flipped: ReadonlySet<string>, id: string): Set<string> {
  const next = new Set(flipped);
  if (!next.delete(id)) next.add(id);
  return next;
}

/** Il mazzo aperto deve vedersi anche se il suo gruppo era chiuso. */
export const reveal = (flipped: ReadonlySet<string>, deck: Deck): ReadonlySet<string> =>
  [avatarOf(deck), ...(deck.folder === undefined ? [] : [folderID(avatarOf(deck), deck.folder)])]
    .reduce((set, id) => (isClosed(set, id) ? flip(set, id) : set), flipped);

// MARK: Larghezze

/** Le tre colonne dell'elenco, in proporzione. */
export const defaultColumns: readonly number[] = [1.2, 1, 1];

/** Sposta la linea dopo la colonna `index`: ciò che una guadagna lo perde quella accanto. */
export function resized(columns: readonly number[], index: number, change: number): number[] {
  const [left, right] = [columns[index]!, columns[index + 1]!];
  const least = Math.min(0.15 * columns.reduce((sum, width) => sum + width, 0), left, right);
  const width = Math.min(Math.max(left + change, least), left + right - least);
  return columns.with(index, width).with(index + 1, left + right - width);
}

export const sideWidth = { least: 230, standard: 280, most: 520 };
export const sideWidthWithin = (width: number) => Math.min(Math.max(Math.round(width), sideWidth.least), sideWidth.most);

// MARK: Preferenze

export interface Preferences {
  grouping: Grouping;
  gallery: boolean;
  preview: boolean;
  columns: readonly number[];
  side: number;
}

/** Ciò che il browser ricorda della schermata; quello che non si legge torna com'è di serie. */
export function preferences(json: string | null): Preferences {
  let saved: any;
  try { saved = JSON.parse(json ?? "null"); } catch { /* come se non ci fosse */ }
  const columns = saved?.columns;
  return {
    grouping: isGrouping(saved?.grouping) ? saved.grouping : "type",
    gallery: saved?.gallery === true,
    preview: saved?.preview !== false,
    columns: Array.isArray(columns) && columns.length === 3 && columns.every((width) => Number.isFinite(width) && width > 0)
      ? columns : defaultColumns,
    side: Number.isFinite(saved?.side) ? sideWidthWithin(saved.side) : sideWidth.standard,
  };
}
