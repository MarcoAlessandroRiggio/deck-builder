import DeckCore
import SwiftUI

enum DeckViewMode: String {
    case list, gallery
}

struct DeckEditorView: View {
    let deckID: UUID
    @Environment(AppModel.self) private var model
    @AppStorage("grouping") private var grouping: Grouping = .type
    @AppStorage("showInspector") private var showInspector = true
    @AppStorage("deckViewMode") private var viewMode = DeckViewMode.list
    @Environment(\.undoManager) private var undoManager
    @State private var showNotes = false

    var body: some View {
        if let deck = model.deck(deckID) {
            Group {
                if model.isAdding {
                    // Ricerca a sinistra, il mazzo a destra: si vede sempre cosa c'è già.
                    // La linea fra le due parti si trascina per allargare il mazzo.
                    HSplitView {
                        AddCardsPane(deckID: deckID, undo: undoManager)
                            .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                            // Lo spazio in più va alla ricerca: il mazzo parte stretto.
                            .layoutPriority(1)
                        DeckSidePane(deckID: deckID, undo: undoManager)
                            .frame(minWidth: 260, idealWidth: 280, maxWidth: 520, maxHeight: .infinity)
                    }
                } else {
                    switch viewMode {
                    case .list: DeckListPane(deck: deck, grouping: grouping)
                    case .gallery: DeckGalleryView(deck: deck, grouping: grouping)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .inspector(isPresented: Binding(
                get: { showInspector && !model.isAdding }, set: { showInspector = $0 })
            ) {
                InspectorPane()
                    .inspectorColumnWidth(min: 230, ideal: 280, max: 380)
            }
            .navigationTitle(deck.name)
            .navigationSubtitle(
                "Spellbook \(deck.total(in: .spellbook)) · Atlas \(deck.total(in: .atlas)) · Collection \(deck.total(in: .collection))")
            .toolbar {
                if model.isAdding {
                    ToolbarItem {
                        Button("Fine") { model.isAdding = false }
                            .keyboardShortcut(.cancelAction)
                            .help("Torna al mazzo (Esc)")
                    }
                } else {
                    deckToolbar(deck)
                }
            }
        }
    }

    @ToolbarContentBuilder
    private func deckToolbar(_ deck: Deck) -> some ToolbarContent {
        ToolbarItemGroup {
            Button("Aggiungi carte", systemImage: "plus.rectangle.on.rectangle") { model.startAdding() }
                .labelStyle(.titleAndIcon)
                .help("Aggiungi carte (⌘F)")
            Picker("Vista", selection: $viewMode) {
                Label("Elenco", systemImage: "list.bullet").tag(DeckViewMode.list)
                Label("Immagini", systemImage: "square.grid.2x2").tag(DeckViewMode.gallery)
            }
            .pickerStyle(.segmented)
            .help("Vista del mazzo: elenco o immagini")
            Picker("Raggruppa per", selection: $grouping) {
                ForEach(Grouping.allCases) { Text("Per \($0.label.lowercased())").tag($0) }
            }
            .help("Raggruppa le carte")
            Button("Note del mazzo", systemImage: deck.notes.isEmpty ? "note.text.badge.plus" : "note.text") {
                showNotes.toggle()
            }
            .help("Note del mazzo")
            .popover(isPresented: $showNotes, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Note di “\(deck.name)”").font(.headline)
                    TextEditor(text: Binding(
                        get: { model.deck(deckID)?.notes ?? "" },
                        // Il campo di testo ha già il suo annullamento.
                        set: { text in model.update(deckID, undo: nil) { $0.notes = text } }))
                        .font(.body)
                }
                .padding(12)
                .frame(width: 340, height: 240)
            }
            Button("Mano di prova", systemImage: "hand.raised") { model.sheet = .sampleHand }
                .help("Mano di prova")
            Button("Versioni", systemImage: "clock.arrow.circlepath") { model.sheet = .versions }
                .help("Versioni salvate del mazzo")
            Button("Partite", systemImage: "flag.checkered") { model.showGames(of: deck.id) }
                .help("Partite giocate con questo mazzo")
            Button("Confronta", systemImage: "arrow.left.arrow.right") { model.selection = .compare }
                .help("Confronta con un altro mazzo o un’altra lista")
            Button("Copia lista", systemImage: "doc.on.doc") { model.copyList(of: deck) }
                .help("Copia la lista negli appunti")
            Button("Carica su PSO", systemImage: "square.and.arrow.up") { model.sheet = .publish }
                .help("Carica su Play Sorcery Online")
            Button("Anteprima carta", systemImage: "sidebar.trailing") { showInspector.toggle() }
                .help("Mostra o nascondi l’anteprima della carta")

        }
    }
}
