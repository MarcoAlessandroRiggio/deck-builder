// Le carte scelte nell'elenco. La prima scelta resta ferma nell'anteprima (vedi `Selection` in `ViewLogic.swift`).

export interface Selection {
  ids: ReadonlySet<string>;
  /** La carta bloccata nell'anteprima. */
  pinned?: string;
  /** Da dove parte un intervallo (Maiusc). */
  anchor?: string;
}
export const nothing: Selection = { ids: new Set() };

function make(ids: Iterable<string>, pinned: string | undefined, anchor: string | undefined): Selection {
  const set = new Set(ids);
  const pin = pinned !== undefined && set.has(pinned) ? pinned : [...set][0];
  return { ids: set, ...(pin === undefined ? {} : { pinned: pin }), ...(anchor === undefined ? {} : { anchor }) };
}

export const only = (id: string): Selection => make([id], id, id);

export function toggled(selection: Selection, id: string): Selection {
  const ids = new Set(selection.ids);
  if (!ids.delete(id)) ids.add(id);
  return make(ids, selection.pinned, id);
}

/** Dall'ultima carta scelta a `id`, nell'ordine in cui si vedono. */
export function extended(selection: Selection, id: string, order: readonly string[]): Selection {
  const [from, to] = [order.indexOf(selection.anchor ?? ""), order.indexOf(id)];
  if (from < 0 || to < 0) return only(id);
  return make(order.slice(Math.min(from, to), Math.max(from, to) + 1), selection.pinned, selection.anchor);
}

/** Le carte sparite (tolte, spostate, raggruppate diversamente) non restano scelte. */
export function pruned(selection: Selection, order: readonly string[]): Selection {
  const ids = [...selection.ids].filter((id) => order.includes(id));
  if (ids.length === selection.ids.size) return selection;
  return make(ids, selection.pinned, order.includes(selection.anchor ?? "") ? selection.anchor : undefined);
}
