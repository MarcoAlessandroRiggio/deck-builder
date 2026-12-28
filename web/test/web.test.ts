import assert from "node:assert/strict";
import { test } from "node:test";
import { currentDecks, queryPartition, sign } from "../src/aws.js";
import { imageURLs, parseCatalog, type Card } from "../src/catalog.js";
import type { Deck, DeckEntry } from "../src/deck.js";
import { Account, challenge, LoginAgain, type Environment } from "../src/discord.js";
import { avatarGroups, deckGroups, issues } from "../src/view-logic.js";

const card = (slug: string, engine: Partial<Card["engine"]> = {}, printings: Card["printings"] = []): Card => ({
  name: slug.toUpperCase(), slug, printings,
  engine: {
    type: "Minion", category: "Spell", rarity: "Ordinary", rules: null, cost: 1, air: 0, earth: 0, fire: 0, water: 0,
    ...engine,
  },
});
const catalog = (...cards: Card[]) => new Map(cards.map((c) => [c.slug, c]));
const deck = (entries: DeckEntry[], more: Partial<Deck> = {}): Deck =>
  ({ id: "x", name: "Mazzo", notes: "", entries, shared: false, ...more });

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

test("di ogni mazzo vale l'elemento più recente fra le due partizioni", () => {
  const names = (...items: any[]) => currentDecks(items).decks.map((d) => [d.name, d.shared]);
  assert.deepEqual(names(item("USER#a", 1, body("Vecchio")), item("SHARED", 2, body("Nuovo"))), [["Nuovo", true]]);
  assert.deepEqual(names(item("USER#a", 1, body("Eliminato")), item("SHARED", 2)), []);
  // A parità di versione è un cambio di condivisione: resta quello con il contenuto, in qualunque ordine.
  assert.deepEqual(names(item("USER#a", 2), item("SHARED", 2, body("Spostato"))), [["Spostato", true]]);
  assert.deepEqual(names(item("USER#a", 2, body("Spostato")), item("SHARED", 2)), [["Spostato", false]]);
});

test("le versioni salvate si ignorano e i mazzi illeggibili si contano", () => {
  assert.deepEqual(currentDecks([item("USER#a", 1, body("x"), `${id}#v#1`)]), { decks: [], unreadable: 0 });
  assert.equal(currentDecks([item("USER#a", 1, "{}")]).unreadable, 1);
  const future = body("x", { entries: [{ card: "a", zone: "zona-nuova", count: 1 }] });
  assert.equal(currentDecks([item("USER#a", 1, future)]).unreadable, 1);
  assert.equal(currentDecks([item("USER#a", 1, body("x", { campoNuovo: [1] }))]).decks.length, 1);
});

test("il mazzo si divide per zona, con lo Spellbook per tipo", () => {
  const cards = catalog(card("a", { cost: 3 }), card("b", { cost: 1 }), card("m", { type: "Magic" }), card("s", { type: "Site" }));
  const groups = deckGroups(deck([
    { card: "s", zone: "atlas", count: 4 }, { card: "a", zone: "spellbook", count: 2 },
    { card: "m", zone: "spellbook", count: 1 }, { card: "b", zone: "spellbook", count: 3 },
    { card: "ignota", zone: "avatar", count: 1 },
  ]), cards);
  assert.deepEqual(groups.map((g) => [g.title, g.count]),
    [["Avatar", 1], ["Spellbook: Magic", 1], ["Spellbook: Minion", 5], ["Atlas", 4]]);
  assert.deepEqual(groups[2]!.items.map((i) => i.name), ["B", "A"]);
  assert.equal(groups[0]!.items[0]!.name, "ignota");
});

test("i mazzi stanno sotto il loro Avatar, prima quelli nelle cartelle", () => {
  const avatar: DeckEntry[] = [{ card: "z", zone: "avatar", count: 1 }];
  const groups = avatarGroups([
    deck([], { name: "Senza" }), deck(avatar, { name: "Fuori" }), deck(avatar, { name: "Dentro", folder: "Torneo" }),
  ], catalog(card("z")));
  assert.deepEqual(groups.map((g) => g.title), ["Z", "Senza Avatar"]);
  assert.deepEqual(groups[0]!.folders.map((f) => [f.name, f.decks[0]!.name]), [["Torneo", "Dentro"], [undefined, "Fuori"]]);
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
    ({ slug: `${code}-abundance-${end}`, set: { code }, meta: { finish, product: "Booster" } });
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
