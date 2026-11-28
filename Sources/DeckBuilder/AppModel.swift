import AppKit
import DeckCore
import Observation
import SwiftUI

enum SidebarItem: Hashable {
    case deck(UUID)
    case analytics
}

enum ActiveSheet: String, Identifiable {
    case addCards, importList, publish, sampleHand
    var id: String { rawValue }
}

@MainActor @Observable
final class AppModel {
    private(set) var catalog = CardCatalog()
    private(set) var decks: [Deck] = []
    private(set) var images = ImageIndex()
    private(set) var isSyncing = false
    var syncMessage = ""
    var errorMessage: String?
    var selection: SidebarItem?
    var sheet: ActiveSheet?
    /// Mazzo scelto nella sezione Analytics.
    var analyticsDeckID: UUID?
    /// Ultima carta passata sotto il mouse.
    var hoverSlug: String?
    /// Carta selezionata: finché c'è, l'anteprima resta su di lei.
    var pinnedSlug: String?
    /// `DeckEntry.id` della carta che si sta trascinando, per evidenziare solo le zone valide.
    @ObservationIgnored var draggingEntry: String?
    /// Slug della carta mostrata nell'ispettore.
    var previewSlug: String? { pinnedSlug ?? hoverSlug }

    var accounts: [String] {
        didSet { UserDefaults.standard.set(accounts, forKey: "accounts") }
    }
    private(set) var imageFolder: URL?

    private let dataFolder: URL
    private let storage: DeckStorage
    private var cardsCache: URL { dataFolder.appending(path: "cards.json") }

    init() {
        // DECKBUILDER_DATA permette di provare l'app senza toccare i mazzi veri.
        dataFolder = ProcessInfo.processInfo.environment["DECKBUILDER_DATA"].map { URL(filePath: $0) }
            ?? URL.applicationSupportDirectory.appending(path: "DeckBuilder")
        storage = DeckStorage(folder: dataFolder.appending(path: "decks"))
        accounts = UserDefaults.standard.stringArray(forKey: "accounts") ?? []

        let loaded = storage.load()
        decks = loaded.decks
        if !loaded.unreadable.isEmpty {
            errorMessage = "Mazzi non leggibili (lasciati intatti): \(loaded.unreadable.joined(separator: ", "))"
        }
        selection = decks.first.map { .deck($0.id) }

        // La cartella scelta nelle Impostazioni, altrimenti quella predefinita nei dati dell'app.
        if let path = UserDefaults.standard.string(forKey: "imageFolder") {
            setImageFolder(URL(filePath: path))
        } else {
            imageFolder = dataFolder.appending(path: "images")
            images = ImageIndex(folder: dataFolder.appending(path: "images"))
        }
        if let data = try? Data(contentsOf: cardsCache), let cached = try? CardCatalog.decode(data) {
            catalog = cached
        }
        let age = (try? cardsCache.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate.map { Date.now.timeIntervalSince($0) }
        if catalog.cards.isEmpty || (age ?? .infinity) > 7 * 86_400 {
            Task { await syncCards() }
        }
    }

    // MARK: Carte e immagini

    func syncCards() async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let (data, response) = try await URLSession.shared.data(from: CardCatalog.endpoint)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let fresh = try CardCatalog.decode(data)
            guard !fresh.cards.isEmpty else { throw URLError(.zeroByteResource) }
            try FileManager.default.createDirectory(at: dataFolder, withIntermediateDirectories: true)
            try data.write(to: cardsCache, options: .atomic)
            catalog = fresh
            syncMessage = "\(fresh.cards.count) carte aggiornate."
        } catch {
            syncMessage = "Aggiornamento non riuscito: \(error.localizedDescription)"
            if catalog.cards.isEmpty { errorMessage = syncMessage }
        }
    }

    func setImageFolder(_ folder: URL) {
        imageFolder = folder
        UserDefaults.standard.set(folder.path(percentEncoded: false), forKey: "imageFolder")
        images = ImageIndex(folder: folder)
    }

    func chooseImageFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Scegli la cartella con le immagini scaricate dal Drive di Sorcery"
        if panel.runModal() == .OK, let url = panel.url { setImageFolder(url) }
    }

    // MARK: Mazzi

    var selectedDeck: Deck? {
        guard case .deck(let id) = selection else { return nil }
        return deck(id)
    }

    func deck(_ id: UUID) -> Deck? { decks.first { $0.id == id } }

    func newDeck() { insert(Deck(name: "Nuovo mazzo")) }

    func insert(_ deck: Deck) {
        decks.append(deck)
        persist(deck)
        selection = .deck(deck.id)
    }

    func duplicate(_ deck: Deck) {
        var copy = deck
        copy.id = UUID()
        copy.name += " (copia)"
        copy.published = [:]
        insert(copy)
    }

    func trash(_ deck: Deck) {
        do {
            try storage.trash(deck)
            decks.removeAll { $0.id == deck.id }
            if selection == .deck(deck.id) { selection = decks.first.map { .deck($0.id) } }
        } catch {
            errorMessage = "Impossibile spostare il mazzo nel Cestino: \(error.localizedDescription)"
        }
    }

    /// Unico punto di modifica di un mazzo: salva e registra l'annullamento.
    func update(_ id: UUID, undo: UndoManager?, _ change: (inout Deck) -> Void) {
        guard let index = decks.firstIndex(where: { $0.id == id }) else { return }
        let before = decks[index]
        var after = before
        change(&after)
        guard after != before else { return }
        after.updatedAt = .now
        decks[index] = after
        persist(after)
        undo?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                model.update(id, undo: undo) { $0 = before }
            }
        }
    }

    private func persist(_ deck: Deck) {
        do { try storage.save(deck) } catch {
            errorMessage = "Salvataggio non riuscito: \(error.localizedDescription)"
        }
    }

    // MARK: Esportazione

    func copySelectedList() {
        if let deck = selectedDeck { copyList(of: deck) }
    }

    func copyList(of deck: Deck) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Decklist.export(deck, catalog: catalog), forType: .string)
    }
}
