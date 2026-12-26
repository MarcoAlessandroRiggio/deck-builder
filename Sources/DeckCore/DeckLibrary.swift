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
    /// Il numero di versione più alto usato in ciascun mazzo, anche da versioni poi eliminate.
    @ObservationIgnored private var versionNumbers: [UUID: Int] = [:]
    /// Mazzi il cui file non si legge: la sincronizzazione non deve sovrascriverli.
    public private(set) var unreadable: Set<UUID> = []
    @ObservationIgnored public private(set) var deletions: [UUID: Date] = [:]
    public var errorMessage: String?
    /// Chiamato dopo ogni modifica salvata (per programmare la sincronizzazione).
    @ObservationIgnored public var didChange: (@MainActor () -> Void)?

    @ObservationIgnored private let storage: DeckStorage
    @ObservationIgnored private let folder: URL
    private var deletionsFile: URL { folder.appending(path: "deletions.json") }
    private var versionDeletionsFile: URL { folder.appending(path: "version-deletions.json") }
    private var versionNumbersFile: URL { folder.appending(path: "version-numbers.json") }
    private var ownerFile: URL { folder.appending(path: "sync-owner.txt") }

    public init(folder: URL) {
        self.folder = folder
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
        if let data = try? Data(contentsOf: versionNumbersFile) {
            versionNumbers = (try? JSONDecoder().decode([UUID: Int].self, from: data)) ?? [:]
        }
        // Le versioni salvate quando non si numeravano.
        for (deck, list) in versions where !unreadableVersions.contains(deck) {
            for version in list.numbering(after: highestNumber(of: deck)) { store(version) }
        }
    }

    public func deck(_ id: UUID) -> Deck? { decks.first { $0.id == id } }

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
        copy.shared = nil
        insert(copy)
        return copy
    }

    /// Unico punto di modifica di un mazzo: salva e registra l'annullamento.
    public func update(_ id: UUID, undo: UndoManager? = nil, _ change: (inout Deck) -> Void) {
        guard let index = decks.firstIndex(where: { $0.id == id }) else { return }
        let before = decks[index]
        var after = before
        change(&after)
        guard after != before else { return }
        after.updatedAt = .now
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
        do {
            try remove(deck)
            deletions[deck.id] = .now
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

    public func versions(of deck: UUID) -> [DeckVersion] { versions[deck] ?? [] }

    /// Il numero che ha, o avrà una volta salvata, la versione con la lista di `deck`.
    public func versionNumber(for deck: Deck) -> Int {
        versions(of: deck.id).matching(deck)?.number ?? highestNumber(of: deck.id) + 1
    }

    private func highestNumber(of deck: UUID) -> Int {
        max(versionNumbers[deck] ?? 0, versions(of: deck).compactMap(\.number).max() ?? 0)
    }

    private func remember(_ number: Int?, of deck: UUID) {
        guard let number, number > versionNumbers[deck] ?? 0 else { return }
        versionNumbers[deck] = number
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(versionNumbers).write(to: versionNumbersFile, options: .atomic)
        } catch {
            errorMessage = "Salvataggio non riuscito: \(error.localizedDescription)"
        }
    }

    /// *Salva versione*. Dice se ha scritto qualcosa: una lista già salvata non serve di nuovo.
    @discardableResult
    public func saveVersion(of id: UUID, name: String? = nil) -> Bool {
        guard let deck = deck(id), let version = versions(of: id).saving(deck, name: name) else { return false }
        store(version)
        return true
    }

    /// Ricorda che PSO, a quella revisione, aveva la lista di `deck` (quella caricata o presa, non per forza
    /// quella di adesso). Se ne nasce una, `number` è quello scritto su PSO, quando è ancora libero.
    public func recordPSO(_ link: PSOLink, account: String, deck: Deck, number: Int? = nil, at date: Date = .now) {
        guard !link.revision.isEmpty else { return }
        let reference = DeckVersionLink(account: account, deckID: link.deckID, revision: link.revision, date: date)
        guard var version = versions(of: deck.id).recording(reference, for: deck) else { return }
        if version.number == nil, let number, number > highestNumber(of: deck.id) { version.number = number }
        store(version)
    }

    /// Mette da parte la lista attuale prima di sostituirla, se non è già in una versione.
    public func preserveList(of id: UUID) {
        guard let deck = deck(id), let version = versions(of: id).preserving(deck) else { return }
        store(version)
    }

    /// Rimette nel mazzo la lista di una versione; quella di adesso, se non è salvata, diventa una versione.
    public func restore(_ version: DeckVersion, undo: UndoManager? = nil) {
        preserveList(of: version.deckID)
        update(version.deckID, undo: undo) { $0.restoreList(from: version) }
    }

    /// Cambia nome e nota; il contenuto di una versione non si tocca.
    public func annotate(_ version: DeckVersion, name: String?, note: String?) {
        guard var current = versions(of: version.deckID).first(where: { $0.id == version.id }) else { return }
        let name = DeckVersion.cleaned(name), note = DeckVersion.cleaned(note)
        guard current.name != name || current.note != note else { return }
        current.name = name
        current.note = note
        current.updatedAt = .now
        store(current)
    }

    public func delete(_ version: DeckVersion) {
        do {
            try remove(version)
            versionDeletions[RemoteVersion.key(deck: version.deckID, version: version.id)] = .now
            saveVersionDeletions()
            didChange?()
        } catch {
            errorMessage = "Impossibile eliminare la versione: \(error.localizedDescription)"
        }
    }

    private func store(_ version: DeckVersion) {
        var version = version
        if version.number == nil { version.number = highestNumber(of: version.deckID) + 1 }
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
        remember(version.number, of: version.deckID)
    }

    private func remove(_ version: DeckVersion) throws {
        remember(version.number, of: version.deckID)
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
        for var version in versions(of: backup.deck.id) {
            version.id = UUID()
            version.deckID = deck.id
            store(version)
        }
        remember(highestNumber(of: backup.deck.id), of: deck.id)
        return deck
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

    /// Allinea i mazzi con la tabella: carica i più recenti, scarica quelli nuovi o cambiati altrove.
    public func sync(table: DeckTable, user: String) async throws {
        healClock()
        let mine = try await table.records(in: RemoteDeck.partition(user: user))
        let common = try await table.records(in: RemoteDeck.sharedPartition)
        let remote = mine.decks + common.decks
        // Fotografia presa dopo la lettura: quello che cambia da qui in poi resta com'è.
        let snapshot = Dictionary(decks.map { ($0.id, $0.updatedAt) }, uniquingKeysWith: { first, _ in first })
        let deleted = deletions
        let plan = try SyncPlan(local: decks, deletions: deleted, remote: remote, ignored: unreadable, user: user)
        for item in plan.uploads { try await table.put(item) }
        try apply(plan, snapshot: snapshot)
        for (id, date) in deleted where deletions[id] == date { deletions[id] = nil }
        saveDeletions()
        try await syncVersions(table: table, remote: mine.versions + common.versions, user: user)
        setSyncOwner(user)
    }

    private func syncVersions(table: DeckTable, remote: [RemoteVersion], user: String) async throws {
        func dates() -> [UUID: Date] {
            Dictionary(versions.values.joined().map { ($0.id, $0.updatedAt) }, uniquingKeysWith: { a, _ in a })
        }
        let snapshot = dates()
        let deleted = versionDeletions
        let plan = try VersionSyncPlan(
            local: Array(versions.values.joined()), decks: decks, deletions: deleted, remote: remote,
            ignored: unreadable.union(unreadableVersions), numbers: versionNumbers, user: user)
        for item in plan.uploads { try await table.put(item) }
        // Quello che è cambiato o è stato eliminato qui nel frattempo resta com'è.
        let now = dates()
        for version in plan.downloads
        where now[version.id] == snapshot[version.id]
            && versionDeletions[RemoteVersion.key(deck: version.deckID, version: version.id)] == nil
        {
            try write(version)
        }
        for version in plan.removals where now[version.id] == snapshot[version.id] { try remove(version) }
        for (deck, number) in plan.highest { remember(number, of: deck) }
        for (key, date) in deleted where versionDeletions[key] == date { versionDeletions[key] = nil }
        saveVersionDeletions()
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
