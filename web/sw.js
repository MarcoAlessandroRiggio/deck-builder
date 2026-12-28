// Service worker: il sito si apre anche senza connessione. `dev/assemble.mjs` scrive versione ed elenco dei file.
//
// La pagina viene sempre da una sola versione, scaricata e controllata per intero prima di usarla. Quella nuova aspetta
// che la persona prema *Aggiorna* o che chiuda tutte le schede (vedi `src/offline.ts`). Dati, accessi e risposte dei
// server non passano di qui: i mazzi stanno in IndexedDB, il catalogo lo tiene `src/cards-cache.ts`.

const version = "__VERSION__";
/** Percorso → impronta del contenuto. */
const files = __FILES__;
const shell = `shell-${version}`;
const pictures = "pictures";
const pictureHost = "https://raw.githubusercontent.com/";

async function install() {
  // `integrity` rifiuta un file di un'altra versione, se si capita durante una pubblicazione: si riproverà dopo.
  const answers = await Promise.all(Object.entries(files).map(async ([path, integrity]) => {
    const response = await fetch(path, { cache: "reload", integrity });
    if (!response.ok) throw new Error(`${path}: HTTP ${response.status}`);
    return [path, response];
  }));
  const cache = await caches.open(shell);
  await Promise.all(answers.map(([path, response]) => cache.put(path, response)));
}

async function activate() {
  const old = (await caches.keys()).filter((name) => name.startsWith("shell-") && name !== shell);
  await Promise.all(old.map((name) => caches.delete(name)));
  await self.clients.claim();
}

async function fromShell(path, request) {
  const cache = await caches.open(shell);
  // Il browser può aver liberato spazio: allora si torna alla rete.
  return await cache.match(path, { ignoreVary: true }) ?? fetch(request);
}

/** Si tengono solo le immagini viste: niente scaricamenti in blocco. */
async function picture(event) {
  const cache = await caches.open(pictures);
  const { url } = event.request;
  const saved = await cache.match(url, { ignoreVary: true });
  if (saved) return saved;
  // Con `cors` si sa se l'immagine è arrivata davvero, e lo spazio occupato è quello vero.
  const response = await fetch(url, { mode: "cors", credentials: "omit" });
  // Senza spazio l'immagine si vede lo stesso.
  if (response.ok) event.waitUntil(cache.put(url, response.clone()).catch(() => {}));
  return response;
}

self.addEventListener("install", (event) => event.waitUntil(install()));
self.addEventListener("activate", (event) => event.waitUntil(activate()));
self.addEventListener("message", ({ data }) => { if (data === "activate") self.skipWaiting(); });
self.addEventListener("fetch", (event) => {
  const { request } = event;
  if (request.method !== "GET") return;
  const { origin, pathname } = new URL(request.url);
  if (origin === self.location.origin) {
    const path = pathname === "/" ? "/index.html" : pathname;
    if (Object.hasOwn(files, path)) event.respondWith(fromShell(path, request));
  } else if (request.destination === "image" && request.url.startsWith(pictureHost)) {
    event.respondWith(picture(event));
  }
});
