// I pezzi della schermata. Il testo entra sempre come testo (mai HTML): nomi e note dei mazzi li scrivono le persone.

import { versionOf, type DeckVersion } from "./deck.js";

export type Child = Node | string | undefined;
export type Props = { [attribute: string]: string | boolean | ((event: any) => void) | undefined };

/** Crea un elemento: le funzioni diventano gestori (`click`), il resto attributi. */
export function h(tag: string, props: Props = {}, ...children: Child[]): HTMLElement {
  const node = document.createElement(tag);
  for (const [name, value] of Object.entries(props)) {
    if (typeof value === "function") node.addEventListener(name, value);
    else if (value === true) node.setAttribute(name, "");
    else if (typeof value === "string") node.setAttribute(name, value);
  }
  node.append(...children.filter((child) => child !== undefined));
  return node;
}

/** Come `h`, per i disegni. */
export function svg(tag: string, attributes: Record<string, string | number> = {}, ...children: Node[]): SVGElement {
  const node = document.createElementNS("http://www.w3.org/2000/svg", tag);
  for (const [name, value] of Object.entries(attributes)) node.setAttribute(name, String(value));
  node.append(...children);
  return node;
}

/** Ridisegna una parte di pagina: chi la usa con la tastiera si ritrova sullo stesso comando, o accanto se è spento. */
export function keepingFocus(node: HTMLElement, work: () => void) {
  const key = node.contains(document.activeElement) ? (document.activeElement as HTMLElement).dataset.focus : undefined;
  work();
  if (key === undefined) return;
  const same = node.querySelector<HTMLButtonElement>(`[data-focus="${CSS.escape(key)}"]`);
  if (same?.disabled) same.parentElement?.querySelector<HTMLElement>("button:not(:disabled)")?.focus();
  else same?.focus();
}

export function showMessage(root: HTMLElement, title: string, text: string, ...actions: [string, () => void][]) {
  root.replaceChildren(
    h("main", { class: "message" }, h("h1", {}, title), h("p", {}, text),
      ...actions.map(([label, click], index) => h("button", { class: index === 0 ? "primary" : "", click }, label))),
  );
}

export const dateAndTime = new Intl.DateTimeFormat("it", { dateStyle: "medium", timeStyle: "short" });
/** Una versione si chiama con la data in cui è stata salvata. */
export const versionTitle = ({ createdAt }: DeckVersion) => dateAndTime.format(versionOf(createdAt));

/** Un avviso che sparisce da solo e che gli screen reader leggono. */
export function toast(text: string) {
  let box = document.querySelector<HTMLElement>(".toast");
  if (!box) document.body.append(box = h("p", { class: "toast", role: "status" }));
  box.textContent = text;
  clearTimeout(Number(box.dataset.timer));
  box.dataset.timer = String(setTimeout(() => { box.textContent = ""; }, 6000));
}

/** Un avviso che resta finché non si risponde o non lo si chiude; ce n'è uno solo. */
export function notice(text: string, action: string, run: () => void) {
  document.querySelector(".notice")?.remove();
  const box = h("div", { class: "notice", role: "status" }, h("span", {}, text),
    h("button", { type: "button", class: "primary", click: run }, action),
    h("button", { type: "button", click: () => box.remove() }, "Più tardi"));
  document.body.append(box);
}

/** Una finestra; si chiude con Esc. `fill` riceve la funzione che la chiude. */
export function dialog(title: string, fill: (close: () => void) => Child[], className = "") {
  const box = h("dialog", { class: className, "aria-label": title, close: () => box.remove() }) as HTMLDialogElement;
  box.append(h("h2", {}, title), ...fill(() => box.close()).filter((child) => child !== undefined));
  document.body.append(box);
  box.showModal();
}

/** Chiede un testo. Se è vuoto il pulsante non fa nulla, tranne che per i testi lunghi (le note). */
export function askText(
  title: string, { label, value, action, long = false }: { label: string; value: string; action: string; long?: boolean },
  done: (text: string) => void,
) {
  dialog(title, (close) => {
    const field = h(long ? "textarea" : "input", { ...(long ? { rows: "12" } : { autocomplete: "off" }) }) as
      HTMLInputElement | HTMLTextAreaElement;
    field.value = value;
    const submit = (event: Event) => {
      event.preventDefault();
      if (!long && field.value.trim() === "") return field.focus();
      close();
      done(long ? field.value : field.value.trim());
    };
    if (!long) queueMicrotask(() => field.select());
    return [h("form", { submit }, h("label", {}, label, field), h("div", { class: "actions" },
      h("button", { type: "button", click: close }, "Annulla"), h("button", { class: "primary" }, action)))];
  });
}

export function confirmation(title: string, text: string, action: string, done: () => void) {
  dialog(title, (close) => [h("p", {}, text), h("div", { class: "actions" },
    h("button", { autofocus: true, click: close }, "Annulla"),
    h("button", { class: "danger", click: () => { close(); done(); } }, action))]);
}

/** Una voce di menu; `checked` per quelle che si scelgono (con `many` anche più d'una), `separated` per staccarla. */
export interface MenuItem {
  label: string;
  run: () => void;
  checked?: boolean;
  many?: boolean;
  separated?: boolean;
}

/** Apre un menu in un punto della finestra; frecce, Inizio, Fine, Invio ed Esc come nei menu di sistema. */
export function openMenu(label: string, at: { x: number; y: number }, items: MenuItem[]) {
  const back = document.activeElement as HTMLElement | null;
  const buttons = items.map(({ label, run, checked, many, separated }) => h("button", {
    role: checked === undefined ? "menuitem" : many ? "menuitemcheckbox" : "menuitemradio", class: separated ? "separated" : "", tabindex: "-1",
    ...(checked === undefined ? {} : { "aria-checked": String(checked) }),
    click: () => { menu.hidePopover(); run(); },
  }, label));
  const menu = h("div", {
    class: "menu", role: "menu", "aria-label": label, popover: "auto",
    toggle: (event: ToggleEvent) => { if (event.newState === "closed") menu.remove(); },
    keydown: (event: KeyboardEvent) => {
      const index = buttons.indexOf(document.activeElement as HTMLElement);
      const next = { ArrowDown: index + 1, ArrowUp: index - 1, Home: 0, End: -1 }[event.key];
      if (event.key === "Tab") menu.hidePopover();
      if (next === undefined) return;
      event.preventDefault();
      buttons.at(next % buttons.length)?.focus();
    },
  }, ...buttons);
  // Fuori dalla finestra aperta il menu non riceverebbe i clic.
  ([...document.querySelectorAll("dialog[open]")].at(-1) ?? document.body).append(menu);
  menu.showPopover();
  const { width, height } = menu.getBoundingClientRect();
  menu.style.left = `${Math.max(8, Math.min(at.x, innerWidth - width - 8))}px`;
  menu.style.top = `${Math.max(8, Math.min(at.y, innerHeight - height - 8))}px`;
  buttons[0]?.focus();
  // Chiuso il menu, la tastiera torna da dove era partita, se c'è ancora.
  menu.addEventListener("beforetoggle", () => { if (menu.contains(document.activeElement)) back?.focus(); });
}

/** Sotto un pulsante. */
export const below = (event: Event) => {
  const { left, bottom } = (event.currentTarget as HTMLElement).getBoundingClientRect();
  return { x: left, y: bottom + 4 };
};

/**
 * Un pulsante che si può anche trascinare: Firefox non trascina i `<button>`. Invio e Spazio valgono come un clic,
 * con gli stessi tasti premuti.
 */
export function pressable(props: Props, ...children: Child[]): HTMLElement {
  const node = h("div", { role: "button", tabindex: "0", ...props }, ...children);
  node.addEventListener("keydown", (event) => {
    if (event.target !== node || (event.key !== "Enter" && event.key !== " ")) return;
    event.preventDefault();
    const { ctrlKey, metaKey, shiftKey } = event;
    node.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, ctrlKey, metaKey, shiftKey }));
  });
  return node;
}

/** Una linea che si trascina, o si muove con le frecce; doppio clic o Invio per tornare alla misura di serie. */
export function divider(label: string, move: (pixels: number) => void, done: () => void, reset: () => void): HTMLElement {
  const line = h("div", { class: "divider", role: "separator", "aria-orientation": "vertical", "aria-label": label, tabindex: "0" });
  line.addEventListener("pointerdown", (event) => {
    if (event.button !== 0) return;
    event.preventDefault();
    line.setPointerCapture(event.pointerId);
    let from = event.clientX;
    const follow = ({ clientX }: PointerEvent) => { move(clientX - from); from = clientX; };
    const stop = () => {
      line.removeEventListener("pointermove", follow);
      done();
    };
    line.addEventListener("pointermove", follow);
    line.addEventListener("lostpointercapture", stop, { once: true });
  });
  line.addEventListener("dblclick", reset);
  line.addEventListener("keydown", (event) => {
    const pixels = { ArrowLeft: -20, ArrowRight: 20 }[event.key];
    if (pixels !== undefined) { move(pixels); done(); } else if (event.key === "Enter") reset(); else return;
    event.preventDefault();
  });
  return line;
}
