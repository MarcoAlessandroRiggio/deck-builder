// Un grafico a colonne, anche impilate, senza librerie: la pagina è chiusa agli script e agli stili di altri.

import { h } from "./ui.js";

export interface Column {
  name: string;
  /** Il valore scritto in cima; vuoto se non serve. */
  cap: string;
  /** Dal basso; `color` è una classe di `style.css`. */
  parts: { value: number; color: string }[];
  /** Ciò che si legge passando sulla colonna: il titolo, poi una riga per voce. */
  tip: string[];
}

/** `ticks` va da zero al massimo dell'asse, con le etichette. Chi non vede il grafico ne legge i valori. */
export function columnChart({ label, axis, ticks, columns }: { label: string; axis: string; ticks: [number, string][]; columns: Column[] }) {
  const top = ticks.at(-1)![0];
  const share = (value: number) => `${(100 * value) / top}%`;
  const grid = ticks.map(([value, text]) => {
    const line = h("span", { class: "tick" }, text ? h("span", {}, text) : undefined);
    line.style.bottom = share(value);
    return line;
  });
  // Con il valore scritto su ogni colonna l'asse non serve: resta la linea di base.
  const bare = ticks.every(([, text]) => text === "");
  return h("div", { class: bare ? "chart bare" : "chart", role: "img", "aria-label": `${label}. ${columns.map(({ tip }) => tip.join(", ")).join("; ")}.` },
    h("div", { class: "plot" }, ...grid, ...columns.map(({ name, cap, parts, tip }) => {
      const visible = parts.filter(({ value }) => value > 0);
      const total = visible.reduce((sum, { value }) => sum + value, 0);
      const stack = h("span", { class: "stack" }, ...visible.map(({ value, color }) => {
        const part = h("span", { class: `part ${color}` });
        // In percentuale: con una somma sotto 1 i pezzi non riempirebbero la colonna.
        part.style.flexGrow = String((100 * value) / total);
        return part;
      }).reverse());
      stack.style.height = share(total);
      if (cap) stack.prepend(h("span", { class: "cap" }, cap));
      return h("span", { class: "chart-column" }, stack, h("span", { class: "name" }, name),
        h("span", { class: "tip" }, ...tip.map((text, i) => h(i === 0 ? "span" : "strong", {}, text))));
    })), h("p", { class: "soft" }, axis));
}
