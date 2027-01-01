import assert from "node:assert/strict";
import { isCuriosaLink } from "../src/decklist.js";
import { stepEntry } from "../src/search.js";
import { test } from "node:test";
import { putItem, queryPartition, sign } from "../src/aws.js";
import { imageURLs, parseCatalog, type Card } from "../src/catalog.js";
import { newDeck, swiftDate, versionOf, type Deck, type DeckEntry } from "../src/deck.js";
import { Account, challenge, LoginAgain, type Environment } from "../src/discord.js";
import { issues } from "../src/rules.js";
import { attributes, healed, ownerToConfirm, records } from "../src/sync.js";
import { newestFirst, preserving, saving } from "../src/versions.js";
import { extended, nothing, only, pruned, toggled } from "../src/selection.js";
import {
  avatarGroups, canFile, chartTypes, defaultColumns, flip, folderID, folderMates, folderNames, isClosed, percent, preferences, resized,
  reveal, tablePercent, ticks,
  pileLayers,
} from "../src/view-logic.js";
import { answer, material } from "../src/analysis.js";
import { merlinIndex } from "../src/merlin.js";
import { thresholdTable } from "../src/odds.js";
import { SampleHand, toggling } from "../src/stats.js";

const card = (slug: string, engine: Partial<Card["engine"]> = {}, printings: Card["printings"] = []): Card => ({
  name: slug.toUpperCase(), slug, printings,
  engine: {
    elements: [], subtypes: [], keywords: [],
    type: "Minion", category: "Spell", rarity: "Ordinary", rules: null, cost: 1, air: 0, earth: 0, fire: 0, water: 0,
    ...engine,
  },
});
const catalog = (...cards: Card[]) => new Map(cards.map((c) => [c.slug, c]));
const deck = (entries: DeckEntry[], more: Partial<Deck> = {}): Deck =>
  newDeck("Mazzo", { entries, ...more });

const id = "0F8FAD5B-D9CB-469F-A165-70867728950E";
const body = (name: string, more = {}) => JSON.stringify({
  id, name, notes: "", entries: [{ card: "a", zone: "spellbook", count: 2 }], tags: [], cardTags: {}, published: {},
  updatedAt: 788000000, ...more,
});
const item = (pk: string, ver: number, content?: string, sk = id) =>
  ({ pk: { S: pk }, sk: { S: sk }, ver: { N: String(ver) }, ...(content ? { body: { S: content } } : {}) });

test("la firma è quella attesa da AWS (esempio get-vanilla, lo stesso di SyncTests.swift)", async () => {
  const headers = await sign(
    { method: "GET", url: "https://example.amazonaws.com/", headers: {}, body: "" },
    { accessKeyID: "AKIDEXAMPLE", secretAccessKey: "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY" },
    "us-east-1", "service", new Date(1_440_938_160_000));
  assert.equal(headers.Authorization, "AWS4-HMAC-SHA256 "
    + "Credential=AKIDEXAMPLE/20150830/us-east-1/service/aws4_request, SignedHeaders=host;x-amz-date, "
    + "Signature=5fa00fa31553b73ebf1942676e86291e8372ff2a2260956d9b8aae1d763fbf31");
});

test("la partizione si legge tutta, pagina dopo pagina, e gli errori hanno il codice", async () => {
  const sent: any[] = [];
  const pages = [{ Items: [item("P", 1)], LastEvaluatedKey: { pk: { S: "P" } } }, { Items: [item("P", 2)] }];
  const credentials = { accessKeyID: "a", secretAccessKey: "b", sessionToken: "c" };
  const items = await queryPartition("P", credentials, async (_, init) => {
    sent.push(JSON.parse(init!.body as string));
    return Response.json(pages.shift());
  });
  assert.equal(items.length, 2);
  assert.equal(sent[0].ExclusiveStartKey, undefined);
  assert.deepEqual(sent[1].ExclusiveStartKey, { pk: { S: "P" } });
  await assert.rejects(
    queryPartition("P", credentials, async () => Response.json({ __type: "x#AccessDenied" }, { status: 400 })),
    /AccessDenied/);
});

test("si scrive solo se in tabella non c'è una versione più recente", async () => {
  const credentials = { accessKeyID: "a", secretAccessKey: "b" };
  const remote = { partition: "USER#a", key: id, version: 5, body: body("x") };
  let sent: any;
  assert.equal(await putItem(remote, credentials, async (_, init) => {
    assert.equal(new Headers(init!.headers).get("x-amz-target"), "DynamoDB_20120810.PutItem");
    sent = JSON.parse(init!.body as string);
    return Response.json({});
  }), true);
  assert.equal(sent.ConditionExpression, "attribute_not_exists(pk) OR #v <= :v");
  assert.deepEqual(sent.ExpressionAttributeValues, { ":v": { N: "5" } });
  assert.deepEqual(sent.Item, item("USER#a", 5, body("x")));
  const refuse = (type: string) => async () => Response.json({ __type: `x#${type}` }, { status: 400 });
  assert.equal(await putItem(remote, credentials, refuse("ConditionalCheckFailedException")), false);
  await assert.rejects(putItem(remote, credentials, refuse("AccessDeniedException")), /AccessDenied/);
});

test("gli elementi della tabella si distinguono dalla chiave; un segnaposto non ha contenuto", () => {
  const version = "1B4E28BA-2FA1-11D2-883F-0016D3CCA427";
  const { decks, versions } = records([
    item("P", 1, "{}"), item("P", 2, undefined, `${id}#v#${version}`), item("P", 1, "{}", `${id}#r#${version}`),
    item("P", 1, "{}", "altro"), { pk: { S: "P" }, sk: { S: id }, ver: { N: "1.5" } },
  ]);
  assert.deepEqual(decks.map(attributes), [item("P", 1, "{}")]);
  assert.deepEqual(versions.map(attributes), [item("P", 2, undefined, `${id}#v#${version}`)]);
  assert.equal(versions[0]!.deckID, id);
});

test("le date sono quelle di Swift e un orologio avanti si corregge", () => {
  const now = Date.UTC(2026, 11, 28);
  assert.equal(versionOf(swiftDate(now)), now);
  assert.equal(swiftDate(Date.UTC(2001, 0, 1)), 0);
  assert.equal(healed(1000 + 300, 1000), 1300);
  assert.equal(healed(1000 + 301, 1000), 1000);
  assert.match(newDeck("x").id, /^[0-9A-F-]{36}$/);
});

test("cambiando utente si conferma, ma solo se ci sono mazzi di un altro", () => {
  assert.equal(ownerToConfirm(undefined, "ada", true), undefined);
  assert.equal(ownerToConfirm("ada", "ada", true), undefined);
  assert.equal(ownerToConfirm("ada", "bea", false), undefined);
  assert.equal(ownerToConfirm("ada", "bea", true), "ada");
});

test("una versione si salva solo se la lista è cambiata", () => {
  const list = (count: number) => deck([{ card: "a", zone: "atlas", count }, { card: "b", zone: "maybeboard", count }]);
  const first = saving([], list(1), 10)!;
  assert.deepEqual(first.entries, [{ card: "a", zone: "atlas", count: 1 }]);
  assert.equal(saving([first], list(1), 20), undefined);
  const second = saving([first], list(2), 20)!;
  assert.deepEqual(newestFirst([first, second]), [second, first]);
  // Tornare a una lista vecchia è un cambiamento, ma prima di un ripristino è già al sicuro.
  assert.ok(saving([first, second], list(1), 30));
  assert.equal(preserving([first, second], list(1), 30), undefined);
  assert.ok(preserving([first, second], list(3), 30));
  assert.equal(preserving([], deck([]), 30), undefined);
});

test("i mazzi stanno sotto il loro Avatar, prima quelli nelle cartelle", () => {
  const avatar: DeckEntry[] = [{ card: "z", zone: "avatar", count: 1 }];
  const groups = avatarGroups([
    deck([], { name: "Senza" }), deck(avatar, { name: "Fuori" }), deck(avatar, { name: "Dentro", folder: "Torneo" }),
  ], catalog(card("z")));
  assert.deepEqual(groups.map((g) => g.title), ["Z", "Senza Avatar"]);
  assert.deepEqual(groups[0]!.folders.map((f) => [f.name, f.decks[0]!.name]), [["Torneo", "Dentro"], [undefined, "Fuori"]]);
});

test("le cartelle sono di un Avatar", () => {
  const avatar = (card: string): DeckEntry[] => [{ card, zone: "avatar", count: 1 }];
  const [a, b, c] = [deck(avatar("z"), { folder: "T" }), deck(avatar("z"), { folder: "A" }), deck(avatar("y"), { folder: "T" })];
  const mate = deck(avatar("z"), { folder: "T" });
  assert.deepEqual(folderMates(a!, [a!, b!, c!, mate]), [a, mate]);
  assert.deepEqual(folderMates(deck([]), [deck([])]), []);
  assert.deepEqual(folderNames(a!, [a!, b!, c!, mate]), ["A", "T"]);
});

test("gli avvisi contano le copie insieme, senza il Maybeboard", () => {
  const cards = catalog(
    card("a", { rarity: "Unique" }), card("lupi", { rules: "Your deck may include any number of these." }));
  const found = issues(deck([
    { card: "a", zone: "spellbook", count: 1 }, { card: "a", zone: "collection", count: 1 },
    { card: "a", zone: "maybeboard", count: 1 }, { card: "lupi", zone: "spellbook", count: 60 },
    { card: "ignota", zone: "atlas", count: 30 },
  ]), cards);
  assert.deepEqual(found,
    ["Serve un Avatar.", "A: 2 copie, massimo 1 (Unique).", "Carta non presente nel catalogo: ignota."]);
});

test("il catalogo salta le carte illeggibili; le immagini partono dalla stampa preferita", () => {
  assert.equal(parseCatalog(JSON.stringify([card("a"), { name: "rotta" }])).size, 1);
  assert.throws(() => parseCatalog("[{}]"));
  const printing = (code: string, end: string, finish: string) =>
    ({ slug: `${code}-abundance-${end}`, set: { code, name: code }, meta: { finish, product: "Booster" } });
  const urls = imageURLs(card("abundance", {}, [
    printing("002", "b-f", "Foil"), printing("777", "b-s", "Standard"), printing("002", "b-s", "Standard"),
  ]));
  assert.deepEqual(urls.map((u) => u.split("/thumbs/")[1]),
    ["Beta/b_s/bet-abundance-b-s.jpg", "Beta/b_f/bet-abundance-b-f.jpg"]);
});

// MARK: Accesso

const hour = 3_600_000;
function environment(session: object | undefined, reply: (url: string, init: RequestInit) => Response) {
  const storage = (values = new Map<string, string>()) => ({
    getItem: (k: string) => values.get(k) ?? null,
    setItem: (k: string, v: string) => void values.set(k, v),
    removeItem: (k: string) => void values.delete(k),
  });
  const calls: string[] = [];
  let queue: Promise<unknown> = Promise.resolve();
  const env: Environment = {
    origin: "https://sito.test", local: storage(), tab: storage(), now: () => 0,
    fetch: async (url, init) => { calls.push(String(url)); return reply(String(url), init!); },
    exclusive: (work) => { const run = queue.then(work); queue = run.catch(() => {}); return run; },
  };
  if (session) env.local.setItem("discord-session", JSON.stringify(session));
  return { env, calls };
}
const tokens = (n: number) => Response.json({ access_token: `a${n}`, refresh_token: `r${n}`, expires_in: 604800 });
const lease = () => Response.json({ user: "deckbuilder-a", expiration: new Date(hour).toISOString() });

test("l'accesso usa PKCE, senza segreti, e vale solo per il tentativo di questa scheda", async () => {
  let form = new URLSearchParams();
  const { env } = environment(undefined, (_, init) => { form = new URLSearchParams(init.body as string); return tokens(1); });
  const account = new Account(env);
  const url = new URL(await account.authorizationURL());
  assert.equal(url.searchParams.get("redirect_uri"), "https://sito.test/");
  await account.finish(new URLSearchParams({ code: "c", state: url.searchParams.get("state")! }));
  assert.equal(await challenge(form.get("code_verifier")!), url.searchParams.get("code_challenge"));
  assert.equal(form.has("client_secret"), false);
  assert.equal(account.session?.refreshToken, "r1");

  await account.authorizationURL();
  await assert.rejects(account.finish(new URLSearchParams({ code: "c", state: "altro" })), /non riconosciuta/);
  await assert.rejects(account.finish(new URLSearchParams({ code: "c", state: "null" })), /non riconosciuta/);
});

test("uscendo da un'altra scheda, le credenziali già avute non valgono più", async () => {
  const { env } = environment({ accessToken: "a", refreshToken: "r", expiresAt: 100 * hour }, lease);
  const account = new Account(env);
  await account.credentials();
  new Account(env).signOut();
  await assert.rejects(account.credentials(), LoginAgain);
});

test("due schede con la stessa sessione in scadenza la rinnovano una volta sola", async () => {
  const { env, calls } = environment({ accessToken: "a", refreshToken: "r", expiresAt: 0 },
    (url) => (url === "/broker" ? lease() : tokens(2)));
  await Promise.all([new Account(env).credentials(), new Account(env).credentials()]);
  assert.equal(calls.filter((url) => url.includes("oauth2/token")).length, 1);
  assert.equal(new Account(env).session?.refreshToken, "r2");
});

test("un token revocato si rinnova una volta; se non basta si rifà l'accesso", async () => {
  const session = { accessToken: "a", refreshToken: "r", expiresAt: 100 * hour };
  const refused = () => Response.json({ message: "no" }, { status: 401 });
  const ok = environment(session, (url, init) =>
    url !== "/broker" ? tokens(3) : new Headers(init.headers).get("authorization") === "Bearer a3" ? lease() : refused());
  assert.equal((await new Account(ok.env).credentials()).user, "deckbuilder-a");
  const dead = environment(session, (url) => (url === "/broker" ? refused() : tokens(3)));
  await assert.rejects(new Account(dead.env).credentials(), LoginAgain);
  assert.equal(dead.calls.length, 3);
  const gone = environment(session, (url) =>
    url === "/broker" ? refused() : Response.json({ error: "invalid_grant" }, { status: 400 }));
  await assert.rejects(new Account(gone.env).credentials(), LoginAgain);
});

test("un account non abilitato vede il motivo e la sessione resta", async () => {
  const { env } = environment({ accessToken: "a", refreshToken: "r", expiresAt: 100 * hour },
    () => Response.json({ message: "Questo account Discord non è abilitato." }, { status: 403 }));
  const account = new Account(env);
  await assert.rejects(account.credentials(), /non è abilitato/);
  assert.ok(account.session);
});

test("il token per PSO si rinnova solo se serve o se il server lo rifiuta", async () => {
  const fresh = environment({ accessToken: "a", refreshToken: "r", expiresAt: hour }, () => tokens(2));
  assert.equal(await new Account(fresh.env).accessToken(), "a");
  assert.equal(await new Account(fresh.env).accessToken(true), "a2");
  const old = environment({ accessToken: "a", refreshToken: "r", expiresAt: 0 }, () => tokens(3));
  assert.equal(await new Account(old.env).accessToken(), "a3");
  await assert.rejects(new Account(environment(undefined, () => tokens(1)).env).accessToken(), LoginAgain);
});

test("copie di una voce: il limite vale, una carta fuori dal catalogo non ne ha", () => {
  const cards = catalog(card("u", { rarity: "Unique" }));
  const [known, lost]: DeckEntry[] = [{ card: "u", zone: "spellbook", count: 1 }, { card: "persa", zone: "spellbook", count: 1 }];
  const start = deck([known!, lost!]);
  assert.equal(stepEntry(start, known!, 1, cards), start);
  assert.deepEqual(stepEntry(start, lost!, 1, cards).entries[1]!.count, 2);
  assert.deepEqual(stepEntry(start, known!, -1, cards).entries, [lost]);
});

test("un link di Curiosa si riconosce, una lista no", () => {
  for (const link of ["https://curiosa.io/decks/abc", " curiosa.io/decks/abc\n", "https://www.sorcerytcg.com/decks/a"]) {
    assert.equal(isCuriosaLink(link), true, link);
  }
  for (const text of ["", "4 Blaze", "4 Blaze\nhttps://curiosa.io/decks/abc"]) assert.equal(isCuriosaLink(text), false, text);
});

test("la selezione blocca la prima carta scelta e segue ciò che si vede", () => {
  const order = ["a", "b", "c", "d"];
  const state = (s: ReturnType<typeof only>) => [[...s.ids].join(""), s.pinned];
  const one = only("b");
  assert.deepEqual(state(one), ["b", "b"]);
  assert.deepEqual(state(toggled(one, "d")), ["bd", "b"]);
  assert.deepEqual(state(toggled(toggled(one, "d"), "b")), ["d", "d"]);
  assert.deepEqual(state(toggled(one, "b")), ["", undefined]);
  const range = extended(one, "d", order);
  assert.deepEqual(state(range), ["bcd", "b"]);
  // Si accorcia e si gira intorno allo stesso punto di partenza.
  assert.deepEqual(state(extended(range, "a", order)), ["ab", "b"]);
  assert.deepEqual(state(extended(nothing, "c", order)), ["c", "c"]);
  assert.deepEqual(state(pruned(range, ["a", "c", "d"])), ["cd", "c"]);
  assert.equal(pruned(range, order), range);
});

test("le cartelle partono chiuse, e il mazzo aperto si vede sempre", () => {
  const filed = deck([{ card: "m", zone: "avatar", count: 1 }], { folder: "T" });
  const folder = folderID("m", "T");
  let flipped: ReadonlySet<string> = new Set<string>();
  assert.deepEqual([isClosed(flipped, "m"), isClosed(flipped, folder)], [false, true]);
  flipped = flip(flipped, "m");
  assert.equal(isClosed(flipped, "m"), true);
  flipped = reveal(flipped, filed);
  assert.deepEqual([isClosed(flipped, "m"), isClosed(flipped, folder)], [false, false]);
  assert.equal(reveal(flipped, filed), flipped);
  assert.deepEqual([canFile(filed, "m", undefined), canFile(filed, "m", "T"), canFile(filed, "x", "A")], [true, false, false]);
});

test("ridimensionando le colonne nessuna sparisce e il totale resta", () => {
  assert.deepEqual(resized([1, 1, 1], 0, 0.25), [1.25, 0.75, 1]);
  for (const change of [-9, 9]) {
    const columns = resized([1, 1, 1], 1, change);
    assert.ok(Math.min(...columns) >= 0.44 && Math.abs(columns.reduce((a, b) => a + b) - 3) < 1e-9);
  }
});

test("le preferenze illeggibili tornano di serie", () => {
  const standard = { grouping: "type", gallery: false, preview: true, columns: defaultColumns, side: 280, merlinSites: 5, merlinShare: 35, labels: [] };
  for (const json of [null, "", "{", "7", '{"grouping":"toString","columns":[1,0,1],"side":"x"}']) {
    assert.deepEqual(preferences(json), standard);
  }
  const saved = { grouping: "tag", gallery: true, preview: false, columns: [1, 2, 3], side: 300, merlinSites: 7, merlinShare: 40, labels: ["Casa"], deck: "m1" };
  assert.deepEqual(preferences(JSON.stringify(saved)), saved);
  assert.equal(preferences('{"side":9000}').side, 520);
  assert.equal(preferences('{"deck":7}').deck, undefined);
});

test("la mano di prova pesca tre siti e tre incantesimi, senza doppioni né carte di altre zone", () => {
  const entries = [
    { card: "sito", zone: "atlas" as const, count: 5 }, { card: "magia", zone: "spellbook" as const, count: 2 },
    { card: "altra", zone: "spellbook" as const, count: 2 }, { card: "riserva", zone: "collection" as const, count: 9 },
  ];
  const sample = SampleHand.deal(entries);
  assert.equal(sample.cards.length, 6);
  assert.deepEqual([sample.remaining("atlas"), sample.remaining("spellbook")], [2, 1]);
  for (let i = 0; i < 5; i += 1) { sample.draw("atlas"); sample.draw("spellbook"); }
  assert.deepEqual(sample.cards.map(({ card }) => card).sort(), ["altra", "altra", "magia", "magia", "sito", "sito", "sito", "sito", "sito"]);
  assert.deepEqual(SampleHand.deal([]).cards, []);
  // Ogni ordine può uscire: con numeri diversi la mano cambia.
  const hand = (random: number) => SampleHand.deal(entries, () => random).from("spellbook").map(({ card }) => card).join();
  assert.notEqual(hand(0), hand(0.99));
});

test("per il mulligan si scelgono al massimo tre carte", () => {
  const three = [4, 1, 2].reduce((chosen, id) => toggling(id, chosen), new Set<number>() as ReadonlySet<number>);
  assert.deepEqual([...three], [4, 1, 2]);
  assert.deepEqual([...toggling(5, three)], [4, 1, 2]);
  assert.deepEqual([...toggling(1, three)], [4, 2]);
});

test("l'asse del grafico contiene il valore più alto con pochi numeri tondi", () => {
  assert.deepEqual(ticks(17), [0, 5, 10, 15, 20]);
  assert.deepEqual(ticks(0), [0, 1]);
  for (let most = 1; most < 3000; most += 1) assert.ok(ticks(most).at(-1)! >= most && ticks(most).length <= 5, String(most));
});

test("il colore di un tipo non dipende dagli altri", () => {
  assert.deepEqual(chartTypes(["Aura", "Minion", "Relic"]).map(({ type, color }) => `${type} ${color}`),
    ["Minion minion", "Aura aura", "Relic other-type"]);
});

test("le percentuali hanno una o due cifre, o quante se ne chiedono", () => {
  assert.deepEqual([0, 0.004, 0.0751, 0.426, 0.999, 1].map((value) => percent(value)), ["0%", "0,4%", "7,5%", "43%", "100%", "100%"]);
  assert.equal(percent(0.4236, 1), "42,4%");
  assert.deepEqual([0, 0.0002, 0.0022, 0.042, 1].map(tablePercent), ["0%", "<0,1%", "0,2%", "4,2%", "100%"]);
});

test("i numeri scelti per Merlino tornano fra quelli permessi", () => {
  const saved = (merlinSites: unknown, merlinShare: unknown) => {
    const read = preferences(JSON.stringify({ merlinSites, merlinShare }));
    return [read.merlinSites, read.merlinShare];
  };
  assert.deepEqual(saved(undefined, "x"), [5, 35]);
  assert.deepEqual(saved(99, 0), [10, 5]);
  assert.deepEqual(saved(1, 42), [3, 40]);
});

test("il worker riceve solo le carte del mazzo e Merlin, e risponde come il calcolo diretto", () => {
  const cards = catalog(card("merlin", { air: 1 }), card("altrove"), card("spire", { type: "Site", air: 1 }), card("spark", { type: "Magic", air: 1 }));
  const deck = material([{ card: "spire", zone: "atlas", count: 2 }, { card: "spark", zone: "spellbook", count: 4 }], cards);
  assert.deepEqual(deck.cards.map(({ slug }) => slug).sort(), ["merlin", "spark", "spire"]);
  const sent = structuredClone(deck);
  assert.deepEqual(answer(sent, { kind: "table", mulligan: 1 }), thresholdTable(deck, cards, 1));
  assert.deepEqual(answer(sent, { kind: "merlin", share: 35, sites: 5 }), merlinIndex(deck, cards, 35, 5));
  const requirement = { threshold: [1, 0, 0, 0], cost: 2 };
  // I siti chiesti sono più di quelli dell'Atlas.
  assert.deepEqual(answer(sent, { kind: "odds", requirement, sites: 9, mulligan: 0 }), { sites: 2, byMulligan: [1, 1, 1, 1], chart: [0, 1] });
});

test("in una pila si vede una carta per copia, fino a quattro", () => {
  assert.deepEqual([0, 1, 2, 4, 9].map(pileLayers), [1, 1, 2, 4, 4]);
});
