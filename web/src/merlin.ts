// L'indice di Merlino: se Merlin è ragionevolmente giocabile in un mazzo (vedi `MerlinIndex.swift`).

import type { Catalog } from "./catalog.js";
import { atlasProfile, probabilities, requirementOf, type Requirement } from "./odds.js";
import type { Entries, Verdict } from "./stats.js";

export const merlinSlug = "merlin";
export const merlinLabels: Record<Verdict, string> = { good: "Giocabile", borderline: "Al limite", bad: "Sconsigliato" };
export const goodAccess = 0.6;

/** Un numero che si sceglie: di serie, estremi e passo. */
export const merlinSites = { standard: 5, least: 3, most: 10, step: 1 };
/** Quota dello Spellbook, in percentuale, da cui le magic bastano per «Giocabile». */
export const merlinShare = { standard: 35, least: 5, most: 100, step: 5 };
export type Choice = typeof merlinSites;
/** Un valore salvato potrebbe non essere fra quelli che si possono scegliere. */
export const within = ({ standard, least, most, step }: Choice, value: unknown) =>
  typeof value === "number" && Number.isFinite(value)
    ? Math.floor((Math.min(Math.max(Math.trunc(value), least), most) + Math.floor(step / 2)) / step) * step : standard;

export interface MerlinIndex {
  sites: number;
  /** Probabilità di poter lanciare Merlin. */
  access: number;
  accessVerdict: Verdict;
  /** Probabilità che la prossima magia sia una magic che con lui si riesce a lanciare. */
  share: number;
  goodShare: number;
  shareVerdict: Verdict;
  /** Le magic e le carte fra cui si cercano, senza Merlin. */
  magics: number;
  spells: number;
  inDeck: boolean;
  /** Da 0 a 100: vale la condizione più debole. */
  score: number;
  verdict: Verdict;
}

const judge = (value: number, good: number, least: number): Verdict =>
  value >= good - 1e-9 ? "good" : value >= least - 1e-9 ? "borderline" : "bad";
const verdicts: Verdict[] = ["bad", "borderline", "good"];

/** Manca se Merlin non è nel catalogo o lo Spellbook non ha altre carte. */
export function merlinIndex(
  deck: Entries, catalog: Catalog, sharePercent = merlinShare.standard, wanted = merlinSites.standard,
): MerlinIndex | undefined {
  const merlin = catalog.get(merlinSlug);
  const spellbook = deck.entries.filter((entry) => entry.zone === "spellbook");
  const others = spellbook.filter((entry) => entry.card !== merlinSlug);
  const spells = others.reduce((sum, entry) => sum + entry.count, 0);
  if (!merlin || spells <= 0) return undefined;

  const profile = atlasProfile(deck, catalog);
  const known = new Map<string, number>();
  const odds = (requirement: Requirement, count: number) => {
    const sites = Math.min(count, profile.total);
    const id = `${requirement.threshold} ${requirement.cost} ${sites}`;
    if (!known.has(id)) known.set(id, probabilities(requirement, [sites], profile)[0]!);
    return known.get(id)!;
  };
  const inPlay = within(merlinSites, wanted);
  const summon = requirementOf(merlin);
  let [magics, castable] = [0, 0];
  for (const { card: name, count } of others) {
    const card = catalog.get(name);
    if (card?.engine.type !== "Magic") continue;
    magics += count;
    // Con Merlin in gioco la sua soglia c'è già: si conta quella della magic sapendo di avere la sua.
    const own = requirementOf(card);
    const both = { threshold: own.threshold.map((value, i) => Math.max(value, summon.threshold[i]!)), cost: Math.max(own.cost, summon.cost) };
    const sites = Math.max(inPlay, both.cost);
    const base = odds(summon, sites);
    if (base > 0) castable += count * Math.min(1, odds(both, sites) / base);
  }

  const access = odds(summon, inPlay);
  const share = castable / spells;
  const percent = within(merlinShare, sharePercent);
  const goodShare = percent / 100;
  const accessVerdict = judge(access, goodAccess, 0.4);
  const shareVerdict = judge(share, goodShare, Math.min(percent, 20) / 100);
  return {
    sites: inPlay, access, accessVerdict, share, goodShare, shareVerdict, magics, spells, inDeck: others.length < spellbook.length,
    score: Math.floor(Math.min(1, access / goodAccess, share / goodShare) * 100 + 1e-9),
    verdict: verdicts[Math.min(verdicts.indexOf(accessVerdict), verdicts.indexOf(shareVerdict))]!,
  };
}
