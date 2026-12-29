import AuthenticationServices
import DeckCore
import SwiftUI

struct SettingsView: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var webAuthentication
    @AppStorage("remoteImages") private var downloadImages = true
    @AppStorage("keepScreenOn") private var keepScreenOn = false
    @State private var cacheSize = 0
    @State private var connecting = false
    @State private var failure = ""
    @State private var sharingLog = false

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
            Section {
                Toggle("Schermo sempre acceso", isOn: $keepScreenOn)
            } header: {
                Text("Contatore di vita")
            } footer: {
                Text("Mentre il contatore è aperto lo schermo non si oscura; fuori dal contatore torna normale.")
            }
            cloud
            Section {
                NavigationLink("Recupera mazzo…") { RecoverView() }
            } footer: {
                Text("Versioni sostituite dalla sincronizzazione e mazzi eliminati su questo iPhone.")
            }
            Section {
                Button("Esporta registro…", systemImage: "square.and.arrow.up") { sharingLog = true }
            } footer: {
                Text("Avvii ed errori di questo iPhone, con i nomi dei mazzi coinvolti; password e token non ci sono. Non parte da solo: lo mandi tu, se serve aiuto.")
            }
        }
        .navigationTitle("Impostazioni")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { dismiss() } } }
        .task { cacheSize = await model.remoteImages.size() }
        .sheet(isPresented: $sharingLog) {
            ShareSheet(file: model.library.log.file).presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder
    private var cloud: some View {
        Section {
            if let user = model.cloud.user {
                LabeledContent("Utente", value: user)
                if let error = model.cloud.error { Text(error).font(.caption).foregroundStyle(.red) }
                Button("Sincronizza ora") { Task { await model.cloud.sync() } }.disabled(model.cloud.isSyncing)
                if !model.cloud.usesDiscord || model.cloud.needsLogin { signInButton }
                Button("Scollega", role: .destructive) { model.cloud.disconnect() }
            } else {
                signInButton
            }
        } header: {
            Text("Sincronizzazione")
        } footer: {
            Text("Serve un account Discord abilitato. La sessione resta nel Portachiavi di questo iPhone.")
        }
        // Ogni via di chiusura passa da un pulsante: la scelta si fa lì, non quando l'avviso scompare.
        .alert(
            "Cambiare utente?",
            isPresented: Binding(get: { model.cloud.accountSwitch != nil }, set: { _ in }),
            presenting: model.cloud.accountSwitch
        ) { change in
            Button("Carica i mazzi come \(change.new)") { Task { await model.cloud.confirmAccountSwitch() } }
            Button("Annulla", role: .cancel) { model.cloud.cancelAccountSwitch() }
        } message: { change in
            Text("I mazzi di questo iPhone sono di «\(change.previous)». Se continui finiscono nello spazio di «\(change.new)», che li vedrà. Per averne di diversi, annulla ed elimina prima quelli di questo iPhone.")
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
                // Pagina chiusa dalla persona: niente da segnalare.
            } catch {
                failure = error.localizedDescription
                model.library.log.failed("Accesso", error)
            }
        }
    }
}

/// Il foglio di condivisione di sistema. Non `ShareLink`: dentro un foglio (le Impostazioni) prova ad aprirsi dalla
/// schermata sotto, e iOS lo rifiuta senza dire nulla.
private struct ShareSheet: UIViewControllerRepresentable {
    let file: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [file], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
