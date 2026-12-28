// Prova della schermata in locale, senza accesso: carte vere, mazzi inventati. Non finisce nel sito pubblicato.

import { start } from "../src/app.js";
import { loadCatalog } from "../src/cards-cache.js";
import type { Catalog } from "../src/catalog.js";
import type { Deck, DeckEntry } from "../src/deck.js";
import { copyLimit } from "../src/view-logic.js";

function sample(catalog: Catalog, id: string, name: string, skip: number, more: Partial<Deck> = {}): Deck {
  const pick = (type: string, count: number, zone: DeckEntry["zone"]) =>
    [...catalog.values()].filter((c) => c.engine.type === type && c.engine.category !== "Token")
      .slice(skip, skip + count)
      .map((c) => ({ card: c.slug, zone, count: zone === "avatar" ? 1 : (copyLimit(c) ?? 1) }));
  const entries = [
    ...pick("Avatar", 1, "avatar"), ...pick("Minion", 14, "spellbook"), ...pick("Magic", 8, "spellbook"),
    ...pick("Artifact", 3, "spellbook"), ...pick("Aura", 2, "spellbook"), ...pick("Site", 12, "atlas"),
  ];
  return { id, name, notes: "", entries, shared: false, ...more };
}

start(document.getElementById("app")!, {
  user: "deckbuilder-prova",
  signOut: () => location.reload(),
  load: async () => {
    const catalog = await loadCatalog();
    const first = sample(catalog, "1", "Mazzo di prova", 3, { notes: "Note del mazzo.\n<b>Non è HTML</b>" });
    first.entries.push({ card: "carta_sparita", zone: "maybeboard", count: 2 });
    const decks = [
      first,
      sample(catalog, "2", "Un altro, con un nome piuttosto lungo per la barra laterale", 3, { folder: "Torneo" }),
      sample(catalog, "3", "In comune", 9, { shared: true }),
      { id: "4", name: "Vuoto", notes: "", entries: [], shared: false },
    ];
    return { decks, unreadable: 1, catalog };
  },
}, (error) => { throw error; });
