// Il mazzo e le sue versioni come li salvano le app (vedi `Deck.swift` e `DeckVersion.swift`). Un mazzo letto e
// riscritto non deve perdere nulla: i campi che il sito non conosce restano in `unknown`.

export const zones = ["avatar", "spellbook", "atlas", "collection", "maybeboard"] as const;
export type Zone = (typeof zones)[number];

export const zoneLabels: Record<Zone, string> = {
  avatar: "Avatar",
  spellbook: "Spellbook",
  atlas: "Atlas",
  collection: "Collection",
  maybeboard: "Maybeboard",
};

/** Una voce letta può avere altri campi, scritti da un'app più recente: chi la cambia la copia (`{ ...entry }`). */
export interface DeckEntry {
  card: string;
  zone: Zone;
  count: number;
}

export interface PSOLink {
  deckID: string;
  revision: string;
  fingerprint: string;
}

/** Un mazzo non si cambia sul posto: ogni modifica (`deck-edit.ts`) ne restituisce uno nuovo. */
export interface Deck {
  /** UUID in maiuscolo, come nelle app: in minuscolo sarebbe un altro elemento della tabella. */
  readonly id: string;
  readonly name: string;
  readonly notes: string;
  readonly entries: readonly DeckEntry[];
  /** Tag del mazzo, nell'ordine in cui si mostrano. */
  readonly tags: readonly string[];
  /** Slug della carta → tag assegnati. */
  readonly cardTags: Readonly<Record<string, readonly string[]>>;
  /** Etichetta → impronta della lista caricata l'ultima volta. */
  readonly published: Readonly<Record<string, string>>;
  /** Secondi dal 2001, come li scrive Swift: vedi `versionOf` e `swiftDate`. */
  readonly updatedAt: number;
  /** Condiviso con tutti: si faceva prima dei team. */
  readonly shared: boolean;
  /** Il team con cui è condiviso (vedi `teams.ts`). */
  readonly team?: string;
  /** Account PSO → mazzo collegato là. */
  readonly pso?: Readonly<Record<string, PSOLink>>;
  readonly folder?: string;
  readonly unknown: Readonly<Record<string, unknown>>;
}

/** Fotografia di una lista, salvata a mano. */
export interface DeckVersion {
  readonly id: string;
  readonly deckID: string;
  readonly createdAt: number;
  readonly updatedAt: number;
  readonly entries: readonly DeckEntry[];
  readonly unknown: Readonly<Record<string, unknown>>;
}

// MARK: Date e id

const secondsTo2001 = 978_307_200;
/** Una data (millisecondi dal 1970) nel formato di Swift. */
export const swiftDate = (milliseconds: number) => milliseconds / 1000 - secondsTo2001;
/** Il numero di versione in tabella: millisecondi dal 1970. */
export const versionOf = (date: number) => Math.round((date + secondsTo2001) * 1000);

const uuid = /^[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}$/i;
/** L'id come lo scrivono le app; `undefined` se non è un UUID. */
export const parseID = (value: unknown) =>
  typeof value === "string" && uuid.test(value) ? value.toUpperCase() : undefined;
export const newID = () => crypto.randomUUID().toUpperCase();

export const entryID = (entry: DeckEntry) => `${entry.zone}/${entry.card}`;

export function newDeck(name: string, more: Partial<Deck> = {}): Deck {
  return {
    id: newID(), name, notes: "", entries: [], tags: [], cardTags: {}, published: {}, updatedAt: swiftDate(Date.now()),
    shared: false, unknown: {}, ...more,
  };
}

export function total(deck: Pick<Deck, "entries">, zone: Zone): number {
  return deck.entries.reduce((sum, entry) => sum + (entry.zone === zone ? entry.count : 0), 0);
}

// MARK: Lettura

/** Il contenuto non è quello che ci si aspetta: per esempio l'ha scritto un'app più recente. */
class Unreadable extends Error {}

const need = <T>(value: T | undefined): T => {
  if (value === undefined) throw new Unreadable();
  return value;
};
const text = (value: unknown) => need(typeof value === "string" ? value : undefined);
const number = (value: unknown) => need(typeof value === "number" ? value : undefined);
const list = <T>(value: unknown, read: (item: unknown) => T) => need(Array.isArray(value) ? value : undefined).map(read);
const object = (value: unknown) =>
  need(typeof value === "object" && value !== null && !Array.isArray(value) ? (value as Record<string, unknown>) : undefined);
// `fromEntries` crea sempre campi propri: una chiave come `__proto__` resta un dato.
const record = <T>(value: unknown, read: (item: unknown) => T): Record<string, T> =>
  Object.fromEntries(Object.entries(object(value)).map(([key, item]) => [key, read(item)]));
const optional = <T>(value: unknown, read: (item: unknown) => T) =>
  value === undefined || value === null ? undefined : read(value);

function entry(value: unknown): DeckEntry {
  const { card, zone, count, ...unknown } = object(value);
  return {
    ...unknown,
    card: text(card),
    zone: need(zones.find((z) => z === zone)),
    count: need(Number.isSafeInteger(count) ? (count as number) : undefined),
  };
}

const link = (value: unknown): PSOLink => {
  const { deckID, revision, fingerprint } = object(value);
  return { deckID: text(deckID), revision: text(revision), fingerprint: text(fingerprint) };
};

function reading<T>(body: string, read: (value: Record<string, unknown>) => T): T | undefined {
  try {
    return read(object(JSON.parse(body)));
  } catch (error) {
    if (error instanceof Unreadable || error instanceof SyntaxError) return undefined;
    throw error;
  }
}

/** Il mazzo contenuto in `body`, `undefined` se non si legge. La condivisione dipende dalla partizione. */
export function parseDeck(body: string, id: string, shared: boolean, team?: string): Deck | undefined {
  return reading(body, (value) => {
    const {
      id: own, name, notes, entries, tags, cardTags, published, updatedAt, shared: written, team: writtenTeam, pso, folder, ...unknown
    } = value;
    if (need(parseID(own)) !== parseID(id)) throw new Unreadable();
    optional(written, (flag) => need(typeof flag === "boolean" ? flag : undefined));
    optional(writtenTeam, text);
    const links = optional(pso, (value) => record(value, link));
    const inside = optional(folder, text);
    return {
      id: id.toUpperCase(),
      name: text(name),
      notes: text(notes),
      entries: list(entries, entry),
      tags: list(tags, text),
      cardTags: record(cardTags, (value) => list(value, text)),
      published: record(published, text),
      updatedAt: number(updatedAt),
      shared,
      ...(team === undefined ? {} : { team }),
      ...(links === undefined ? {} : { pso: links }),
      ...(inside === undefined ? {} : { folder: inside }),
      unknown,
    };
  });
}

export function encodeDeck(deck: Deck): string {
  const { unknown, shared, ...known } = deck;
  return JSON.stringify({ ...unknown, ...known, ...(shared ? { shared } : {}) });
}

export function parseVersion(body: string, id: string, deckID: string): DeckVersion | undefined {
  return reading(body, (value) => {
    const { id: own, deckID: deck, createdAt, updatedAt, entries, ...unknown } = value;
    if (need(parseID(own)) !== parseID(id) || need(parseID(deck)) !== parseID(deckID)) throw new Unreadable();
    return {
      id: id.toUpperCase(), deckID: deckID.toUpperCase(), createdAt: number(createdAt), updatedAt: number(updatedAt),
      entries: list(entries, entry), unknown,
    };
  });
}

export function encodeVersion(version: DeckVersion): string {
  const { unknown, ...known } = version;
  return JSON.stringify({ ...unknown, ...known });
}
