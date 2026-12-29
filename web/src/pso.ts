// Dati e decisioni per Play Sorcery Online (vedi `PSO.swift`). Le richieste sono in `pso-client.ts`. PSO si aggiorna solo
// quando lo chiede l'utente.

import type { Catalog } from "./catalog.js";
import { adjust, equal } from "./deck-edit.js";
import type { Deck, DeckEntry, PSOLink, Zone } from "./deck.js";
import { zones } from "./deck.js";
import { exportList } from "./decklist.js";
import { naturalZone } from "./rules.js";
import { cardNamed, normalize } from "./search.js";
import { hash, swiftOrder } from "./versions.js";

/** Una carta come la descrive PSO; in scrittura basta `name` o `variantSlug` (la stampa scelta). */
export interface PSOCard {
  cardId?: string;
  name?: string;
  variantSlug?: string;
  quantity: number;
  /** Senza, PSO sceglie in base al tipo. */
  zone?: string;
}

/** Un mazzo su PSO. Nell'elenco `cards` manca. */
export interface PSODeck {
  id: string;
  title: string;
  kind: string;
  /** Cambia a ogni modifica: serve per non sovrascrivere ciò che è cambiato su PSO. */
  revision: string;
  editable?: boolean;
  cards?: PSOCard[];
}

/** Il corpo per creare (con `visibility`) o sostituire un mazzo. */
export interface PSODeckBody {
  title: string;
  visibility?: string;
  cards: PSOCard[];
}

export type PSOFailure = "relink" | "conflict" | "notFound" | "cards" | "server";
const failures: Partial<Record<PSOFailure, string>> = {
  relink: "Il collegamento con PSO non è più valido: ricollega l’account.",
  conflict: "Il mazzo è cambiato su PSO.",
  notFound: "Non trovato su PSO.",
};
export class PSOError extends Error {
  constructor(readonly kind: PSOFailure, message = failures[kind] ?? "") {
    super(message);
  }
}
const missingCards = () => new PSOError("cards", "PSO non ha restituito le carte del mazzo.");
const unknownCards = (cards: readonly string[]) => new PSOError("cards",
  `Carte non presenti nel catalogo: ${[...cards].sort(swiftOrder).join(", ")}. Aggiorna il catalogo.`);

export const maxCards = 200;

/** Si possono modificare solo i Constructed. */
export const isWritable = (deck: PSODeck) => deck.kind === "constructed" && deck.editable !== false;

/** Il nome senza il « · vN » che le app scrivevano una volta nel titolo. */
export const baseName = (title: string) => title.replace(/ · v[0-9]+$/, "");

/** Cambia solo se cambia ciò che PSO riceve: nome e carte, senza Maybeboard, tag e note. */
export const psoFingerprint = (deck: Deck, catalog: Catalog) => hash(`${deck.name}\n${exportList(deck, catalog)}`);

/** L'impronta della lista per il caricamento manuale (`Decklist.fingerprint`). */
export const listFingerprint = (deck: Deck, catalog: Catalog) => hash(exportList(deck, catalog));
export const publishText = (saved: string | undefined, current: string) =>
  saved === undefined ? "Mai caricato" : saved === current ? "Aggiornato" : "Modificato dopo il caricamento";

/** Segna, o no, che la lista `fingerprint` è stata caricata a mano con questa etichetta. */
export function publish(deck: Deck, label: string, fingerprint: string | undefined): Deck {
  const others = Object.entries(deck.published).filter(([name]) => name !== label);
  return { ...deck, published: Object.fromEntries(fingerprint === undefined ? others : [...others, [label, fingerprint]]) };
}

// MARK: Collegamento

export const linkOf = (deck: Deck, account: string): PSOLink | undefined =>
  deck.pso !== undefined && Object.hasOwn(deck.pso, account) ? deck.pso[account] : undefined;

export function setLink({ pso, ...deck }: Deck, account: string, link: PSOLink | undefined): Deck {
  const links = [...Object.entries(pso ?? {}).filter(([key]) => key !== account), ...(link ? [[account, link] as const] : [])];
  return links.length ? { ...deck, pso: Object.fromEntries(links) } : deck;
}

/** Dopo una scrittura o una lettura: `deck` è ciò che ora coincide con `remote`. */
export const synced = (remote: PSODeck, deck: Deck, catalog: Catalog): PSOLink =>
  ({ deckID: remote.id, revision: remote.revision, fingerprint: psoFingerprint(deck, catalog) });

/** Collega un mazzo che su PSO c'è già. Se è diverso resta in conflitto: sarà l'utente a dire quale vale. */
export const adopting = (remote: PSODeck, deck: Deck, catalog: Catalog): PSOLink =>
  matchesRemote(remote, deck, catalog) ? synced(remote, deck, catalog) : { deckID: remote.id, revision: "", fingerprint: "" };

export const statusTexts = {
  notLinked: "Non ancora su PSO", upToDate: "Aggiornato", localChanged: "Modificato qui", remoteChanged: "Modificato su PSO",
  conflict: "Diverso su PSO e qui", missing: "Non più su PSO", readOnly: "Su PSO non è modificabile",
} as const;
export type PSOStatus = keyof typeof statusTexts;
/** `ask`: scegliere se sovrascrivere PSO o portare qui quella versione. */
export type PSOAction = "create" | "update" | "ask" | "nothing";
export const actionFor = (status: PSOStatus): PSOAction =>
  ({
    notLinked: "create", missing: "create", localChanged: "update", remoteChanged: "ask", conflict: "ask", upToDate: "nothing",
    readOnly: "nothing",
  } as const)[status];

/** `remote` è l'elenco dei mazzi dell'account, assente se non è stato letto. */
export function statusOf(deck: Deck, account: string, remote: readonly PSODeck[] | undefined, catalog: Catalog): PSOStatus {
  const link = linkOf(deck, account);
  if (!link) return "notLinked";
  const found = remote?.find(({ id }) => id === link.deckID);
  if (remote && !found) return "missing";
  if (found && !isWritable(found)) return "readOnly";
  if (link.revision === "") return "conflict";
  const here = psoFingerprint(deck, catalog) !== link.fingerprint;
  const there = found !== undefined && found.revision !== link.revision;
  return here ? (there ? "conflict" : "localChanged") : there ? "remoteChanged" : "upToDate";
}

/** I mazzi di PSO modificabili e non già collegati a un mazzo di qui; prima quelli con lo stesso nome. */
export function linkCandidates(deck: Deck, account: string, remote: readonly PSODeck[], library: readonly Deck[]): PSODeck[] {
  const taken = new Set(library.map((other) => linkOf(other, account)?.deckID));
  const free = remote.filter((item) => isWritable(item) && !taken.has(item.id));
  const same = (item: PSODeck) => normalize(baseName(item.title)) === normalize(deck.name);
  return [...free.filter(same), ...free.filter((item) => !same(item))];
}

// MARK: Mazzi

/**
 * Ciò che si invia. Con `current` (il mazzo letto da PSO) le carte che restano tengono la stampa scelta là; le copie in
 * più vanno sulla prima stampa. PSO non prevede il foil in scrittura.
 */
export function bodyFor(deck: Deck, current: PSODeck | undefined, catalog: Catalog): PSODeckBody {
  if (current && !current.cards) throw missingCards();
  const entries = deck.entries.filter(({ zone }) => zone !== "maybeboard");
  const unknown = entries.filter(({ card }) => !catalog.has(card)).map(({ card }) => card);
  if (unknown.length) throw unknownCards(unknown);
  const total = entries.reduce((sum, { count }) => sum + count, 0);
  if (total > maxCards) throw new PSOError("cards", `PSO accetta al massimo ${maxCards} carte, il mazzo ne ha ${total}.`);

  // Le stampe presenti su PSO, per carta e per parte (mazzo o Collection).
  const keyOf = (slug: string, collection: boolean) => `${collection ? "collection" : "deck"}/${slug}`;
  const printings = new Map<string, Map<string, number>>();
  for (const { name, variantSlug, quantity, zone } of current?.cards ?? []) {
    const known = variantSlug === undefined || name === undefined ? undefined : cardNamed(catalog, name);
    if (!known) continue;
    const key = keyOf(known.slug, zone === "collection");
    const list = printings.get(key) ?? new Map<string, number>();
    printings.set(key, list.set(variantSlug!, (list.get(variantSlug!) ?? 0) + quantity));
  }

  const name = ({ card }: DeckEntry) => catalog.get(card)!.name;
  const cards = [...entries]
    .sort((a, b) => zones.indexOf(a.zone) - zones.indexOf(b.zone) || swiftOrder(name(a), name(b)))
    .flatMap((entry): PSOCard[] => {
      const part = entry.zone === "collection" ? { zone: "collection" } : {};
      const known = printings.get(keyOf(entry.card, entry.zone === "collection"));
      if (!known) return [{ name: name(entry), quantity: entry.count, ...part }];
      let left = entry.count;
      const kept: PSOCard[] = [];
      for (const [variantSlug, available] of known) {
        if (left <= 0) break;
        const quantity = Math.min(left, available);
        kept.push({ variantSlug, quantity, ...part });
        left -= quantity;
      }
      if (left > 0) kept[0]!.quantity += left;
      return kept;
    });
  return { title: deck.name, ...(current ? {} : { visibility: "private" }), cards };
}

/** `deck` con nome e carte di PSO: restano Maybeboard, tag e note. Le carte in `unknown` mancano dal catalogo. */
export function applying(remote: PSODeck, deck: Deck, catalog: Catalog): { deck: Deck; unknown: string[] } {
  // Senza carte (la voce dell'elenco) il mazzo si svuoterebbe.
  if (!remote.cards) throw missingCards();
  let result: Deck = { ...deck, name: baseName(remote.title), entries: [] };
  const unknown: string[] = [];
  for (const item of remote.cards) {
    if (item.quantity <= 0) continue;
    const card = item.name === undefined ? undefined : cardNamed(catalog, item.name);
    if (!card) {
      unknown.push(item.name ?? item.cardId ?? item.variantSlug ?? "?");
      continue;
    }
    const zone: Zone = zones.find((z) => z === item.zone) ?? naturalZone(card);
    result = adjust(result, card.slug, zone, item.quantity);
  }
  const maybeboard = deck.entries.filter(({ zone }) => zone === "maybeboard");
  // Le carte che restano tengono i campi che PSO (e questa versione del sito) non conosce.
  const kept = result.entries.map((entry) =>
    ({ ...deck.entries.find(({ card, zone }) => card === entry.card && zone === entry.zone), ...entry }));
  return { deck: { ...result, entries: [...kept, ...maybeboard] }, unknown };
}

/** `deck` con la versione di PSO e collegato all'account. Con carte sconosciute fallisce, senza cambiare nulla. */
export function taking(remote: PSODeck, account: string, deck: Deck, catalog: Catalog): Deck {
  const { deck: taken, unknown } = applying(remote, deck, catalog);
  if (unknown.length) throw unknownCards(unknown);
  return setLink(taken, account, isWritable(remote) ? synced(remote, taken, catalog) : undefined);
}

/** Se nome e carte sono gli stessi (le stampe non contano). */
export function matchesRemote(remote: PSODeck, deck: Deck, catalog: Catalog): boolean {
  if (!remote.cards) return false;
  const { deck: other, unknown } = applying(remote, deck, catalog);
  const plain = ({ entries }: Deck) => [...new Set(entries.map(({ card, zone, count }) => `${zone}/${card}/${count}`))].sort();
  return unknown.length === 0 && other.name.normalize("NFC") === deck.name.normalize("NFC") && equal(plain(other), plain(deck));
}
