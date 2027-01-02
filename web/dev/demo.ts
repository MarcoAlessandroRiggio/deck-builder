// Prova del sito in locale, senza accesso: carte vere, mazzi inventati e una tabella finta in `localStorage`, con
// le stesse regole di scrittura di quella vera. Non finisce nel sito pubblicato.
// `?user=bea` entra come un altro utente, `?reset` ricomincia; `demo.offline = true` stacca la tabella e
// `demo.teams([…])` cambia i team di chi è entrato, `demo.elsewhere(nome, modifica)` cambia un mazzo come se fosse un altro dispositivo.

import { loadCatalog } from "../src/cards-cache.js";
import type { Catalog } from "../src/catalog.js";
import { encodeDeck, encodeVersion, newDeck, newID, swiftDate, versionOf, type Deck, type DeckEntry } from "../src/deck.js";
import type { Table } from "../src/library.js";
import type { LiveSocket } from "../src/live.js";
import { Unreachable } from "../src/network.js";
import { PSOClient } from "../src/pso-client.js";
import { copyLimit } from "../src/rules.js";
import { run } from "../src/session.js";
import { attributes, partitionOf, remoteDeck, records, sharedPartition, teamPartition, versionKey, type Item } from "../src/sync.js";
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
const teamsKey = `demo-teams ${user}`;
const rossi = { id: "rossi", name: "Team Rossi" };
const someTeams = user === "deckbuilder-prova" ? [rossi, { id: "marzo", name: "Torneo di marzo" }] : user === "deckbuilder-bea" ? [rossi] : [];
const teams = (): typeof someTeams => JSON.parse(localStorage.getItem(teamsKey) ?? "null") ?? someTeams;
const demo = {
  teams: (value: typeof someTeams) => localStorage.setItem(teamsKey, JSON.stringify(value)),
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
  if (demo.offline) throw new Unreachable();
};
// Gli avvisi in tempo reale finti: anche fra due schede. `demo.sockets` sono i collegamenti aperti; `.close()` li fa cadere.
const notices = new BroadcastChannel("demo-notices");
const sockets = new Set<any>();
Object.assign(demo, { sockets });
const deliver = (data: string) => sockets.forEach((socket) => socket.onmessage?.({ data }));
notices.onmessage = ({ data }) => deliver(data);
function announce(id: string, ver: number) {
  const data = JSON.stringify({ type: "data", id: "decks-0", event: JSON.stringify({ changes: [{ id, ver }] }) });
  setTimeout(() => { deliver(data); notices.postMessage(data); }, 300);
}
function fakeSocket(): LiveSocket {
  const reply = (value: object) => setTimeout(() => socket.onmessage?.({ data: JSON.stringify(value) }), 50);
  const socket: any = {
    send(text: string) {
      const { type, id } = JSON.parse(text);
      if (type === "connection_init") reply({ type: "connection_ack", connectionTimeoutMs: 300_000 });
      if (type === "subscribe") reply({ type: "subscribe_success", id });
    },
    close() { if (sockets.delete(socket)) socket.onclose?.(); },
  };
  sockets.add(socket);
  setTimeout(() => socket.onopen?.(), 50);
  return socket;
}
const live = {
  open: async () => {
    if (demo.offline) throw new Unreachable();
    return { user, credentials: { accessKeyID: "finta", secretAccessKey: "finta" }, events: { host: "h", realtime: "r" } };
  },
  socket: fakeSocket,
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
    announce(item.key, item.version);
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
    sample(catalog, "Del team", 6, { team: "rossi" }),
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
      partition: deck.team ? teamPartition(deck.team) : deck.shared ? sharedPartition : partitionOf("deckbuilder-prova"), key: deck.id,
      version: versionOf(deck.updatedAt), body: encodeDeck(deck),
    })),
    attributes({ partition: sharedPartition, key: newID(), version: 1, body: "{}" }),
  ]));
}

// Una PSO finta, con le stesse risposte del nostro server: `demo.pso` la guarda e la cambia, `demo.psoAnswer = 401` la rompe.
const psoKey = "demo-pso";
const fakePSO = {
  read: (): any => JSON.parse(localStorage.getItem(psoKey) ?? '{"accounts":[],"decks":{},"next":1}'),
  write: (value: any) => localStorage.setItem(psoKey, JSON.stringify(value)),
};
Object.assign(demo, { pso: fakePSO, psoAnswer: 0 });
const psoFetch = (async (path: string, { method = "GET", headers, body }: any) => {
  await new Promise((resolve) => setTimeout(resolve, 250));
  const broken = (demo as any).psoAnswer;
  if (broken) return Response.json({ error: broken === 401 ? "relink" : "not_available", message: "PSO finta: guasta." }, { status: broken });
  const state = fakePSO.read();
  const sent = body && JSON.parse(body);
  const summary = ({ cards: _, ...deck }: any) => deck;
  const write = (deck: any) => {
    // Come PSO: ogni scrittura cambia la revisione e completa le carte.
    const cards = sent.cards.map((card: any) => {
      const known = deck.cards?.find((old: any) => old.variantSlug === card.variantSlug && card.variantSlug);
      const label = card.name ?? known?.name;
      return { ...card, name: label, variantSlug: card.variantSlug ?? `alp-${label}` };
    });
    return { ...deck, title: sent.title, cards, revision: String(state.next += 1) };
  };
  if (path === "/pso/link") return Response.json({ url: "https://playsorcery.online/oauth/authorize?state=finto" });
  if (path === "/pso/accounts" && method === "POST") {
    const number = state.accounts.length + 1;
    const account = { id: `20000000000000000${number}`, name: `Prova ${number}` };
    state.accounts.push(account);
    state.decks[account.id] = [
      { id: `m${number}a`, title: "Mazzo di prova · v2", kind: "constructed", revision: "1", editable: true, cards: [{ name: "Blaze", quantity: 2, variantSlug: "bet-blaze" }] },
      { id: `m${number}b`, title: "Bozza", kind: "draft", revision: "1", cards: [{ name: "Blaze", quantity: 1 }] },
    ];
    fakePSO.write(state);
    return Response.json(account);
  }
  if (path === "/pso/accounts") return Response.json({ accounts: state.accounts });
  const [, , , account, , id] = path.split("/") as string[];
  const decks: any[] = state.decks[account!] ?? [];
  if (method === "DELETE") {
    state.accounts = state.accounts.filter((item: any) => item.id !== account);
    fakePSO.write(state);
    return Response.json({});
  }
  if (id === undefined && method === "GET") return Response.json({ decks: decks.map(summary) });
  if (method === "POST") {
    const deck = write({ id: `n${state.next}`, kind: "constructed", editable: true, visibility: sent.visibility });
    decks.push(deck);
    fakePSO.write(state);
    return Response.json(deck, { status: 201 });
  }
  const index = decks.findIndex((deck) => deck.id === id);
  if (index < 0) return Response.json({}, { status: 404 });
  if (method === "PUT") {
    if (headers["If-Match"] !== `"${decks[index].revision}"`) return Response.json({}, { status: 409 });
    decks[index] = write(decks[index]);
    fakePSO.write(state);
  }
  return Response.json(decks[index]);
}) as unknown as typeof fetch;
const pso = new PSOClient({
  fetch: psoFetch, token: async () => "finto", tab: sessionStorage,
  go: () => location.assign("/demo?pso=1&code=c&state=finto"),
});
const linking = query.has("pso") ? { linking: query } : {};
if (query.has("pso")) history.replaceState(null, "", "/demo");

const name = "deck-builder-demo";
if (query.has("reset")) {
  localStorage.removeItem(tableKey);
  localStorage.removeItem(psoKey);
  localStorage.removeItem(teamsKey);
  await new Promise((resolve) => { const r = indexedDB.deleteDatabase(name); r.onsuccess = r.onerror = r.onblocked = resolve; });
}
if (!localStorage.getItem(tableKey)) await seed();
const root = document.getElementById("app")!;
const enter = () => run({
  root, name, pso, live, ...linking, open: async () => ({ user, table, teams: teams() }), forget: () => {}, signIn: () => location.reload(), fail,
  askToSignIn: () => showMessage(root, "Demo", "Sei uscito.", ["Rientra", () => location.reload()]),
}, true).catch(fail);
function fail(error: unknown) {
  showMessage(root, "Errore", String(error));
  throw error;
}
void enter();
