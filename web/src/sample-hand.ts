// La mano di prova: siti sopra, incantesimi sotto, cimitero ed esilio a lato. Le carte si spostano trascinandole, dal menu
// contestuale o dall'ingrandimento. Le regole sono in `stats.ts`, le misure in `view-logic.ts`.

import { picture } from "./card-parts.js";
import type { Catalog } from "./catalog.js";
import type { Deck } from "./deck.js";
import { draggable, droppable } from "./drag.js";
import { allPlaces, mulliganLimit, places, SampleHand, toggling, type Held, type Place } from "./stats.js";
import { dialog, h, keepingFocus, openMenu, pressable } from "./ui.js";
import { handSide } from "./view-logic.js";

export function openSampleHand(deck: Deck, catalog: Catalog) {
  let sample = SampleHand.deal(deck.entries);
  /** Le carte scelte per il mulligan; niente se non si sta scegliendo. */
  let chosen: ReadonlySet<number> | undefined;
  /** I pulsanti delle carte in mano: tenendoli, le immagini già sul tavolo non si ricaricano. */
  const held = new Map<number, HTMLElement>();
  const name = (slug: string) => catalog.get(slug)?.name ?? slug;

  /** L'immagine di una carta; quella di un sito, se arriva in verticale, si raddrizza. */
  const image = (slug: string) => {
    const box = picture(catalog.get(slug), name(slug), false);
    // `load` non risale: si ascolta mentre scende.
    box.addEventListener("load", ({ target }) => {
      const { naturalWidth, naturalHeight } = target as HTMLImageElement;
      box.classList.toggle("turned", naturalHeight > naturalWidth);
    }, true);
    return box;
  };
  /** Le stesse mosse del trascinamento, per chi non trascina: tastiera e schermi a tocco. */
  const moves = (id: number) => allPlaces.filter((place) => place !== sample.placeOf(id))
    .map((place) => ({ label: places[place].command, run: () => move(id, place) }));
  const move = (id: number, place: Place) => { sample.move(id, place); draw(); };
  const enlarge = ({ id, card, zone }: Held) => dialog(name(card), (close) => [
    h("button", { type: "button", class: `enlarged-card${zone === "atlas" ? " site" : ""}`, "aria-label": "Chiudi", click: close }, image(card)),
    h("div", { class: "actions" }, ...moves(id).map(({ label, run }) =>
      h("button", { type: "button", click: () => { close(); run(); } }, label))),
  ], "enlarged");
  /** Un riquadro che riceve le carte che stanno altrove. */
  const receiving = (node: HTMLElement, place: Place) => droppable(node,
    (what) => what.kind === "held" && !chosen && sample.placeOf(what.id) !== place,
    (what) => { if (what.kind === "held") move(what.id, place); });

  const sections = ([["Siti", "atlas", "Nessun sito nell’Atlas.", "Nessun sito in mano."],
    ["Incantesimi", "spellbook", "Nessun incantesimo nello Spellbook.", "Nessun incantesimo in mano."]] as const)
    .map(([title, zone, none, noneInHand]) => {
      const count = h("span", { class: "soft" });
      const left = h("span", { class: "soft left" });
      const pick = h("button", {
        type: "button", "aria-label": `Pesca dai ${title.toLowerCase()}`, click: () => { sample.draw(zone); draw(); scrollToLatest(); },
      }, "Pesca") as HTMLButtonElement;
      const cards = h("div", { class: "hand-cards" });
      return {
        zone, cards, count, left, pick, empty: () => (sample.hasDrawn(zone) ? noneInHand : none),
        box: h("section", {}, h("div", { class: "hand-head" }, h("h3", {}, title), count, left, pick), cards),
      };
    });
  const table = receiving(h("div", { class: "hand" }, ...sections.map(({ box }) => box)), "hand");
  const piles = (["cemetery", "banished"] as const).map((place) => {
    const count = h("span", { class: "soft" });
    const cards = h("div", { class: "pile-cards" });
    return {
      place, count, cards,
      box: receiving(h("section", { class: "hand-pile" }, h("div", { class: "hand-head" }, h("h3", {}, places[place].label), count), cards), place),
    };
  });
  const actions = h("div", { class: "actions" });

  const button = (card: Held) => {
    const node = draggable(pressable({
      class: `held${card.zone === "atlas" ? " site" : ""}`,
      click: () => {
        if (!chosen) return enlarge(card);
        chosen = toggling(card.id, chosen);
        draw();
      },
      contextmenu: (event: MouseEvent) => {
        event.preventDefault();
        if (chosen) return;
        // Dalla tastiera il menu non ha un punto: si apre sulla carta.
        const { left, top } = node.getBoundingClientRect();
        openMenu(name(card.card), event.clientX ? { x: event.clientX, y: event.clientY } : { x: left + 16, y: top + 16 }, moves(card.id));
      },
    }, image(card.card), h("span", { class: "change", "aria-hidden": "true" }, "Cambia")), name(card.card),
    () => ({ kind: "held", id: card.id }));
    held.set(card.id, node);
    return node;
  };
  const scrollToLatest = () => {
    for (const id of sample.latest) held.get(id)?.scrollIntoView({ block: "nearest" });
  };
  const fit = () => {
    const style = getComputedStyle(table);
    const inner = (sides: string[]) => sides.reduce((sum, side) => sum + parseFloat(style.getPropertyValue(side)), 0);
    // Ciò che non è carte: i titoli delle due sezioni (38 + 10) e lo spazio fra loro.
    const side = handSide(sample.from("atlas").length, sample.from("spellbook").length,
      table.clientWidth - inner(["padding-left", "padding-right"]),
      table.clientHeight - inner(["padding-top", "padding-bottom", "row-gap"]) - 2 * 48);
    table.style.setProperty("--side", `${side}px`);
  };

  let shut = () => {};
  const deal = () => {
    sample = SampleHand.deal(deck.entries);
    chosen = undefined;
    held.clear();
    draw();
    table.scrollTop = 0;
  };
  const command = (key: string, label: string, click: () => void, more: { class?: string; disabled?: boolean } = {}) =>
    h("button", { type: "button", "data-focus": key, click, ...more }, label);
  const drawActions = () => keepingFocus(actions, () => {
    if (chosen) {
      const picked = chosen;
      actions.replaceChildren(
        h("span", { class: "soft", role: "status" }, `Scegli fino a ${mulliganLimit} carte da cambiare`),
        command("mulligan", "Annulla", () => { chosen = undefined; draw(); }),
        command("deal", picked.size === 1 ? "Cambia 1 carta" : `Cambia ${picked.size} carte`, () => {
          sample.mulligan(picked);
          chosen = undefined;
          draw();
          scrollToLatest();
        }, { class: "primary", disabled: picked.size === 0 }));
    } else {
      actions.replaceChildren(
        command("close", "Chiudi", () => shut()),
        command("mulligan", "Mulligan…", () => { chosen = new Set(); draw(); }, { disabled: !sample.canMulligan }),
        command("deal", "Nuova mano", deal, { class: "primary", disabled: !sample.hasDrawn("atlas") && !sample.hasDrawn("spellbook") }));
    }
  });
  const lay = (box: HTMLElement, mine: readonly Held[], empty: string) => {
    const nodes = mine.map((card) => held.get(card.id) ?? button(card));
    // Rimettere al loro posto carte che non cambiano toglierebbe il fuoco a quella appena premuta.
    if (nodes.length !== box.children.length || nodes.some((node, index) => node !== box.children[index])) {
      box.replaceChildren(...nodes);
    }
    if (mine.length === 0) box.replaceChildren(h("p", { class: "soft" }, empty));
    for (const [index, { id, card }] of mine.entries()) {
      const node = nodes[index]!;
      const latest = !chosen && sample.latest.has(id);
      node.classList.toggle("latest", latest);
      node.setAttribute("aria-label", latest ? `${name(card)}, appena pescata` : name(card));
      node.draggable = !chosen;
      if (chosen) node.setAttribute("aria-pressed", String(chosen.has(id)));
      else node.removeAttribute("aria-pressed");
    }
  };
  const draw = () => {
    for (const { place, count, cards } of piles) {
      const mine = sample.at(place);
      lay(cards, mine, "Trascina qui");
      count.textContent = String(mine.length);
    }
    for (const { zone, cards, count, left, pick, empty } of sections) {
      const mine = sample.from(zone);
      lay(cards, mine, empty());
      count.textContent = String(mine.length);
      left.textContent = `${sample.remaining(zone)} nel mazzo`;
      pick.disabled = sample.remaining(zone) === 0 || chosen !== undefined;
    }
    drawActions();
    fit();
  };

  dialog("Mano di prova", (close) => {
    shut = close;
    draw();
    return [h("div", { class: "hand-board" }, table, h("div", { class: "hand-piles" }, ...piles.map(({ box }) => box))), actions];
  }, "hand-dialog");
  new ResizeObserver(fit).observe(table);
  actions.querySelector<HTMLElement>('[data-focus="deal"]:not(:disabled)')?.focus();
}
