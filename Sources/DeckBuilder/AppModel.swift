import AppKit
import DeckCore
import Observation
import SwiftUI

enum SidebarItem: Hashable {
    case deck(UUID)
    case analytics
}

enum ActiveSheet: String, Identifiable {
    case importList, importPSO, recover, publish, sampleHand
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
    var selection: SidebarItem? {
        // Analytics parte dall'ultimo mazzo aperto; dal menu si può poi scegliere un altro.
        didSet {
            if case .deck(let id) = selection { analyticsDeckID = id }
            if selection != oldValue { isAdding = false }
        }
    }
    /// Si stanno aggiungendo carte al mazzo aperto: l'editor mostra la ricerca e il mazzo a destra.
    var isAdding = false
    /// Ultima voce aggiunta (`DeckEntry.id`), evidenziata nell'elenco del mazzo.
    var lastAdded: String?
    /// Cresce a ogni aggiunta, per tornare a mostrarla anche se è la stessa di prima.
    var additions = 0
    var sheet: ActiveSheet?
    /// Mazzo scelto nella sezione Analytics.
    var analyticsDeckID: UUID?
    /// Ultima carta passata sotto il mouse.
    var hoverSlug: String?
    /// Carta selezionata: finché c'è, l'anteprima resta su di lei.
    var pinnedSlug: String?
    /// `DeckEntry.id` della carta che si sta trascinando, per evidenziare solo le zone valide.
    @ObservationIgnored var draggingEntry: String?
    /// Tag da cui parte il trascinamento, nella vista per tag.
    @ObservationIgnored var draggingTag: String?
    /// Slug della carta mostrata nell'ispettore.
    var previewSlug: String? { pinnedSlug ?? hoverSlug }

    var accounts: [String] {
        didSet { UserDefaults.standard.set(accounts, forKey: "accounts") }
    }
    private(set) var imageFolder: URL?
    /// Account PSO collegati sul server (vedi PSOViews.swift).
    var psoAccounts: [PSOAccount] = []
    /// L'elenco degli account PSO è stato letto dal server (può essere vuoto).
    var psoLoaded = false

    // MARK: Stato della sincronizzazione (vedi CloudSync.swift)

    /// Utente IAM collegato; nil se la sincronizzazione non è configurata.
    var cloudUser: String? {
        didSet { if allowsCloud { UserDefaults.standard.set(cloudUser, forKey: "cloudUser") } }
    }
    var cloudError: String?
    var lastSync: Date?
    var isCloudSyncing = false
    /// Falso nelle istanze di prova (DECKBUILDER_DATA).
    let allowsCloud = ProcessInfo.processInfo.environment["DECKBUILDER_DATA"] == nil
    @ObservationIgnored var cloudAccount: CloudAccount?
    /// L'accesso è con Discord (altrimenti si usano ancora le vecchie chiavi AWS salvate).
    var usesDiscord = false {
        didSet { if allowsCloud { UserDefaults.standard.set(usesDiscord, forKey: "cloudDiscord") } }
    }
    /// La sessione Discord è scaduta o revocata: serve rifare l'accesso.
    var needsLogin = false
    @ObservationIgnored var pendingSync: Task<Void, Never>?
    /// Mazzi eliminati qui e non ancora comunicati alla tabella.
    @ObservationIgnored private(set) var deletions: [UUID: Date] = [:]
    /// Mazzi il cui file non si legge: la sincronizzazione non deve sovrascriverli.
    @ObservationIgnored private(set) var unreadableDecks: Set<UUID> = []
    private var deletionsFile: URL { dataFolder.appending(path: "deletions.json") }

    private let dataFolder: URL
    /// Immagini scaricate al primo bisogno, quando non ci sono nella cartella locale.
    let remoteImages: RemoteImageStore
    private let storage: DeckStorage
    private var cardsCache: URL { dataFolder.appending(path: "cards.json") }

    init() {
        // DECKBUILDER_DATA permette di provare l'app senza toccare i mazzi veri.
        dataFolder = ProcessInfo.processInfo.environment["DECKBUILDER_DATA"].map { URL(filePath: $0) }
            ?? URL.applicationSupportDirectory.appending(path: "DeckBuilder")
        storage = DeckStorage(folder: dataFolder.appending(path: "decks"))
        remoteImages = RemoteImageStore(folder: dataFolder.appending(path: "image-cache"))
        accounts = UserDefaults.standard.stringArray(forKey: "accounts") ?? []

        let loaded = storage.load()
        decks = loaded.decks
        if !loaded.unreadable.isEmpty {
            errorMessage = "Mazzi non leggibili (lasciati intatti): \(loaded.unreadable.joined(separator: ", "))"
        }
        selection = decks.first.map { .deck($0.id) }
        analyticsDeckID = decks.first?.id
        unreadableDecks = Set(loaded.unreadable.compactMap { UUID(uuidString: String($0.dropLast(5))) })
        if let data = try? Data(contentsOf: deletionsFile) {
            deletions = (try? JSONDecoder().decode([UUID: Date].self, from: data)) ?? [:]
        }
        if allowsCloud {
            cloudUser = UserDefaults.standard.string(forKey: "cloudUser")
            usesDiscord = UserDefaults.standard.bool(forKey: "cloudDiscord")
        }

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

    func startAdding() {
        guard selectedDeck != nil else { return }
        lastAdded = nil
        isAdding = true
    }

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
        copy.pso = nil
        copy.shared = nil
        insert(copy)
    }

    func trash(_ deck: Deck) {
        do {
            try remove(deck)
            deletions[deck.id] = .now
            saveDeletions()
            scheduleSync()
        } catch {
            errorMessage = "Impossibile spostare il mazzo nel Cestino: \(error.localizedDescription)"
        }
    }

    /// Versioni precedenti e mazzi eliminati, dalla più recente.
    func backups() -> [DeckBackup] { storage.backups() }

    func recover(_ backup: DeckBackup) { insert(backup.recovered()) }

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
                model.update(id, undo: undo) { $0 = .restoring(before, undoing: after, from: $0) }
            }
        }
    }

    private func remove(_ deck: Deck) throws {
        try storage.trash(deck)
        decks.removeAll { $0.id == deck.id }
        if selection == .deck(deck.id) { selection = decks.first.map { .deck($0.id) } }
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
        if selection == nil { selection = decks.first.map { .deck($0.id) } }
    }

    func forget(deletions done: [UUID: Date]) {
        for (id, date) in done where deletions[id] == date { deletions[id] = nil }
        saveDeletions()
    }

    private func saveDeletions() {
        do {
            try FileManager.default.createDirectory(at: dataFolder, withIntermediateDirectories: true)
            try JSONEncoder().encode(deletions).write(to: deletionsFile, options: .atomic)
        } catch {
            errorMessage = "Salvataggio non riuscito: \(error.localizedDescription)"
        }
    }

    private func persist(_ deck: Deck) {
        defer { scheduleSync() }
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
