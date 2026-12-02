import DeckCore
import Foundation
import Observation
import Security
import SwiftUI

/// Lo stato dell'app: mazzi (in `DeckLibrary`), catalogo delle carte, immagini e sincronizzazione.
@MainActor @Observable
final class PhoneModel {
    let library: DeckLibrary
    let remoteImages: RemoteImageStore
    private(set) var catalog = CardCatalog()
    private(set) var isLoadingCards = false
    var cardsMessage = ""

    // Sincronizzazione con la tabella (stessa dell'app Mac)
    var cloudUser: String? {
        didSet { if allowsCloud { UserDefaults.standard.set(cloudUser, forKey: "cloudUser") } }
    }
    var cloudError: String?
    var lastSync: Date?
    private(set) var isSyncing = false
    /// Falso nelle istanze di prova (PHONE_DATA): non toccano mai la tabella vera.
    let allowsCloud = ProcessInfo.processInfo.environment["PHONE_DATA"] == nil

    @ObservationIgnored private var credentials: AWSCredentials?
    @ObservationIgnored private var pendingSync: Task<Void, Never>?
    private let folder: URL
    private var cardsCache: URL { folder.appending(path: "cards.json") }

    init() {
        folder = ProcessInfo.processInfo.environment["PHONE_DATA"].map { URL(filePath: $0) }
            ?? URL.applicationSupportDirectory.appending(path: "DeckBuilder")
        library = DeckLibrary(folder: folder)
        remoteImages = RemoteImageStore(folder: folder.appending(path: "image-cache"))
        if allowsCloud { cloudUser = UserDefaults.standard.string(forKey: "cloudUser") }
        library.didChange = { [weak self] in self?.scheduleSync() }

        if let data = try? Data(contentsOf: cardsCache), let cached = try? CardCatalog.decode(data) {
            catalog = cached
        }
        let age = (try? cardsCache.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate.map { Date.now.timeIntervalSince($0) }
        if catalog.cards.isEmpty || (age ?? .infinity) > 7 * 86_400 {
            Task { await syncCards() }
        }
    }

    // MARK: Carte

    func syncCards() async {
        guard !isLoadingCards else { return }
        isLoadingCards = true
        defer { isLoadingCards = false }
        do {
            let (data, response) = try await URLSession.shared.data(from: CardCatalog.endpoint)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let fresh = try CardCatalog.decode(data)
            guard !fresh.cards.isEmpty else { throw URLError(.zeroByteResource) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: cardsCache, options: .atomic)
            catalog = fresh
            cardsMessage = "\(fresh.cards.count) carte aggiornate."
        } catch {
            cardsMessage = "Aggiornamento non riuscito: \(error.localizedDescription)"
        }
    }

    // MARK: Sincronizzazione

    /// Verifica le chiavi, le salva nel Portachiavi e fa il primo allineamento.
    func connect(accessKeyID: String, secretAccessKey: String) async throws {
        let keys = AWSCredentials(
            accessKeyID: accessKeyID.trimmingCharacters(in: .whitespacesAndNewlines),
            secretAccessKey: secretAccessKey.trimmingCharacters(in: .whitespacesAndNewlines))
        let table = DeckTable(credentials: keys)
        let user = try await table.userName()
        // La lettura conferma che l'utente ha accesso alla tabella.
        _ = try await table.items(in: RemoteDeck.partition(user: user))
        try Keychain.save(keys)
        credentials = keys
        cloudUser = user
        await sync()
    }

    func disconnect() {
        Keychain.delete()
        credentials = nil
        cloudUser = nil
        cloudError = nil
        lastSync = nil
    }

    /// Dopo una modifica aspetta qualche secondo, per non scrivere a ogni tocco.
    func scheduleSync() {
        guard cloudUser != nil else { return }
        pendingSync?.cancel()
        pendingSync = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { Task { await sync() } }
        }
    }

    func sync() async {
        guard allowsCloud, let user = cloudUser else { return }
        guard !isSyncing else { return scheduleSync() }
        guard let keys = credentials ?? Keychain.load() else {
            cloudError = "Chiavi AWS non trovate nel Portachiavi: ricollega l'account."
            return
        }
        credentials = keys
        isSyncing = true
        defer { isSyncing = false }
        do {
            try await library.sync(table: DeckTable(credentials: keys), user: user)
            lastSync = .now
            cloudError = nil
        } catch {
            cloudError = error.localizedDescription
        }
    }

    // MARK: Mazzi

    func newDeck() -> Deck {
        let deck = Deck(name: "Nuovo mazzo")
        library.insert(deck)
        return deck
    }
}

/// Le chiavi AWS stanno solo nel Portachiavi di questo iPhone.
enum Keychain {
    private static let item = (service: "local.deckbuilder.aws", account: "credentials")

    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: item.service,
            kSecAttrAccount as String: item.account,
        ]
    }

    static func load() -> AWSCredentials? {
        var search = query
        search[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data
        else { return nil }
        return try? JSONDecoder().decode(AWSCredentials.self, from: data)
    }

    static func save(_ credentials: AWSCredentials) throws {
        delete()
        var new = query
        new[kSecValueData as String] = try JSONEncoder().encode(credentials)
        // Solo su questo dispositivo e solo dopo il primo sblocco.
        new[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(new as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    static func delete() { SecItemDelete(query as CFDictionary) }
}
