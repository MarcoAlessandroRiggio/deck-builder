// La mano di prova: tre siti e tre incantesimi, poi si pesca da dove si vuole.

import { picture } from "./card-parts.js";
import type { Catalog } from "./catalog.js";
import type { Deck } from "./deck.js";
import { SampleHand } from "./stats.js";
import { dialog, h, keepingFocus } from "./ui.js";

export function openSampleHand(deck: Deck, catalog: Catalog) {
  dialog("Mano di prova", (close) => {
    let sample = new SampleHand(deck.entries);
    const cards = h("div", { class: "hand" });
    const actions = h("div", { class: "actions" });
    const drawFrom = (zone: "atlas" | "spellbook", label: string) => h("button", {
      "data-focus": zone, disabled: sample.remaining(zone) === 0, click: () => { sample.draw(zone); draw(); },
    }, `${label} (${sample.remaining(zone)})`);
    const draw = () => keepingFocus(actions, () => {
      // Solo le carte nuove: le immagini già sul tavolo non si ricaricano.
      while (cards.children.length > sample.hand.length) cards.lastElementChild!.remove();
      for (const slug of sample.hand.slice(cards.children.length)) {
        const card = catalog.get(slug);
        const image = picture(card, card?.name ?? slug, false);
        image.setAttribute("role", "img");
        image.setAttribute("aria-label", card?.name ?? slug);
        cards.append(image);
      }
      actions.replaceChildren(
        h("button", { "data-focus": "deal", click: () => { sample = new SampleHand(deck.entries); cards.replaceChildren(); draw(); } }, "Nuova mano"),
        drawFrom("atlas", "Pesca dall’Atlas"), drawFrom("spellbook", "Pesca dallo Spellbook"),
        h("button", { class: "primary", click: close }, "Chiudi"));
      cards.lastElementChild?.scrollIntoView({ block: "nearest" });
    });
    draw();
    return [sample.hand.length ? undefined : h("p", { class: "soft" }, "Il mazzo non ha siti né incantesimi."), cards, actions];
  }, "hand-dialog");
}
