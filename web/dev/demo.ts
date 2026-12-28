// Prova del sito in locale, senza accesso: carte vere, mazzi inventati e una tabella finta in `localStorage`, con
// le stesse regole di scrittura di quella vera. Non finisce nel sito pubblicato.
// `?user=bea` entra come un altro utente, `?reset` ricomincia; `demo.offline = true` stacca la tabella e
// `demo.elsewhere(nome, modifica)` cambia un mazzo come se fosse un altro dispositivo.

import { loadCatalog } from "../src/cards-cache.js";
import type { Catalog } from "../src/catalog.js";
import { encodeDeck, encodeVersion, newDeck, newID, swiftDate, versionOf, type Deck, type DeckEntry } from "../src/deck.js";
import type { Table } from "../src/library.js";
import { copyLimit } from "../src/rules.js";
import { run } from "../src/session.js";
import { attributes, partitionOf, remoteDeck, records, sharedPartition, versionKey, type Item } from "../src/sync.js";
import { showMessage } from "../src/ui.js";
import { newVersion } from "../src/versions.js";

function sample(catalog: Catalog, name: string, skip: number, more: Partial<Deck> = {}): Deck {
  const pick = (type: string, count: number, zone: DeckEntry["zone"]) =>
    [...catalog.values()].filter((c) => c.engine.type === type && c.engine.category !== "Token")
      .slice(skip, skip + count)
      .map((c) => ({ card: c.slug, zone, count: zone === "avatar" ? 1 : (copyLimit(c) ?? 1) }));
  const entries = [
    ...pick("Avatar", 1, "avatar"), ...pick("Minion", 14, "spellbook"), ...pick("Magic", 8, "spellbook"),
    ...pick("Artifact", 3, "spellbook"), ...pick("Aura", 2, "spellbook"), ...pick("Site", 12, "atlas"),
  ];
  return newDeck(name, { entries, ...more });
}

const tableKey = "demo-table";
const query = new URLSearchParams(location.search);
const user = `deckbuilder-${query.get("user") ?? "prova"}`;
const items = (): Item[] => JSON.parse(localStorage.getItem(tableKey) ?? "[]");
const demo = {
  offline: false,
  items,
  elsewhere(name: string, change: Partial<Deck> | null) {
    const found = records(items()).decks.find((item) => remoteDeck(item)?.name === name)!;
    const deck = { ...remoteDeck(found)!, updatedAt: swiftDate(Date.now()), ...change };
    const { body: _, ...gone } = { ...found, version: versionOf(deck.updatedAt) };
    return table.put(change ? { ...gone, body: encodeDeck(deck) } : gone);
  },
};
Object.assign(window, { demo });

const network = async () => {
  await new Promise((resolve) => setTimeout(resolve, 150));
  if (demo.offline) throw new Error("La tabella finta è staccata.");
};
const table: Table = {
  query: async (partition) => { await network(); return items().filter((item) => item.pk!.S === partition); },
  put: async (item) => {
    await network();
    const all = items();
    const same = (other: Item) => other.pk!.S === item.partition && other.sk!.S === item.key;
    const old = all.find(same);
    if (old && Number(old.ver!.N) > item.version) return false;
    localStorage.setItem(tableKey, JSON.stringify([...all.filter((other) => !same(other)), attributes(item)]));
    return true;
  },
};

async function seed() {
  const catalog = await loadCatalog();
  const first = sample(catalog, "Mazzo di prova", 3, { notes: "Note del mazzo.\n<b>Non è HTML</b>" });
  const decks = [
    { ...first, entries: [...first.entries, { card: "carta_sparita", zone: "maybeboard" as const, count: 2 }] },
    sample(catalog, "Un altro, con un nome piuttosto lungo per la barra laterale", 3, { folder: "Torneo" }),
    sample(catalog, "In comune", 9, { shared: true }),
    newDeck("Vuoto"),
  ];
  const versions = [2, 1].map((days) => ({
    ...newVersion({ ...first, entries: first.entries.slice(0, -days * 3) }, swiftDate(Date.now() - days * 86_400_000)),
  }));
  localStorage.setItem(tableKey, JSON.stringify([
    ...versions.map((version) => attributes({
      partition: partitionOf("deckbuilder-prova"), key: versionKey(first.id, version.id),
      version: versionOf(version.updatedAt), body: encodeVersion(version),
    })),
    ...decks.map((deck) => attributes({
      partition: deck.shared ? sharedPartition : partitionOf("deckbuilder-prova"), key: deck.id,
      version: versionOf(deck.updatedAt), body: encodeDeck(deck),
    })),
    attributes({ partition: sharedPartition, key: newID(), version: 1, body: "{}" }),
  ]));
}

const name = "deck-builder-demo";
if (query.has("reset")) {
  localStorage.removeItem(tableKey);
  await new Promise((resolve) => { const r = indexedDB.deleteDatabase(name); r.onsuccess = r.onerror = r.onblocked = resolve; });
}
if (!localStorage.getItem(tableKey)) await seed();
const root = document.getElementById("app")!;
const enter = () => run({
  root, name, open: async () => ({ user, table }), forget: () => {}, signIn: () => location.reload(), fail,
  askToSignIn: () => showMessage(root, "Demo", "Sei uscito.", ["Rientra", () => location.reload()]),
}, true).catch(fail);
function fail(error: unknown) {
  showMessage(root, "Errore", String(error));
  throw error;
}
void enter();
