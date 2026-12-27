import AppKit
import DeckCore
import Observation
import SwiftUI

enum SidebarItem: Hashable {
    case deck(UUID)
    case analytics
    case compare
    case games
}

enum ActiveSheet: String, Identifiable {
    case importList, importPSO, recover, publish, sampleHand, versions
    var id: String { rawValue }
}

@MainActor @Observable
final class AppModel {
    private(set) var catalog = CardCatalog()
    /// I mazzi: salvataggio, annullamento, eliminazioni e sincronizzazione sono in `DeckLibrary`, come su iPhone.
    let library: DeckLibrary
    var decks: [Deck] { library.decks }
    private(set) var images = ImageIndex()
    private(set) var isSyncing = false
    var syncMessage = ""
    private var ownError: String?
    var errorMessage: String? {
        get { ownError ?? library.errorMessage }
        set {
            ownError = newValue
            if newValue == nil { library.errorMessage = nil }
        }
    }
    var selection: SidebarItem? {
        // Analytics e Confronto partono dall'ultimo mazzo aperto; dal menu si può poi scegliere un altro.
        didSet {
            if case .deck(let id) = selection {
                analyticsDeckID = id
                comparison.deckID = id
            }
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
    /// Il mazzo da mettere in una cartella nuova, e quello di cui si rinomina la cartella (barra laterale e menu).
    var newFolderFor: Deck?
    var renamingFolderOf: Deck?
    var folderName = ""
    /// L'annullamento della finestra, per i comandi della barra dei menu.
    @ObservationIgnored weak var windowUndo: UndoManager?
    /// Mazzo scelto nella sezione Analytics.
    var analyticsDeckID: UUID?
    /// Il mazzo di cui la sezione Partite mostra le partite; nil per tutti.
    var gamesDeckID: UUID?
    /// Scelte della sezione Confronto.
    var comparison = Comparison()
    /// Ultima carta passata sotto il mouse.
    var hoverSlug: String?
    /// Carta selezionata: finché c'è, l'anteprima resta su di lei.
    var pinnedSlug: String?
    /// `DeckEntry.id` della carta che si sta trascinando, per evidenziare solo le zone valide.
    @ObservationIgnored var draggingEntry: String?
    /// Tag da cui parte il trascinamento, nella vista per tag.
    @ObservationIgnored var draggingTag: String?
    /// Il mazzo trascinato nella barra laterale.
    @ObservationIgnored var draggingDeck: UUID?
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
    /// Un accesso che aspetta la conferma: i mazzi di questo Mac sono di un altro utente.
    var accountSwitch: AccountSwitch?
    @ObservationIgnored var pendingSignIn: (account: CloudAccount, user: String, previous: DiscordSession?)?
    /// L'accesso è con Discord (altrimenti chi non l'ha fatto non sincronizza).
    var usesDiscord = false {
        didSet { if allowsCloud { UserDefaults.standard.set(usesDiscord, forKey: "cloudDiscord") } }
    }
    /// La sessione Discord è scaduta o revocata: serve rifare l'accesso.
    var needsLogin = false
    @ObservationIgnored var pendingSync: Task<Void, Never>?
    private let dataFolder: URL
    /// Immagini scaricate al primo bisogno, quando non ci sono nella cartella locale.
    let remoteImages: RemoteImageStore
    private var cardsCache: URL { dataFolder.appending(path: "cards.json") }

    init() {
        // DECKBUILDER_DATA permette di provare l'app senza toccare i mazzi veri.
        dataFolder = ProcessInfo.processInfo.environment["DECKBUILDER_DATA"].map { URL(filePath: $0) }
            ?? URL.applicationSupportDirectory.appending(path: "DeckBuilder")
        library = DeckLibrary(folder: dataFolder)
        remoteImages = RemoteImageStore(folder: dataFolder.appending(path: "image-cache"))
        accounts = UserDefaults.standard.stringArray(forKey: "accounts") ?? []

        selection = library.decks.first.map { .deck($0.id) }
        analyticsDeckID = library.decks.first?.id
        comparison.deckID = analyticsDeckID
        if allowsCloud {
            cloudUser = UserDefaults.standard.string(forKey: "cloudUser")
            usesDiscord = UserDefaults.standard.bool(forKey: "cloudDiscord")
        }

        library.didChange = { [weak self] in self?.scheduleSync() }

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

    func deck(_ id: UUID) -> Deck? { library.deck(id) }

    func startAdding() {
        guard selectedDeck != nil else { return }
        lastAdded = nil
        isAdding = true
    }

    func newDeck() { insert(Deck(name: "Nuovo mazzo")) }

    func insert(_ deck: Deck) {
        library.insert(deck)
        selection = .deck(deck.id)
    }

    func duplicate(_ deck: Deck) { selection = .deck(library.duplicate(deck).id) }

    func trash(_ deck: Deck) {
        library.trash(deck)
        fixSelection()
    }

    /// Versioni precedenti e mazzi eliminati, dalla più recente.
    func backups() -> [DeckBackup] { library.backups() }

    func showGames(of deck: UUID) {
        gamesDeckID = deck
        selection = .games
    }

    /// Apre Confronto fra due liste del mazzo: nil è quella attuale.
    func compare(_ deck: UUID, from: UUID?, to: UUID?) {
        comparison.compareVersions(of: deck, from: from, to: to)
        selection = .compare
    }

    func recover(_ backup: DeckBackup) { selection = .deck(library.recover(backup).id) }

    /// Unico punto di modifica di un mazzo: salva e registra l'annullamento.
    func update(_ id: UUID, undo: UndoManager?, _ change: (inout Deck) -> Void) {
        library.update(id, undo: undo, change)
    }

    /// Dopo un'eliminazione (anche arrivata da un altro dispositivo) la selezione passa a un mazzo che c'è.
    func fixSelection() {
        if case .deck(let id) = selection, deck(id) != nil { return }
        if selection == .analytics || selection == .compare || selection == .games { return }
        selection = decks.first.map { .deck($0.id) }
    }

    // MARK: Cartelle

    func askNewFolder(for deck: Deck) {
        folderName = ""
        newFolderFor = deck
    }

    func askRenameFolder(of deck: Deck) {
        folderName = deck.folder ?? ""
        renamingFolderOf = deck
    }

    func setFolder(_ name: String?, of decks: [Deck], undo: UndoManager?) {
        for deck in decks { update(deck.id, undo: undo) { $0.setFolder(name) } }
    }

    func dissolveFolder(of deck: Deck, undo: UndoManager?) {
        setFolder(nil, of: AvatarGroup.folderMates(of: deck, among: decks), undo: undo)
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
