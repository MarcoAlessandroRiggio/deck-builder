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

    /// Aggiorna la voce se c'è, altrimenti la aggiunge: mai «cancella e poi aggiungi», che se fallisce a metà
    /// perde la sessione (il token di rinnovo di Discord cambia a ogni uso, quello vecchio non vale più).
    private static func write(_ data: Data, to item: (service: String, account: String)) throws {
        var status = SecItemUpdate(query(item) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var new = query(item)
            new[kSecValueData as String] = data
            status = SecItemAdd(new as CFDictionary, nil)
        }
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
    /// Se i mazzi di questo Mac sono di un altro utente, si ferma e chiede conferma (`accountSwitch`).
    func signIn(_ authorization: DiscordAuthorization, callback: URL) async throws {
        let session = try await DiscordClient().signIn(authorization, callback: callback)
        // Se l'accesso nuovo non riesce, la sessione che c'era (ancora valida) non va persa.
        let previous = Keychain.loadDiscord()
        try Keychain.saveDiscord(session)
        let account = CloudAccount(session: session) { try Keychain.saveDiscord($0) }
        let user: String
        do {
            let lease = try await account.lease()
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
            pendingSignIn = (account, user, previous)
            accountSwitch = AccountSwitch(previous: before, new: user)
            return
        }
        await finishSignIn(account, user: user)
    }

    /// La persona ha confermato: i mazzi di questo Mac passano al nuovo utente.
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

    private func finishSignIn(_ account: CloudAccount, user: String) async {
        cloudAccount = account
        cloudUser = user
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
            try await library.sync(table: table, user: user)
            fixSelection()
            // Scollegato mentre si sincronizzava: l'esito non riguarda più nessun account.
            guard cloudUser == user else { return }
            lastSync = .now
            cloudError = nil
            needsLogin = false
        } catch {
            guard cloudUser == user else { return }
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
                } else if model.needsLogin {
                    // Senza accesso non si sincronizza più: va detto chiaramente, con la via per rimediare.
                    SettingsLink {
                        Label("Sessione scaduta: accedi di nuovo", systemImage: "exclamationmark.triangle.fill")
                    }
                    .foregroundStyle(.orange)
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
        syncSection
            .alert("Cambiare utente?", isPresented: switching, presenting: model.accountSwitch) { change in
                Button("Carica i mazzi come \(change.new)") { Task { await model.confirmAccountSwitch() } }
                Button("Annulla", role: .cancel) { model.cancelAccountSwitch() }
            } message: { change in
                Text("I mazzi di questo Mac sono di «\(change.previous)». Se continui finiscono nello spazio di «\(change.new)», che li vedrà. Per averne di diversi, annulla ed elimina prima quelli di questo Mac.")
            }
    }

    @ViewBuilder
    private var syncSection: some View {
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

    private var switching: Binding<Bool> {
        // Ogni via di chiusura passa da un pulsante: la scelta si fa lì, non quando l'avviso scompare.
        Binding(get: { model.accountSwitch != nil }, set: { _ in })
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
