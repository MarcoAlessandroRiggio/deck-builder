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

    // Sincronizzazione con la tabella (stessa dell'app Mac)
    var cloudUser: String? {
        didSet { if allowsCloud { UserDefaults.standard.set(cloudUser, forKey: "cloudUser") } }
    }
    var cloudError: String?
    var lastSync: Date?
    private(set) var isSyncing = false
    /// Falso nelle istanze di prova (PHONE_DATA): non toccano mai la tabella vera.
    let allowsCloud = ProcessInfo.processInfo.environment["PHONE_DATA"] == nil

    @ObservationIgnored private var account: CloudAccount?
    /// Un accesso che aspetta la conferma: i mazzi di questo iPhone sono di un altro utente.
    var accountSwitch: AccountSwitch?
    @ObservationIgnored private var pendingSignIn: (account: CloudAccount, user: String, previous: DiscordSession?)?
    /// L'accesso è con Discord (altrimenti si usano ancora le vecchie chiavi AWS salvate).
    var usesDiscord = false {
        didSet { if allowsCloud { UserDefaults.standard.set(usesDiscord, forKey: "cloudDiscord") } }
    }
    /// La sessione Discord è scaduta o revocata: serve rifare l'accesso.
    var needsLogin = false
    @ObservationIgnored private var pendingSync: Task<Void, Never>?
    private let folder: URL
    private var cardsCache: URL { folder.appending(path: "cards.json") }

    init() {
        folder = ProcessInfo.processInfo.environment["PHONE_DATA"].map { URL(filePath: $0) }
            ?? URL.applicationSupportDirectory.appending(path: "DeckBuilder")
        library = DeckLibrary(folder: folder)
        remoteImages = RemoteImageStore(folder: folder.appending(path: "image-cache"))
        prices = PriceCache(folder: folder.appending(path: "price-cache"))
        cardmarketFolder = folder.appending(path: "price-cache/cardmarket")
        cardTraderFolder = folder.appending(path: "price-cache/cardtrader")
        if allowsCloud {
            cloudUser = UserDefaults.standard.string(forKey: "cloudUser")
            usesDiscord = UserDefaults.standard.bool(forKey: "cloudDiscord")
        }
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

    /// Completa l'accesso con Discord, controlla di poter leggere i propri mazzi e fa il primo allineamento.
    /// Se i mazzi di questo iPhone sono di un altro utente, si ferma e chiede conferma (`accountSwitch`).
    func signIn(_ authorization: DiscordAuthorization, callback: URL) async throws {
        let session = try await DiscordClient().signIn(authorization, callback: callback)
        // Se l'accesso nuovo non riesce, la sessione che c'era (ancora valida) non va persa.
        let previous = Keychain.loadDiscord()
        try Keychain.saveDiscord(session)
        let signedIn = CloudAccount(session: session) { try Keychain.saveDiscord($0) }
        let user: String
        do {
            let lease = try await signedIn.lease()
            _ = try await DeckTable(credentials: lease.credentials)
                .items(in: RemoteDeck.partition(user: lease.user))
            user = lease.user
        } catch {
            if let previous { try? Keychain.saveDiscord(previous) } else { Keychain.deleteDiscord() }
            throw error
        }
        if case .confirm(let before) = SyncOwner.decision(
            saved: library.syncOwner, signingIn: user, hasDecks: !library.decks.isEmpty)
        {
            pendingSignIn = (signedIn, user, previous)
            accountSwitch = AccountSwitch(previous: before, new: user)
            return
        }
        await finishSignIn(signedIn, user: user)
    }

    /// La persona ha confermato: i mazzi di questo iPhone passano al nuovo utente.
    func confirmAccountSwitch() async {
        guard let pending = pendingSignIn else { return }
        pendingSignIn = nil
        accountSwitch = nil
        library.adoptOwner(pending.user)
        await finishSignIn(pending.account, user: pending.user)
    }

    /// La persona ha annullato: resta l'accesso di prima, se c'era.
    func cancelAccountSwitch() {
        if let pending = pendingSignIn {
            if let previous = pending.previous { try? Keychain.saveDiscord(previous) } else { Keychain.deleteDiscord() }
        }
        pendingSignIn = nil
        accountSwitch = nil
    }

    private func finishSignIn(_ signedIn: CloudAccount, user: String) async {
        account = signedIn
        cloudUser = user
        // Da qui le chiavi AWS non servono più.
        Keychain.delete()
        usesDiscord = true
        needsLogin = false
        cloudError = nil
        await sync()
    }

    /// Toglie l'accesso da questo iPhone. Non revoca il token: la revoca scollegherebbe anche gli altri dispositivi.
    func disconnect() {
        Keychain.delete()
        Keychain.deleteDiscord()
        account = nil
        usesDiscord = false
        needsLogin = false
        cloudUser = nil
        cloudError = nil
        lastSync = nil
    }

    private func currentCredentials() async throws -> AWSCredentials {
        if let account { return try await account.lease().credentials }
        if let session = Keychain.loadDiscord() {
            let restored = CloudAccount(session: session) { try Keychain.saveDiscord($0) }
            account = restored
            return try await restored.lease().credentials
        }
        // Chi non ha ancora fatto l'accesso con Discord continua con le chiavi salvate.
        if let keys = Keychain.load() { return keys }
        throw DiscordError.loginAgain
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
        isSyncing = true
        defer { isSyncing = false }
        do {
            let table = DeckTable(credentials: try await currentCredentials())
            try await library.sync(table: table, user: user)
            // Scollegato mentre si sincronizzava: l'esito non riguarda più nessun account.
            guard cloudUser == user else { return }
            lastSync = .now
            cloudError = nil
            needsLogin = false
        } catch {
            guard cloudUser == user else { return }
            if error as? DiscordError == .loginAgain {
                needsLogin = true
                account = nil
            }
            cloudError = error.localizedDescription
        }
    }

    // MARK: CardTrader

    /// Perché i prezzi di CardTrader non si possono chiedere, oppure nil. Passano dal nostro server, che riconosce
    /// chi chiede dall'accesso Discord.
    var cardTraderUnavailable: String? {
        if CardTraderConfig.standard.server == nil { return "Il server per CardTrader non è ancora configurato." }
        return usesDiscord ? nil : "Per i prezzi accedi con Discord nelle Impostazioni."
    }

    func cardTrader() -> CardTrader? {
        guard cardTraderUnavailable == nil, let server = CardTraderConfig.standard.server else { return nil }
        return CardTrader(server: server, folder: cardTraderFolder) { [weak self] renew in
            guard let self else { throw CancellationError() }
            return try await self.discordToken(renew: renew)
        }
    }

    private func discordToken(renew: Bool) async throws -> String {
        if account == nil, let session = Keychain.loadDiscord() {
            account = CloudAccount(session: session) { try Keychain.saveDiscord($0) }
        }
        guard let account else { throw DiscordError.loginAgain }
        return try await account.accessToken(renew: renew)
    }

    // MARK: Mazzi

    func newDeck() -> Deck {
        let deck = Deck(name: "Nuovo mazzo")
        library.insert(deck)
        return deck
    }
}

/// La sessione Discord (o le vecchie chiavi AWS) sta solo nel Portachiavi di questo iPhone.
enum Keychain {
    private static let aws = (service: "local.deckbuilder.aws", account: "credentials")
    private static let discord = (service: "local.deckbuilder.discord", account: "session")

    static func load() -> AWSCredentials? {
        read(aws).flatMap { try? JSONDecoder().decode(AWSCredentials.self, from: $0) }
    }

    static func delete() { remove(aws) }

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
