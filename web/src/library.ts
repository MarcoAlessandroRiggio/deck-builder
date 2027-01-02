// I mazzi salvati in questo browser: modifiche, annulla, eliminazioni, copie di riserva e sincronizzazione (vedi
// `DeckLibrary.swift` e `DeckStorage.swift`). Più schede usano lo stesso archivio: ogni modifica rilegge quello
// che c'è, sotto un blocco comune, così una scheda non riscrive un mazzo con dati vecchi.

import { equal, restoreList, restoring } from "./deck-edit.js";
import {
  encodeDeck, encodeVersion, newDeck, newID, parseDeck, parseVersion, swiftDate, versionOf, type Deck, type DeckVersion,
} from "./deck.js";
import {
  healed, ItemRejected, ownerToConfirm, partitionOf, records, sharedPartition, syncPlan, SyncRejected, teamPartition, toApply, unreadableDecks, versionKey,
  versionSyncPlan, type Item, type RemoteItem,
} from "./sync.js";
import type { LiveChange } from "./live.js";
import type { Team } from "./teams.js";
import { newestFirst, preserving, saving } from "./versions.js";

export type Area = "data" | "backups";
/** Senza `value` la chiave si toglie. */
export interface Change {
  area: Area;
  key: string;
  value?: unknown;
}
/** Dove stanno i dati; nei test è una mappa. `write` scrive tutto o niente. */
export interface Store {
  read(area: Area): Promise<Map<string, unknown>>;
  write(changes: readonly Change[]): Promise<void>;
  clear(): Promise<void>;
}
/** La tabella dei mazzi; `put` restituisce `false` se là c'è una versione più recente, e fallisce con `ItemRejected` se l'elemento non va bene. */
export interface Table {
  query(partition: string): Promise<Item[]>;
  put(item: RemoteItem): Promise<boolean>;
}
export interface LibraryEnvironment {
  store: Store;
  /** Millisecondi. */
  now: () => number;
  /** Una cosa alla volta per ogni nome, fra tutte le schede. */
  exclusive: <T>(name: string, work: () => Promise<T>) => Promise<T>;
  /** Avvisa le altre schede. */
  announce: () => void;
}

/** I mazzi di questo browser sono di un altro utente: caricarli per chi accede va confermato. */
export class OwnerChanged extends Error {
  constructor(readonly previous: string, readonly user: string) {
    super("I mazzi in questo browser sono di un altro utente.");
  }
}

export interface Backup {
  key: string;
  /** Millisecondi. */
  savedAt: number;
  /** Sostituito dalla sincronizzazione, oppure eliminato (qui o altrove). */
  reason: "replaced" | "deleted";
  deck: Deck;
}
export const backupsPerDeck = 10;

interface State {
  decks: Map<string, Deck>;
  versions: Map<string, DeckVersion>;
  deletions: Map<string, number>;
  versionDeletions: Map<string, number>;
  /** Mazzi e versioni → data (`ver`) già in tabella. */
  synced: Map<string, number>;
  owner?: string;
  /** I team dell'utente, gli ultimi detti dal server: i nomi servono anche senza connessione. */
  teams: readonly Team[];
  /** Mazzi che non si leggono, o con una versione che non si legge: non si toccano. */
  unreadable: Set<string>;
  unreadableVersions: Set<string>;
}
const empty = (): State => ({
  decks: new Map(), versions: new Map(), deletions: new Map(), versionDeletions: new Map(), synced: new Map(), teams: [],
  unreadable: new Set(), unreadableVersions: new Set(),
});

const prefixes = { decks: "deck/", versions: "version/", deletions: "deletion/", versionDeletions: "version-deletion/", synced: "synced/" };
type Section = keyof typeof prefixes;

/** Con chi è condiviso non si legge dal contenuto: vale quello scritto accanto, come la partizione in tabella. */
const stored = (deck: Deck) =>
  ({ body: encodeDeck(deck), shared: deck.shared, ...(deck.team === undefined ? {} : { team: deck.team }) });
type Stored = { body: string; shared: boolean; team?: string };

/** Lo stato letto dall'archivio più le modifiche da scrivere insieme. */
class Draft {
  readonly changes: Change[] = [];
  readonly backups: { deck: Deck; reason: Backup["reason"] }[] = [];

  constructor(readonly state: State) {}

  put(section: "decks", key: string, value: Deck): void;
  put(section: "versions", key: string, value: DeckVersion): void;
  put(section: "deletions" | "versionDeletions" | "synced", key: string, value: number): void;
  put(section: Section, key: string, value: any) {
    (this.state[section] as Map<string, unknown>).set(key, value);
    const content = section === "decks" ? stored(value)
      : section === "versions" ? encodeVersion(value) : value;
    this.changes.push({ area: "data", key: prefixes[section] + key, value: content });
  }

  remove(section: Section, key: string) {
    if (this.state[section].delete(key)) this.changes.push({ area: "data", key: prefixes[section] + key });
  }

  setTeams(teams: readonly Team[]) {
    if (equal(this.state.teams, teams)) return;
    this.state.teams = teams;
    this.changes.push({ area: "data", key: "teams", value: teams });
  }

  setOwner(user: string) {
    if (this.state.owner === user) return;
    this.state.owner = user;
    this.changes.push({ area: "data", key: "owner", value: user });
  }
}

type Step = { before: Deck; after: Deck };

export class Library {
  private state = empty();
  private undoStack: Step[][] = [];
  private redoStack: Step[][] = [];
  /** Mazzi in tabella che questa versione del sito non sa leggere. */
  private remoteUnreadable = new Set<string>();
  /** Chiamata dopo ogni cambiamento; `edited` se c'è qualcosa di nuovo da sincronizzare. */
  onChange: (edited: boolean) => void = () => {};

  constructor(private readonly env: LibraryEnvironment) {}

  get decks(): Deck[] { return [...this.state.decks.values()]; }
  get teams() { return this.state.teams; }
  get owner() { return this.state.owner; }
  get canUndo() { return this.undoStack.length > 0; }
  get canRedo() { return this.redoStack.length > 0; }
  get unreadable() { return new Set([...this.state.unreadable, ...this.remoteUnreadable]).size; }
  deck(id: string | undefined) { return id === undefined ? undefined : this.state.decks.get(id); }

  /** Quante cose di questo browser non sono ancora in tabella. */
  get pending(): number {
    const { decks, versions, synced, deletions, versionDeletions } = this.state;
    const missing = (key: string, date: number) => synced.get(key) !== versionOf(date);
    return [...decks].filter(([key, deck]) => missing(key, deck.updatedAt)).length
      + [...versions].filter(([key, version]) => missing(key, version.updatedAt)).length
      + deletions.size + versionDeletions.size;
  }

  // MARK: Archivio

  /** Rilegge tutto: all'apertura e quando un'altra scheda ha cambiato qualcosa. */
  async reload(): Promise<void> {
    this.state = await this.env.exclusive("deck-library", () => this.load());
    this.onChange(false);
  }

  private async load(): Promise<State> {
    const state = empty();
    for (const [key, value] of await this.env.store.read("data")) {
      if (key === "owner") {
        state.owner = value as string;
        continue;
      }
      if (key === "teams") {
        state.teams = value as Team[];
        continue;
      }
      const section = (Object.keys(prefixes) as Section[]).find((name) => key.startsWith(prefixes[name]));
      if (!section) continue;
      const id = key.slice(prefixes[section].length);
      if (section === "decks") {
        const { body, shared, team } = value as Stored;
        const deck = parseDeck(body, id, shared, team);
        if (deck) state.decks.set(id, deck);
        else state.unreadable.add(id);
      } else if (section === "versions") {
        const [deckID, versionID] = id.split("#v#") as [string, string];
        const version = parseVersion(value as string, versionID, deckID);
        if (version) state.versions.set(id, version);
        else state.unreadableVersions.add(deckID);
      } else {
        state[section].set(id, value as number);
      }
    }
    return state;
  }

  /** Rilegge, modifica e scrive in un colpo solo. Se la scrittura fallisce non cambia nulla. */
  private transaction<T>(work: (draft: Draft) => T): Promise<T> {
    return this.env.exclusive("deck-library", async () => {
      const draft = new Draft(await this.load());
      const result = work(draft);
      const backups = draft.backups.length > 0 ? await this.backupChanges(draft.backups) : [];
      if (draft.changes.length + backups.length > 0) await this.env.store.write([...draft.changes, ...backups]);
      this.state = draft.state;
      return result;
    });
  }

  private changed(edited: boolean) {
    this.env.announce();
    this.onChange(edited);
  }

  // MARK: Modifiche

  async insert(deck: Deck): Promise<Deck> {
    await this.transaction((draft) => draft.put("decks", deck.id, deck));
    this.changed(true);
    return deck;
  }

  create(name = "Nuovo mazzo") {
    return this.insert(newDeck(name, { updatedAt: this.date }));
  }

  /** Una copia personale, senza i collegamenti dell'originale. */
  duplicate(deck: Deck) {
    return this.insert(this.copy(deck, `${deck.name} (copia)`));
  }

  private get date() { return swiftDate(this.env.now()); }

  /** Adesso, ma sempre dopo l'ultima modifica: con l'orologio in ritardo su un altro dispositivo si perderebbe. */
  private after({ updatedAt }: { updatedAt: number }) { return Math.max(this.date, updatedAt + 0.001); }

  private copy({ pso: _, team: _team, ...deck }: Deck, name: string): Deck {
    return { ...deck, id: newID(), name, published: {}, shared: false, updatedAt: this.date };
  }

  /**
   * Cambia uno o più mazzi; insieme si annullano insieme. Restituisce `false` se non è cambiato nulla. `before` scrive
   * altro nella stessa transazione, che l'annulla non tocca.
   */
  async edit(ids: readonly string[], change: (deck: Deck) => Deck, before?: (draft: Draft) => void): Promise<boolean> {
    const steps = await this.apply(ids.map((id) => [id, change]), before);
    if (steps.length === 0) return false;
    this.undoStack.push(steps);
    this.redoStack = [];
    this.changed(true);
    return true;
  }

  /** Come `edit`, ma senza passare da *Annulla*: per ciò che si ricorda di un caricamento. */
  async note(id: string, change: (deck: Deck) => Deck): Promise<void> {
    if ((await this.apply([[id, change]])).length > 0) this.changed(true);
  }

  private apply(
    changes: readonly (readonly [string, (deck: Deck) => Deck])[], first: (draft: Draft) => void = () => {},
  ): Promise<Step[]> {
    return this.transaction((draft) => (first(draft), changes.flatMap(([id, change]) => {
      const before = draft.state.decks.get(id);
      const next = before && change(before);
      if (!before || !next || equal(before, next)) return [];
      const after = { ...next, updatedAt: this.after(before) };
      draft.put("decks", id, after);
      return [{ before, after }];
    })));
  }

  /** `false` se il mazzo nel frattempo è cambiato (o sparito) e quindi non si è annullato nulla. */
  undo() { return this.revert(this.undoStack, this.redoStack); }
  redo() { return this.revert(this.redoStack, this.undoStack); }

  private async revert(from: Step[][], to: Step[][]): Promise<boolean> {
    const steps = from.pop();
    if (!steps) return false;
    const done = await this.apply(
      steps.toReversed().map(({ before, after }) => [before.id, (current) => restoring(before, after, current)]));
    if (done.length > 0) to.push(done);
    this.changed(done.length > 0);
    return done.length > 0;
  }

  // MARK: Versioni

  /** Le versioni di un mazzo, dalla più recente. */
  /** Vero se qui c'è già questa modifica, o una più recente. */
  knows({ id, ver }: LiveChange): boolean {
    const found = this.state.decks.get(id) ?? this.state.versions.get(id);
    return found !== undefined && versionOf(found.updatedAt) >= ver;
  }

  versions(deckID: string): DeckVersion[] {
    return newestFirst([...this.state.versions.values()].filter((version) => version.deckID === deckID));
  }

  /** *Salva versione*: `false` se la lista è quella dell'ultima versione. */
  async saveVersion(deckID: string): Promise<boolean> {
    const saved = await this.transaction((draft) => {
      const deck = draft.state.decks.get(deckID);
      const version = deck && saving(this.versionsIn(draft, deckID), deck, this.date);
      if (version) draft.put("versions", versionKey(deckID, version.id), version);
      return version !== undefined;
    });
    if (saved) this.changed(true);
    return saved;
  }

  /** Rimette nel mazzo la lista di una versione; quella di adesso, se non è salvata, diventa una versione. Si annulla. */
  restore(version: DeckVersion): Promise<boolean> {
    return this.edit([version.deckID], (deck) => restoreList(deck, version), (draft) => {
      const deck = draft.state.decks.get(version.deckID);
      const current = deck && preserving(this.versionsIn(draft, deck.id), deck, this.date);
      if (current) draft.put("versions", versionKey(current.deckID, current.id), current);
    });
  }

  /** Elimina una versione, qui e alla prossima sincronizzazione anche altrove. */
  async deleteVersion({ deckID, id }: DeckVersion): Promise<void> {
    const key = versionKey(deckID, id);
    const deleted = await this.transaction((draft) => {
      const version = draft.state.versions.get(key);
      if (!version) return false;
      draft.remove("versions", key);
      draft.remove("synced", key);
      draft.put("versionDeletions", key, this.after(version));
      return true;
    });
    if (deleted) this.changed(true);
  }

  private versionsIn(draft: Draft, deckID: string) {
    return [...draft.state.versions.values()].filter((version) => version.deckID === deckID);
  }

  /** Elimina il mazzo, qui e alla prossima sincronizzazione anche altrove. Ne resta una copia di riserva. */
  async trash(id: string): Promise<void> {
    await this.transaction((draft) => {
      const deck = draft.state.decks.get(id);
      if (!deck) return;
      draft.backups.push({ deck, reason: "deleted" });
      draft.remove("decks", id);
      draft.remove("synced", id);
      draft.put("deletions", id, this.after(deck));
    });
    this.changed(true);
  }

  // MARK: Copie di riserva

  /** Le nuove copie, e le più vecchie da togliere: ne restano dieci per mazzo. */
  private async backupChanges(wanted: Draft["backups"]): Promise<Change[]> {
    const keys = new Set((await this.env.store.read("backups")).keys());
    const changes: Change[] = [];
    for (const { deck, reason } of wanted) {
      const savedAt = this.env.now();
      const own = [...keys].filter((other) => other.startsWith(`${deck.id}/`)).sort();
      // Le chiavi sono in ordine di tempo: la copia nuova va sempre in fondo, anche nello stesso millisecondo.
      const time = Math.max(savedAt, Number(own.at(-1)?.split("/")[1] ?? 0) + 1);
      const key = `${deck.id}/${String(time).padStart(15, "0")}`;
      keys.add(key);
      own.push(key);
      changes.push({ area: "backups", key, value: { savedAt, reason, ...stored(deck) } });
      for (const old of own.slice(0, -backupsPerDeck)) {
        keys.delete(old);
        changes.push({ area: "backups", key: old });
      }
    }
    return changes;
  }

  /** Dalla più recente. */
  async backups(): Promise<Backup[]> {
    return [...await this.env.store.read("backups")]
      .flatMap(([key, value]) => {
        const { savedAt, reason, body, shared, team } = value as Omit<Backup, "deck" | "key"> & Stored;
        const deck = parseDeck(body, key.split("/")[0]!, shared, team);
        return deck ? [{ key, savedAt, reason, deck }] : [];
      })
      .sort((a, b) => b.savedAt - a.savedAt || (a.key < b.key ? 1 : -1));
  }

  /** Reinserisce una copia personale con un id nuovo, così la sincronizzazione non la elimina di nuovo. */
  async recover(backup: Backup): Promise<Deck> {
    const deck = this.copy(backup.deck, `${backup.deck.name} (recuperato)`);
    await this.transaction((draft) => {
      draft.put("decks", deck.id, deck);
      for (const version of [...draft.state.versions.values()].filter((v) => v.deckID === backup.deck.id)) {
        const id = newID();
        draft.put("versions", versionKey(deck.id, id), { ...version, id, deckID: deck.id });
      }
    });
    this.changed(true);
    return deck;
  }

  // MARK: Sincronizzazione

  /**
   * Allinea i mazzi con la tabella. `open` si chiama quando tocca a questa scheda: se nel frattempo si è usciti
   * dall'account deve fallire, così i mazzi non tornano in un browser appena svuotato. Se la tabella rifiuta un mazzo gli
   * altri si allineano lo stesso, e alla fine fallisce con `SyncRejected`. `teams` arriva con le credenziali della tabella; se
   * manca il server non conosce i team, e i loro mazzi restano come sono.
   */
  async sync(open: () => Promise<{ user: string; table: Table; teams?: readonly Team[] }>): Promise<void> {
    const rejected = await this.env.exclusive("deck-sync", async () => {
      const { user, table, teams } = await open();
      await this.transaction((draft) => {
        const previous = ownerToConfirm(draft.state.owner, user, draft.state.decks.size > 0);
        if (previous !== undefined) throw new OwnerChanged(previous, user);
        this.healClock(draft);
        draft.setTeams(teams ?? []);
      });
      const mine = teams && new Set(teams.map(({ id }) => id));
      const partitions = [partitionOf(user), sharedPartition, ...[...mine ?? []].map(teamPartition)];
      const items = await Promise.all(partitions.map((partition) => table.query(partition)));
      const remote = records(items.flat());
      const { rejected: decks, left } = await this.syncDecks(table, remote.decks, user, mine);
      // Le versioni seguono la partizione del mazzo: se il mazzo non è passato, restano dove sono.
      const versions = await this.syncVersions(table, remote.versions, decks, left, user, mine);
      this.remoteUnreadable = unreadableDecks(remote.decks);
      return new Set([...decks, ...versions]);
    });
    this.changed(false);
    if (rejected.size > 0) throw new SyncRejected([...rejected].map((id) => this.deck(id)?.name ?? "mazzo eliminato").sort());
  }

  private healClock(draft: Draft) {
    const { decks, versions, deletions, versionDeletions } = draft.state;
    const now = this.date;
    const late = (date: number) => healed(date, now) !== date;
    for (const deck of decks.values()) if (late(deck.updatedAt)) draft.put("decks", deck.id, { ...deck, updatedAt: now });
    for (const [key, version] of versions) if (late(version.updatedAt)) draft.put("versions", key, { ...version, updatedAt: now });
    for (const [key, date] of deletions) if (late(date)) draft.put("deletions", key, now);
    for (const [key, date] of versionDeletions) if (late(date)) draft.put("versionDeletions", key, now);
  }

  /**
   * Scrive in tabella. `refused` è ciò che non è passato: là c'è di più recente, si vedrà al prossimo giro, oppure
   * l'elemento non va bene (`rejected`). Dopo un rifiuto si saltano gli altri elementi con la stessa chiave: cambiando la
   * condivisione, segnare come eliminata la vecchia copia senza aver scritto la nuova eliminerebbe il mazzo altrove.
   */
  private async upload(table: Table, items: readonly RemoteItem[]) {
    const refused = new Set<string>();
    const rejected = new Set<string>();
    for (const item of items) {
      if (rejected.has(item.key)) continue;
      try {
        if (!await table.put(item)) refused.add(item.key);
      } catch (error) {
        if (!(error instanceof ItemRejected)) throw error;
        refused.add(item.key);
        rejected.add(item.key);
      }
    }
    return { refused, rejected };
  }

  /** Lo stato di adesso: ciò che cambia da qui in poi, mentre si aspetta la rete, resta com'è. */
  private snapshot() { return this.env.exclusive("deck-library", () => this.load()); }

  private async syncDecks(table: Table, remote: ReturnType<typeof records>["decks"], user: string, teams?: ReadonlySet<string>) {
    const start = await this.snapshot();
    const left = outside(start, teams);
    const plan = syncPlan({
      local: [...start.decks.values()], deletions: start.deletions, remote, user,
      ignored: new Set([...start.unreadable, ...(teams ? [] : left)]), teams: teams ?? new Set(),
    });
    const { refused, rejected } = await this.upload(table, plan.uploads);
    const dates = (state: State) => new Map([...state.decks].map(([id, deck]) => [id, deck.updatedAt]));
    const seen = dates(start);
    await this.transaction((draft) => {
      const { decks, deletions, synced } = draft.state;
      const { downloads, removals } = toApply(plan, dates(draft.state), seen, deletions);
      for (const deck of downloads) {
        const old = decks.get(deck.id);
        if (old && !sameContent(old, deck)) draft.backups.push({ deck: old, reason: "replaced" });
        draft.put("decks", deck.id, deck);
        seen.set(deck.id, deck.updatedAt);
      }
      for (const id of removals) {
        draft.backups.push({ deck: decks.get(id)!, reason: "deleted" });
        draft.remove("decks", id);
        draft.remove("synced", id);
      }
      for (const [id, date] of start.deletions) if (deletions.get(id) === date && !rejected.has(id)) draft.remove("deletions", id);
      for (const { id, updatedAt } of decks.values()) {
        const version = versionOf(updatedAt);
        if (seen.get(id) === updatedAt && !refused.has(id) && synced.get(id) !== version) draft.put("synced", id, version);
      }
      draft.setOwner(user);
    });
    return { rejected, left };
  }

  /** Restituisce i mazzi con una versione rifiutata dalla tabella. `left`: i mazzi dei team da cui si è usciti. */
  private async syncVersions(
    table: Table, remote: ReturnType<typeof records>["versions"], refusedDecks: ReadonlySet<string>, left: ReadonlySet<string>,
    user: string, teams?: ReadonlySet<string>,
  ): Promise<Set<string>> {
    const start = await this.snapshot();
    const skipped = new Set([...refusedDecks, ...outside(start, teams)]);
    const plan = versionSyncPlan({
      local: [...start.versions.values()], decks: [...start.decks.values()], deletions: start.versionDeletions, remote,
      ignored: new Set([...start.unreadable, ...start.unreadableVersions, ...skipped]), left, user,
    });
    const { refused, rejected } = await this.upload(table, plan.uploads);
    const seen = new Map([...start.versions].filter(([, version]) => !skipped.has(version.deckID)).map(([key, version]) => [key, version.updatedAt]));
    await this.transaction((draft) => {
      const { versions, versionDeletions, synced } = draft.state;
      const untouched = (key: string) => versions.get(key)?.updatedAt === start.versions.get(key)?.updatedAt;
      for (const version of plan.downloads) {
        const key = versionKey(version.deckID, version.id);
        // Eliminata qui mentre si sincronizzava, o prima ma con una data più recente di quella in tabella.
        const deleted = versionDeletions.get(key);
        if (!untouched(key) || (deleted !== undefined && deleted !== start.versionDeletions.get(key))) continue;
        draft.put("versions", key, version);
        seen.set(key, version.updatedAt);
      }
      for (const version of plan.removals) {
        const key = versionKey(version.deckID, version.id);
        if (!untouched(key)) continue;
        draft.remove("versions", key);
        draft.remove("synced", key);
      }
      for (const [key, date] of start.versionDeletions) {
        // Quelle dei mazzi saltati non sono state comunicate: restano in sospeso.
        if (versionDeletions.get(key) !== date || rejected.has(key) || skipped.has(key.split("#v#")[0]!)) continue;
        draft.remove("versionDeletions", key);
      }
      for (const [key, { updatedAt }] of versions) {
        const version = versionOf(updatedAt);
        if (seen.get(key) === updatedAt && !refused.has(key) && synced.get(key) !== version) draft.put("synced", key, version);
      }
    });
    return new Set([...rejected].map((key) => key.split("#v#")[0]!));
  }

  /** Confermato: i mazzi di questo browser passano a `user`. Le eliminazioni in sospeso erano dell'altro. */
  async adopt(user: string): Promise<void> {
    await this.transaction((draft) => {
      for (const section of ["deletions", "versionDeletions", "synced"] as const) {
        for (const key of [...draft.state[section].keys()]) draft.remove(section, key);
      }
      draft.setOwner(user);
    });
    this.changed(false);
  }

  /** Svuota questo browser; in tabella non cambia nulla. Aspetta la fine di una sincronizzazione in corso. */
  async wipe(before: () => void = () => {}): Promise<void> {
    await this.env.exclusive("deck-sync", () => this.env.exclusive("deck-library", async () => {
      before();
      await this.env.store.clear();
      this.state = empty();
    }));
    [this.undoStack, this.redoStack, this.remoteUnreadable] = [[], [], new Set()];
    this.changed(false);
  }
}

/** I mazzi di team dove non si può (più) scrivere. */
const outside = ({ decks }: State, teams?: ReadonlySet<string>) =>
  new Set([...decks.values()].flatMap(({ id, team }) => (team === undefined || teams?.has(team) ? [] : [id])));

/** Se fra i due cambia solo la data o i caricamenti, la copia di riserva non serve. */
const sameContent = (a: Deck, b: Deck) =>
  (["name", "notes", "entries", "tags", "cardTags"] as const).every((field) => equal(a[field], b[field]));
