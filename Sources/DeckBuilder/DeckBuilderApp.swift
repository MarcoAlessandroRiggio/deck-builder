import AppKit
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
    @State private var model = AppModel()
    @State private var updater = Updater()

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
            CommandGroup(after: .appInfo) {
                Button("Cerca aggiornamenti…") { Task { await updater.check() } }
                    .disabled(updater.isChecking || updater.isInstalling)
            }
            CommandGroup(replacing: .newItem) {
                Button("Nuovo mazzo") { model.newDeck() }
                    .keyboardShortcut("n")
                Button("Importa lista…") { model.sheet = .importList }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
            }
            CommandMenu("Mazzo") {
                Group {
                    Button("Aggiungi carte…") { model.sheet = .addCards }
                        .keyboardShortcut("f")
                    Button("Copia lista") { model.copySelectedList() }
                        .keyboardShortcut("c", modifiers: [.command, .shift])
                    Button("Carica su Play Sorcery Online…") { model.sheet = .publish }
                        .keyboardShortcut("u", modifiers: [.command, .shift])
                    Button("Mano di prova") { model.sheet = .sampleHand }
                        .keyboardShortcut("h", modifiers: [.command, .shift])
                }
                .disabled(model.selectedDeck == nil)
                Divider()
                Button("Sincronizza mazzi") { Task { await model.syncDecks() } }
                    .keyboardShortcut("r")
                    .disabled(model.cloudUser == nil || model.isCloudSyncing)
                Button("Aggiorna carte") { Task { await model.syncCards() } }
                    .disabled(model.isSyncing)
            }
        }

        Settings {
            SettingsView().environment(model).environment(updater)
        }
    }
}
