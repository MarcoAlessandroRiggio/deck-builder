import DeckCore
import SwiftUI

struct SettingsView: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("remoteImages") private var downloadImages = true
    @State private var cacheSize = 0
    @State private var accessKeyID = ""
    @State private var secret = ""
    @State private var connecting = false
    @State private var failure = ""

    var body: some View {
        Form {
            Section("Carte") {
                LabeledContent("Catalogo locale", value: "\(model.catalog.cards.count) carte")
                Button("Aggiorna ora") { Task { await model.syncCards() } }.disabled(model.isLoadingCards)
                if !model.cardsMessage.isEmpty {
                    Text(model.cardsMessage).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                Toggle("Scarica le immagini", isOn: $downloadImages)
                if downloadImages || cacheSize > 0 {
                    LabeledContent("Immagini scaricate", value: cacheSize.formatted(.byteCount(style: .file)))
                    Button("Elimina le immagini scaricate", role: .destructive) {
                        Task {
                            await model.remoteImages.clear()
                            cacheSize = await model.remoteImages.size()
                        }
                    }
                    .disabled(cacheSize == 0)
                }
            } header: {
                Text("Immagini")
            } footer: {
                Text("Si scaricano dal repository sorcery-tcg-cards-db al primo uso e restano sul telefono.")
            }
            cloud
        }
        .navigationTitle("Impostazioni")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { dismiss() } } }
        .task { cacheSize = await model.remoteImages.size() }
    }

    @ViewBuilder
    private var cloud: some View {
        Section {
            if let user = model.cloudUser {
                LabeledContent("Utente", value: user)
                if let error = model.cloudError { Text(error).font(.caption).foregroundStyle(.red) }
                Button("Sincronizza ora") { Task { await model.sync() } }.disabled(model.isSyncing)
                Button("Scollega", role: .destructive) { model.disconnect() }
            } else {
                // Riconosciuti come nome utente e password: dalla tastiera si sceglie la voce salvata nelle
                // Password (o in un altro gestore) e si compilano entrambi i campi.
                TextField("Access key ID", text: $accessKeyID)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Access key ID")
                SecureField("Secret access key", text: $secret)
                    .textContentType(.password)
                    .accessibilityLabel("Secret access key")
                HStack {
                    Button("Collega", action: connect)
                        .disabled(connecting || accessKeyID.isEmpty || secret.isEmpty || !model.allowsCloud)
                    if connecting { ProgressView().controlSize(.small) }
                }
                if !failure.isEmpty { Text(failure).font(.caption).foregroundStyle(.red) }
            }
        } header: {
            Text("Sincronizzazione (AWS)")
        } footer: {
            Text("Salva le chiavi nelle Password (nome utente = Access key ID, password = Secret) e scegli la voce dalla tastiera. Restano poi nel Portachiavi di questo iPhone.")
        }
    }

    private func connect() {
        connecting = true
        failure = ""
        Task {
            do {
                try await model.connect(accessKeyID: accessKeyID, secretAccessKey: secret)
                (accessKeyID, secret) = ("", "")
            } catch {
                failure = error.localizedDescription
            }
            connecting = false
        }
    }
}
