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
    let prices: PriceCache
    /// Il catalogo e il listino di Cardmarket scaricati.
    let cardmarketFolder: URL
    let cardTraderFolder: URL
    private(set) var catalog = CardCatalog()
    private(set) var isLoadingCards = false
    var cardsMessage = ""

    /// Accesso, cambio di utente e sincronizzazione (in `DeckCore`, come sul Mac).
    let cloud: CloudSession
    private let folder: URL
    private var cardsCache: URL { folder.appending(path: "cards.json") }

    init() {
        folder = ProcessInfo.processInfo.environment["PHONE_DATA"].map { URL(filePath: $0) }
            ?? URL.applicationSupportDirectory.appending(path: "DeckBuilder")
        library = DeckLibrary(folder: folder)
        library.log.started()
        // Le istanze di prova (PHONE_DATA) non toccano mai la tabella vera.
        cloud = CloudSession(
            library: library, store: KeychainStore(),
            isEnabled: ProcessInfo.processInfo.environment["PHONE_DATA"] == nil)
        remoteImages = RemoteImageStore(folder: folder.appending(path: "image-cache"))
        prices = PriceCache(folder: folder.appending(path: "price-cache"))
        cardmarketFolder = folder.appending(path: "price-cache/cardmarket")
        cardTraderFolder = folder.appending(path: "price-cache/cardtrader")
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
            library.log.succeeded("Carte")
            cardsMessage = "\(fresh.cards.count) carte aggiornate."
        } catch {
            cardsMessage = "Aggiornamento non riuscito: \(error.localizedDescription)"
            library.log.failed("Carte", error)
        }
    }

    // MARK: CardTrader

    /// Perché i prezzi di CardTrader non si possono chiedere, oppure nil. Passano dal nostro server, che riconosce
    /// chi chiede dall'accesso Discord.
    var cardTraderUnavailable: String? {
        if CardTraderConfig.standard.server == nil { return "Il server per CardTrader non è ancora configurato." }
        return cloud.usesDiscord ? nil : "Per i prezzi accedi con Discord nelle Impostazioni."
    }

    func cardTrader() -> CardTrader? {
        guard cardTraderUnavailable == nil, let server = CardTraderConfig.standard.server else { return nil }
        return CardTrader(server: server, folder: cardTraderFolder) { [cloud] renew in
            try await cloud.accessToken(renew: renew)
        }
    }

    // MARK: Mazzi

    func newDeck() -> Deck {
        let deck = Deck(name: "Nuovo mazzo")
        library.insert(deck)
        return deck
    }
}

/// La sessione Discord sta solo nel Portachiavi di questo iPhone.
enum Keychain {
    private static let discord = (service: "local.deckbuilder.discord", account: "session")

    static func loadDiscord() -> DiscordSession? {
        read(discord).flatMap { try? JSONDecoder().decode(DiscordSession.self, from: $0) }
    }

    /// Aggiorna la voce se c'è, altrimenti la aggiunge: mai «cancella e poi aggiungi», che se fallisce a metà
    /// perde la sessione (il token di rinnovo di Discord cambia a ogni uso, quello vecchio non vale più).
    static func saveDiscord(_ session: DiscordSession) throws {
        let data = try JSONEncoder().encode(session)
        // Solo su questo dispositivo e solo dopo il primo sblocco.
        let accessible = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        var status = SecItemUpdate(
            query(discord) as CFDictionary,
            [kSecValueData as String: data, kSecAttrAccessible as String: accessible] as CFDictionary)
        if status == errSecItemNotFound {
            var new = query(discord)
            new[kSecValueData as String] = data
            new[kSecAttrAccessible as String] = accessible
            status = SecItemAdd(new as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    static func deleteDiscord() { remove(discord) }

    private static func query(_ item: (service: String, account: String)) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: item.service,
            kSecAttrAccount as String: item.account,
        ]
    }

    private static func read(_ item: (service: String, account: String)) -> Data? {
        var search = query(item)
        search[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    private static func remove(_ item: (service: String, account: String)) {
        SecItemDelete(query(item) as CFDictionary)
    }
}

struct KeychainStore: DiscordSessionStore {
    func load() -> DiscordSession? { Keychain.loadDiscord() }
    func save(_ session: DiscordSession) throws { try Keychain.saveDiscord(session) }
    func delete() { Keychain.deleteDiscord() }
}
