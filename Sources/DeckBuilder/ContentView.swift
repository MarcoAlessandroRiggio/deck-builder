import DeckCore
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 170, ideal: 200, max: 300)
        } detail: {
            switch model.selection {
            case .deck(let id) where model.deck(id) != nil:
                DeckEditorView(deckID: id).id(id)
            case .analytics:
                AnalyticsView()
            default:
                ContentUnavailableView {
                    Label("Nessun mazzo", systemImage: "rectangle.stack")
                } description: {
                    Text("Crea un mazzo o importa una lista.")
                } actions: {
                    Button("Nuovo mazzo") { model.newDeck() }.buttonStyle(.borderedProminent)
                    Button("Importa lista…") { model.sheet = .importList }
                }
            }
        }
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .addCards:
                if let deck = model.selectedDeck { CardSearchSheet(deckID: deck.id, undo: undoManager) }
            case .importList: ImportSheet()
            case .publish: PublishSheet()
            case .sampleHand: SampleHandSheet()
            }
        }
        .alert("Attenzione", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @State private var renaming: Deck?
    @State private var newName = ""
    @State private var deleting: Deck?

    var body: some View {
        @Bindable var model = model
        List(selection: $model.selection) {
            Section("Mazzi") {
                ForEach(model.decks) { deck in
                    Label(deck.name, systemImage: "rectangle.stack")
                        .tag(SidebarItem.deck(deck.id))
                        .contextMenu {
                            Button("Rinomina…") {
                                newName = deck.name
                                renaming = deck
                            }
                            Button("Duplica") { model.duplicate(deck) }
                            Divider()
                            Button("Sposta nel Cestino…", role: .destructive) { deleting = deck }
                        }
                }
            }
            Section("Strumenti") {
                Label("Analytics", systemImage: "chart.bar.xaxis").tag(SidebarItem.analytics)
            }
        }
        .toolbar {
            Button("Nuovo mazzo", systemImage: "plus") { model.newDeck() }
                .help("Nuovo mazzo")
        }
        .safeAreaInset(edge: .bottom) {
            if model.isSyncing {
                ProgressView("Aggiorno le carte…").controlSize(.small).padding(8)
            }
        }
        .alert("Rinomina mazzo", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Nome", text: $newName)
            Button("Annulla", role: .cancel) {}
            Button("Rinomina") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if let deck = renaming, !name.isEmpty {
                    model.update(deck.id, undo: undoManager) { $0.name = name }
                }
            }
        }
        .confirmationDialog(
            "Spostare “\(deleting?.name ?? "")” nel Cestino?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
        ) {
            Button("Sposta nel Cestino", role: .destructive) {
                if let deck = deleting { model.trash(deck) }
            }
        }
    }
}
