// I casi di `Tests/Shared/cases.json`: `expected` è ciò che risponde `DeckCore` (vedi `SharedCasesTests.swift`).
// Se cambia una regola là, i risultati si riscrivono da Swift, mai a mano, e qui si adegua il codice.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import type { Card } from "../src/catalog.js";
import { elements } from "../src/catalog.js";
import {
  encodeDeck, encodeVersion, entryID, parseDeck, parseVersion, zones, type Deck, type DeckVersion,
} from "../src/deck.js";
import * as edit from "../src/deck-edit.js";
import { exportList, parseList } from "../src/decklist.js";
import {
  candidates, changes, delta, diff, lists, unknownLines, visibleSections, type Comparison, type DiffSection,
} from "../src/comparison.js";
import {
  count, gallerySections, groupings, mainGroups, sideGroups, tagDestination, tagSuggestions, typeSections, type Group,
} from "../src/grouping.js";
import { liveAuthorization, parseLive } from "../src/live.js";
import { merlinIndex, merlinLabels } from "../src/merlin.js";
import {
  atlasProfile, probabilities, requirementLabel, spellbookCards, textSites, thresholdTable, weakness,
} from "../src/odds.js";
import {
  actionFor, adopting, bodyFor, linkCandidates, matchesRemote, psoFingerprint, PSOError, setLink, statusOf, statusTexts, taking,
} from "../src/pso.js";
import { issues, moveTargets } from "../src/rules.js";
import { best, noFilter, search, searchAdjust } from "../src/search.js";
import {
  syncPlan, toApply, versionKey, versionSyncPlan, type RemoteDeck, type RemoteItem, type RemoteVersion,
} from "../src/sync.js";
import { atlasComposition } from "../src/atlas.js";
import { courtIndex, courtLabels, deckStats, SampleHand, type Place } from "../src/stats.js";
import { handSide } from "../src/view-logic.js";
import { fingerprint, hash, matches, newestFirst, preserving, previous, saving } from "../src/versions.js";

// Da `web/build/js/test`.
const sections = JSON.parse(readFileSync(new URL("../../../../Tests/Shared/cases.json", import.meta.url), "utf8"));
const catalogFrom = (cards: Card[]) => new Map(cards.map((card) => [card.slug, card]));
const catalog = catalogFrom(sections.catalog);
const library = catalogFrom(sections.library);
const analyticsCatalog = catalogFrom(sections.analyticsCatalog);

const deckFrom = (value: any): Deck => {
  const deck = parseDeck(JSON.stringify(value), value.id, value.shared === true, value.team);
  assert.ok(deck, "Il mazzo del caso non si legge");
  return deck;
};
const versionFrom = (value: any): DeckVersion => {
  const version = parseVersion(JSON.stringify(value), value.id, value.deckID);
  assert.ok(version, "La versione del caso non si legge");
  return version;
};
/** L'ordine delle somme cambia le ultime cifre: si confrontano le prime nove dopo la virgola, come in Swift. */
const rounded = (value: number) => Math.round(value * 1e9) / 1e9;
const plain = (deck: Deck | undefined) => (deck ? JSON.parse(encodeDeck(deck)) : null);
const plainVersion = (version: DeckVersion | undefined) => (version ? JSON.parse(encodeVersion(version)) : null);
const body = (value: unknown) =>
  value === null ? {} : { body: typeof value === "string" ? value : JSON.stringify(value) };
const upload = (item: RemoteItem) =>
  ({ pk: item.partition, sk: item.key, version: item.version, body: item.body ? JSON.parse(item.body) : null });
const dates = (value: Record<string, number>) => new Map(Object.entries(value));

function freeze<T>(value: T): T {
  if (typeof value === "object" && value !== null) Object.values(Object.freeze(value)).forEach(freeze);
  return value;
}

/** Il risultato, oppure il messaggio dell'errore. Passa da JSON: i campi assenti non contano. */
function outcome(work: () => unknown) {
  try {
    return JSON.parse(JSON.stringify(work()));
  } catch (error) {
    if (error instanceof PSOError) return { error: error.message };
    throw error;
  }
}

function operate(deck: Deck, step: any): Deck {
  switch (step.op) {
    case "adjust": return edit.adjust(deck, step.card, step.zone, step.by);
    case "add": return edit.add(deck, catalog.get(step.card)!, step.zone, step.count);
    case "move": return edit.move(deck, step.entry, step.to, catalog);
    case "drag": return edit.drag(deck, step.entry, step.to, catalog, step.copies);
    case "searchAdjust": return searchAdjust(deck, catalog.get(step.card)!, step.zone, step.by);
    case "remove": return edit.removeEntries(deck, step.cards);
    case "setFolder": return edit.setFolder(deck, step.name ?? undefined);
    case "addTag": return edit.addTag(deck, step.tag);
    case "setTag": return edit.setTag(deck, step.tag, step.cards, step.on);
    case "retag": return edit.retag(deck, step.cards, step.from ?? undefined, step.to ?? undefined, step.keep);
    case "renameTag": return edit.renameTag(deck, step.tag, step.to);
    case "deleteTag": return edit.deleteTag(deck, step.tag);
    case "restoreList": return edit.restoreList(deck, step);
    default: throw new Error(`Operazione sconosciuta: ${step.op}`);
  }
}

const answers: Record<string, (input: any) => unknown> = {
  liveMessages: ({ text }) => parseLive(text),
  formats: ({ body, id, shared }) => plain(parseDeck(body, id, shared)),
  versionFormats: ({ body, id, deckID }) => plainVersion(parseVersion(body, id, deckID)),
  // Congelato: una modifica sul posto rovinerebbe l'annullamento.
  operations: ({ deck, ops }) => plain(ops.reduce((d: Deck, step: any) => freeze(operate(d, step)), freeze(deckFrom(deck)))),
  rules: (input) => {
    const deck = deckFrom(input.deck);
    const room = (card: Card) => Object.fromEntries(zones.map((zone) => [zone, edit.room(deck, card, zone) ?? null]));
    return {
      issues: issues(deck, catalog),
      room: Object.fromEntries([...catalog.values()].map((card) => [card.slug, room(card)])),
      drags: deck.entries.map(entryID).flatMap((id) =>
        zones.filter((zone) => edit.canDrag(deck, id, zone, catalog)).map((zone) => `${id} ${zone}`)),
      mainZones: deck.entries.map((entry) => edit.mainZone(deck, entryID(entry), catalog) ?? null),
    };
  },
  restoring: ({ before, after, current }) => plain(edit.restoring(deckFrom(before), deckFrom(after), deckFrom(current))),
  sync: ({ local, deletions, remote, ignored, user, teams }) => {
    const plan = syncPlan({
      local: local.map(deckFrom), deletions: dates(deletions), ignored: new Set(ignored), user, teams: new Set<string>(teams),
      remote: remote.map((item: any): RemoteDeck => ({ ...item, key: item.id, body: undefined, ...body(item.body) })),
    });
    return { uploads: plan.uploads.map(upload), downloads: plan.downloads.map(plain), removals: plan.removals };
  },
  versionSync: ({ local, decks, deletions, remote, ignored, left, user }) => {
    const plan = versionSyncPlan({
      local: local.map(versionFrom), decks: decks.map(deckFrom), deletions: dates(deletions), ignored: new Set(ignored),
      left: new Set<string>(left), user, remote: remote.map((item: any): RemoteVersion =>
        ({ ...item, key: versionKey(item.deckID, item.id), body: undefined, ...body(item.body) })),
    });
    return {
      uploads: plan.uploads.map(upload), downloads: plan.downloads.map(plainVersion),
      removals: plan.removals.map(plainVersion),
    };
  },
  applying: ({ downloads, removals, local, snapshot, deletions }) => {
    const result = toApply({ downloads: downloads.map(deckFrom), removals }, dates(local), dates(snapshot), dates(deletions));
    return { downloads: result.downloads.map((deck) => deck.id), removals: result.removals };
  },
  fingerprints: ({ entries }) => fingerprint(entries),
  searches: ({ filter }) => {
    const results = search(library, { ...noFilter, ...filter });
    return { cards: results.map((card) => card.slug), best: best(results, filter.text ?? "")?.slug ?? null };
  },
  comparisons: ({ decks: values, versions, expected: _, ...input }) => {
    const decks = values.map(deckFrom);
    const comparison = Object.fromEntries(Object.entries(input).filter(([, value]) => value !== null)) as unknown as Comparison;
    const { base, other } = lists(comparison, decks, versions.map(versionFrom), library);
    const sections = base && other && diff(base, other, library);
    const plain = (list: DiffSection[]) => list.map(({ zone, rows }) =>
      ({ zone, rows: rows.map((row) => [row.card, row.name, row.mine, row.theirs, delta(row)]) }));
    const { added, removed } = changes(sections ?? []);
    return {
      base: base ?? null, other: other ?? null, candidates: candidates(comparison, decks).map((deck) => deck.id),
      unknown: unknownLines(comparison, library), counts: [added, removed],
      all: sections ? plain(visibleSections(sections, true)) : null, changed: sections ? plain(visibleSections(sections, false)) : null,
    };
  },
  versionLists: ({ versions: values, deck: value }) => {
    const [versions, deck] = [values.map(versionFrom), deckFrom(value)];
    const order = newestFirst(versions);
    return {
      order: order.map(({ id }) => id), previous: order.map(({ id }) => previous(versions, id)?.id ?? null),
      matching: order.map((version) => matches(version, deck)),
      saving: saving(versions, deck, 0)?.entries ?? null, preserving: preserving(versions, deck, 0)?.entries ?? null,
    };
  },
  groupings: ({ deck: value, by }) => {
    const deck = deckFrom(value);
    const ids = (group: Group) => group.items.map((item) => item.id);
    const plain = (group: Group) => ({ title: group.title, count: count(group), items: ids(group) });
    assert.ok(by in groupings);
    const main = mainGroups(deck, by, library);
    return {
      main: main.map(plain),
      side: (["atlas", "collection", "maybeboard"] as const).map((zone) => sideGroups(deck, zone, by, library).map(plain)),
      types: typeSections(deck, library).map(plain),
      gallery: gallerySections(deck, by, library).map(({ title, zone, group }) => ({ title, zone, items: ids(group) })),
      tags: main.map((group) => tagDestination(deck, group, by) ?? null),
    };
  },
  tagSuggestions: ({ deck, decks }) => tagSuggestions(deckFrom(deck), decks.map(deckFrom)),
  exports: ({ deck }) => exportList(deckFrom(deck), library),
  imports: ({ text }) => {
    const { deck, unknown } = parseList(text, "Lista", library);
    return { entries: deck.entries, unknown };
  },
  moveTargets: ({ card, from }) => moveTargets(catalog.get(card), from),
  hashes: ({ text }) => hash(text),
  analytics: ({ deck: value }) => {
    const deck = deckFrom(value);
    const { curve, types, averageCost, elements: byElement } = deckStats(deck, analyticsCatalog);
    const courts = courtIndex(deck, analyticsCatalog);
    const atlas = atlasComposition(deck, analyticsCatalog);
    return {
      curve: [...curve].sort(([a], [b]) => a - b)
        .flatMap(([cost, slices]) => [...slices].sort(([a], [b]) => (a < b ? -1 : 1)).map(([type, count]) => [cost, type, count])),
      types, average: rounded(averageCost), elements: elements.map((e) => [byElement[e].cards, byElement[e].highest, byElement[e].sites]),
      atlas: { ...atlas, rows: atlas.rows.map((row) => ({ ...row, askedShare: rounded(row.askedShare), givenShare: rounded(row.givenShare) })) },
      courts: courts ? { ...courts, tax: rounded(courts.tax), verdict: courtLabels[courts.verdict] } : null,
      spellbook: spellbookCards(deck, analyticsCatalog).map((card) => card.slug), textSites: textSites(deck, analyticsCatalog).map((card) => card.slug),
    };
  },
  odds: ({ deck, threshold, cost, sites, mulligan }) => {
    const requirement = { threshold: elements.map((e) => threshold[e]), cost };
    const values = probabilities(requirement, sites, atlasProfile(deckFrom(deck), analyticsCatalog), mulligan);
    return { label: requirementLabel(requirement), values: values.map(rounded) };
  },
  thresholdTables: ({ deck, mulligan }) => {
    const { sites, rows } = thresholdTable(deckFrom(deck), analyticsCatalog, mulligan);
    return {
      sites, rows: rows.map(({ kind, requirement, values }) => ({
        kind, label: requirementLabel(requirement), values: values.map((value) => value && rounded(value)),
        weakness: values.map((value) => value && rounded(weakness(value))),
      })),
    };
  },
  merlin: ({ deck, share, sites }) => {
    const index = merlinIndex(deckFrom(deck), analyticsCatalog, share, sites);
    return index ? {
      ...index, access: rounded(index.access), share: rounded(index.share), verdict: merlinLabels[index.verdict],
      accessVerdict: merlinLabels[index.accessVerdict], shareVerdict: merlinLabels[index.shareVerdict],
    } : null;
  },
  hands: ({ atlas, spellbook, steps }) => {
    const hand = new SampleHand(atlas, spellbook);
    for (const step of steps) {
      if (typeof step === "string") hand.draw(step as "atlas" | "spellbook");
      else if (Array.isArray(step)) hand.mulligan(new Set(step));
      else hand.move(step.move, step.to);
    }
    const plainPlace = (place: Place) => hand.at(place).map(({ id, zone, card }) => `${id} ${zone}/${card}`);
    return {
      cards: plainPlace("hand"), cemetery: plainPlace("cemetery"), banished: plainPlace("banished"), latest: [...hand.latest].sort((a, b) => a - b),
      canMulligan: hand.canMulligan, remaining: [hand.remaining("atlas"), hand.remaining("spellbook")],
    };
  },
  handSides: ({ sites, spells, width, height }) => handSide(sites, spells, width, height),
  psoBodies: ({ deck, current }) => outcome(() => bodyFor(deckFrom(deck), current ?? undefined, library)),
  psoTakings: ({ deck: value, remote, account }) => {
    const deck = freeze(deckFrom(value));
    return {
      taken: outcome(() => plain(taking(remote, account, deck, library))), matches: matchesRemote(remote, deck, library),
      adopted: adopting(remote, deck, library),
    };
  },
  psoStatuses: ({ deck: value, account, revision, changed, remote }) => {
    let deck = deckFrom(value);
    if (revision !== null) deck = setLink(deck, account, { deckID: "r1", revision, fingerprint: psoFingerprint(deck, library) });
    if (changed) deck = edit.adjust(deck, "blaze", "spellbook", 1);
    const status = statusOf(deck, account, remote ?? undefined, library);
    return { text: statusTexts[status], action: actionFor(status) };
  },
  psoCandidates: ({ deck, account, remote, decks }) =>
    linkCandidates(deckFrom(deck), account, remote, decks.map(deckFrom)).map(({ id }) => id),
};

test("ogni sezione dei casi condivisi è provata", () => {
  assert.deepEqual(Object.keys(sections).sort(), ["catalog", "library", "analyticsCatalog", "liveAuthorizations", ...Object.keys(answers)].sort());
});

for (const { name, channel, expected } of sections.liveAuthorizations) {
  test(`liveAuthorizations: ${name}`, async () => {
    const credentials = { accessKeyID: "AKID", secretAccessKey: "chiave", sessionToken: "sessione" };
    const date = new Date("2027-01-01T12:00:00Z");
    assert.deepEqual(await liveAuthorization(channel, { host: "api.test", realtime: "rt.test" }, credentials, date), expected);
  });
}

for (const [section, answer] of Object.entries(answers)) {
  test(`come DeckCore: ${section}`, () => {
    assert.ok(sections[section].length > 0);
    for (const [index, input] of sections[section].entries()) {
      assert.ok("expected" in input, `${section} ${index}: manca il risultato di Swift`);
      assert.deepEqual(answer(input), input.expected, `${section}: ${input.name ?? index}`);
    }
  });
}
