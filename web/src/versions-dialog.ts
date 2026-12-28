// Le versioni salvate di un mazzo: si salvano a mano, si confrontano, si ripristinano e si eliminano (vedi
// `VersionsView.swift`).

import type { Comparison } from "./comparison.js";
import { total, type DeckVersion } from "./deck.js";
import type { Library } from "./library.js";
import { confirmation, dialog, h, versionTitle } from "./ui.js";
import { matches, previous, saving } from "./versions.js";

interface Host {
  library: Library;
  /** Esegue una modifica e, se non riesce, lo dice. */
  attempt: (work: () => Promise<unknown>) => Promise<void>;
  compare: (deckID: string, start: Pick<Comparison, "from" | "to">) => void;
}

/** Apre la finestra; la funzione restituita la aggiorna, e non fa nulla se è chiusa. */
export function openVersions(deckID: string, { library, attempt, compare }: Host): () => void {
  const box = h("div", { class: "versions" });
  let shut = () => {};
  let shown = "";

  function update() {
    if (!box.isConnected) return;
    const deck = library.deck(deckID);
    if (!deck) return shut();
    const versions = library.versions(deckID);
    const key = JSON.stringify([deck.entries, versions.map(({ id, updatedAt }) => [id, updatedAt])]);
    if (key === shown) return;
    shown = key;
    const focus = box.contains(document.activeElement) ? (document.activeElement as HTMLElement).dataset.focus : undefined;
    const button = (label: string, name: string, click: () => void, disabled = false) =>
      h("button", { "data-focus": name, disabled, click }, label);
    const leave = (start: Pick<Comparison, "from" | "to">) => () => { shut(); compare(deckID, start); };
    const row = (version: DeckVersion) => {
      const title = versionTitle(version);
      const current = matches(version, deck);
      const before = previous(versions, version.id);
      const list = (zone: "spellbook" | "atlas" | "collection") => total(version, zone);
      return h("li", { "aria-label": `Versione del ${title}` },
        h("div", {}, h("strong", {}, title), current ? h("span", { class: "tag" }, "lista attuale") : undefined,
          h("p", { class: "soft" }, `Spellbook ${list("spellbook")}, Atlas ${list("atlas")}, Collection ${list("collection")}`)),
        h("div", { class: "commands" },
          button("Ripristina", `restore ${version.id}`, () => attempt(() => library.restore(version)), current),
          button("Confronta con adesso", `compare ${version.id}`, leave({ from: version.id }), current),
          before ? button("Cosa è cambiato", `changes ${version.id}`, leave({ from: before.id, to: version.id })) : undefined,
          button("Elimina…", `delete ${version.id}`, () => confirmation("Eliminare la versione?",
            `La versione del ${title} sarà eliminata anche dagli altri dispositivi.`, "Elimina",
            () => attempt(() => library.deleteVersion(version))))));
    };
    box.replaceChildren(
      h("p", { class: "soft" }, "Una versione ricorda Avatar, Spellbook, Atlas e Collection, non il Maybeboard. "
        + "Ripristinarla si può annullare; se la lista di adesso non è salvata, prima diventa una versione."),
      h("div", { class: "commands" },
        button("Salva versione", "save", () => attempt(() => library.saveVersion(deckID)), saving(versions, deck, 0) === undefined)),
      versions.length ? h("ul", { class: "backups" }, ...versions.map(row)) : h("p", {}, "Nessuna versione salvata."));
    if (focus === undefined) return;
    const same = [...box.querySelectorAll<HTMLButtonElement>("button")].find((node) => node.dataset.focus === focus && !node.disabled);
    (same ?? box.parentElement?.querySelector<HTMLElement>(".actions button"))?.focus();
  }

  dialog(`Versioni di «${library.deck(deckID)?.name ?? ""}»`, (close) => {
    shut = close;
    return [box, h("div", { class: "actions" }, h("button", { click: close }, "Chiudi"))];
  }, "wide-dialog");
  update();
  return update;
}
