import Foundation

/// Un file JSON per mazzo: leggibile, facile da salvare e sincronizzare.
public struct DeckStorage: Sendable {
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    private func url(for id: UUID) -> URL { folder.appending(path: "\(id.uuidString).json") }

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

    /// Sposta il mazzo nel Cestino, così è recuperabile.
    public func trash(_ deck: Deck) throws {
        try FileManager.default.trashItem(at: url(for: deck.id), resultingItemURL: nil)
    }
}
