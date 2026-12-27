import Foundation

/// Una versione precedente di un mazzo, messa da parte prima di perderla.
public struct DeckBackup: Codable, Identifiable, Sendable {
    public enum Reason: String, Codable, Sendable {
        /// Sostituita da una versione più recente arrivata con la sincronizzazione.
        case replaced
        /// Il mazzo è stato eliminato, qui o altrove.
        case deleted
    }

    public var savedAt: Date
    public var reason: Reason
    public var deck: Deck

    public var id: String { "\(deck.id.uuidString)/\(savedAt.timeIntervalSince1970)" }

    /// Il mazzo da reinserire: una copia personale con identità nuova, così la sincronizzazione non la elimina
    /// di nuovo e non tocca l'originale.
    public func recovered() -> Deck {
        var copy = deck
        copy.id = UUID()
        copy.name += " (recuperato)"
        copy.published = [:]
        copy.pso = nil
        copy.shared = nil
        copy.updatedAt = .now
        return copy
    }
}

/// Un file JSON per mazzo: leggibile, facile da salvare e sincronizzare.
public struct DeckStorage: Sendable {
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    public func url(for id: UUID) -> URL { folder.appending(path: "\(id.uuidString).json") }

    /// `unreadable` elenca i file che non si riescono a leggere; non vengono toccati.
    public func load() -> (decks: [Deck], unreadable: [String]) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var decks: [Deck] = []
        var unreadable: [String] = []
        for file in files where file.pathExtension == "json" {
            do {
                decks.append(try JSONDecoder().decode(Deck.self, from: Data(contentsOf: file)))
            } catch {
                unreadable.append(file.lastPathComponent)
            }
        }
        return (decks.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, unreadable)
    }

    public func save(_ deck: Deck) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(deck).write(to: url(for: deck.id), options: .atomic)
    }

    /// Sposta il mazzo nel Cestino, così è recuperabile; ne resta anche una copia di riserva.
    public func trash(_ deck: Deck) throws {
        // Con il Cestino la copia di riserva è solo una seconda rete: non deve impedire l'eliminazione.
        let backedUp = (try? backup(deck, reason: .deleted)) != nil
        do {
            try FileManager.default.trashItem(at: url(for: deck.id), resultingItemURL: nil)
        } catch {
            // Senza Cestino (iPhone) l'eliminazione è definitiva: solo se la copia di riserva è al sicuro.
            guard backedUp else { throw error }
            try FileManager.default.removeItem(at: url(for: deck.id))
        }
    }

    // MARK: Versioni

    /// Accanto alla cartella dei mazzi, non dentro: `load` legge tutti i `.json` di quella.
    public var versionFolder: URL { folder.deletingLastPathComponent().appending(path: "deck-versions") }

    private func versionURL(_ version: DeckVersion) -> URL {
        versionFolder.appending(path: version.deckID.uuidString).appending(path: "\(version.id.uuidString).json")
    }

    /// Tutte le versioni leggibili, per mazzo. I mazzi con un file illeggibile sono in `unreadable`: la
    /// sincronizzazione non li tocca.
    public func loadVersions() -> (versions: [UUID: [DeckVersion]], unreadable: Set<UUID>) {
        var versions: [UUID: [DeckVersion]] = [:]
        var unreadable: Set<UUID> = []
        for folder in files(in: versionFolder) {
            guard let deckID = UUID(uuidString: folder.lastPathComponent) else { continue }
            for file in files(in: folder) where file.pathExtension == "json" {
                if let value = try? JSONDecoder().decode(DeckVersion.self, from: Data(contentsOf: file)),
                    value.deckID == deckID
                {
                    versions[deckID, default: []].append(value)
                } else {
                    unreadable.insert(deckID)
                }
            }
        }
        return (versions.mapValues(\.newestFirst), unreadable)
    }

    public func save(_ version: DeckVersion) throws {
        let url = versionURL(version)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(version).write(to: url, options: .atomic)
    }

    public func delete(_ version: DeckVersion) throws {
        try FileManager.default.removeItem(at: versionURL(version))
    }

    // MARK: Partite

    public var gameFolder: URL { folder.deletingLastPathComponent().appending(path: "deck-games") }

    private func gameURL(_ game: Game) -> URL {
        gameFolder.appending(path: game.deckID.uuidString).appending(path: "\(game.id.uuidString).json")
    }

    /// Le partite leggibili; i mazzi con un file illeggibile sono in `unreadable`.
    public func loadGames() -> (games: [Game], unreadable: Set<UUID>) {
        var games: [Game] = []
        var unreadable: Set<UUID> = []
        for folder in files(in: gameFolder) {
            guard let deckID = UUID(uuidString: folder.lastPathComponent) else { continue }
            for file in files(in: folder) where file.pathExtension == "json" {
                if let value = try? JSONDecoder().decode(Game.self, from: Data(contentsOf: file)),
                    value.deckID == deckID
                {
                    games.append(value)
                } else {
                    unreadable.insert(deckID)
                }
            }
        }
        return (games, unreadable)
    }

    public func save(_ game: Game) throws {
        let url = gameURL(game)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(game).write(to: url, options: .atomic)
    }

    public func delete(_ game: Game) throws {
        try FileManager.default.removeItem(at: gameURL(game))
    }

    // MARK: Copie di riserva

    /// Versioni tenute per ciascun mazzo.
    public static let backupsPerDeck = 10

    public var backupFolder: URL {
        folder.deletingLastPathComponent().appending(path: folder.lastPathComponent + "-backups")
    }

    /// Mette da parte `old` se `new` ne cambia il contenuto (non per le sole date o i caricamenti).
    public func backup(_ old: Deck, ifReplacedBy new: Deck) throws {
        let same = old.name == new.name && old.notes == new.notes && old.entries == new.entries
            && old.tags == new.tags && old.cardTags == new.cardTags
        if !same { try backup(old, reason: .replaced) }
    }

    public func backup(_ deck: Deck, reason: DeckBackup.Reason, at date: Date = .now) throws {
        let folder = backupFolder.appending(path: deck.id.uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(DeckBackup(savedAt: date, reason: reason, deck: deck))
        // Millisecondi con zeri davanti: l'ordine dei nomi è quello del tempo. Due copie nello stesso millisecondo
        // non si sovrascrivono: la seconda prende il millisecondo dopo.
        var millis = Int64(date.timeIntervalSince1970 * 1000)
        while FileManager.default.fileExists(atPath: folder.appending(path: String(format: "%015lld.json", millis)).path) {
            millis += 1
        }
        try data.write(to: folder.appending(path: String(format: "%015lld.json", millis)), options: .atomic)
        for old in files(in: folder).dropFirst(Self.backupsPerDeck) { try FileManager.default.removeItem(at: old) }
    }

    /// Tutte le copie di riserva, dalla più recente.
    public func backups() -> [DeckBackup] {
        files(in: backupFolder)
            .flatMap(files(in:))
            .compactMap { try? JSONDecoder().decode(DeckBackup.self, from: Data(contentsOf: $0)) }
            .sorted { $0.savedAt > $1.savedAt }
    }

    private func files(in folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}
