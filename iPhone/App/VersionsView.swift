import DeckCore
import SwiftUI

/// Le versioni salvate di un mazzo: si salvano, si rinominano, si ripristinano e si confrontano.
struct VersionsView: View {
    let deckID: UUID
    @Environment(PhoneModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var editing: DeckVersion?
    @State private var editedName = ""
    @State private var editedNote = ""
    @State private var deleting: DeckVersion?
    @State private var restoring: DeckVersion?

    var body: some View {
        NavigationStack {
            if let deck = model.library.deck(deckID) {
                let versions = model.library.versions(of: deckID)
                List {
                    Section {
                        TextField("Nome (facoltativo)", text: $name)
                        Button("Salva versione") {
                            if model.library.saveVersion(of: deckID, name: name) { name = "" }
                        }
                        .disabled(versions.saving(deck, name: name) == nil)
                    } footer: {
                        Text("Una versione ricorda Avatar, Spellbook, Atlas e Collection. Il Maybeboard no.")
                    }
                    if !versions.isEmpty {
                        Section("Salvate") {
                            ForEach(versions) { row($0, deck) }
                        }
                    }
                }
                .navigationTitle("Versioni")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { dismiss() } } }
                .alert("Nome e nota", isPresented: Binding(
                    get: { editing != nil }, set: { if !$0 { editing = nil } })
                ) {
                    TextField("Nome", text: $editedName)
                    TextField("Nota", text: $editedNote)
                    Button("Annulla", role: .cancel) {}
                    Button("Salva") {
                        if let editing { model.library.annotate(editing, name: editedName, note: editedNote) }
                    }
                }
                .alert("Eliminare la versione?", isPresented: Binding(
                    get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
                ) { version in
                    Button("Annulla", role: .cancel) {}
                    Button("Elimina", role: .destructive) { model.library.delete(version) }
                } message: { version in
                    Text("«\(version.title)» sarà eliminata anche dagli altri dispositivi.")
                }
                .alert("Ripristinare la versione?", isPresented: Binding(
                    get: { restoring != nil }, set: { if !$0 { restoring = nil } }), presenting: restoring
                ) { version in
                    Button("Annulla", role: .cancel) {}
                    Button("Ripristina") { model.library.restore(version, undo: undoManager) }
                } message: { version in
                    Text("Le carte tornano quelle di «\(version.title)». La lista di adesso resta in una versione.")
                }
            }
        }
    }

    private func row(_ version: DeckVersion, _ deck: Deck) -> some View {
        NavigationLink {
            CompareView(deckID: deckID, versionID: version.id)
        } label: {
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
            .accessibilityElement(children: .combine)
        }
        .accessibilityHint("Confronta col mazzo")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Elimina", systemImage: "trash") { deleting = version }.tint(.red)
            Button("Nome e nota", systemImage: "pencil") { edit(version) }
        }
        .swipeActions(edge: .leading) {
            if !version.matches(deck) {
                Button("Ripristina", systemImage: "arrow.uturn.backward") { restoring = version }.tint(.accentColor)
            }
        }
        .contextMenu {
            Button("Ripristina", systemImage: "arrow.uturn.backward") { restoring = version }
                .disabled(version.matches(deck))
            Button("Nome e nota…", systemImage: "pencil") { edit(version) }
            Button("Elimina…", systemImage: "trash", role: .destructive) { deleting = version }
        }
    }

    private func edit(_ version: DeckVersion) {
        editedName = version.name ?? ""
        editedNote = version.note ?? ""
        editing = version
    }
}
