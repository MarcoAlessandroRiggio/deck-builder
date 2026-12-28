// La schermata. Il testo entra sempre come testo (mai HTML): nomi e note dei mazzi li scrivono le persone.

import { elements, imageURLs, thresholdText, typeline, type Card, type Catalog } from "./catalog.js";
import { total, zoneLabels, zones, type Deck, type Zone } from "./deck.js";
import { avatarGroups, copyLimit, deckGroups, issues, type Item } from "./view-logic.js";

export interface Services {
  user: string;
  load: () => Promise<{ decks: Deck[]; unreadable: number; catalog: Catalog }>;
  signOut: () => void;
}

type Child = Node | string | undefined;
type Props = { class?: string; [attribute: string]: string | boolean | ((event: any) => void) | undefined };

/** Crea un elemento: le funzioni diventano gestori (`click`), il resto attributi. */
function h(tag: string, props: Props = {}, ...children: Child[]): HTMLElement {
  const node = document.createElement(tag);
  for (const [name, value] of Object.entries(props)) {
    if (typeof value === "function") node.addEventListener(name, value);
    else if (value === true) node.setAttribute(name, "");
    else if (typeof value === "string") node.setAttribute(name, value);
  }
  node.append(...children.filter((child) => child !== undefined));
  return node;
}

const paths = {
  fire: "M1 12 L13 12 L7 1 Z",
  air: "M1 12 L13 12 L7 1 Z M2.5 6.2 L11.5 6.2",
  water: "M1 1 L13 1 L7 12 Z",
  earth: "M1 1 L13 1 L7 12 Z M2.5 6.8 L11.5 6.8",
};

function symbols(card: Card): HTMLElement {
  const box = h("span", { class: "symbols" });
  const label = thresholdText(card);
  if (!label) return box;
  box.setAttribute("role", "img");
  box.setAttribute("aria-label", label);
  for (const element of elements) {
    for (let i = 0; i < card.engine[element]; i += 1) {
      const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
      svg.setAttribute("viewBox", "0 0 14 13");
      const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
      path.setAttribute("d", paths[element]);
      svg.append(path);
      box.append(svg);
    }
  }
  return box;
}

/** L'immagine della carta; se una stampa manca prova le altre, e senza immagini resta il nome. */
function picture(card: Card | undefined, name: string, lazy: boolean): HTMLElement {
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

export function showMessage(root: HTMLElement, title: string, text: string, action?: [string, () => void]) {
  root.replaceChildren(
    h("main", { class: "message" }, h("h1", {}, title), h("p", {}, text),
      action && h("button", { class: "primary", click: action[1] }, action[0])),
  );
}

export async function start(root: HTMLElement, services: Services, onError: (error: unknown) => void) {
  let decks: Deck[] = [];
  let catalog: Catalog = new Map();
  let unreadable = 0;
  let deck: Deck | undefined;
  let selected: Item | undefined;
  let gallery = false;
  let zone: Zone = "spellbook";
  let previewOpen = false;

  const preview = h("aside", { class: "preview", "aria-label": "Carta" });

  function drawPreview(item: Item | undefined) {
    const { card, name } = item ?? {};
    const limit = card && copyLimit(card);
    const facts = card && [card.engine.type, card.engine.rarity, card.engine.cost !== null && `costo ${card.engine.cost}`];
    const warnings = deck ? issues(deck, catalog) : [];
    preview.classList.toggle("open", previewOpen);
    preview.replaceChildren(
      h("button", { class: "narrow", click: closePreview }, "Torna al mazzo"),
      ...(item && name
        ? [
            picture(card, name, false),
            h("div", {},
              h("h2", { class: "card-name" }, name),
              card && h("p", { class: "soft" }, typeline(card)),
              h("p", {}, card ? facts!.filter(Boolean).join(", ") : "Carta non presente nel catalogo."),
              card && thresholdText(card) ? h("p", {}, thresholdText(card)) : undefined),
            card?.engine.rules ? h("p", { class: "rules" }, card.engine.rules) : undefined,
            limit !== undefined ? h("p", { class: "soft" }, `Massimo ${limit} nel mazzo.`) : undefined,
          ]
        : []).filter((node) => node !== undefined),
      h("section", { class: "checks" }, h("h3", {}, "Controllo del mazzo"),
        ...(warnings.length ? warnings.map((w) => h("p", { class: "warning" }, w)) : [h("p", {}, "Nessun problema.")])),
    );
  }

  function closePreview() {
    previewOpen = false;
    drawPreview(selected);
    root.querySelector<HTMLElement>('[aria-current="true"].card')?.focus();
  }

  function cardButton(item: Item, className: string, ...children: Child[]) {
    const same = selected?.entry.card === item.entry.card && selected.entry.zone === item.entry.zone;
    return h("button", {
      class: `card ${className}`,
      "aria-current": same ? "true" : "false",
      mouseenter: () => { if (!previewOpen) drawPreview(item); },
      mouseleave: () => { if (!previewOpen) drawPreview(selected); },
      click: (event: MouseEvent) => {
        selected = item;
        previewOpen = matchMedia("(max-width: 820px)").matches;
        root.querySelector('.card[aria-current="true"]')?.setAttribute("aria-current", "false");
        (event.currentTarget as HTMLElement).setAttribute("aria-current", "true");
        drawPreview(item);
        if (previewOpen) preview.querySelector("button")?.focus();
      },
    }, ...children);
  }

  function open(id: string) {
    deck = decks.find((d) => d.id === id);
    selected = deck && deckGroups(deck, catalog)[0]?.items[0];
    previewOpen = false;
    draw();
    scrollTo(0, 0);
  }

  function sidebar() {
    const groups = avatarGroups(decks, catalog);
    const link = (d: Deck) =>
      h("button", { class: "deck", "aria-current": d === deck ? "true" : "false", click: () => open(d.id) },
        d.name, d.shared ? h("span", { class: "soft" }, "Condiviso") : undefined);
    return h("nav", { class: "sidebar", "aria-label": "Mazzi" },
      ...groups.map((group) => h("section", {}, h("h2", {}, group.title),
        ...group.folders.flatMap((folder) => [
          ...(folder.name === undefined ? [] : [h("h3", {}, folder.name)]),
          ...folder.decks.map(link),
        ]))),
      h("p", { class: "soft account" }, `Accesso come ${services.user.replace(/^deckbuilder-/, "")}`),
      h("button", { click: services.signOut }, "Esci"));
  }

  function picker() {
    const select = h("select", { change: (e: Event) => open((e.target as HTMLSelectElement).value) },
      ...avatarGroups(decks, catalog).map((group) => h("optgroup", { label: group.title },
        ...group.folders.flatMap((f) => f.decks).map((d) => h("option", { value: d.id, selected: d === deck }, d.name)))));
    return h("div", { class: "narrow picker" }, h("label", {}, "Mazzo", select),
      h("button", { click: services.signOut }, "Esci"));
  }

  function body(current: Deck) {
    const groups = deckGroups(current, catalog);
    const present = zones.filter((z) => total(current, z) > 0);
    if (!present.includes(zone)) zone = present.includes("spellbook") ? "spellbook" : (present[0] ?? "spellbook");
    const tab = (label: string, on: boolean, click: () => void) =>
      h("button", { class: "segment", "aria-pressed": String(on), click }, label);
    return [
      h("header", {},
        h("div", { class: "title" }, h("h1", {}, current.name),
          h("p", { class: "soft" }, `Spellbook ${total(current, "spellbook")}, Atlas ${total(current, "atlas")}, `
            + `Collection ${total(current, "collection")}`)),
        h("div", { class: "segments", role: "group", "aria-label": "Vista" },
          tab("Elenco", !gallery, () => { gallery = false; draw(); }),
          tab("Galleria", gallery, () => { gallery = true; draw(); })),
        h("button", { click: refresh }, "Aggiorna")),
      h("div", { class: "narrow zones", role: "group", "aria-label": "Zona" },
        ...present.map((z) => tab(`${zoneLabels[z]} ${total(current, z)}`, z === zone, () => { zone = z; draw(); }))),
      groups.length ? undefined : h("p", { class: "soft" }, "Questo mazzo non ha ancora carte."),
      h("div", { class: gallery ? "gallery" : "list" }, ...groups.map((group) =>
        h("section", { class: group.zone === zone ? "group" : "group other-zone" },
          h("h2", {}, group.title, h("span", { class: "soft" }, String(group.count))),
          h("div", { class: "cards" }, ...group.items.map((item) => gallery
            ? cardButton(item, "tile", picture(item.card, item.name, true),
              h("span", {}, h("strong", {}, `${item.entry.count}×`), ` ${item.name}`))
            : cardButton(item, "row", h("strong", {}, String(item.entry.count)), h("span", { class: "name" }, item.name),
              item.card && symbols(item.card), h("span", { class: "cost soft" }, String(item.card?.engine.cost ?? "")))))))),
      current.notes.trim() ? h("section", {}, h("h2", {}, "Note"), h("p", { class: "notes" }, current.notes)) : undefined,
    ];
  }

  function draw() {
    root.replaceChildren(h("div", { class: "layout" }, sidebar(),
      h("main", {}, picker(),
        unreadable ? h("p", { class: "warning" }, unreadable === 1
          ? "Un mazzo non si legge: forse è stato salvato da una versione più recente."
          : `${unreadable} mazzi non si leggono: forse sono stati salvati da una versione più recente.`) : undefined,
        ...(deck ? body(deck) : [h("p", {}, "Non ci sono ancora mazzi.")])),
      preview));
    drawPreview(selected);
  }

  async function refresh() {
    try {
      showMessage(root, "Deck Builder", "Carico i mazzi…");
      ({ decks, unreadable, catalog } = await services.load());
      const id = deck?.id;
      const first = avatarGroups(decks, catalog)[0]?.folders[0]?.decks[0]?.id;
      open(decks.some((d) => d.id === id) ? id! : (first ?? ""));
    } catch (error) {
      onError(error);
    }
  }

  await refresh();
}
