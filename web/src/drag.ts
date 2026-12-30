// Trascinamento di carte e mazzi. Ciò che si trascina sta qui e non nei dati del browser, che mentre si passa sopra
// una zona non si possono leggere. Tutto ciò che si fa trascinando si fa anche dai menu.

export type Dragged =
  /** Voci del mazzo (`entryID`) e il tag da cui partono, se la vista è per tag. */
  | { kind: "cards"; ids: string[]; tag?: string }
  | { kind: "deck"; id: string }
  /** Una carta della mano di prova. */
  | { kind: "held"; id: number };

let current: Dragged | undefined;
let target: HTMLElement | undefined;
let whenOver: (() => void) | undefined;

export const isDragging = () => current !== undefined;
/** Un ridisegno durante il trascinamento lo interromperebbe: si rimanda a quando finisce. */
export const afterDrag = (work: () => void) => { whenOver = work; };

function highlight(node: HTMLElement | undefined) {
  if (node === target) return;
  target?.classList.remove("drop");
  target = node;
  node?.classList.add("drop");
}

function finish() {
  current = undefined;
  highlight(undefined);
  const work = whenOver;
  whenOver = undefined;
  work?.();
}

export function draggable(node: HTMLElement, name: string, what: () => Dragged): HTMLElement {
  node.draggable = true;
  node.addEventListener("dragstart", (event) => {
    event.stopPropagation();
    current = what();
    // Senza un testo Firefox non comincia; serve anche a chi rilascia fuori dal sito.
    event.dataTransfer?.setData("text/plain", name);
    if (event.dataTransfer) event.dataTransfer.effectAllowed = "copyMove";
  });
  node.addEventListener("dragend", finish);
  return node;
}

/** Ctrl (o ⌘) porta tutte le copie, Alt (⌥) lascia la carta anche nel tag di partenza. */
export const allCopies = (event: DragEvent) => event.ctrlKey || event.metaKey;
export const keepsTag = (event: DragEvent) => event.altKey;

/** Riceve ciò che `accepts` ammette; il resto passa al bersaglio che lo contiene. */
export function droppable(
  node: HTMLElement, accepts: (what: Dragged) => boolean, drop: (what: Dragged, event: DragEvent) => void,
): HTMLElement {
  node.addEventListener("dragover", (event) => {
    if (!current || !accepts(current)) return;
    event.preventDefault();
    event.stopPropagation();
    if (event.dataTransfer) event.dataTransfer.dropEffect = "move";
    highlight(node);
  });
  node.addEventListener("dragleave", (event) => {
    if (target === node && !node.contains(event.relatedTarget as Node | null)) highlight(undefined);
  });
  node.addEventListener("drop", (event) => {
    const what = current;
    if (!what || !accepts(what)) return;
    event.preventDefault();
    event.stopPropagation();
    finish();
    drop(what, event);
  });
  return node;
}
