import DeckCore
import Foundation
import Security
import SwiftUI

/// Le chiavi AWS stanno solo nel Portachiavi.
enum Keychain {
    private static var query: [String: Any] {
        [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "local.deckbuilder.aws",
        kSecAttrAccount as String: "credentials",
        ]
    }

    static func load() -> AWSCredentials? {
        var search = query
        search[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess, let data = result as? Data
        else { return nil }
        return try? JSONDecoder().decode(AWSCredentials.self, from: data)
    }

    static func save(_ credentials: AWSCredentials) throws {
        delete()
        var item = query
        item[kSecValueData as String] = try JSONEncoder().encode(credentials)
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    static func delete() { SecItemDelete(query as CFDictionary) }
}

extension AppModel {
    /// Verifica le chiavi, le salva e fa il primo allineamento.
    func connectCloud(accessKeyID: String, secretAccessKey: String) async throws {
        let credentials = AWSCredentials(
            accessKeyID: accessKeyID.trimmingCharacters(in: .whitespacesAndNewlines),
            secretAccessKey: secretAccessKey.trimmingCharacters(in: .whitespacesAndNewlines))
        let table = DeckTable(credentials: credentials)
        let user = try await table.userName()
        // La lettura conferma che l'utente ha accesso alla tabella.
        _ = try await table.items(in: RemoteDeck.partition(user: user))
        try Keychain.save(credentials)
        cloudCredentials = credentials
        cloudUser = user
        await syncDecks()
    }

    func disconnectCloud() {
        Keychain.delete()
        cloudCredentials = nil
        cloudUser = nil
        cloudError = nil
        lastSync = nil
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
        guard let credentials = cloudCredentials ?? Keychain.load() else {
            cloudError = "Chiavi AWS non trovate nel Portachiavi: ricollega l’account."
            return
        }
        cloudCredentials = credentials
        isCloudSyncing = true
        defer { isCloudSyncing = false }

        do {
            let table = DeckTable(credentials: credentials)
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
        } catch {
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
    @State private var accessKeyID = ""
    @State private var secret = ""
    @State private var connecting = false
    @State private var failure = ""

    var body: some View {
        Section("Sincronizzazione (AWS)") {
            if let user = model.cloudUser {
                LabeledContent("Utente", value: user)
                if let error = model.cloudError { Text(error).font(.caption).foregroundStyle(.red) }
                HStack {
                    Button("Sincronizza ora") { Task { await model.syncDecks() } }.disabled(model.isCloudSyncing)
                    Spacer()
                    Button("Scollega") { model.disconnectCloud() }
                        .help("Toglie le chiavi da questo Mac. I mazzi restano, qui e in tabella.")
                }
            } else {
                TextField("Access key ID", text: $accessKeyID)
                SecureField("Secret access key", text: $secret)
                HStack {
                    Button("Collega", action: connect)
                        .disabled(connecting || accessKeyID.isEmpty || secret.isEmpty || !model.allowsCloud)
                    if connecting { ProgressView().controlSize(.small) }
                }
                if !failure.isEmpty { Text(failure).font(.caption).foregroundStyle(.red) }
                Text("Le chiavi del tuo utente IAM restano nel Portachiavi di questo Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func connect() {
        connecting = true
        failure = ""
        Task {
            do {
                try await model.connectCloud(accessKeyID: accessKeyID, secretAccessKey: secret)
                (accessKeyID, secret) = ("", "")
            } catch {
                failure = error.localizedDescription
            }
            connecting = false
        }
    }
}
