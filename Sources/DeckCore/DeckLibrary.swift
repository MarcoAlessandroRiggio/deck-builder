import Foundation
import Observation

/// L'insieme dei mazzi di un'installazione: li legge e li salva (un file per mazzo), ricorda quelli eliminati
/// e li allinea con la tabella. Lo usano sia l'app Mac sia quella per iPhone.
@MainActor @Observable
public final class DeckLibrary {
    public private(set) var decks: [Deck] = []
    /// Le versioni salvate, per mazzo, dalla più recente.
    public private(set) var versions: [UUID: [DeckVersion]] = [:]
    /// Mazzi con un file di versione illeggibile: le loro versioni non si sincronizzano.
    @ObservationIgnored private var unreadableVersions: Set<UUID> = []
    @ObservationIgnored public private(set) var versionDeletions: [String: Date] = [:]
    /// Mazzi il cui file non si legge: la sincronizzazione non deve sovrascriverli.
    public private(set) var unreadable: Set<UUID> = []
    @ObservationIgnored public private(set) var deletions: [UUID: Date] = [:]
    public var errorMessage: String? {
        didSet { if let errorMessage { log.record("Mazzi", errorMessage) } }
    }
    /// Il registro di questa installazione, usato anche dal resto dell'app.
    @ObservationIgnored public let log: EventLog
    /// Chiamato dopo ogni modifica salvata (per programmare la sincronizzazione).
    @ObservationIgnored public var didChange: (@MainActor () -> Void)?

    @ObservationIgnored private let storage: DeckStorage
    @ObservationIgnored private let folder: URL
    private var deletionsFile: URL { folder.appending(path: "deletions.json") }
    private var versionDeletionsFile: URL { folder.appending(path: "version-deletions.json") }
    private var ownerFile: URL { folder.appending(path: "sync-owner.txt") }
    private var lastOpenedFile: URL { folder.appending(path: "last-deck.txt") }

    public init(folder: URL) {
        self.folder = folder
        log = EventLog(folder: folder)
        storage = DeckStorage(folder: folder.appending(path: "decks"))
        let loaded = storage.load()
        decks = loaded.decks
        unreadable = Set(loaded.unreadable.compactMap { UUID(uuidString: String($0.dropLast(5))) })
        if !loaded.unreadable.isEmpty {
            errorMessage = "Mazzi non leggibili (lasciati intatti): \(loaded.unreadable.joined(separator: ", "))"
        }
        if let data = try? Data(contentsOf: deletionsFile) {
            deletions = (try? JSONDecoder().decode([UUID: Date].self, from: data)) ?? [:]
        }
        (versions, unreadableVersions) = storage.loadVersions()
        if let data = try? Data(contentsOf: versionDeletionsFile) {
            versionDeletions = (try? JSONDecoder().decode([String: Date].self, from: data)) ?? [:]
        }
    }

    public func deck(_ id: UUID) -> Deck? { decks.first { $0.id == id } }

    /// L'ultimo mazzo aperto su questo dispositivo. Sta nella cartella dati, e non nelle preferenze, così
    /// un'installazione di prova non cambia quello dell'app vera.
    public var lastOpened: UUID? {
        get {
            (try? String(contentsOf: lastOpenedFile, encoding: .utf8))
                .flatMap { UUID(uuidString: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        set {
            guard let newValue, newValue != lastOpened else { return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? Data(newValue.uuidString.utf8).write(to: lastOpenedFile, options: .atomic)
        }
    }

    /// Il mazzo da mostrare all'avvio: l'ultimo aperto o, se non si sa o non c'è più, l'ultimo modificato.
    public var startingDeck: Deck? {
        lastOpened.flatMap { deck($0) } ?? decks.max { $0.updatedAt < $1.updatedAt }
    }

    public func insert(_ deck: Deck) {
        decks.append(deck)
        persist(deck)
    }

    public func duplicate(_ deck: Deck) -> Deck {
        var copy = deck
        copy.id = UUID()
        copy.name += " (copia)"
        copy.published = [:]
        copy.pso = nil
        copy.audience = .personal
        insert(copy)
        return copy
    }

    /// Adesso, ma sempre dopo l'ultima modifica: con l'orologio in ritardo su un altro dispositivo una modifica fatta
    /// subito dopo averne scaricata una sarebbe la più vecchia, e la sincronizzazione la butterebbe via.
    private static func next(after last: Date) -> Date { max(.now, last.addingTimeInterval(0.001)) }

    /// Unico punto di modifica di un mazzo: salva e registra l'annullamento.
    public func update(_ id: UUID, undo: UndoManager? = nil, _ change: (inout Deck) -> Void) {
        guard let index = decks.firstIndex(where: { $0.id == id }) else { return }
        let before = decks[index]
        var after = before
        change(&after)
        guard after != before else { return }
        after.updatedAt = Self.next(after: before.updatedAt)
        decks[index] = after
        persist(after)
        undo?.registerUndo(withTarget: self) { library in
            MainActor.assumeIsolated {
                library.update(id, undo: undo) { $0 = .restoring(before, undoing: after, from: $0) }
            }
        }
    }

    /// Toglie il mazzo: nel Cestino dove c'è (Mac), altrimenti lo cancella. Ne resta il ricordo, per
    /// eliminarlo anche dagli altri dispositivi alla prossima sincronizzazione.
    public func trash(_ deck: Deck) {
        let last = self.deck(deck.id)?.updatedAt ?? deck.updatedAt
        do {
            try remove(deck)
            deletions[deck.id] = Self.next(after: last)
            saveDeletions()
            didChange?()
        } catch {
            errorMessage = "Impossibile eliminare il mazzo: \(error.localizedDescription)"
        }
    }

    private func remove(_ deck: Deck) throws {
        try storage.trash(deck)
        decks.removeAll { $0.id == deck.id }
    }

    // MARK: Versioni

    /// Vero se qui c'è già questa modifica (o una più recente): l'avviso è, di solito, di ciò che ha scritto questo dispositivo.
    func knows(_ change: LiveChange) -> Bool {
        let parts = change.id.components(separatedBy: "#v#").compactMap(UUID.init(uuidString:))
        let date = switch parts.count {
        case 1: deck(parts[0])?.updatedAt
        case 2: versions(of: parts[0]).first { $0.id == parts[1] }?.updatedAt
        default: nil as Date?
        }
        return date.map { RemoteDeck.version(of: $0) >= change.ver } ?? false
    }

    public func versions(of deck: UUID) -> [DeckVersion] { versions[deck] ?? [] }

    /// *Salva versione*. Dice se ha scritto qualcosa: la lista dell'ultima versione non serve di nuovo.
    @discardableResult
    public func saveVersion(of id: UUID, at date: Date = .now) -> Bool {
        guard let deck = deck(id), let version = versions(of: id).saving(deck, at: date) else { return false }
        store(version)
        return true
    }

    /// Rimette nel mazzo la lista di una versione; quella di adesso, se non è salvata, diventa una versione.
    public func restore(_ version: DeckVersion, undo: UndoManager? = nil) {
        if let deck = deck(version.deckID), let current = versions(of: deck.id).preserving(deck) { store(current) }
        update(version.deckID, undo: undo) { $0.restoreList(from: version) }
    }

    public func delete(_ version: DeckVersion) {
        do {
            try remove(version)
            versionDeletions[RemoteVersion.key(deck: version.deckID, version: version.id)] = Self.next(after: version.updatedAt)
            saveVersionDeletions()
            didChange?()
        } catch {
            errorMessage = "Impossibile eliminare la versione: \(error.localizedDescription)"
        }
    }

    private func store(_ version: DeckVersion) {
        defer { didChange?() }
        do { try write(version) } catch {
            errorMessage = "Salvataggio non riuscito: \(error.localizedDescription)"
        }
    }

    private func write(_ version: DeckVersion) throws {
        try storage.save(version)
        var list = versions(of: version.deckID).filter { $0.id != version.id }
        list.append(version)
        versions[version.deckID] = list.newestFirst
    }

    private func remove(_ version: DeckVersion) throws {
        try storage.delete(version)
        let list = versions(of: version.deckID).filter { $0.id != version.id }
        versions[version.deckID] = list.isEmpty ? nil : list
    }

    private func saveVersionDeletions() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(versionDeletions).write(to: versionDeletionsFile, options: .atomic)
        } catch {
            errorMessage = "Salvataggio non riuscito: \(error.localizedDescription)"
        }
    }

    // MARK: Copie di riserva

    /// Versioni precedenti e mazzi eliminati, dalla più recente.
    public func backups() -> [DeckBackup] { storage.backups() }

    public func recover(_ backup: DeckBackup) -> Deck {
        let deck = backup.recovered()
        insert(deck)
        // Il mazzo recuperato ha un id nuovo: le versioni di quello di prima si copiano.
        copy(versions(of: backup.deck.id), to: deck.id)
        return deck
    }

    func copy(_ versions: [DeckVersion], to deck: UUID) {
        for var version in versions {
            version.id = UUID()
            version.deckID = deck
            store(version)
        }
    }

    // MARK: Sincronizzazione

    /// Margine con cui una data «nel futuro» si considera un orologio sbagliato e non una modifica vera.
    public static let clockTolerance: TimeInterval = 300

    /// A chi appartengono i mazzi di questa installazione: l'utente con cui si è sincronizzato per ultimo.
    /// Serve a non caricare i mazzi di una persona nello spazio di un'altra quando cambia l'accesso.
    public var syncOwner: String? {
        (try? String(contentsOf: ownerFile, encoding: .utf8)).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
    }

    private func setSyncOwner(_ user: String) {
        guard syncOwner != user else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data(user.utf8).write(to: ownerFile, options: .atomic)
    }

    /// Dopo aver confermato l'accesso di un altro utente: i mazzi diventano suoi. Le eliminazioni in sospeso erano
    /// del vecchio utente e non vanno applicate al suo spazio.
    public func adoptOwner(_ user: String) {
        deletions = [:]
        saveDeletions()
        versionDeletions = [:]
        saveVersionDeletions()
        setSyncOwner(user)
    }

    /// Un mazzo (o un'eliminazione) con la data più avanti di `now` oltre la tolleranza viene da un orologio sbagliato:
    /// la sua versione supererebbe per sempre le modifiche vere fatte dopo, anche da altri dispositivi. La data si
    /// riporta a `now`. Restituisce quanti mazzi ha corretto.
    @discardableResult
    public func healClock(now: Date = .now) -> Int {
        let limit = now.addingTimeInterval(Self.clockTolerance)
        var healed = 0
        for index in decks.indices where decks[index].updatedAt > limit {
            decks[index].updatedAt = now
            persist(decks[index])
            healed += 1
        }
        let late = deletions.filter { $0.value > limit }.keys
        if !late.isEmpty {
            for id in late { deletions[id] = now }
            saveDeletions()
        }
        for var version in versions.values.joined() where version.updatedAt > limit {
            version.updatedAt = now
            store(version)
        }
        let lateVersions = versionDeletions.filter { $0.value > limit }.keys
        if !lateVersions.isEmpty {
            for key in lateVersions { versionDeletions[key] = now }
            saveVersionDeletions()
        }
        return healed
    }

    /// Porta in locale il risultato della sincronizzazione, saltando i mazzi cambiati nel frattempo.
    func apply(_ plan: SyncPlan, snapshot: [UUID: Date]) throws {
        let local = Dictionary(decks.map { ($0.id, $0.updatedAt) }, uniquingKeysWith: { first, _ in first })
        for deck in plan.downloadsToApply(local: local, snapshot: snapshot, deletions: deletions) {
            if let old = self.deck(deck.id) { try storage.backup(old, ifReplacedBy: deck) }
            try storage.save(deck)
            if let i = decks.firstIndex(where: { $0.id == deck.id }) { decks[i] = deck } else { decks.append(deck) }
        }
        for id in plan.removalsToApply(local: local, snapshot: snapshot) {
            if let deck = deck(id) { try remove(deck) }
        }
    }

    /// Carica gli elementi e restituisce quelli rifiutati, per chiave. Dopo un rifiuto si saltano gli altri elementi con la
    /// stessa chiave: cambiando la condivisione, segnare come eliminata la vecchia copia senza aver scritto la nuova
    /// eliminerebbe il mazzo dagli altri dispositivi.
    private func upload<Item: Sendable, Key: Hashable>(
        _ items: [Item], key: (Item) -> Key, put: (Item) async throws -> Bool
    ) async throws -> Set<Key> {
        var rejected: Set<Key> = []
        for item in items where !rejected.contains(key(item)) {
            do { _ = try await put(item) } catch let error as AWSError where error.rejectsItem {
                rejected.insert(key(item))
            }
        }
        return rejected
    }

    /// Allinea i mazzi con la tabella: carica i più recenti, scarica quelli nuovi o cambiati altrove. Se la tabella
    /// rifiuta un mazzo gli altri si allineano lo stesso, e alla fine fallisce con `SyncRejected`.
    ///
    /// `teams` sono i team dell'utente, dalla stessa risposta che ha dato le credenziali di `table`; nil se il server non li
    /// conosce: allora i mazzi dei team restano come sono.
    public func sync(table: DeckTable, user: String, teams: Set<String>? = []) async throws {
        healClock()
        let mine = try await table.records(in: RemoteDeck.partition(user: user))
        let common = try await table.records(in: RemoteDeck.sharedPartition)
        var remote = mine.decks + common.decks
        var remoteVersions = mine.versions + common.versions
        for team in (teams ?? []).sorted() {
            let found = try await table.records(in: RemoteDeck.partition(team: team))
            remote += found.decks
            remoteVersions += found.versions
        }
        // Fotografia presa dopo la lettura: quello che cambia da qui in poi resta com'è.
        let snapshot = Dictionary(decks.map { ($0.id, $0.updatedAt) }, uniquingKeysWith: { first, _ in first })
        let deleted = deletions
        func outside() -> Set<UUID> {
            Set(decks.filter { deck in deck.team.map { teams?.contains($0) != true } ?? false }.map(\.id))
        }
        let foreign = outside()
        let plan = try SyncPlan(
            local: decks, deletions: deleted, remote: remote, ignored: teams == nil ? unreadable.union(foreign) : unreadable,
            user: user, teams: teams ?? [])
        let rejected = try await upload(plan.uploads, key: \.id) { try await table.put($0) }
        try apply(plan, snapshot: snapshot)
        for (id, date) in deleted where deletions[id] == date && !rejected.contains(id) { deletions[id] = nil }
        saveDeletions()
        // Le versioni seguono la partizione del mazzo: se il mazzo non è passato, restano dove sono.
        let others = try await syncVersions(
            table: table, remote: remoteVersions, ignored: rejected, outside: outside(), left: foreign, user: user)
        setSyncOwner(user)
        let names = rejected.union(others).map { deck($0)?.name ?? "mazzo eliminato" }
        if !names.isEmpty { throw SyncRejected(names: names.sorted()) }
    }

    /// Restituisce i mazzi con una versione rifiutata dalla tabella. `outside` sono i mazzi, ancora qui, di team dove non si può
    /// scrivere; `left` quelli che lo erano prima di allinearsi.
    private func syncVersions(
        table: DeckTable, remote: [RemoteVersion], ignored: Set<UUID>, outside: Set<UUID>, left: Set<UUID>, user: String
    ) async throws -> Set<UUID> {
        func dates() -> [UUID: Date] {
            Dictionary(versions.values.joined().map { ($0.id, $0.updatedAt) }, uniquingKeysWith: { a, _ in a })
        }
        let snapshot = dates()
        let deleted = versionDeletions
        let plan = try VersionSyncPlan(
            local: Array(versions.values.joined()), decks: decks, deletions: deleted, remote: remote,
            ignored: unreadable.union(unreadableVersions).union(ignored).union(outside), left: left, user: user)
        let rejected = try await upload(plan.uploads, key: \.key) { try await table.put($0) }
        // Quello che è cambiato o è stato eliminato qui nel frattempo resta com'è.
        let now = dates()
        for version in plan.downloads
        where now[version.id] == snapshot[version.id]
            && versionDeletions[RemoteVersion.key(deck: version.deckID, version: version.id)] == nil
        {
            try write(version)
        }
        for version in plan.removals where now[version.id] == snapshot[version.id] { try remove(version) }
        // Quelle dei mazzi ignorati non sono state comunicate: restano in sospeso.
        let skipped = rejected.union(deleted.keys.filter { key in ignored.union(outside).contains { key.hasPrefix("\($0.uuidString)#") } })
        for (key, date) in deleted where versionDeletions[key] == date && !skipped.contains(key) {
            versionDeletions[key] = nil
        }
        saveVersionDeletions()
        return Set(plan.uploads.filter { rejected.contains($0.key) }.map(\.deckID))
    }

    private func saveDeletions() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(deletions).write(to: deletionsFile, options: .atomic)
        } catch {
            errorMessage = "Salvataggio non riuscito: \(error.localizedDescription)"
        }
    }

    private func persist(_ deck: Deck) {
        defer { didChange?() }
        do { try storage.save(deck) } catch {
            errorMessage = "Salvataggio non riuscito: \(error.localizedDescription)"
        }
    }
}
