import Foundation
import Observation

/// L'insieme dei mazzi di un'installazione: li legge e li salva (un file per mazzo), ricorda quelli eliminati
/// e li allinea con la tabella. Lo usano sia l'app Mac sia quella per iPhone.
@MainActor @Observable
public final class DeckLibrary {
    public private(set) var decks: [Deck] = []
    /// Mazzi il cui file non si legge: la sincronizzazione non deve sovrascriverli.
    public private(set) var unreadable: Set<UUID> = []
    @ObservationIgnored public private(set) var deletions: [UUID: Date] = [:]
    public var errorMessage: String?
    /// Chiamato dopo ogni modifica salvata (per programmare la sincronizzazione).
    @ObservationIgnored public var didChange: (@MainActor () -> Void)?

    @ObservationIgnored private let storage: DeckStorage
    @ObservationIgnored private let folder: URL
    private var deletionsFile: URL { folder.appending(path: "deletions.json") }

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
        do { try storage.trash(deck) } catch {
            try FileManager.default.removeItem(at: storage.url(for: deck.id))
        }
        decks.removeAll { $0.id == deck.id }
    }

    // MARK: Copie di riserva

    /// Versioni precedenti e mazzi eliminati, dalla più recente.
    public func backups() -> [DeckBackup] { storage.backups() }

    public func recover(_ backup: DeckBackup) -> Deck {
        let deck = backup.recovered()
        insert(deck)
        return deck
    }

    // MARK: Sincronizzazione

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
        let remote = try await table.items(in: RemoteDeck.partition(user: user))
            + table.items(in: RemoteDeck.sharedPartition)
        // Fotografia presa dopo la lettura: quello che cambia da qui in poi resta com'è.
        let snapshot = Dictionary(decks.map { ($0.id, $0.updatedAt) }, uniquingKeysWith: { first, _ in first })
        let deleted = deletions
        let plan = try SyncPlan(local: decks, deletions: deleted, remote: remote, ignored: unreadable, user: user)
        for item in plan.uploads { try await table.put(item) }
        try apply(plan, snapshot: snapshot)
        for (id, date) in deleted where deletions[id] == date { deletions[id] = nil }
        saveDeletions()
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
