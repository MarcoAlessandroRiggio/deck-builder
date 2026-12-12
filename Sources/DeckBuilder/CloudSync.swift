import AuthenticationServices
import DeckCore
import Foundation
import Security
import SwiftUI

/// La sessione Discord (o le vecchie chiavi AWS) e il token degli aggiornamenti stanno solo nel Portachiavi.
enum Keychain {
    private static let aws = (service: "local.deckbuilder.aws", account: "credentials")
    private static let discord = (service: "local.deckbuilder.discord", account: "session")
    private static let updates = (service: "local.deckbuilder.updates", account: "github-token")

    static func load() -> AWSCredentials? {
        read(aws).flatMap { try? JSONDecoder().decode(AWSCredentials.self, from: $0) }
    }

    static func delete() { remove(aws) }

    static func loadDiscord() -> DiscordSession? {
        read(discord).flatMap { try? JSONDecoder().decode(DiscordSession.self, from: $0) }
    }

    static func saveDiscord(_ session: DiscordSession) throws {
        try write(JSONEncoder().encode(session), to: discord)
    }

    static func deleteDiscord() { remove(discord) }

    static func loadUpdateToken() -> String? { read(updates).flatMap { String(data: $0, encoding: .utf8) } }
    static func saveUpdateToken(_ token: String) throws { try write(Data(token.utf8), to: updates) }
    static func deleteUpdateToken() { remove(updates) }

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

    private static func write(_ data: Data, to item: (service: String, account: String)) throws {
        remove(item)
        var new = query(item)
        new[kSecValueData as String] = data
        let status = SecItemAdd(new as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    private static func remove(_ item: (service: String, account: String)) {
        SecItemDelete(query(item) as CFDictionary)
    }
}

extension AppModel {
    /// Completa l'accesso con Discord, controlla di poter leggere i propri mazzi e fa il primo allineamento.
    func signIn(_ authorization: DiscordAuthorization, callback: URL) async throws {
        let session = try await DiscordClient().signIn(authorization, callback: callback)
        try Keychain.saveDiscord(session)
        let account = CloudAccount(session: session) { try Keychain.saveDiscord($0) }
        do {
            let lease = try await account.lease()
            _ = try await DeckTable(credentials: lease.credentials)
                .items(in: RemoteDeck.partition(user: lease.user))
            cloudAccount = account
            cloudUser = lease.user
        } catch {
            Keychain.deleteDiscord()
            throw error
        }
        // Da qui le chiavi AWS non servono più.
        Keychain.delete()
        usesDiscord = true
        needsLogin = false
        cloudError = nil
        await syncDecks()
    }

    /// Toglie l'accesso da questo Mac. Non revoca il token: la revoca scollegherebbe anche gli altri dispositivi.
    func disconnectCloud() {
        Keychain.delete()
        Keychain.deleteDiscord()
        cloudAccount = nil
        psoAccounts = []
        psoLoaded = false
        usesDiscord = false
        needsLogin = false
        cloudUser = nil
        cloudError = nil
        lastSync = nil
    }

    private func currentCredentials() async throws -> AWSCredentials {
        if let account = cloudAccount { return try await account.lease().credentials }
        if let session = Keychain.loadDiscord() {
            let account = CloudAccount(session: session) { try Keychain.saveDiscord($0) }
            cloudAccount = account
            return try await account.lease().credentials
        }
        // Chi non ha ancora fatto l'accesso con Discord continua con le chiavi salvate.
        if let keys = Keychain.load() { return keys }
        throw DiscordError.loginAgain
    }

    /// Dopo una modifica aspetta qualche secondo, per non scrivere a ogni clic.
    func scheduleSync() {
        guard cloudUser != nil else { return }
        pendingSync?.cancel()
        pendingSync = Task {
            try? await Task.sleep(for: .seconds(3))
            // In un task a parte: una modifica successiva annulla l'attesa, non la richiesta in corso.
            if !Task.isCancelled { Task { await syncDecks() } }
        }
    }

    func syncDecks() async {
        // Le istanze di prova non toccano mai la tabella vera.
        guard allowsCloud, let user = cloudUser else { return }
        guard !isCloudSyncing else { return scheduleSync() }
        isCloudSyncing = true
        defer { isCloudSyncing = false }

        do {
            let table = DeckTable(credentials: try await currentCredentials())
            let remote = try await table.items(in: RemoteDeck.partition(user: user))
                + table.items(in: RemoteDeck.sharedPartition)
            // Fotografia presa dopo la lettura: quello che cambia da qui in poi resta com'è.
            let snapshot = Dictionary(decks.map { ($0.id, $0.updatedAt) }, uniquingKeysWith: { first, _ in first })
            let deleted = deletions
            let plan = try SyncPlan(
                local: decks, deletions: deleted, remote: remote, ignored: unreadableDecks, user: user)
            for item in plan.uploads { try await table.put(item) }
            try apply(plan, snapshot: snapshot)
            forget(deletions: deleted)
            lastSync = .now
            cloudError = nil
            needsLogin = false
        } catch {
            if error as? DiscordError == .loginAgain {
                needsLogin = true
                cloudAccount = nil
            }
            cloudError = error.localizedDescription
        }
    }
}

/// Stato della sincronizzazione in fondo alla barra laterale.
struct SyncStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.cloudUser != nil {
            HStack(spacing: 6) {
                if model.isCloudSyncing {
                    ProgressView().controlSize(.small)
                    Text("Sincronizzo…")
                } else if let error = model.cloudError {
                    Label("Non sincronizzato", systemImage: "exclamationmark.icloud").help(error)
                } else if let date = model.lastSync {
                    Label("Sincronizzato \(date.formatted(date: .omitted, time: .shortened))", systemImage: "checkmark.icloud")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(8)
        }
    }
}

struct CloudSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuthentication
    @State private var connecting = false
    @State private var failure = ""

    var body: some View {
        Section("Sincronizzazione") {
            if let user = model.cloudUser {
                LabeledContent("Utente", value: user)
                if let error = model.cloudError { Text(error).font(.caption).foregroundStyle(.red) }
                HStack {
                    Button("Sincronizza ora") { Task { await model.syncDecks() } }.disabled(model.isCloudSyncing)
                    Spacer()
                    Button("Scollega") { model.disconnectCloud() }
                        .help("Toglie l’accesso da questo Mac. I mazzi restano, qui e in tabella.")
                }
                if !model.usesDiscord || model.needsLogin { signInButton }
            } else {
                signInButton
                Text("Serve un account Discord abilitato. La sessione resta nel Portachiavi di questo Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var signInButton: some View {
        HStack {
            Button("Accedi con Discord", action: signIn)
                .disabled(connecting || !model.allowsCloud || DiscordConfig.standard.broker == nil)
            if connecting { ProgressView().controlSize(.small) }
        }
        if !failure.isEmpty { Text(failure).font(.caption).foregroundStyle(.red) }
    }

    private func signIn() {
        connecting = true
        failure = ""
        Task {
            defer { connecting = false }
            do {
                let authorization = DiscordAuthorization()
                let callback = try await webAuthentication.authenticate(
                    using: authorization.url, callbackURLScheme: DiscordConfig.standard.callbackScheme)
                try await model.signIn(authorization, callback: callback)
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                // Finestra chiusa dalla persona: niente da segnalare.
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
