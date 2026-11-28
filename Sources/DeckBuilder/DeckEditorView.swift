import DeckCore
import SwiftUI

struct DeckEditorView: View {
    let deckID: UUID
    @Environment(AppModel.self) private var model
    @AppStorage("grouping") private var grouping: Grouping = .type
    @AppStorage("showInspector") private var showInspector = true
    @State private var showNotes = false

    var body: some View {
        if let deck = model.deck(deckID) {
            DeckListPane(deck: deck, grouping: grouping)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            .inspector(isPresented: $showInspector) {
                InspectorPane()
                    .inspectorColumnWidth(min: 230, ideal: 280, max: 380)
            }
            .navigationTitle(deck.name)
            .navigationSubtitle(
                "Spellbook \(deck.total(in: .spellbook)) · Atlas \(deck.total(in: .atlas)) · Collection \(deck.total(in: .collection))")
            .toolbar {
                Button("Aggiungi carte", systemImage: "plus.rectangle.on.rectangle") { model.sheet = .addCards }
                    .labelStyle(.titleAndIcon)
                    .help("Aggiungi carte (⌘F)")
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
                Button("Copia lista", systemImage: "doc.on.doc") { model.copyList(of: deck) }
                    .help("Copia la lista negli appunti")
                Button("Carica su PSO", systemImage: "square.and.arrow.up") { model.sheet = .publish }
                    .help("Carica su Play Sorcery Online")
                Button("Anteprima carta", systemImage: "sidebar.trailing") { showInspector.toggle() }
                    .help("Mostra o nascondi l’anteprima della carta")
            }
        }
    }
}
