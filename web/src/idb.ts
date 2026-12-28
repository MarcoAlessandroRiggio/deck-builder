// L'archivio dei mazzi in IndexedDB.

import type { Area, Change, Store } from "./library.js";

const areas: Area[] = ["data", "backups"];

export async function openStore(name = "deck-builder"): Promise<Store> {
  const database = await new Promise<IDBDatabase>((resolve, reject) => {
    const request = indexedDB.open(name, 1);
    request.onupgradeneeded = () => { for (const area of areas) request.result.createObjectStore(area); };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(new Error("Questo browser non lascia salvare i mazzi.", { cause: request.error }));
  });
  // Una versione futura del sito in un'altra scheda deve poter aggiornare l'archivio.
  database.onversionchange = () => database.close();

  /** Si risolve quando la transazione è scritta davvero, non quando la richiesta è accettata. */
  const write = (work: (store: (area: Area) => IDBObjectStore) => void) => new Promise<void>((resolve, reject) => {
    const transaction = database.transaction(areas, "readwrite", { durability: "strict" });
    transaction.oncomplete = () => resolve();
    transaction.onabort = () =>
      reject(new Error("Salvataggio non riuscito: forse lo spazio del browser è finito.", { cause: transaction.error }));
    work((area) => transaction.objectStore(area));
  });

  return {
    read: (area) => new Promise((resolve, reject) => {
      const store = database.transaction(area, "readonly").objectStore(area);
      const keys = store.getAllKeys();
      const values = store.getAll();
      values.onsuccess = () => resolve(new Map(keys.result.map((key, i) => [String(key), values.result[i]])));
      values.onerror = keys.onerror = () => reject(new Error("I mazzi salvati non si leggono.", { cause: values.error }));
    }),
    write: (changes: readonly Change[]) => write((store) => {
      for (const { area, key, value } of changes) {
        if (value === undefined) store(area).delete(key);
        else store(area).put(value, key);
      }
    }),
    clear: () => write((store) => { for (const area of areas) store(area).clear(); }),
  };
}
