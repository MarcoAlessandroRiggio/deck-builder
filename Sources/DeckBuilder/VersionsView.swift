import DeckCore
import SwiftUI

/// Le versioni salvate di un mazzo: si salvano, si rinominano, si ripristinano e si confrontano.
struct VersionsSheet: View {
    /// Il gestore di annullamento della finestra principale, non del foglio.
    let undo: UndoManager?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var editing: DeckVersion?
    @State private var editedName = ""
    @State private var editedNote = ""
    @State private var deleting: DeckVersion?

    var body: some View {
        if let deck = model.selectedDeck {
            let versions = model.library.versions(of: deck.id)
            VStack(alignment: .leading, spacing: 12) {
                Text("Versioni di “\(deck.name)”").font(.title2.bold())
                HStack {
                    TextField("Nome (facoltativo)", text: $name)
                        .onSubmit { save(deck) }
                    Button("Salva versione") { save(deck) }
                        .disabled(versions.saving(deck, name: name) == nil)
                }
                if versions.isEmpty {
                    ContentUnavailableView(
                        "Nessuna versione", systemImage: "clock.arrow.circlepath",
                        description: Text("Salva la lista di adesso per poterci tornare. Il Maybeboard non ne fa parte."))
                } else {
                    List(versions) { row($0, deck) }
                }
                HStack {
                    Spacer()
                    Button("Chiudi") { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
            .padding(20)
            .frame(width: 560, height: 460)
            .alert("Nome e nota", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
                TextField("Nome", text: $editedName)
                TextField("Nota", text: $editedNote)
                Button("Salva") {
                    if let editing { model.library.annotate(editing, name: editedName, note: editedNote) }
                }
                Button("Annulla", role: .cancel) {}
            }
            .confirmationDialog(
                "Eliminare la versione?",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                presenting: deleting
            ) { version in
                Button("Elimina", role: .destructive) { model.library.delete(version) }
            } message: { version in
                Text("«\(version.title)» sarà eliminata anche dagli altri dispositivi.")
            }
        }
    }

    private func row(_ version: DeckVersion, _ deck: Deck) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(version.title).bold()
                    if version.matches(deck) {
                        Text("lista attuale").font(.caption).foregroundStyle(.green)
                    }
                }
                Text(version.summary).font(.caption).foregroundStyle(.secondary)
                if let note = version.note { Text(note).font(.caption) }
            }
            Spacer()
            Button("Ripristina") { model.library.restore(version, undo: undo) }
                .disabled(version.matches(deck))
                .help("Rimette Avatar, Spellbook, Atlas e Collection di questa versione; si può annullare")
            Menu("Altro", systemImage: "ellipsis.circle") {
                Button("Confronta col mazzo") {
                    model.compare(deck.id, with: version)
                    dismiss()
                }
                Button("Nome e nota…") {
                    editedName = version.name ?? ""
                    editedNote = version.note ?? ""
                    editing = version
                }
                Button("Elimina…", role: .destructive) { deleting = version }
            }
            .labelStyle(.iconOnly)
            .fixedSize()
        }
    }

    private func save(_ deck: Deck) {
        if model.library.saveVersion(of: deck.id, name: name) { name = "" }
    }
}
