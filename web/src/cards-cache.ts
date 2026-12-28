// Copia locale del catalogo: l'API si chiede al massimo una volta al giorno.

import { parseCatalog, type Catalog } from "./catalog.js";

const endpoint = "https://api.sorcerytcg.com/api/cards";
const day = 24 * 60 * 60 * 1000;

export async function loadCatalog(): Promise<Catalog> {
  const cache = await caches.open("cards").catch(() => undefined);
  const saved = await cache?.match(endpoint);
  const local = await saved?.text().then(parseCatalog).catch(() => undefined);
  if (local && Date.now() - Number(saved?.headers.get("x-saved")) < day) return local;
  try {
    const response = await fetch(endpoint, { signal: AbortSignal.timeout(30_000) });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const text = await response.text();
    const catalog = parseCatalog(text);
    await cache?.put(endpoint, new Response(text, { headers: { "x-saved": String(Date.now()) } })).catch(() => {});
    return catalog;
  } catch (error) {
    if (local) return local; // meglio carte di ieri che nessuna carta
    throw new Error("Le carte non si scaricano: controlla la connessione e riprova.", { cause: error });
  }
}
