// La libreria contro un archivio in memoria e una tabella finta. I casi seguono `DeckLibraryTests.swift`, più ciò che
// sul web è diverso: più schede sullo stesso archivio, uscita dall'account, cose non ancora sincronizzate.

import assert from "node:assert/strict";
import { test } from "node:test";
import { Cloud } from "../src/cloud.js";
import { setFolder } from "../src/deck-edit.js";
import { encodeDeck, newDeck, newID, parseDeck, swiftDate, versionOf, type Deck } from "../src/deck.js";
import { LoginAgain } from "../src/discord.js";
import { Unreachable } from "../src/network.js";
import { backupsPerDeck, Library, OwnerChanged, type Area, type Store, type Table } from "../src/library.js";
import { shareChoices, sharedWith, shareWith } from "../src/teams.js";
import { attributes, ItemRejected, partitionOf, sharedPartition, SyncRejected, versionKey, type Item, type RemoteItem } from "../src/sync.js";
import { newVersion } from "../src/versions.js";

const start = Date.UTC(2026, 11, 28);

/** Un browser: archivio, blocchi e orologio comuni a tutte le schede. */
function browser() {
  const areas: Record<Area, Map<string, unknown>> = { data: new Map(), backups: new Map() };
  const queues = new Map<string, Promise<unknown>>();
  const it = {
    now: start, full: false, areas, tabs: [] as Library[],
    async tab() {
      const library = new Library({
        store, now: () => (it.now += 1000),
        exclusive: (name, work) => {
          const run = (queues.get(name) ?? Promise.resolve()).then(work);
          queues.set(name, run.catch(() => {}));
          return run;
        },
        announce: () => {},
      });
      await library.reload();
      return library;
    },
  };
  const store: Store = {
    read: async (area) => new Map(areas[area]),
    write: async (changes) => {
      if (it.full) throw new Error("Spazio finito");
      for (const { area, key, value } of changes) {
        if (value === undefined) areas[area].delete(key);
        else areas[area].set(key, structuredClone(value));
      }
    },
    clear: async () => { areas.data.clear(); areas.backups.clear(); },
  };
  return it;
}

/** La tabella, con la scrittura condizionata di quella vera; `during` si esegue mentre si aspetta una risposta. */
function cloudTable() {
  const items = new Map<string, Item>();
  const table: Table = {
    query: async (partition) => [...items.values()].filter((item) => item.pk!.S === partition),
    put: async (item) => {
      await fake.during?.(item);
      const old = items.get(`${item.partition} ${item.key}`);
      if (old && Number(old.ver!.N) > item.version) return false;
      items.set(`${item.partition} ${item.key}`, attributes(item));
      fake.puts += 1;
      return true;
    },
  };
  const fake = {
    table, items, puts: 0, during: undefined as ((item: RemoteItem) => unknown) | undefined,
    set(deck: Deck, partition = partitionOf("ada"), body: string | undefined = encodeDeck(deck)) {
      items.set(`${partition} ${deck.id}`, attributes(
        { partition, key: deck.id, version: versionOf(deck.updatedAt), ...(body === "" ? {} : { body }) }));
    },
    deck(id: string, partition = partitionOf("ada")) {
      const body = items.get(`${partition} ${id}`)?.body?.S;
      return body === undefined ? undefined : parseDeck(body, id, partition === sharedPartition);
    },
    as: (user: string) => async () => ({ user, table }),
  };
  return fake;
}
const ada = "ada";
const names = (library: Library) => library.decks.map((deck) => deck.name).sort();
const rename = (name: string) => (deck: Deck) => ({ ...deck, name });

test("le modifiche si salvano e si ritrovano riaprendo", async () => {
  const here = browser();
  const library = await here.tab();
  const deck = await library.create("Fuoco");
  const before = library.deck(deck.id)!.updatedAt;
  assert.equal(await library.edit([deck.id], rename("Fuoco 2")), true);
  assert.ok(library.deck(deck.id)!.updatedAt > before);
  assert.deepEqual(names(await here.tab()), ["Fuoco 2"]);
});

test("una modifica che non cambia nulla non si salva e non si segnala", async () => {
  const library = await browser().tab();
  const deck = await library.create();
  const seen: boolean[] = [];
  library.onChange = (edited) => seen.push(edited);
  assert.equal(await library.edit([deck.id, "ignoto"], (d) => ({ ...d })), false);
  assert.deepEqual([seen, library.canUndo], [[], false]);
  await library.edit([deck.id], rename("x"));
  assert.deepEqual([seen, library.canUndo], [[true], true]);
});

test("se il browser non salva, il mazzo resta com'era", async () => {
  const here = browser();
  const library = await here.tab();
  const deck = await library.create("A");
  here.full = true;
  await assert.rejects(library.edit([deck.id], rename("B")), /Spazio finito/);
  assert.deepEqual([names(library), library.canUndo], [["A"], false]);
  here.full = false;
  await library.edit([deck.id], rename("C"));
  assert.deepEqual(names(library), ["C"]);
});

test("annulla e ripeti, anche su più mazzi insieme", async () => {
  const library = await browser().tab();
  const ids = [(await library.create("A")).id, (await library.create("B")).id];
  const folders = () => ids.map((id) => library.deck(id)!.folder);
  await library.edit(ids, (deck) => setFolder(deck, "Torneo"));
  await library.edit([ids[0]!], (deck) => setFolder(deck));
  assert.equal(await library.undo(), true);
  assert.deepEqual(folders(), ["Torneo", "Torneo"]);
  await library.undo();
  assert.deepEqual([folders(), library.canUndo], [[undefined, undefined], false]);
  await library.redo();
  await library.redo();
  assert.deepEqual([folders(), library.canRedo], [[undefined, "Torneo"], false]);
  // Una modifica nuova cancella ciò che si poteva ripetere.
  await library.undo();
  await library.edit([ids[1]!], rename("C"));
  assert.equal(library.canRedo, false);
});

test("non si annulla sopra ciò che è cambiato altrove", async () => {
  const here = browser();
  const [one, two] = [await here.tab(), await here.tab()];
  const deck = await one.create("A");
  await one.edit([deck.id], rename("B"));
  await two.edit([deck.id], rename("C"));
  assert.equal(await one.undo(), false);
  assert.deepEqual(names(one), ["C"]);
});

test("due schede cambiano lo stesso mazzo senza perdersi le modifiche", async () => {
  const here = browser();
  const [one, two] = [await here.tab(), await here.tab()];
  const { id } = await one.create("A");
  // `two` non ha ancora riletto: la modifica parte comunque dal mazzo di adesso.
  await Promise.all([
    one.edit([id], rename("B")), two.edit([id], (deck) => ({ ...deck, notes: "due" })),
    one.edit([id], (deck) => ({ ...deck, tags: ["t"] })),
  ]);
  await one.reload();
  const deck = one.deck(id)!;
  assert.deepEqual([deck.name, deck.notes, deck.tags], ["B", "due", ["t"]]);
});

test("la copia è personale e senza collegamenti, il resto rimane", async () => {
  const library = await browser().tab();
  const link = { deckID: "d", revision: "1", fingerprint: "f" };
  const deck = await library.insert(newDeck("Base", {
    shared: true, published: { a: "x" }, pso: { "1": link }, folder: "T", unknown: { nuovo: 1 },
  }));
  const copy = await library.duplicate(deck);
  assert.notEqual(copy.id, deck.id);
  assert.deepEqual([copy.name, copy.shared, copy.published, copy.pso, copy.folder, copy.unknown],
    ["Base (copia)", false, {}, undefined, "T", { nuovo: 1 }]);
});

test("un mazzo eliminato si recupera con un id nuovo e le sue versioni", async () => {
  const here = browser();
  const library = await here.tab();
  const deck = await library.insert(newDeck("A", { entries: [{ card: "c", zone: "atlas", count: 1 }], shared: true }));
  const version = newVersion(deck, 1);
  here.areas.data.set(`version/${versionKey(deck.id, version.id)}`, JSON.stringify(version));
  await library.trash(deck.id);
  assert.deepEqual([names(library), library.pending], [[], 2]);
  const [backup] = await library.backups();
  assert.equal(backup!.reason, "deleted");
  const copy = await library.recover(backup!);
  assert.notEqual(copy.id, deck.id);
  assert.deepEqual([copy.name, copy.shared, copy.entries], ["A (recuperato)", false, deck.entries]);
  assert.ok([...here.areas.data.keys()].some((key) => key.startsWith(`version/${copy.id}`)));
});

test("restano dieci copie di riserva per mazzo, anche nello stesso millisecondo", async () => {
  const here = browser();
  const library = await here.tab();
  const deck = newDeck("A");
  const other = await library.create("Altro");
  await library.trash(other.id);
  for (let i = 0; i < 12; i += 1) {
    here.now = start; // l'orologio torna sempre allo stesso istante
    await library.insert({ ...deck, name: `A${i}` });
    here.now = start;
    await library.trash(deck.id);
  }
  const saved = (await library.backups()).map((backup) => backup.deck.name);
  assert.equal(saved.length, backupsPerDeck + 1);
  assert.ok(saved.includes("A11") && !saved.includes("A1") && saved.includes("Altro"));
});

test("un mazzo illeggibile si conta e non si tocca", async () => {
  const here = browser();
  const id = newID();
  here.areas.data.set(`deck/${id}`, { body: "{}", shared: false });
  const library = await here.tab();
  const cloud = cloudTable();
  cloud.set(newDeck("Dalla tabella", { id }));
  await library.sync(cloud.as(ada));
  assert.deepEqual([names(library), library.unreadable, cloud.puts], [[], 1, 0]);
  assert.deepEqual(here.areas.data.get(`deck/${id}`), { body: "{}", shared: false });
});

// MARK: Sincronizzazione

test("una modifica va e torna fra due dispositivi, e la seconda volta non c'è nulla da fare", async () => {
  const [mac, pc, cloud] = [await browser().tab(), await browser().tab(), cloudTable()];
  const { id } = await mac.create("A");
  assert.equal(mac.pending, 1);
  await mac.sync(cloud.as(ada));
  assert.deepEqual([mac.pending, mac.owner, cloud.puts], [0, ada, 1]);
  await pc.sync(cloud.as(ada));
  assert.deepEqual([names(pc), pc.pending], [["A"], 0]);
  await pc.edit([id], rename("B"));
  assert.equal(pc.pending, 1);
  await pc.sync(cloud.as(ada));
  await mac.sync(cloud.as(ada));
  assert.deepEqual([names(mac), (await mac.backups()).map((b) => [b.deck.name, b.reason])], [["B"], [["A", "replaced"]]]);
  await Promise.all([mac.sync(cloud.as(ada)), pc.sync(cloud.as(ada))]);
  assert.equal(cloud.puts, 2);
});

test("condividere sposta il mazzo; eliminarlo lo toglie a tutti, con una copia per ciascuno", async () => {
  const [one, two, cloud] = [await browser().tab(), await browser().tab(), cloudTable()];
  const { id } = await one.create("A");
  await one.sync(cloud.as(ada));
  await one.edit([id], (deck) => ({ ...deck, shared: true }));
  await one.sync(cloud.as(ada));
  assert.deepEqual([cloud.deck(id), cloud.deck(id, sharedPartition)?.name], [undefined, "A"]);
  await two.sync(cloud.as("bea"));
  assert.equal(two.deck(id)?.shared, true);
  await two.trash(id);
  await two.sync(cloud.as("bea"));
  await one.sync(cloud.as(ada));
  assert.deepEqual([one.decks, two.pending, (await one.backups()).map((b) => b.reason)], [[], 0, ["deleted"]]);
});

test("ciò che si modifica mentre si sincronizza non si perde e resta da caricare", async () => {
  const [library, cloud] = [await browser().tab(), cloudTable()];
  const [a, b] = [await library.create("A"), await library.create("B")];
  cloud.during = async (item) => {
    cloud.during = undefined;
    await library.edit([item.key], rename("Dopo"));
    // Nel frattempo l'altro mazzo si elimina: non deve tornare.
    await library.trash(item.key === a.id ? b.id : a.id);
  };
  await library.sync(cloud.as(ada));
  assert.deepEqual([names(library), library.pending], [["Dopo"], 2]);
  await library.sync(cloud.as(ada));
  assert.deepEqual([names(library), library.pending], [["Dopo"], 0]);
  assert.deepEqual([...cloud.items.values()].filter((item) => item.body).length, 1);
});

test("se intanto arriva di meglio in tabella, il mazzo resta da sincronizzare e poi si scarica", async () => {
  const [library, cloud] = [await browser().tab(), cloudTable()];
  const deck = await library.create("Qui");
  cloud.during = () => { cloud.set({ ...deck, name: "Altrove", updatedAt: deck.updatedAt + 60 }); };
  await library.sync(cloud.as(ada));
  assert.deepEqual([names(library), library.pending], [["Qui"], 1]);
  await library.sync(cloud.as(ada));
  assert.deepEqual([names(library), library.pending, cloud.deck(deck.id)?.name], [["Altrove"], 0, "Altrove"]);
});

test("con l'orologio indietro la modifica vince lo stesso, e una data nel futuro si corregge", async () => {
  const here = browser();
  const [library, cloud] = [await here.tab(), cloudTable()];
  const ahead = newDeck("Avanti di due minuti", { updatedAt: swiftDate(start) + 120 });
  cloud.set(ahead);
  await library.sync(cloud.as(ada));
  await library.edit([ahead.id], rename("Mio"));
  await library.sync(cloud.as(ada));
  assert.equal(cloud.deck(ahead.id)?.name, "Mio");
  await library.trash(ahead.id);
  await library.sync(cloud.as(ada));
  assert.deepEqual([library.decks, cloud.deck(ahead.id)], [[], undefined]);

  const wrong = await library.insert(newDeck("Futuro", { updatedAt: swiftDate(start) + 1e6 }));
  await library.sync(cloud.as(ada));
  assert.ok(cloud.deck(wrong.id)!.updatedAt < swiftDate(start) + 1000);
});

test("se la rete cade a metà non si perde nulla", async () => {
  const [library, cloud] = [await browser().tab(), cloudTable()];
  await library.create("A");
  await library.create("B");
  let calls = 0;
  cloud.during = () => { if ((calls += 1) === 2) throw new Error("rete"); };
  await assert.rejects(library.sync(cloud.as(ada)), /rete/);
  assert.deepEqual([names(library), library.pending], [["A", "B"], 2]);
  await library.sync(cloud.as(ada));
  assert.deepEqual([library.pending, cloud.items.size], [0, 2]);
});

test("un mazzo rifiutato non ferma gli altri e resta da sincronizzare", async () => {
  const library = await browser().tab();
  const cloud = cloudTable();
  const big = await library.create("Enorme");
  await library.sync(cloud.as(ada));
  // Ora si condivide: la copia di prima non va segnata come eliminata se la nuova non passa.
  await library.edit([big.id], (deck) => ({ ...deck, shared: true }));
  await library.saveVersion(big.id);
  const fine = await library.create("Normale");
  cloud.set(newDeck("Da iPhone", { updatedAt: swiftDate(start) }));
  cloud.during = ({ key, body }) => { if (key === big.id && body !== undefined) throw new ItemRejected("troppo grande"); };
  await assert.rejects(library.sync(cloud.as(ada)), (error) => {
    assert.ok(error instanceof SyncRejected);
    assert.deepEqual(error.names, ["Enorme"]);
    return true;
  });
  assert.deepEqual(names(library), ["Da iPhone", "Enorme", "Normale"]);
  assert.ok(cloud.deck(fine.id) && cloud.deck(big.id));
  // Il mazzo e la sua versione.
  assert.equal(library.pending, 2);
  cloud.during = undefined;
  await library.sync(cloud.as(ada));
  assert.deepEqual([library.pending, cloud.deck(big.id), cloud.deck(big.id, sharedPartition)?.name], [0, undefined, "Enorme"]);
});

test("una versione rifiutata, o eliminata mentre il mazzo non passa, resta in sospeso", async () => {
  const library = await browser().tab();
  const cloud = cloudTable();
  const deck = await library.create("Mio");
  await library.saveVersion(deck.id);
  cloud.during = ({ key }) => { if (key.includes("#v#")) throw new ItemRejected("no"); };
  await assert.rejects(library.sync(cloud.as(ada)), SyncRejected);
  assert.equal(library.pending, 1);
  cloud.during = undefined;
  await library.sync(cloud.as(ada));

  await library.edit([deck.id], rename("Altro"));
  await library.deleteVersion(library.versions(deck.id)[0]!);
  cloud.during = ({ key }) => { if (key === deck.id) throw new ItemRejected("no"); };
  await assert.rejects(library.sync(cloud.as(ada)), SyncRejected);
  assert.equal(library.pending, 2);
  cloud.during = undefined;
  await library.sync(cloud.as(ada));
  assert.equal(library.pending, 0);
});

test("i mazzi di un altro utente non si caricano senza conferma", async () => {
  const [library, cloud] = [await browser().tab(), cloudTable()];
  const kept = await library.create("Di Ada");
  const gone = await library.create("Eliminato da Ada");
  await library.sync(cloud.as(ada));
  await library.trash(gone.id);
  const puts = cloud.puts;
  await assert.rejects(library.sync(cloud.as("bea")), (error) => error instanceof OwnerChanged && error.previous === ada);
  assert.deepEqual([cloud.puts, library.owner], [puts, ada]);
  // Le eliminazioni in sospeso erano di Ada: Bea non le eredita.
  await library.adopt("bea");
  await library.sync(cloud.as("bea"));
  assert.equal(cloud.deck(kept.id, partitionOf("bea"))?.name, "Di Ada");
  assert.equal(cloud.deck(gone.id)?.name, "Eliminato da Ada");
});

test("uscendo il browser si svuota, e un'altra scheda non rimette i mazzi", async () => {
  const here = browser();
  const [one, two, cloud] = [await here.tab(), await here.tab(), cloudTable()];
  const deck = await one.create("A");
  await one.sync(cloud.as(ada));
  await one.trash((await one.create("B")).id);
  let inside = true;
  await one.wipe(() => { inside = false; });
  await assert.rejects(two.sync(async () => { if (!inside) throw new LoginAgain(); return cloud.as(ada)(); }), LoginAgain);
  assert.deepEqual([one.decks, one.owner, one.canUndo, here.areas.data.size, here.areas.backups.size], [[], undefined, false, 0, 0]);
  assert.equal(cloud.deck(deck.id)?.name, "A");
});

test("le versioni salvate dalle app si scaricano, seguono il mazzo e non si perdono", async () => {
  const [one, two, cloud] = [await browser().tab(), await browser().tab(), cloudTable()];
  const deck = newDeck("A", { entries: [{ card: "c", zone: "atlas", count: 1 }], updatedAt: swiftDate(start) });
  const version = newVersion(deck, deck.updatedAt);
  cloud.set(deck);
  const key = versionKey(deck.id, version.id);
  const { unknown: _, ...stored } = version;
  cloud.items.set(`v`, attributes({ partition: partitionOf(ada), key, version: versionOf(version.updatedAt), body: JSON.stringify({ ...stored, note: "di prima" }) }));
  await one.sync(cloud.as(ada));
  assert.deepEqual([one.pending, cloud.puts], [0, 0]);
  await one.edit([deck.id], (d) => ({ ...d, shared: true }));
  await one.sync(cloud.as(ada));
  assert.match(cloud.items.get(`${sharedPartition} ${key}`)!.body!.S!, /di prima/);
  await two.sync(cloud.as("bea"));
  assert.equal(two.pending, 0);
});

const listed = (count: number) => (d: Deck): Deck =>
  ({ ...d, entries: [{ card: "c", zone: "atlas", count }, { card: "m", zone: "maybeboard", count: 1 }] });
const counts = (library: Library, id: string) => library.versions(id).map((version) => version.entries[0]?.count);

test("una versione si salva, si ripristina e si annulla; la lista di prima non si perde", async () => {
  const library = await browser().tab();
  const { id } = await library.create();
  await library.edit([id], listed(1));
  assert.deepEqual([await library.saveVersion(id), await library.saveVersion(id)], [true, false]);
  await library.edit([id], listed(2));
  await library.edit([id], (d) => ({ ...d, notes: "nuove" }));
  const [first] = library.versions(id);
  assert.equal(await library.restore(first!), true);
  assert.deepEqual([library.deck(id)!.entries.map((e) => e.count), library.deck(id)!.notes], [[1, 1], "nuove"]);
  // La lista da 2 non era salvata: ora lo è, e l'annulla non la toglie.
  assert.deepEqual(counts(library, id), [2, 1]);
  await library.undo();
  assert.equal(library.deck(id)!.entries[0]!.count, 2);
  assert.deepEqual(counts(library, id), [2, 1]);
  assert.equal(await library.saveVersion("ALTRO"), false);
});

test("se lo spazio è finito un ripristino non lascia nulla a metà", async () => {
  const here = browser();
  const library = await here.tab();
  const { id } = await library.create();
  await library.edit([id], listed(1));
  await library.saveVersion(id);
  await library.edit([id], listed(2));
  here.full = true;
  await assert.rejects(library.restore(library.versions(id)[0]!));
  assert.deepEqual([library.deck(id)!.entries[0]!.count, counts(library, id)], [2, [1]]);
});

test("versioni salvate ed eliminate arrivano all'altro dispositivo", async () => {
  const [one, two, cloud] = [await browser().tab(), await browser().tab(), cloudTable()];
  const { id } = await one.create();
  await one.edit([id], listed(1));
  await one.saveVersion(id);
  await one.sync(cloud.as(ada));
  await two.sync(cloud.as(ada));
  assert.deepEqual([counts(two, id), one.pending], [[1], 0]);
  await two.deleteVersion(two.versions(id)[0]!);
  assert.deepEqual([counts(two, id), two.pending], [[], 1]);
  await two.sync(cloud.as(ada));
  await one.sync(cloud.as(ada));
  assert.deepEqual([counts(one, id), one.pending, two.pending], [[], 0, 0]);
  // Eliminare il mazzo non elimina le versioni.
  await one.saveVersion(id);
  await one.trash(id);
  await one.sync(cloud.as(ada));
  assert.deepEqual(counts(one, id), [1]);
});

// MARK: Quando sincronizzare

test("più richieste insieme fanno un giro alla volta; l'esito si legge nello stato", async () => {
  let running = 0, most = 0, runs = 0;
  let failure: Error | undefined;
  const cloud = new Cloud(async () => {
    runs += 1;
    most = Math.max(most, running += 1);
    await new Promise((resolve) => setTimeout(resolve, 1));
    running -= 1;
    if (failure) throw failure;
  }, 1);
  await Promise.all([cloud.sync(), cloud.sync(), cloud.sync()]);
  assert.deepEqual([most, runs, cloud.state], [1, 2, "idle"]);
  failure = new Error("rete");
  await cloud.sync();
  assert.deepEqual([cloud.state, cloud.message], ["error", "rete"]);
  failure = new Unreachable();
  await cloud.sync();
  assert.equal(cloud.state, "offline");
  failure = new LoginAgain();
  await cloud.sync();
  assert.equal(cloud.state, "login");
  failure = undefined;
  cloud.schedule();
  cloud.schedule();
  await new Promise((resolve) => setTimeout(resolve, 30));
  assert.deepEqual([cloud.state, runs], ["idle", 6]);
});

test("ciò che si ricorda di un caricamento non passa da Annulla e non lo blocca", async () => {
  const library = await browser().tab();
  const { id } = await library.create("Prova");
  await library.edit([id], (deck) => ({ ...deck, name: "Nuovo nome" }));
  const { updatedAt } = library.deck(id)!;
  await library.note(id, (deck) => ({ ...deck, published: { Casa: "1" } }));
  // Cambia la data, così si sincronizza.
  assert.ok(library.deck(id)!.updatedAt > updatedAt);
  assert.equal(await library.undo(), true);
  assert.deepEqual([library.deck(id)!.name, library.deck(id)!.published], ["Prova", { Casa: "1" }]);
  assert.equal(await library.undo(), false);
});

test("un avviso di ciò che ha scritto questo browser si riconosce", async () => {
  const library = await browser().tab();
  const { id, updatedAt } = await library.create("Prova");
  await library.edit([id], listed(1));
  await library.saveVersion(id);
  const version = library.versions(id)[0]!;
  const ver = versionOf(library.deck(id)!.updatedAt);
  assert.ok(ver > versionOf(updatedAt));
  const key = versionKey(id, version.id);
  assert.deepEqual(
    [[id, ver], [id, ver + 1], [key, versionOf(version.updatedAt)], [newID(), 1]].map(([id, ver]) =>
      library.knows({ id: id as string, ver: ver as number })),
    [true, false, true, false]);
});

test("il mazzo di un team arriva solo a chi ne fa parte, e chi esce lo perde con una copia di riserva", async () => {
  const [one, two, other, cloud] = [await browser().tab(), await browser().tab(), await browser().tab(), cloudTable()];
  const teams = (...ids: string[]) => ids.map((id) => ({ id, name: `Team ${id}` }));
  const open = (user: string, mine?: ReturnType<typeof teams>) => async () => ({ ...await cloud.as(user)(), ...(mine ? { teams: mine } : {}) });
  const deck = await one.create("A");
  await one.saveVersion(deck.id);
  await one.edit([deck.id], (d) => shareWith(d, { shared: false, team: "r" }));
  await one.sync(open(ada, teams("r")));
  assert.deepEqual([cloud.deck(deck.id), cloud.deck(deck.id, sharedPartition), cloud.deck(deck.id, "TEAM#r") !== undefined],
    [undefined, undefined, true]);
  await two.sync(open("bea", teams("r", "b")));
  await other.sync(open("carlo", teams("b")));
  assert.deepEqual([two.deck(deck.id)?.team, two.versions(deck.id).length, other.decks, two.teams.length], ["r", 1, [], 2]);

  // Un server che non conosce i team non fa sparire né riscrivere nulla.
  await two.edit([deck.id], (d) => ({ ...d, notes: "mie" }));
  const writes = cloud.puts;
  await two.sync(open("bea"));
  assert.deepEqual([two.deck(deck.id)?.notes, two.versions(deck.id).length, cloud.puts], ["mie", 1, writes]);

  await two.sync(open("bea", teams("b")));
  const [backup] = await two.backups();
  assert.deepEqual([two.decks, two.versions(deck.id), two.pending, cloud.puts, backup!.deck.notes, backup!.deck.team],
    [[], [], 0, writes, "mie", "r"]);
  const copy = await two.recover(backup!);
  assert.deepEqual([copy.shared, copy.team], [false, undefined]);
});

test("si sceglie una cosa sola; «Tutti» resta solo a chi ce l'ha già", () => {
  const teams = [{ id: "r", name: "Rossi" }, { id: "b", name: "Blu" }];
  const deck = newDeck("A");
  assert.deepEqual(shareChoices(deck, []), []);
  assert.deepEqual(shareChoices(deck, teams).map((c) => [c.label, c.current]), [["Nessuno", true], ["Blu", false], ["Rossi", false]]);
  const all = { ...deck, shared: true };
  assert.deepEqual(shareChoices(all, teams).map((c) => c.label), ["Nessuno (sparisce agli altri)", "Blu", "Rossi", "Tutti"]);
  const inTeam = shareWith(all, { shared: false, team: "r" });
  assert.deepEqual([inTeam.shared, inTeam.team, sharedWith(inTeam, teams), sharedWith(inTeam, [])], [false, "r", "Rossi", "Altro team"]);
  assert.ok(!("team" in shareWith(inTeam, { shared: false })));
});
