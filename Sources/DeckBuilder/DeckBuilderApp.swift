import AppKit
import DeckCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Necessario quando l'eseguibile è avviato senza bundle (swift run, Xcode su Package.swift).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }
}

@main
struct DeckBuilderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: AppModel
    @State private var updater: Updater

    init() {
        let model = AppModel()
        _model = State(initialValue: model)
        _updater = State(initialValue: Updater(log: model.library.log))
    }

    var body: some Scene {
        Window("Deck Builder", id: "main") {
            ContentView()
                .modifier(UpdateAlerts())
                .environment(model)
                .environment(updater)
                .frame(minWidth: 1100, minHeight: 600)
        }
        .defaultSize(width: 1320, height: 820)
        .commands {
            SidebarCommands()
            ViewCommands(model: model)
            CommandGroup(after: .appInfo) {
                Button("Cerca aggiornamenti…") { Task { await updater.check() } }
                    .disabled(updater.isChecking || updater.isInstalling)
                if model.canManageTeams { Button("Gestisci i team…") { model.sheet = .teams } }
            }
            CommandGroup(replacing: .newItem) {
                Button("Nuovo mazzo") { model.newDeck() }
                    .keyboardShortcut("n")
                Button("Importa lista…") { model.sheet = .importList }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                Button("Importa da Play Sorcery Online…") { model.sheet = .importPSO }
                Divider()
                Button("Recupera mazzo…") { model.sheet = .recover }
                Divider()
                Button("Esporta tutti i mazzi…") { model.exportArchive() }.disabled(model.decks.isEmpty)
                Button("Ripristina da un archivio…") { model.restoreArchive() }
            }
            CommandMenu("Mazzo") {
                Group {
                    Button("Aggiungi carte…") { model.startAdding() }
                        .keyboardShortcut("f")
                    Button("Versioni…") { model.sheet = .versions }
                        .keyboardShortcut("s", modifiers: [.command, .shift])
                    Button("Confronta con…") { model.selection = .compare }
                        .keyboardShortcut("d", modifiers: [.command, .shift])
                    Button("Copia lista") { model.copySelectedList() }
                        .keyboardShortcut("c", modifiers: [.command, .shift])
                    Button("Carica su Play Sorcery Online…") { model.sheet = .publish }
                        .keyboardShortcut("u", modifiers: [.command, .shift])
                    Button("Mano di prova") { model.sheet = .sampleHand }
                        .keyboardShortcut("h", modifiers: [.command, .shift])
                }
                .disabled(model.selectedDeck == nil)
                if let deck = model.selectedDeck {
                    // I comandi delle cartelle non stanno solo nel menu contestuale.
                    FolderMenu(deck: deck, undo: model.windowUndo, model: model)
                }
                Divider()
                Button("Sincronizza mazzi") { Task { await model.cloud.sync() } }
                    .keyboardShortcut("r")
                    .disabled(model.cloud.user == nil || model.cloud.isSyncing)
                Button("Aggiorna carte") { Task { await model.syncCards() } }
                    .disabled(model.isSyncing)
            }
        }

        Settings {
            SettingsView().environment(model).environment(updater)
        }
    }
}

/// Le scelte della barra degli strumenti del mazzo, anche nel menu Vista. Leggono le stesse preferenze
/// dell'editor (`@AppStorage`), quindi restano allineate.
struct ViewCommands: Commands {
    let model: AppModel
    @AppStorage("grouping") private var grouping: Grouping = .type
    @AppStorage("showInspector") private var showInspector = true
    @AppStorage("deckViewMode") private var viewMode = DeckViewMode.list

    var body: some Commands {
        CommandGroup(before: .sidebar) {
            Group {
                Picker("Vista del mazzo", selection: $viewMode) {
                    Text("Elenco").tag(DeckViewMode.list)
                    Text("Immagini").tag(DeckViewMode.gallery)
                }
                .pickerStyle(.inline)
                Picker("Raggruppa per", selection: $grouping) {
                    ForEach(Grouping.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
                Toggle("Anteprima carta", isOn: $showInspector)
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .disabled(model.isAdding)
            }
            .disabled(model.selectedDeck == nil)
            Divider()
        }
    }
}
