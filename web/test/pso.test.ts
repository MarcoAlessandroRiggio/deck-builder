import assert from "node:assert/strict";
import { test } from "node:test";
import type { Card } from "../src/catalog.js";
import { newDeck, type Deck } from "../src/deck.js";
import { LoginAgain } from "../src/discord.js";
import { listFingerprint, psoFingerprint, publish, publishText, setLink, type PSODeck } from "../src/pso.js";
import { isAuthorizationPage, PSOClient, segment } from "../src/pso-client.js";
import { addingName } from "../src/view-logic.js";

const butcher: Card = {
  name: "Pudge Butcher", slug: "pudge_butcher", printings: [],
  engine: {
    type: "Minion", category: "Spell", rarity: "Ordinary", rules: null, cost: 2, water: 0, earth: 0, fire: 0, air: 0, elements: [],
    subtypes: [], keywords: [],
  },
} as unknown as Card;
const catalog = new Map([[butcher.slug, butcher]]);
const account = "247563860746305536";

const remote = (revision: string, copies = 2, more: Partial<PSODeck> = {}) => ({
  id: "abc", title: "Prova", kind: "constructed", revision, editable: true,
  cards: [{ name: "Pudge Butcher", quantity: copies, zone: "spellbook", variantSlug: "bet", foil: false }], ...more,
});
function deck(linkedAt?: string, copies = 2): Deck {
  const plain = newDeck("Prova", { entries: [{ card: butcher.slug, zone: "spellbook", count: copies }] });
  return linkedAt === undefined ? plain
    : setLink(plain, account, { deckID: "abc", revision: linkedAt, fingerprint: psoFingerprint(plain, catalog) });
}

/** Un server finto: risponde in ordine e ricorda le richieste. */
function server(...answers: [number, unknown][]) {
  const requests: { method: string; url: string; headers: any; body: any }[] = [];
  const renewals: boolean[] = [];
  const opened: string[] = [];
  const saved = new Map<string, string>();
  const client = new PSOClient({
    token: async (renew) => { renewals.push(renew); return "token"; },
    fetch: async (url, init) => {
      requests.push({ url: String(url), method: init!.method!, headers: init!.headers, body: init!.body && JSON.parse(init!.body as string) });
      const [status, body] = answers.shift()!;
      return typeof body === "string" ? new Response(body, { status }) : Response.json(body, { status });
    },
    tab: { getItem: (k) => saved.get(k) ?? null, setItem: (k, v) => void saved.set(k, v), removeItem: (k) => void saved.delete(k) },
    go: (url) => void opened.push(url),
  });
  return { client, requests, renewals, opened };
}
const linkAt = (revision: string, copies = 2) =>
  ({ link: { deckID: "abc", revision, fingerprint: psoFingerprint(deck(undefined, copies), catalog) } });

test("il primo caricamento crea un mazzo privato", async () => {
  const { client, requests } = server([201, remote("1")]);
  assert.deepEqual(await client.push(deck(), account, catalog), linkAt("1"));
  assert.deepEqual([requests[0]!.method, requests[0]!.url], ["POST", `/pso/accounts/${account}/decks`]);
  assert.equal(requests[0]!.body.visibility, "private");
  assert.equal(requests[0]!.headers.Authorization, "Bearer token");
});

test("un aggiornamento manda la revisione letta e tiene le stampe", async () => {
  const { client, requests } = server([200, remote("1")], [200, remote("2", 3)]);
  assert.deepEqual(await client.push({ ...deck("1"), ...{ entries: deck(undefined, 3).entries } }, account, catalog), linkAt("2", 3));
  assert.equal(requests[1]!.method, "PUT");
  assert.equal(requests[1]!.headers["If-Match"], '"1"');
  assert.deepEqual(requests[1]!.body, { title: "Prova", cards: [{ variantSlug: "bet", quantity: 3 }] });
});

test("ciò che è cambiato su PSO non si sovrascrive senza chiederlo", async () => {
  const changed = server([200, remote("2", 4)]);
  assert.equal(await changed.client.push(deck("1"), account, catalog), "choose");
  assert.equal(changed.requests.length, 1);
  // Uguale di qua e di là: basta ricordare la revisione nuova.
  assert.deepEqual(await server([200, remote("2")]).client.push(deck("1"), account, catalog), linkAt("2"));
  const forced = server([200, remote("2", 4)], [200, remote("3")]);
  assert.deepEqual(await forced.client.push(deck("1"), account, catalog, true), linkAt("3"));
  assert.equal(forced.requests[1]!.headers["If-Match"], '"2"');
  // Cambiato fra la lettura e la scrittura.
  assert.equal(await server([200, remote("1")], [409, {}]).client.push(deck("1"), account, catalog), "choose");
});

test("un mazzo sparito o in sola lettura non si scrive", async () => {
  assert.equal(await server([404, {}]).client.push(deck("1"), account, catalog), "missing");
  const draft = server([200, remote("1", 2, { kind: "draft" })]);
  await assert.rejects(draft.client.push(deck("1"), account, catalog), /non è modificabile/);
  assert.equal(draft.requests.length, 1);
});

test("un token rifiutato si rinnova una volta; un collegamento scaduto si rifà", async () => {
  const again = server([401, { error: "discord" }], [200, { accounts: [{ id: account, name: "Aadu", altro: 1 }] }]);
  assert.deepEqual(await again.client.accounts(), [{ id: account, name: "Aadu" }]);
  assert.deepEqual(again.renewals, [false, true]);
  await assert.rejects(server([401, {}], [401, {}]).client.accounts(), LoginAgain);
  const relink = server([401, { error: "relink" }]);
  await assert.rejects(relink.client.decks(account), /ricollega/);
  assert.equal(relink.requests.length, 1);
});

test("le risposte che non si capiscono non diventano mazzi", async () => {
  for (const answer of ["<html>", {}, { decks: [{ id: "a" }] }, { decks: [remote("1", 1.5)] }, null]) {
    await assert.rejects(server([200, answer]).client.decks(account), /non riconosciuta/);
  }
  await assert.rejects(server([403, "<Error/>"]).client.accounts(), /HTTP 403/);
  await assert.rejects(server([429, {}]).client.accounts(), /Troppe richieste/);
});

test("gli identificativi non portano altrove", async () => {
  assert.equal(segment("a/b?c"), "a%2Fb%3Fc");
  for (const id of ["", ".", "..", "x".repeat(129), "\ud800"]) assert.throws(() => segment(id), /non valido/);
});

test("si apre solo la pagina di PSO", () => {
  for (const url of ["https://playsorcery.online/oauth", "https://www.playsorcery.online/"]) assert.ok(isAuthorizationPage(url));
  for (const url of ["http://playsorcery.online/", "https://playsorcery.online.evil.test/", "https://evilplaysorcery.online/",
    "https://playsorcery.online@evil.test/", "https://a@playsorcery.online/", "https://playsorcery.online:8443/", "javascript:alert(1)", ""]) {
    assert.equal(isAuthorizationPage(url), false, url);
  }
});

test("il collegamento vale solo per il tentativo di questa scheda, una volta", async () => {
  const page = "https://playsorcery.online/oauth/authorize?state=s1";
  const { client, opened, requests } = server([200, { url: page }], [200, { id: account, name: "Aadu" }], [200, { url: page }], [200, { url: page }]);
  await client.startLink("MAZZO");
  assert.deepEqual(opened, [page]);
  const back = new URLSearchParams({ pso: "1", code: "c", state: "s1" });
  assert.deepEqual(await client.finishLink(back), { account: { id: account, name: "Aadu" }, deckID: "MAZZO" });
  assert.deepEqual(requests[1]!.body, { code: "c", state: "s1" });
  await assert.rejects(client.finishLink(back), /non riconosciuta/);
  await client.startLink();
  await assert.rejects(client.finishLink(new URLSearchParams({ code: "c", state: "altro" })), /non riconosciuta/);
  await client.startLink();
  await assert.rejects(client.finishLink(new URLSearchParams({ error: "access_denied", state: "s1" })), /non autorizzato/);
  assert.equal(requests.length, 4);
  const evil = server([200, { url: "https://evil.test/?state=s" }]);
  await assert.rejects(evil.client.startLink(), /non è di PSO/);
  assert.deepEqual(evil.opened, []);
});

test("le etichette del caricamento a mano dicono se la lista è cambiata", () => {
  const [before, after] = [deck(), deck(undefined, 3)];
  const mark = listFingerprint(before, catalog);
  const done = publish(before, "Casa", mark);
  assert.deepEqual(done.published, { Casa: mark });
  assert.deepEqual(publish(done, "Casa", undefined).published, {});
  assert.deepEqual([undefined, mark].map((saved) => publishText(saved, mark)), ["Mai caricato", "Aggiornato"]);
  assert.equal(publishText(mark, listFingerprint(after, catalog)), "Modificato dopo il caricamento");
  assert.deepEqual(["  Casa ", " ", "Altra"].map((name) => addingName(name, ["Casa"])), [["Casa"], ["Casa"], ["Casa", "Altra"]]);
});
