import AppKit
import DeckCore
import SwiftUI

/// Cerca nuove versioni all'avvio e quando si torna sull'app (al massimo una volta l'ora), e le installa su richiesta.
@MainActor
@Observable
final class Updater {
    /// 0 per le compilazioni locali, che non si aggiornano da sole.
    let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    private(set) var hasToken = UserDefaults.standard.bool(forKey: "hasUpdateToken")
    private(set) var isChecking = false
    private(set) var isInstalling = false
    var available: AppUpdate?
    /// Esito da mostrare dopo una ricerca chiesta dall'utente o un'installazione fallita.
    var message: String?
    private var lastCheck: Date?

    var version: String { build == 0 ? "di sviluppo" : "build \(build)" }

    func saveToken(_ token: String) async {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try await UpdateSource(token: token).latest()
        } catch UpdateError.notFound {
            // Può voler dire "ancora nessuna versione": il token si tiene, la ricerca dirà il resto.
        } catch {
            message = error.localizedDescription
            return
        }
        do {
            try Keychain.saveUpdateToken(token)
            setHasToken(true)
        } catch {
            message = "Il Portachiavi non ha salvato il token."
        }
    }

    func removeToken() {
        Keychain.deleteUpdateToken()
        setHasToken(false)
        available = nil
    }

    private func setHasToken(_ value: Bool) {
        hasToken = value
        UserDefaults.standard.set(value, forKey: "hasUpdateToken")
    }

    func checkAutomatically() async {
        guard build > 0, hasToken, lastCheck.map({ $0.timeIntervalSinceNow < -3600 }) ?? true else { return }
        await check(userInitiated: false)
    }

    func check(userInitiated: Bool = true) async {
        guard !isChecking, !isInstalling else { return }
        guard hasToken, let token = Keychain.loadUpdateToken() else {
            if userInitiated { message = "Per cercare aggiornamenti inserisci il token GitHub in Impostazioni." }
            return
        }
        isChecking = true
        defer { isChecking = false }
        lastCheck = .now
        do {
            let latest = try await UpdateSource(token: token).latest()
            if let latest, latest.build > build {
                available = latest
            } else if userInitiated {
                message = "Hai già l’ultima versione (\(version))."
            }
        } catch {
            // Senza rete o col token scaduto, all'avvio non si disturba.
            if userInitiated { message = error.localizedDescription }
        }
    }

    func install(_ update: AppUpdate) async {
        guard let token = Keychain.loadUpdateToken(), let bundleID = Bundle.main.bundleIdentifier else { return }
        isInstalling = true
        defer { isInstalling = false }
        let app = Bundle.main.bundleURL
        let current = build
        do {
            let zip = try await UpdateSource(token: token).download(update)
            defer { try? FileManager.default.removeItem(at: zip) }
            try await Task.detached {
                try UpdateInstaller.install(zip: zip, over: app, bundleID: bundleID, newerThan: current)
            }.value
            try relaunch(app)
        } catch {
            message = error.localizedDescription
        }
    }

    /// Aspetta che questa copia si chiuda e riapre l'app dallo stesso percorso.
    private func relaunch(_ app: URL) throws {
        let pid = ProcessInfo.processInfo.processIdentifier
        _ = try Process.run(
            URL(filePath: "/bin/sh"),
            arguments: ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; open \"$1\"", "sh", app.path])
        NSApp.terminate(nil)
    }
}

/// Avvisi dell'aggiornamento sulla finestra principale.
struct UpdateAlerts: ViewModifier {
    @Environment(Updater.self) private var updater

    func body(content: Content) -> some View {
        @Bindable var updater = updater

        content
            .task { await updater.checkAutomatically() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { await updater.checkAutomatically() }
            }
            .alert(
                "Aggiornamento disponibile",
                isPresented: Binding(get: { updater.available != nil }, set: { if !$0 { updater.available = nil } }),
                presenting: updater.available
            ) { update in
                Button("Installa e riavvia") { Task { await updater.install(update) } }
                Button("Più tardi", role: .cancel) {}
            } message: { update in
                Text("È pronta la build \(update.build); tu hai la versione \(updater.version).")
            }
            .alert("Aggiornamenti", isPresented: Binding(
                get: { updater.message != nil }, set: { if !$0 { updater.message = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(updater.message ?? "")
            }
            .overlay(alignment: .bottom) {
                if updater.isInstalling {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Installo l’aggiornamento…")
                    }
                    .padding(10)
                    .background(.regularMaterial, in: .capsule)
                    .padding()
                }
            }
    }
}

struct UpdateSettings: View {
    @Environment(Updater.self) private var updater
    @State private var token = ""
    @State private var saving = false
    @State private var confirmingRemoval = false

    var body: some View {
        Section("Aggiornamenti") {
            LabeledContent("Versione", value: updater.version)
            if updater.hasToken {
                HStack {
                    Button("Cerca aggiornamenti") { Task { await updater.check() } }.disabled(updater.isChecking)
                    Spacer()
                    Button("Rimuovi token", role: .destructive) { confirmingRemoval = true }
                        .confirmationDialog(
                            "Rimuovere il token?", isPresented: $confirmingRemoval, titleVisibility: .visible
                        ) {
                            Button("Rimuovi token", role: .destructive) { updater.removeToken() }
                        } message: {
                            Text("Senza token l'app non cerca più aggiornamenti, finché non lo inserisci di nuovo.")
                        }
                }
            } else {
                SecureField("Token GitHub", text: $token)
                    .textContentType(.password)
                    .accessibilityLabel("Token GitHub")
                HStack {
                    Button("Salva") {
                        saving = true
                        Task {
                            await updater.saveToken(token)
                            if updater.hasToken { token = "" }
                            saving = false
                        }
                    }
                    .disabled(saving || token.isEmpty)
                    if saving { ProgressView().controlSize(.small) }
                }
                Text("Token di sola lettura sul repository, conservato nel Portachiavi. Puoi salvarlo nelle Password e sceglierlo da lì: tasto destro sul campo ▸ Password.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
