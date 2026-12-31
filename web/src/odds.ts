// Probabilità di avere soglia e mana con un certo numero di siti in gioco: lo stesso calcolo esatto di
// `ThresholdOdds.swift` (lì è spiegato il modello), e la tabella di `ThresholdTable.swift`.

import { elementLabels, elements, type Card, type Catalog } from "./catalog.js";
import type { Entries } from "./stats.js";

/** Un numero per elemento, nell'ordine di `elements`. */
type Values = readonly number[];
const zero: Values = elements.map(() => 0);
const sum = (values: Values) => values.reduce((total, value) => total + value, 0);
const key = (values: Values) => values.join(",");

function lexicographic(a: Values, b: Values): number {
  for (let i = 0; i < Math.min(a.length, b.length); i += 1) if (a[i] !== b[i]) return a[i]! - b[i]!;
  return a.length - b.length;
}

/** Ciò che serve per lanciare una carta; ogni sito in gioco dà un mana. */
export interface Requirement {
  threshold: Values;
  cost: number;
}
export const noRequirement: Requirement = { threshold: zero, cost: 0 };
export const thresholdOf = (card: Card | undefined): Values => elements.map((e) => Math.max(0, card?.engine[e] ?? 0));
/** La soglia e il costo stampati sulla carta: il testo non conta. */
export const requirementOf = (card: Card): Requirement => ({ threshold: thresholdOf(card), cost: Math.max(0, card.engine.cost ?? 0) });
/** «1 Terra + 2 Fuoco». */
export const requirementLabel = ({ threshold }: Requirement) =>
  elements.flatMap((e, i) => (threshold[i]! > 0 ? [`${threshold[i]} ${elementLabels[e][0]!.toUpperCase()}${elementLabels[e].slice(1)}`] : []))
    .join(" + ");

/** Come un sito dà soglia: quella stampata, un elemento a scelta, o la copia del migliore in gioco. */
const kinds = ["printed", "anyElement", "mirror"] as const;
type SiteKind = (typeof kinds)[number];
export const textKinds = new Map<string, SiteKind>([["valley_of_delight", "anyElement"], ["mirror_realm", "mirror"]]);

/** I siti dell'Atlas raggruppati per la soglia che danno. */
export interface Profile {
  groups: { threshold: Values; kind: SiteKind; count: number }[];
  total: number;
}

/** Un sito assente dal catalogo non dà soglia, ma occupa il suo posto. */
export function atlasProfile({ entries }: Entries, catalog: Catalog): Profile {
  const groups = new Map<string, Profile["groups"][number]>();
  for (const { card, zone, count } of entries) {
    if (zone !== "atlas" || count <= 0) continue;
    const kind = textKinds.get(card) ?? "printed";
    const threshold = kind === "printed" ? thresholdOf(catalog.get(card)) : zero;
    const id = `${kind} ${key(threshold)}`;
    groups.set(id, { threshold, kind, count: (groups.get(id)?.count ?? 0) + count });
  }
  const list = [...groups.values()];
  return { groups: list, total: sum(list.map((group) => group.count)) };
}

const binomials = new Map<number, number>();
function binomial(n: number, k: number): number {
  if (k < 0 || k > n) return 0;
  const id = n * 65536 + k;
  const known = binomials.get(id);
  if (known !== undefined) return known;
  const small = Math.min(k, n - k);
  let result = 1;
  for (let i = 0; i < small; i += 1) result = (result * (n - i)) / (i + 1);
  result = Math.round(result);
  binomials.set(id, result);
  return result;
}

/** Ciò che serve sapere di un insieme di siti per dire se copre il requisito. */
interface State {
  taken: number;
  /** Soglia stampata, fermata a quella richiesta. */
  have: Values;
  /** Siti a scelta e siti che copiano, fermati ai punti di soglia richiesti. */
  wild: number;
  mirrors: number;
  /** I gruppi stampati che vale la pena copiare. */
  targets: Values;
}

/** Distingue due stati: un numero, che si confronta in fretta, se non ci sono siti da copiare. */
function stateID({ taken, have, wild, mirrors, targets }: State): number | string {
  const id = have.reduce((packed, value) => packed * 32 + value, mirrors * 128 + wild) * 4096 + taken;
  return targets.length ? `${id} ${key(targets)}` : id;
}

/** L'Atlas ridotto a ciò che conta per un requisito: i siti che danno lo stesso contributo stanno insieme. */
class Model {
  readonly slots: { kind: SiteKind; gives: Values }[];
  readonly counts: number[];
  private readonly pips: number;
  private readonly hasMirror: boolean;

  constructor(profile: Profile, private readonly need: Values) {
    this.pips = sum(need);
    const merged = new Map<string, { kind: SiteKind; gives: Values; count: number }>();
    for (const { threshold, kind, count } of profile.groups) {
      const gives = this.capped(threshold);
      const id = `${kind} ${key(gives)}`;
      merged.set(id, { kind, gives, count: (merged.get(id)?.count ?? 0) + count });
    }
    const sorted = [...merged.values()]
      .sort((a, b) => kinds.indexOf(a.kind) - kinds.indexOf(b.kind) || lexicographic(a.gives, b.gives));
    this.slots = sorted;
    this.counts = sorted.map((slot) => slot.count);
    this.hasMirror = sorted.some((slot) => slot.kind === "mirror");
  }

  private capped(values: Values): Values { return values.map((value, i) => Math.min(value, this.need[i]!)); }

  private adding(slot: number, count: number, state: State): State {
    if (count <= 0) return state;
    const { kind, gives } = this.slots[slot]!;
    const next = { ...state, taken: state.taken + count };
    if (kind === "anyElement") next.wild = Math.min(state.wild + count, this.pips);
    else if (kind === "mirror") next.mirrors = Math.min(state.mirrors + count, this.pips);
    else {
      next.have = this.capped(state.have.map((value, i) => value + gives[i]! * count));
      if (this.hasMirror && sum(gives) > 0) {
        // Un contributo superato in tutto da un altro è inutile copiarlo.
        const all = [...state.targets.filter((other) => other !== slot), slot];
        next.targets = all.filter((a) => !all.some((b) => a !== b
          && this.slots[a]!.gives.every((value, i) => value <= this.slots[b]!.gives[i]!))).sort((a, b) => a - b);
      }
    }
    return next;
  }

  /** Punti di soglia che mancano, scegliendo al meglio le copie e gli elementi. */
  private missing({ have, wild, mirrors, targets }: State): number {
    const search = (now: Values, free: number, copies: number): number => {
      let best = Math.max(0, sum(this.need.map((value, i) => value - now[i]!)) - free);
      if (copies <= 0 || best === 0) return best;
      for (const target of targets) {
        const { gives } = this.slots[target]!;
        best = Math.min(best, search(this.capped(now.map((value, i) => value + gives[i]!)), free, copies - 1));
      }
      // La copia di un sito a scelta è un altro elemento a scelta.
      return wild > 0 ? Math.min(best, search(now, free + 1, copies - 1)) : best;
    };
    return search(have, wild, mirrors);
  }

  private state(counts: Values): State {
    return counts.reduce<State>((state, count, slot) => this.adding(slot, count, state),
      { taken: 0, have: zero, wild: 0, mirrors: 0, targets: [] });
  }

  /** I siti tenuti al mulligan: se ne cambiano più che si può, ma solo di quelli che non servono. */
  keep(hand: Values, swaps: number): Values {
    const size = sum(hand);
    const value = (counts: Values) =>
      sum(counts.map((count, i) => count * (this.slots[i]!.kind === "printed" ? sum(this.slots[i]!.gives) : 1)));
    for (let kept = Math.max(size - swaps, 0); kept <= size; kept += 1) {
      let best: Values | undefined;
      for (const option of compositions(kept, hand)) {
        const { have } = this.state(option);
        const allowed = this.slots.every(({ kind, gives }, slot) => hand[slot] === option[slot]
          || (kind === "printed" && gives.every((give, i) => give === 0 || have[i] === this.need[i])));
        if (allowed && (!best || value(option) > value(best))) best = option;
      }
      if (best) return best;
    }
    return hand;
  }

  /** Modi di pescare `draw` siti da `pool` fra cui, con quelli di `start`, `played` coprono il requisito. */
  choosing(pool: Values, start: Values, draw: number, played: number): number {
    return sum(compositions(draw, pool).map((drawn) => {
      const hand = start.map((count, i) => count + drawn[i]!);
      const covers = compositions(Math.min(played, sum(hand)), hand).some((chosen) => this.missing(this.state(chosen)) === 0);
      return covers ? ways(pool, drawn) : 0;
    }));
  }

  /** Per ogni numero di siti pescati fino a `limit`, i modi che con quelli di `start`, tutti in gioco, coprono il requisito. */
  drawing(pool: Values, start: Values, limit: number): number[] {
    let states: { state: State; ways: number }[] = [{ state: { ...this.state(start), taken: 0 }, ways: 1 }];
    for (const [slot, available] of pool.entries()) {
      if (available <= 0) continue;
      const next = new Map<number | string, { state: State; ways: number }>();
      for (const { state, ways } of states) {
        for (let take = 0; take <= Math.min(available, Math.max(limit - state.taken, 0)); take += 1) {
          const added = this.adding(slot, take, state);
          const id = stateID(added);
          const more = ways * binomial(available, take);
          const same = next.get(id);
          if (same) same.ways += more;
          else next.set(id, { state: added, ways: more });
        }
      }
      states = [...next.values()];
    }
    const result = Array<number>(Math.max(limit, 0) + 1).fill(0);
    for (const { state, ways } of states) if (this.missing(state) === 0) result[state.taken]! += ways;
    return result;
  }
}

const ways = (pool: Values, drawn: Values) => drawn.reduce((product, count, i) => product * binomial(pool[i]!, count), 1);

/** Tutti i modi di prendere `size` siti da gruppi con `limits` siti ciascuno. */
function compositions(size: number, limits: Values): Values[] {
  const result: Values[] = [];
  const visit = (index: number, current: Values, left: number) => {
    if (index === limits.length) {
      if (left === 0) result.push(current);
      return;
    }
    for (let take = 0; take <= Math.min(limits[index]!, left); take += 1) visit(index + 1, [...current, take], left - take);
  };
  visit(0, [], size);
  return result;
}

export const openingSites = 3;
export const maxMulligan = 3;

/**
 * Per ogni numero di siti in gioco la probabilità di pagare `requirement`, dopo aver cambiato al mulligan al più
 * `mulligan` siti. Zero se i siti non bastano per il costo o l'Atlas non ne ha abbastanza.
 */
export function probabilities({ threshold: need, cost }: Requirement, sites: readonly number[], profile: Profile, mulligan = 0): number[] {
  const { total } = profile;
  const valid = [...new Set(sites.filter((count) => count >= cost && count <= total && count >= 0))];
  if (valid.length === 0) return sites.map(() => 0);
  if (sum(need) === 0) return sites.map((count) => (valid.includes(count) ? 1 : 0));

  const model = new Model(profile, need);
  const hand = Math.min(openingSites, total);
  const swaps = Math.min(Math.max(mulligan, 0), hand);
  const empty = model.counts.map(() => 0);
  const maxSeen = Math.max(hand, ...valid);
  const result = new Map(valid.map((count) => [count, 0]));
  // Con meno siti in gioco che in mano si scelgono i migliori; altrimenti tutti i siti visti sono in gioco.
  if (swaps === 0) {
    const byDraw = model.drawing(model.counts, empty, maxSeen);
    for (const count of valid) {
      const good = count < hand ? model.choosing(model.counts, empty, hand, count) : byDraw[count]!;
      result.set(count, good / binomial(total, Math.max(count, hand)));
    }
  } else {
    const rest = total - hand;
    for (const start of compositions(hand, model.counts)) {
      const weight = ways(model.counts, start) / binomial(total, hand);
      const kept = model.keep(start, swaps);
      const size = sum(kept);
      const pool = model.counts.map((count, i) => count - start[i]!);
      const byDraw = model.drawing(pool, kept, Math.min(maxSeen - size, rest));
      for (const count of valid) {
        const draw = Math.min(Math.max(count, hand) - size, rest);
        const good = count < hand ? model.choosing(pool, kept, draw, count) : byDraw[draw]!;
        result.set(count, result.get(count)! + (weight * good) / binomial(rest, draw));
      }
    }
  }
  return sites.map((count) => Math.min(1, result.get(count) ?? 0));
}

// MARK: Calcolatore

export const maxThreshold = 6;
export const maxCost = 12;
export const mulliganLabel = (count: number) => (count <= 0 ? "Nessun mulligan" : count === 1 ? "1 sito" : `${count} siti`);
/** I siti in gioco scelti, riportati fra 1 e quelli dell'Atlas. */
export const sitesInPlay = (wanted: number, total: number) => Math.min(Math.max(wanted, 1), Math.max(total, 1));
/** Da 1 al più piccolo fra `limit` e i siti dell'Atlas. */
export const siteColumns = (total: number, limit: number) => Array.from({ length: Math.max(0, Math.min(total, limit)) }, (_, i) => i + 1);

const byName = new Intl.Collator("it", { numeric: true });
const cardsIn = ({ entries }: Entries, catalog: Catalog, wanted: (entry: Entries["entries"][number]) => boolean) =>
  [...new Set(entries.filter(wanted).map((entry) => entry.card))].flatMap((slug) => catalog.get(slug) ?? [])
    .sort((a, b) => byName.compare(a.name, b.name));
/** Le carte dello Spellbook, una volta sola: le propone il calcolatore. */
export const spellbookCards = (deck: Entries, catalog: Catalog) => cardsIn(deck, catalog, ({ zone }) => zone === "spellbook");
/** I siti dell'Atlas contati per effetto del testo. */
export const textSites = (deck: Entries, catalog: Catalog) =>
  cardsIn(deck, catalog, ({ zone, card }) => zone === "atlas" && textKinds.has(card));

export const modelSummary = (sites: readonly string[]) =>
  `La mano iniziale ha ${openingSites} siti; poi ogni sito pescato va in gioco. `
  + "Al mulligan si cambiano al più i siti scelti, solo quelli che non servono per la soglia. "
  + "Valley of Delight dà l'elemento che serve; Mirror Realm copia il sito migliore in gioco. "
  + "Il resto del testo delle carte e le altre fonti di soglia non sono considerati."
  + (sites.length ? ` Contati dal testo in questo mazzo: ${sites.join(", ")}.` : "");

// MARK: Tabella

export interface Row {
  /** Le soglie più alte insieme, le carte che costano quanto i siti in gioco, o la soglia di una carta. */
  kind: "allThresholds" | "castAtCost" | "threshold";
  /** Solo soglia, senza costo. */
  requirement: Requirement;
  /** Un valore per colonna; `null` se nessuna carta ha quel costo. */
  values: (number | null)[];
}
export interface Table {
  sites: number[];
  rows: Row[];
}

/** Quanto far risaltare un valore, da 0 a 1. Lo zero esatto non conta: con quei siti la soglia non si può avere. */
export const weakness = (value: number) => (value > 0 && value < 0.75 ? (0.75 - value) / 0.75 : 0);

export function thresholdTable(deck: Entries, catalog: Catalog, mulligan = 0): Table {
  const profile = atlasProfile(deck, catalog);
  const sites = siteColumns(profile.total, 10);
  const copies = new Map<string, number>();
  for (const { card, zone, count } of deck.entries) if (zone === "spellbook") copies.set(card, (copies.get(card) ?? 0) + count);
  const cards = [...copies].flatMap(([slug, count]) => {
    const card = catalog.get(slug);
    return card ? [{ cost: card.engine.cost, need: thresholdOf(card), count }] : [];
  });
  if (sites.length === 0 || cards.length === 0) return { sites, rows: [] };

  const known = new Map<string, number[]>();
  const odds = (threshold: Values) => {
    const id = key(threshold);
    if (!known.has(id)) known.set(id, probabilities({ threshold, cost: 0 }, sites, profile, mulligan));
    return known.get(id)!;
  };
  const row = (kind: Row["kind"], threshold: Values): Row => ({ kind, requirement: { threshold, cost: 0 }, values: odds(threshold) });
  const highest = zero.map((_, i) => Math.max(...cards.map(({ need }) => need[i]!)));
  const distinct = [...new Map(cards.map(({ need }) => [key(need), need])).values()].filter((need) => sum(need) > 0);
  // Prima le soglie più basse, poi quelle di un solo elemento, poi per ordine degli elementi.
  const order = (need: Values) => [sum(need), need.filter((value) => value > 0).length, ...need.map((value) => -value)];
  return {
    sites, rows: [
      ...(sum(highest) > 0 ? [row("allThresholds", highest)] : []),
      {
        kind: "castAtCost", requirement: noRequirement, values: sites.map((count, column) => {
          // Le carte da 0 contano con un sito: prima non si gioca nulla.
          const group = cards.filter(({ cost }) => cost !== null && Math.max(cost, 1) === count);
          const total = sum(group.map((card) => card.count));
          return total > 0 ? sum(group.map((card) => card.count * odds(card.need)[column]!)) / total : null;
        }),
      },
      ...distinct.sort((a, b) => lexicographic(order(a), order(b))).map((need) => row("threshold", need)),
    ],
  };
}
