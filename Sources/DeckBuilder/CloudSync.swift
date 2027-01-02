import AuthenticationServices
import DeckCore
import Foundation
import Security
import SwiftUI

/// La sessione Discord sta solo nel Portachiavi.
enum Keychain {
    private static let discord = (service: "local.deckbuilder.discord", account: "session")
    private static let updates = (service: "local.deckbuilder.updates", account: "github-token")

    static func loadDiscord() -> DiscordSession? {
        read(discord).flatMap { try? JSONDecoder().decode(DiscordSession.self, from: $0) }
    }

    static func saveDiscord(_ session: DiscordSession) throws {
        try write(JSONEncoder().encode(session), to: discord)
    }

    static func deleteDiscord() { remove(discord) }

    /// Il token degli aggiornamenti delle versioni di prima.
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

struct KeychainStore: DiscordSessionStore {
    func load() -> DiscordSession? { Keychain.loadDiscord() }
    func save(_ session: DiscordSession) throws { try Keychain.saveDiscord(session) }
    func delete() { Keychain.deleteDiscord() }
}

extension AppModel {
    /// Toglie l'accesso da questo Mac.
    func disconnectCloud() {
        cloud.disconnect()
        psoAccounts = []
        psoLoaded = false
    }
}

/// Stato della sincronizzazione in fondo alla barra laterale.
struct SyncStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.cloud.user != nil {
            HStack(spacing: 6) {
                if model.cloud.isSyncing {
                    ProgressView().controlSize(.small)
                    Text("Sincronizzo…")
                } else if model.cloud.needsLogin {
                    // Senza accesso non si sincronizza più: va detto chiaramente, con la via per rimediare.
                    SettingsLink {
                        Label("Sessione scaduta: accedi di nuovo", systemImage: "exclamationmark.triangle.fill")
                    }
                    .foregroundStyle(.orange)
                } else if let error = model.cloud.error {
                    Label("Non sincronizzato", systemImage: "exclamationmark.icloud").help(error)
                } else if let date = model.cloud.lastSync {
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
            .alert("Cambiare utente?", isPresented: switching, presenting: model.cloud.accountSwitch) { change in
                Button("Carica i mazzi come \(change.new)") { Task { await model.cloud.confirmAccountSwitch() } }
                Button("Annulla", role: .cancel) { model.cloud.cancelAccountSwitch() }
            } message: { change in
                Text("I mazzi di questo Mac sono di «\(change.previous)». Se continui finiscono nello spazio di «\(change.new)», che li vedrà. Per averne di diversi, annulla ed elimina prima quelli di questo Mac.")
            }
    }

    @ViewBuilder
    private var syncSection: some View {
        Section("Sincronizzazione") {
            if let user = model.cloud.user {
                LabeledContent("Utente", value: user)
                if let role = model.cloud.role { LabeledContent("Ruolo", value: role.label) }
                LabeledContent("Aggiornamenti in tempo reale", value: model.cloud.isLive ? "Attivi" : "Non collegati")
                if let error = model.cloud.error { Text(error).font(.caption).foregroundStyle(.red) }
                HStack {
                    Button("Sincronizza ora") { Task { await model.cloud.sync() } }.disabled(model.cloud.isSyncing)
                    Spacer()
                    Button("Scollega") { model.disconnectCloud() }
                        .help("Toglie l’accesso da questo Mac. I mazzi restano, qui e in tabella.")
                }
                if !model.cloud.usesDiscord || model.cloud.needsLogin { signInButton }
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
                .disabled(connecting || !model.cloud.isEnabled || DiscordConfig.standard.broker == nil)
            if connecting { ProgressView().controlSize(.small) }
        }
        if !failure.isEmpty { Text(failure).font(.caption).foregroundStyle(.red) }
    }

    private var switching: Binding<Bool> {
        // Ogni via di chiusura passa da un pulsante: la scelta si fa lì, non quando l'avviso scompare.
        Binding(get: { model.cloud.accountSwitch != nil }, set: { _ in })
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
                try await model.cloud.signIn(authorization, callback: callback)
                model.library.log.succeeded("Accesso")
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                // Finestra chiusa dalla persona: niente da segnalare.
            } catch {
                failure = error.localizedDescription
                model.library.log.failed("Accesso", error)
            }
        }
    }
}
