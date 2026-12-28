// Il sito senza connessione: il service worker (`sw.js`), l'avviso di una versione nuova e la memoria che il browser non libera.

const hour = 3_600_000;

/** Ciò che serve del browser; nei test si sostituisce. */
export interface Workers {
  container: ServiceWorkerContainer;
  reload: () => void;
  /** Si chiama quando la pagina torna in vista. */
  onVisible: (work: () => void) => void;
  now: () => number;
}

/**
 * Tiene il sito nel browser. `announce` riceve ciò che applica la versione nuova: lo decide la persona, perché ricaricare
 * chiude le finestre aperte. Le altre schede restano com'erano, con il loro avviso.
 */
export async function keepOffline({ container, reload, onVisible, now }: Workers, announce: (apply: () => void) => void) {
  let applying = false;
  container.addEventListener("controllerchange", () => { if (applying) reload(); });
  const registration = await container.register("/sw.js", { updateViaCache: "none" });

  const ready = () => {
    // Senza una versione già in uso è la prima visita: non c'è niente da aggiornare.
    if (!registration.waiting || !container.controller) return;
    announce(() => {
      applying = true;
      // Se l'ha già applicata un'altra scheda basta ricaricare.
      if (registration.waiting) registration.waiting.postMessage("activate");
      else reload();
    });
  };
  registration.addEventListener("updatefound", () => {
    const worker = registration.installing;
    worker?.addEventListener("statechange", () => { if (worker.state === "installed") ready(); });
  });
  ready();

  // Il browser controlla a ogni apertura; una scheda lasciata aperta per giorni controlla quando ci si torna.
  let checked = now();
  onVisible(() => {
    if (now() - checked < hour) return;
    checked = now();
    registration.update().catch(() => {});
  });
}

const askedKey = "deck-builder-storage-asked";

/**
 * Chiede al browser di non cancellare i mazzi quando gli serve spazio. Firefox lo domanda alla persona: si fa dopo una modifica,
 * quando c'è qualcosa da perdere, e non più di una volta al mese.
 */
export async function keepStorage(
  storage: Pick<StorageManager, "persist" | "persisted"> | undefined, local: Pick<Storage, "getItem" | "setItem">, now: number,
): Promise<void> {
  try {
    if (!storage || now - Number(local.getItem(askedKey) ?? 0) < 30 * 24 * hour || await storage.persisted()) return;
    local.setItem(askedKey, String(now));
    await storage.persist();
  } catch { /* i mazzi restano comunque sincronizzati */ }
}
