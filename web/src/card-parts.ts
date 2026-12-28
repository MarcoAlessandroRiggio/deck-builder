// Come si mostra una carta: immagine, soglia, testo.

import { elements, imageURLs, thresholdText, typeline, type Card, type Element } from "./catalog.js";
import { copyLimit } from "./rules.js";
import { h, type Child } from "./ui.js";

const paths = {
  fire: "M1 12 L13 12 L7 1 Z",
  air: "M1 12 L13 12 L7 1 Z M2.5 6.2 L11.5 6.2",
  water: "M1 1 L13 1 L7 12 Z",
  earth: "M1 1 L13 1 L7 12 Z M2.5 6.8 L11.5 6.8",
};

export function elementIcon(element: Element): SVGElement {
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  svg.setAttribute("viewBox", "0 0 14 13");
  svg.setAttribute("aria-hidden", "true");
  const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
  path.setAttribute("d", paths[element]);
  svg.append(path);
  return svg;
}

export function symbols(card: Card): HTMLElement {
  const box = h("span", { class: "symbols" });
  const label = thresholdText(card);
  if (!label) return box;
  box.setAttribute("role", "img");
  box.setAttribute("aria-label", label);
  for (const element of elements) {
    for (let i = 0; i < card.engine[element]; i += 1) box.append(elementIcon(element));
  }
  return box;
}

/** L'immagine della carta; se una stampa manca prova le altre, e senza immagini resta il nome. */
export function picture(card: Card | undefined, name: string, lazy: boolean): HTMLElement {
  const box = h("span", { class: "picture" }, h("span", { class: "missing" }, name));
  const urls = card ? imageURLs(card) : [];
  const next = () => {
    const url = urls.shift();
    if (!url) return;
    const image = h("img", { alt: "", src: url, ...(lazy ? { loading: "lazy" } : {}) });
    image.addEventListener("error", () => { image.remove(); next(); });
    box.append(image);
  };
  next();
  return box;
}

/** Immagine, dati e testo, per l'anteprima e per la finestra dei dettagli. */
export function details(card: Card | undefined, name: string, title: Child = h("h2", { class: "card-name" }, name)): Child[] {
  if (!card) return [picture(card, name, false), h("div", {}, title, h("p", {}, "Carta non presente nel catalogo."))];
  const { type, rarity, cost, rules } = card.engine;
  const limit = copyLimit(card);
  const threshold = thresholdText(card);
  return [
    picture(card, name, false),
    h("div", {}, title, h("p", { class: "soft" }, typeline(card)),
      h("p", {}, [type, rarity, cost !== null && `costo ${cost}`].filter(Boolean).join(", ")),
      threshold ? h("p", {}, threshold) : undefined),
    rules ? h("p", { class: "rules" }, rules) : undefined,
    limit !== undefined ? h("p", { class: "soft" }, `Massimo ${limit} nel mazzo.`) : undefined,
    h("p", { class: "soft" }, [...new Set(card.printings.map((printing) => printing.set.name))].sort().join(", ")),
    // Si apre nel browser di chi clicca: il sito non legge Curiosa.
    h("p", {}, h("a", {
      href: `https://curiosa.io/cards/${encodeURIComponent(card.slug)}`, target: "_blank", rel: "noopener noreferrer",
    }, "Apri le FAQ su Curiosa")),
  ];
}
