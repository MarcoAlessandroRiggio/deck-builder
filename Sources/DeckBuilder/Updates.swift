import AppKit
import DeckCore
import SwiftUI

/// Cerca nuove versioni all'avvio e quando si torna sull'app (al massimo una volta l'ora), e le installa su richiesta.
@MainActor
@Observable
final class Updater {
    /// 0 per le compilazioni locali, che non si aggiornano da sole.
    let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    private(set) var isChecking = false
    private(set) var isInstalling = false
    var available: AppUpdate?
    /// Esito da mostrare dopo una ricerca chiesta dall'utente o un'installazione fallita.
    var message: String?
    private var lastCheck: Date?
    private let log: EventLog

    var version: String { build == 0 ? "di sviluppo" : "build \(build)" }

    init(log: EventLog) {
        self.log = log
        // Prima serviva un token GitHub: non serve più, e non deve restare nel Portachiavi. Le compilazioni locali non lo
        // toccano, perché potrebbe usarlo ancora una versione vecchia installata.
        if build > 0, UserDefaults.standard.bool(forKey: "hasUpdateToken") {
            Keychain.deleteUpdateToken()
            UserDefaults.standard.removeObject(forKey: "hasUpdateToken")
        }
    }

    private var watch: UpdateWatch {
        get {
            UserDefaults.standard.data(forKey: "updateWatch")
                .flatMap { try? JSONDecoder().decode(UpdateWatch.self, from: $0) } ?? UpdateWatch()
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "updateWatch") }
    }

    func checkAutomatically() async {
        guard build > 0, lastCheck.map({ $0.timeIntervalSinceNow < -3600 }) ?? true else { return }
        await check(userInitiated: false)
    }

    func check(userInitiated: Bool = true) async {
        guard !isChecking, !isInstalling else { return }
        isChecking = true
        defer { isChecking = false }
        lastCheck = .now
        do {
            let latest = try await UpdateSource().latest()
            watch.succeeded(at: .now)
            log.succeeded("Ricerca aggiornamenti")
            if let latest, latest.build > build {
                available = latest
            } else if userInitiated {
                message = "Hai già l’ultima versione (\(version))."
            }
        } catch {
            log.failed("Ricerca aggiornamenti", error)
            // All'avvio un errore non disturba, a meno che non duri da giorni.
            if userInitiated {
                message = error.localizedDescription
            } else if let days = watch.failed(at: .now) {
                message = "Da \(days) giorni non riesco a cercare aggiornamenti. \(error.localizedDescription)"
            }
        }
    }

    func install(_ update: AppUpdate) async {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        isInstalling = true
        defer { isInstalling = false }
        let app = Bundle.main.bundleURL
        let current = build
        log.record("Aggiornamento", "dalla build \(current) alla \(update.build)")
        do {
            let zip = try await UpdateSource().download(update)
            defer { try? FileManager.default.removeItem(at: zip) }
            try await Task.detached {
                try UpdateInstaller.install(zip: zip, over: app, bundleID: bundleID, newerThan: current)
            }.value
            try relaunch(app)
        } catch {
            message = error.localizedDescription
            log.failed("Aggiornamento", error)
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

    var body: some View {
        Section("Aggiornamenti") {
            LabeledContent("Versione", value: updater.version)
            Button("Cerca aggiornamenti") { Task { await updater.check() } }.disabled(updater.isChecking)
        }
    }
}
