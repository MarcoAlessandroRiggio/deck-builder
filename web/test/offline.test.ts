// Il service worker vero, montato come per la pubblicazione, dentro un browser finto; e chi lo registra dalla pagina.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { runInNewContext } from "node:vm";
import { LoginAgain } from "../src/discord.js";
import { reaching, Unreachable } from "../src/network.js";
import { keepOffline, keepStorage } from "../src/offline.js";

const source = readFileSync(new URL("../../../sw.js", import.meta.url), "utf8");
const picture = "https://raw.githubusercontent.com/doppiam/sorcery-tcg-cards-db/main/a.jpg";

/** `caches` in memoria, comune alle versioni che si succedono. */
function storage() {
  const all = new Map<string, Map<string, Response>>();
  return {
    all,
    open: async (name: string) => {
      if (!all.has(name)) all.set(name, new Map());
      const cache = all.get(name)!;
      return {
        match: async (key: string) => cache.get(key)?.clone(),
        put: async (key: string, value: Response) => void cache.set(key, value),
      };
    },
    keys: async () => [...all.keys()],
    delete: async (name: string) => all.delete(name),
  };
}

function worker(version: string, files: string[], caches: ReturnType<typeof storage>, network: (url: string, init: any) => Response) {
  const listeners = new Map<string, (event: any) => void>();
  const asked: { url: string; init: any }[] = [];
  let skipped = false;
  runInNewContext(source.replace("__VERSION__", version)
    .replace("__FILES__", JSON.stringify(Object.fromEntries(files.map((file) => [file, `sha256-${file}`])))), {
    caches, URL, Object, Promise, Error,
    self: {
      location: { origin: "https://sito.test" }, clients: { claim: async () => {} }, skipWaiting: () => { skipped = true; },
      addEventListener: (name: string, work: (event: any) => void) => listeners.set(name, work),
    },
    fetch: async (request: any, init: any) => {
      const url = String(request.url ?? request);
      asked.push({ url, init });
      return network(url, init);
    },
  });
  const run = async (name: string, event: object = {}) => {
    const waits: Promise<unknown>[] = [];
    let answer: Promise<Response> | undefined;
    listeners.get(name)!({ ...event, waitUntil: (p: Promise<unknown>) => waits.push(p), respondWith: (p: Promise<Response>) => { answer = p; } });
    const response = await answer;
    await Promise.all(waits);
    return response;
  };
  return {
    asked, run, isSkipped: () => skipped,
    get: (url: string, more: object = {}) => run("fetch", { request: { url, method: "GET", destination: "", ...more } }),
  };
}
const offline = () => { throw new TypeError("Failed to fetch"); };

test("installata una versione, la pagina si apre senza rete anche con una query", async () => {
  const caches = storage();
  const online = worker("1", ["/index.html", "/js/main.js"], caches, (url) => new Response(`v1 ${url}`));
  await online.run("install");
  await online.run("activate");
  assert.deepEqual(online.asked.map(({ url, init }) => [url, init.integrity, init.cache]),
    [["/index.html", "sha256-/index.html", "reload"], ["/js/main.js", "sha256-/js/main.js", "reload"]]);
  const away = worker("1", ["/index.html", "/js/main.js"], caches, offline);
  assert.equal(await (await away.get("https://sito.test/?code=c&state=s"))!.text(), "v1 /index.html");
  assert.equal(await (await away.get("https://sito.test/js/main.js"))!.text(), "v1 /js/main.js");
  assert.equal(away.asked.length, 0);
});

test("accessi, dati e servizi non passano dal service worker", async () => {
  const it = worker("1", ["/index.html"], storage(), offline);
  for (const url of ["https://sito.test/broker", "https://sito.test/pso/accounts", "https://sito.test/toString", "https://discord.com/api/oauth2/token",
    "https://dynamodb.eu-central-1.amazonaws.com/", "https://api.sorcerytcg.com/api/cards", picture]) {
    assert.equal(await it.get(url), undefined, url);
  }
  assert.equal(await it.get("https://sito.test/", { method: "POST" }), undefined);
});

test("una versione nuova arrivata a metà non sostituisce quella che c'è", async () => {
  const caches = storage();
  const first = worker("1", ["/index.html"], caches, () => new Response("v1"));
  await first.run("install");
  const broken = worker("2", ["/index.html", "/js/a.js"], caches, (url) => new Response("v2", { status: url === "/js/a.js" ? 404 : 200 }));
  await assert.rejects(broken.run("install"), /404/);
  assert.deepEqual(await caches.keys(), ["shell-1"]);

  const second = worker("2", ["/index.html"], caches, () => new Response("v2"));
  await second.run("install");
  // Finché non la si applica, resta in uso la vecchia.
  assert.equal(second.isSkipped(), false);
  assert.equal(await (await first.get("https://sito.test/"))!.text(), "v1");
  await second.run("message", { data: "altro" });
  assert.equal(second.isSkipped(), false);
  await second.run("message", { data: "activate" });
  assert.equal(second.isSkipped(), true);
  await caches.open("pictures");
  await caches.open("cards");
  await second.run("activate");
  assert.deepEqual((await caches.keys()).sort(), ["cards", "pictures", "shell-2"]);
});

test("si tengono solo le immagini viste e arrivate davvero", async () => {
  const caches = storage();
  let status = 404;
  const it = worker("1", [], caches, () => new Response("img", { status }));
  const image = { destination: "image" };
  assert.equal((await it.get(picture, image))!.status, 404);
  status = 200;
  assert.equal((await it.get(picture, image))!.status, 200);
  assert.equal((await it.get(picture, image))!.status, 200);
  assert.deepEqual(it.asked.map(({ init }) => [init.mode, init.credentials]), [["cors", "omit"], ["cors", "omit"]]);
  assert.deepEqual([...caches.all.get("pictures")!.keys()], [picture]);
  assert.equal(await it.get("https://altro.test/a.jpg", image), undefined);
});

test("se il browser ha liberato spazio si torna alla rete", async () => {
  const it = worker("1", ["/index.html"], storage(), () => new Response("rete"));
  assert.equal(await (await it.get("https://sito.test/"))!.text(), "rete");
});

function page(controlled: boolean) {
  const container = Object.assign(new EventTarget(), { controller: controlled ? {} : null }) as any;
  const registration = Object.assign(new EventTarget(), { waiting: null, installing: null, updates: 0 }) as any;
  registration.update = async () => { registration.updates += 1; };
  container.register = async () => registration;
  const it = {
    container, registration, reloads: 0, time: 0, announced: [] as (() => void)[], back: () => {},
    start: () => keepOffline({
      container, reload: () => { it.reloads += 1; }, now: () => it.time, onVisible: (work) => { it.back = work; },
    }, (apply) => void it.announced.push(apply)),
    install() {
      const worker = Object.assign(new EventTarget(), { state: "installing", sent: [] as string[] }) as any;
      worker.postMessage = (text: string) => worker.sent.push(text);
      registration.installing = worker;
      registration.dispatchEvent(new Event("updatefound"));
      worker.state = "installed";
      registration.waiting = worker;
      worker.dispatchEvent(new Event("statechange"));
      return worker;
    },
  };
  return it;
}

test("la prima visita non annuncia aggiornamenti e non ricarica", async () => {
  const it = page(false);
  await it.start();
  it.install();
  it.container.dispatchEvent(new Event("controllerchange"));
  assert.deepEqual([it.announced.length, it.reloads], [0, 0]);
});

test("una versione nuova si applica solo quando lo dice la persona", async () => {
  const it = page(true);
  await it.start();
  const worker = it.install();
  assert.deepEqual([it.announced.length, worker.sent, it.reloads], [1, [], 0]);
  it.announced[0]!();
  assert.deepEqual([worker.sent, it.reloads], [["activate"], 0]);
  it.container.dispatchEvent(new Event("controllerchange"));
  assert.equal(it.reloads, 1);
});

test("se l'ha applicata un'altra scheda, questa non si ricarica da sola", async () => {
  const it = page(true);
  await it.start();
  it.install();
  it.registration.waiting = null;
  it.container.dispatchEvent(new Event("controllerchange"));
  assert.equal(it.reloads, 0);
  it.announced[0]!();
  assert.equal(it.reloads, 1);
});

test("una scheda aperta a lungo cerca aggiornamenti quando ci si torna, al massimo ogni ora", async () => {
  const it = page(true);
  await it.start();
  for (const minutes of [10, 61, 70, 122]) { it.time = minutes * 60_000; it.back(); }
  assert.equal(it.registration.updates, 2);
});

test("la memoria permanente si chiede al massimo una volta al mese", async () => {
  const values = new Map<string, string>();
  const local = { getItem: (k: string) => values.get(k) ?? null, setItem: (k: string, v: string) => void values.set(k, v) };
  let [asked, granted] = [0, false];
  const storage = { persisted: async () => granted, persist: async () => { asked += 1; return false; } };
  const day = 24 * 3_600_000;
  for (const at of [100, 101, 129, 131]) await keepStorage(storage, local, at * day);
  assert.equal(asked, 2);
  granted = true;
  await keepStorage(storage, local, 200 * day);
  await keepStorage(undefined, local, 300 * day);
  await keepStorage({ ...storage, persisted: async () => { throw new Error("no"); } }, local, 400 * day);
  assert.equal(asked, 2);
});

test("la rete che manca si distingue da un rifiuto", async () => {
  await assert.rejects(reaching(async () => offline())("/broker"), Unreachable);
  assert.equal((await reaching(async () => new Response("", { status: 500 }))("/broker")).status, 500);
  assert.ok(!(new Unreachable() instanceof LoginAgain));
});
