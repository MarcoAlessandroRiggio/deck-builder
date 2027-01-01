// Le decisioni della schermata, senza DOM: elenco dei mazzi, cartelle, larghezze.

import type { Catalog } from "./catalog.js";
import type { Deck } from "./deck.js";
import { isGrouping, type Grouping } from "./grouping.js";
import { merlinShare, merlinSites, within } from "./merlin.js";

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

// MARK: Numeri e grafici

/** Una percentuale con `digits` cifre dopo la virgola, o senza dirlo con una o due cifre in tutto («7,5%», «42%»). */
export const percent = (value: number, digits?: number) => value.toLocaleString("it", {
  style: "percent", ...(digits === undefined ? { maximumSignificantDigits: 2 } : { minimumFractionDigits: digits, maximumFractionDigits: digits }),
});
/** Per le celle strette: sotto l'1% una cifra sola, sotto lo 0,1% si dice soltanto che non è zero. */
export const tablePercent = (value: number) =>
  value > 0 && value < 0.001 ? "<0,1%" : value < 0.01 ? percent(value, value === 0 ? 0 : 1) : percent(value);
export const decimal = (value: number, digits: number) =>
  value.toLocaleString("it", { minimumFractionDigits: digits, maximumFractionDigits: digits });

/** I valori dell'asse: da zero al primo numero tondo che contiene `most`, in quattro passi al più. */
export function ticks(most: number): number[] {
  const step = [1, 2, 5].flatMap((n) => [n, n * 10, n * 100]).sort((a, b) => a - b).find((n) => n * 4 >= most) ?? most;
  return Array.from({ length: Math.max(1, Math.ceil(most / step)) + 1 }, (_, index) => index * step);
}

const typeOrder = ["Minion", "Magic", "Artifact", "Aura"];
/** I tipi nell'ordine in cui si impilano. Il colore è del tipo, non del posto: due vicini si distinguono sempre. */
export const chartTypes = (types: readonly string[]): { type: string; color: string }[] => [
  ...typeOrder.filter((type) => types.includes(type)).map((type) => ({ type, color: type.toLowerCase() })),
  ...types.filter((type) => !typeOrder.includes(type)).map((type) => ({ type, color: "other-type" })),
];

// MARK: Preferenze

export interface Preferences {
  grouping: Grouping;
  gallery: boolean;
  preview: boolean;
  columns: readonly number[];
  side: number;
  /** I siti in gioco e la quota di magic, in percentuale, dell'indice di Merlino. */
  merlinSites: number;
  merlinShare: number;
  /** Le etichette dei caricamenti a mano su PSO. */
  labels: readonly string[];
  /** L’ultimo mazzo aperto in questo browser, da riaprire la volta dopo. */
  deck?: string;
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
    merlinSites: within(merlinSites, saved?.merlinSites), merlinShare: within(merlinShare, saved?.merlinShare),
    labels: Array.isArray(saved?.labels) ? [...new Set<string>(saved.labels.filter((label: unknown) => typeof label === "string" && label))] : [],
    ...(typeof saved?.deck === "string" ? { deck: saved.deck } : {}),
  };
}

/** L'elenco con `typed` aggiunto, se non è vuoto né già presente. */
export function addingName(typed: string, names: readonly string[]): readonly string[] {
  const name = typed.trim();
  return !name || names.includes(name) ? names : [...names, name];
}

/** Quante carte si vedono in una pila della galleria: oltre quattro basta il numero. */
export const pileLayers = (count: number) => Math.min(Math.max(count, 1), 4);

// MARK: Mano di prova

/** Come `HandLayout` in `DeckCore`: lo spazio fra le carte e la larghezza di una carta divisa per l'altezza. */
export const handSpacing = 12;
const cardRatio = 0.716;

/**
 * Il lato lungo più grande con cui siti (orizzontali) e incantesimi (verticali) stanno in `width` × `height`; sotto il
 * minimo le carte restano leggibili e si scorre.
 */
export function handSide(sites: number, spells: number, width: number, height: number) {
  const tall = (count: number, wide: number, high: number) => {
    if (count === 0) return 0;
    const rows = Math.ceil(count / Math.max(1, Math.floor((width + handSpacing) / (wide + handSpacing))));
    return rows * high + (rows - 1) * handSpacing;
  };
  for (let side = 300; side > 128; side -= 1) {
    if (side <= width && tall(sites, side, side * cardRatio) + tall(spells, side * cardRatio, side) <= height) return side;
  }
  return 128;
}
