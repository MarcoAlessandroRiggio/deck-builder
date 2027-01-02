// Cosa fare per allineare i mazzi del browser e la tabella (vedi `DeckSync.swift` e `VersionSync.swift`). Qui si
// decide soltanto: vince la modifica più recente, e i mazzi eliminati restano come segnaposto senza contenuto.

import {
  encodeDeck, encodeVersion, parseDeck, parseID, parseVersion, versionOf, type Deck, type DeckVersion,
} from "./deck.js";

export type Attribute = { S?: string; N?: string };
export type Item = Record<string, Attribute>;

export const sharedPartition = "SHARED";
export const partitionOf = (user: string) => `USER#${user}`;
const teamPrefix = "TEAM#";
export const teamPartition = (team: string) => teamPrefix + team;
/** Dove sta un mazzo in tabella, secondo con chi è condiviso. */
const partitionFor = ({ shared, team }: Deck, user: string) =>
  team !== undefined ? teamPartition(team) : shared ? sharedPartition : partitionOf(user);

/** La tabella non accetta questo elemento, di solito perché è troppo grande: gli altri possono passare. */
export class ItemRejected extends Error {}

/** La sincronizzazione è finita, ma la tabella ha rifiutato alcuni mazzi (o loro versioni). */
export class SyncRejected extends Error {
  constructor(readonly names: readonly string[]) {
    super(`La tabella non accetta ${names.map((name) => `«${name}»`).join(", ")}: forse le note sono troppo lunghe. `
      + "Gli altri mazzi sono sincronizzati.");
  }
}

/** Un elemento della tabella. */
export interface RemoteItem {
  partition: string;
  key: string;
  /** Millisecondi dell'ultima modifica. */
  version: number;
  /** Assente se eliminato. */
  body?: string;
}
export interface RemoteDeck extends RemoteItem {
  id: string;
}
export interface RemoteVersion extends RemoteItem {
  id: string;
  deckID: string;
}

export const attributes = ({ partition, key, version, body }: RemoteItem): Item => ({
  pk: { S: partition }, sk: { S: key }, ver: { N: String(version) }, ...(body === undefined ? {} : { body: { S: body } }),
});

export const versionKey = (deckID: string, id: string) => `${deckID}#v#${id}`;

/** Mazzi e versioni di una lettura; ciò che non è né l'uno né l'altra (per esempio le partite) si ignora. */
export function records(items: readonly Item[]): { decks: RemoteDeck[]; versions: RemoteVersion[] } {
  const decks: RemoteDeck[] = [];
  const versions: RemoteVersion[] = [];
  for (const { pk, sk, ver, body } of items) {
    if (pk?.S === undefined || sk?.S === undefined || !/^-?\d+$/.test(ver?.N ?? "")) continue;
    const common = {
      partition: pk.S, version: Number(ver!.N), ...(body?.S === undefined ? {} : { body: body.S }),
    };
    const parts = sk.S.split("#v#");
    const ids = parts.map(parseID);
    if (parts.length === 1 && ids[0]) decks.push({ ...common, key: ids[0], id: ids[0] });
    if (parts.length === 2 && ids[0] && ids[1]) {
      versions.push({ ...common, key: versionKey(ids[0], ids[1]), deckID: ids[0], id: ids[1] });
    }
  }
  return { decks, versions };
}

const isDeleted = (item: RemoteItem) => item.body === undefined;
/** Il più recente; a parità quello non eliminato (è un cambio di condivisione), poi il primo. */
const newest = <T extends RemoteItem>(items: readonly T[]) =>
  items.reduce<T | undefined>((best, item) => {
    if (!best || item.version > best.version) return item;
    return item.version === best.version && isDeleted(best) && !isDeleted(item) ? item : best;
  }, undefined);

function grouped<T extends RemoteItem>(items: readonly T[]): Map<string, T[]> {
  const groups = new Map<string, T[]>();
  for (const item of items) groups.set(item.key, [...(groups.get(item.key) ?? []), item]);
  return groups;
}

export const remoteDeck = (item: RemoteDeck) =>
  item.body === undefined ? undefined : parseDeck(item.body, item.id, item.partition === sharedPartition,
    item.partition.startsWith(teamPrefix) ? item.partition.slice(teamPrefix.length) : undefined);
export const remoteVersion = (item: RemoteVersion) =>
  item.body === undefined ? undefined : parseVersion(item.body, item.id, item.deckID);

/** I mazzi la cui copia più recente non si legge: forse l'ha scritta un'app più nuova. */
export const unreadableDecks = (items: readonly RemoteDeck[]) =>
  new Set([...grouped(items)].flatMap(([id, group]) => {
    const latest = newest(group)!;
    return isDeleted(latest) || remoteDeck(latest) ? [] : [id];
  }));

export interface SyncPlan {
  /** Da scrivere in tabella. */
  uploads: RemoteItem[];
  /** Mazzi nuovi o più recenti da salvare nel browser. */
  downloads: Deck[];
  /** Mazzi eliminati (o non più condivisi) altrove. */
  removals: string[];
}

/**
 * `deletions`: mazzi eliminati qui e non ancora comunicati, con la data. `ignored`: mazzi da non toccare, per
 * esempio quelli salvati nel browser che non si leggono. `teams`: i team di cui si fa parte; un mazzo di un altro team si
 * toglie da qui, non è più suo.
 */
export function syncPlan({ local, deletions, remote, ignored = new Set(), user, teams = new Set() }: {
  local: readonly Deck[]; deletions: ReadonlyMap<string, number>; remote: readonly RemoteDeck[];
  ignored?: ReadonlySet<string>; user: string; teams?: ReadonlySet<string>;
}): SyncPlan {
  const plan: SyncPlan = { uploads: [], downloads: [], removals: [] };
  const remoteByID = grouped(remote);
  const localByID = new Map(local.map((deck) => [deck.id, deck]));

  for (const id of [...new Set([...remoteByID.keys(), ...localByID.keys()])].sort()) {
    if (ignored.has(id)) continue;
    const items = remoteByID.get(id) ?? [];
    const latest = newest(items);
    const deck = localByID.get(id);
    if (deck?.team !== undefined && !teams.has(deck.team)) {
      // Uscito dal team: là non si può più scrivere, e ricaricarlo altrove ne farebbe un doppione. Se intanto il mazzo è
      // passato dove si può ancora vedere, si prende quello.
      if (!latest || isDeleted(latest)) plan.removals.push(id);
      else {
        const other = remoteDeck(latest);
        if (other) plan.downloads.push(other);
      }
      continue;
    }
    if (deck) {
      const version = versionOf(deck.updatedAt);
      if (latest && latest.version > version) {
        const newer = remoteDeck(latest);
        if (isDeleted(latest)) plan.removals.push(id);
        else if (newer) plan.downloads.push(newer);
        // Contenuto illeggibile (app più recente?): non si tocca nulla.
        continue;
      }
      const target = partitionFor(deck, user);
      if (!items.some((item) => item.partition === target && item.version === version && !isDeleted(item))) {
        plan.uploads.push({ partition: target, key: id, version, body: encodeDeck(deck) });
      }
      // Cambiata la condivisione: la vecchia copia va segnata come eliminata.
      for (const item of items) {
        if (item.partition !== target && !isDeleted(item)) plan.uploads.push({ partition: item.partition, key: id, version });
      }
    } else if (latest && !isDeleted(latest)) {
      const deleted = deletions.get(id);
      if (deleted !== undefined && versionOf(deleted) >= latest.version) {
        for (const item of items) {
          if (!isDeleted(item)) plan.uploads.push({ partition: item.partition, key: id, version: versionOf(deleted) });
        }
      } else {
        const found = remoteDeck(latest);
        if (found) plan.downloads.push(found);
      }
    }
  }
  return plan;
}

export interface VersionSyncPlan {
  uploads: RemoteItem[];
  downloads: DeckVersion[];
  removals: DeckVersion[];
}

/**
 * Le versioni seguono la partizione del loro mazzo. `decks` sono i mazzi dopo il loro allineamento, `left` quelli tolti da
 * qui perché si è usciti dal loro team.
 */
export function versionSyncPlan({ local, decks, deletions, remote, ignored = new Set(), left = new Set(), user }: {
  local: readonly DeckVersion[]; decks: readonly Deck[]; deletions: ReadonlyMap<string, number>;
  remote: readonly RemoteVersion[]; ignored?: ReadonlySet<string>; left?: ReadonlySet<string>; user: string;
}): VersionSyncPlan {
  const plan: VersionSyncPlan = { uploads: [], downloads: [], removals: [] };
  const mine = partitionOf(user);
  const remoteByKey = grouped(remote);
  const localByKey = new Map(local.map((version) => [versionKey(version.deckID, version.id), version]));
  const partitions = new Map(decks.map((deck) => [deck.id, partitionFor(deck, user)]));

  for (const key of [...new Set([...remoteByKey.keys(), ...localByKey.keys()])].sort()) {
    const items = remoteByKey.get(key) ?? [];
    const live = items.filter((item) => !isDeleted(item));
    const latest = newest(items);
    const here = localByKey.get(key);
    const deckID = here?.deckID ?? items[0]!.deckID;
    if (ignored.has(deckID)) continue;

    if (here) {
      // Le versioni restano al team, come il mazzo: qui non devono diventare personali.
      if (left.has(deckID) && !partitions.has(deckID) && live.length === 0) {
        plan.removals.push(here);
        continue;
      }
      const version = versionOf(here.updatedAt);
      const orphan = !partitions.has(deckID) && live.length === 0;
      if (latest && isDeleted(latest) && (latest.version > version || (orphan && latest.version >= version))) {
        plan.removals.push(here);
        continue;
      }
      const there = newest(live);
      const other = there && remoteVersion(there);
      if (there && !other) continue; // Contenuto illeggibile: non si tocca nulla.
      const wins = other !== undefined && versionOf(other.updatedAt) > version;
      const current = wins ? other : here;
      if (wins) plan.downloads.push(other);
      // Senza mazzo (eliminato) le versioni restano dove sono.
      const target = partitions.get(deckID) ?? live[0]?.partition ?? mine;
      const wanted = versionOf(current.updatedAt);
      if (!live.some((item) => item.partition === target && item.version === wanted)) {
        plan.uploads.push({ partition: target, key, version: wanted, body: encodeVersion(current) });
      }
      for (const item of live) {
        if (item.partition !== target) plan.uploads.push({ partition: item.partition, key, version: wanted });
      }
    } else if (latest && !isDeleted(latest)) {
      const deleted = deletions.get(key);
      if (deleted !== undefined && versionOf(deleted) >= latest.version) {
        for (const item of live) plan.uploads.push({ partition: item.partition, key, version: versionOf(deleted) });
      } else {
        const found = remoteVersion(latest);
        if (found) plan.downloads.push(found);
      }
    }
  }
  return plan;
}

type Dates = ReadonlyMap<string, number>;

/**
 * Cosa applicare davvero: si saltano i mazzi cambiati qui mentre si sincronizzava (`snapshot` = date viste
 * all'inizio) e quelli eliminati qui dopo l'ultima modifica in tabella.
 */
export function toApply(
  plan: Pick<SyncPlan, "downloads" | "removals">, local: Dates, snapshot: Dates, deletions: Dates,
): Pick<SyncPlan, "downloads" | "removals"> {
  return {
    downloads: plan.downloads.filter(({ id, updatedAt }) =>
      local.get(id) === snapshot.get(id) && (snapshot.has(id) || (deletions.get(id) ?? -Infinity) < updatedAt)),
    removals: plan.removals.filter((id) => local.has(id) && local.get(id) === snapshot.get(id)),
  };
}

/** Margine, in secondi, oltre il quale una data «nel futuro» viene da un orologio sbagliato. */
export const clockTolerance = 300;

/**
 * La data corretta: oltre la tolleranza torna a `now`, altrimenti batterebbe per sempre le modifiche vere fatte dopo.
 * Vale per mazzi, versioni ed eliminazioni, all'inizio di ogni sincronizzazione.
 */
export const healed = (date: number, now: number) => (date > now + clockTolerance ? now : date);

/**
 * Il vecchio proprietario dei mazzi di questo browser, se chi accede è un altro: caricarli nel suo spazio è una
 * scelta da confermare.
 */
export const ownerToConfirm = (saved: string | undefined, user: string, hasDecks: boolean) =>
  saved !== undefined && saved !== user && hasDecks ? saved : undefined;
