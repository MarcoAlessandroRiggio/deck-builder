import Foundation

/// Tutti i mazzi di un'installazione, con le versioni salvate, in un solo file: una copia da tenere altrove.
public struct DeckArchive: Codable, Sendable {
    public static let currentFormat = 1

    public var format: Int
    public var exportedAt: Date?
    public var decks: [Deck]
    public var versions: [DeckVersion]
    /// Mazzi e versioni che questa app non sa leggere: li ha scritti una più recente, o il file è rovinato.
    public private(set) var unreadable = 0

    private enum CodingKeys: String, CodingKey { case format, exportedAt, decks, versions }

    /// Un elemento illeggibile non deve far perdere gli altri.
    private struct Lenient<Value: Decodable>: Decodable {
        var value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }

    public init(decks: [Deck], versions: [DeckVersion], at date: Date = .now) {
        format = Self.currentFormat
        exportedAt = date
        self.decks = decks
        self.versions = versions
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        format = try values.decode(Int.self, forKey: .format)
        exportedAt = try? values.decode(Date.self, forKey: .exportedAt)
        let decks = try values.decode([Lenient<Deck>].self, forKey: .decks)
        let versions = try values.decodeIfPresent([Lenient<DeckVersion>].self, forKey: .versions) ?? []
        self.decks = decks.compactMap(\.value)
        self.versions = versions.compactMap(\.value)
        unreadable = decks.count - self.decks.count + versions.count - self.versions.count
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    public static func read(_ data: Data) throws -> DeckArchive {
        guard let archive = try? JSONDecoder().decode(DeckArchive.self, from: data) else { throw ArchiveError.notAnArchive }
        guard archive.format <= currentFormat else { throw ArchiveError.newer }
        return archive
    }

    public static func fileName(at date: Date = .now, timeZone: TimeZone = .current) -> String {
        "Mazzi Deck Builder \(date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())).json"
    }
}

public enum ArchiveError: LocalizedError, Equatable, Sendable {
    case notAnArchive
    case newer

    public var errorDescription: String? {
        switch self {
        case .notAnArchive: "Questo file non è un archivio di mazzi del Deck Builder."
        case .newer: "Questo archivio viene da una versione più recente dell’app: aggiornala e riprova."
        }
    }
}

/// Com'è andato un ripristino.
public struct ArchiveRestore: Equatable, Sendable {
    /// I nomi dei mazzi aggiunti.
    public var added: [String] = []
    /// Quanti c'erano già, uguali.
    public var present = 0
    public var unreadable = 0

    public var summary: String {
        var parts = [added.count == 1 ? "1 mazzo ripristinato." : "\(added.count) mazzi ripristinati."]
        if present > 0 { parts.append(present == 1 ? "1 c’era già, uguale." : "\(present) c’erano già, uguali.") }
        if unreadable > 0 {
            parts.append(
                (unreadable == 1 ? "1 elemento non si legge" : "\(unreadable) elementi non si leggono")
                    + ": forse serve una versione più recente dell’app.")
        }
        return parts.joined(separator: " ")
    }
}

extension DeckLibrary {
    /// I mazzi con un file illeggibile (`unreadable`) non ci sono.
    public func archive(at date: Date = .now) -> DeckArchive {
        DeckArchive(decks: decks, versions: decks.flatMap { versions(of: $0.id) }, at: date)
    }

    /// Aggiunge i mazzi dell'archivio che non ci sono già. Non tocca quelli presenti: ognuno entra come mazzo personale
    /// con un'identità nuova, perché con la sua potrebbe essere eliminato di nuovo dalla sincronizzazione, o togliere agli
    /// altri un mazzo condiviso.
    public func restore(_ archive: DeckArchive) -> ArchiveRestore {
        var result = ArchiveRestore(unreadable: archive.unreadable)
        let versions = Dictionary(grouping: archive.versions, by: \.deckID)
        for original in archive.decks {
            var deck = original.personalCopy()
            let renamed = original.name + " (ripristinato)"
            // Anche già ripristinato una volta, con l'altro nome.
            if decks.contains(where: { $0.hasSameContent(as: original) && [original.name, renamed].contains($0.name) }) {
                result.present += 1
                continue
            }
            if decks.contains(where: { $0.name == original.name }) { deck.name = renamed }
            insert(deck)
            copy(versions[original.id] ?? [], to: deck.id)
            result.added.append(deck.name)
        }
        return result
    }
}
