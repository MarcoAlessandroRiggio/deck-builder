import DeckCore
import SwiftUI

/// Le versioni salvate di un mazzo: si salvano a mano, si confrontano, si ripristinano e si eliminano.
struct VersionsView: View {
    let deckID: UUID
    @Environment(PhoneModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @Environment(\.dismiss) private var dismiss
    @State private var deleting: DeckVersion?
    @State private var restoring: DeckVersion?

    var body: some View {
        NavigationStack {
            if let deck = model.library.deck(deckID) {
                let versions = model.library.versions(of: deckID)
                List {
                    Section {
                        Button("Salva versione") { model.library.saveVersion(of: deckID) }
                            .disabled(versions.saving(deck) == nil)
                        if !versions.isEmpty {
                            NavigationLink("Confronta due versioni") {
                                CompareView(deckID: deckID, from: versions.first?.id, to: nil)
                            }
                        }
                    } footer: {
                        Text("Una versione ricorda Avatar, Spellbook, Atlas e Collection. Il Maybeboard no.")
                    }
                    if !versions.isEmpty {
                        Section("Salvate") {
                            ForEach(versions) { row($0, deck, versions) }
                        }
                    }
                }
                .navigationTitle("Versioni")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { dismiss() } } }
                .alert("Eliminare la versione?", isPresented: Binding(
                    get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
                ) { version in
                    Button("Annulla", role: .cancel) {}
                    Button("Elimina", role: .destructive) { model.library.delete(version) }
                } message: { version in
                    Text("La versione del \(version.title) sarà eliminata anche dagli altri dispositivi.")
                }
                .alert("Ripristinare la versione?", isPresented: Binding(
                    get: { restoring != nil }, set: { if !$0 { restoring = nil } }), presenting: restoring
                ) { version in
                    Button("Annulla", role: .cancel) {}
                    Button("Ripristina") { model.library.restore(version, undo: undoManager) }
                } message: { version in
                    Text("Le carte tornano quelle del \(version.title). La lista di adesso resta in una versione.")
                }
            }
        }
    }

    /// Toccando una versione si vede cosa è cambiato rispetto alla precedente (la prima, rispetto a oggi).
    private func row(_ version: DeckVersion, _ deck: Deck, _ versions: [DeckVersion]) -> some View {
        let previous = versions.previous(of: version)
        return NavigationLink {
            CompareView(deckID: deckID, from: previous?.id ?? version.id, to: previous == nil ? nil : version.id)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(version.title).bold()
                    if version.matches(deck) {
                        Text("lista attuale").font(.caption).foregroundStyle(.green)
                    }
                }
                Text(version.summary).font(.caption).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Elimina", systemImage: "trash") { deleting = version }.tint(.red)
        }
        .swipeActions(edge: .leading) {
            if !version.matches(deck) {
                Button("Ripristina", systemImage: "arrow.uturn.backward") { restoring = version }.tint(.accentColor)
            }
        }
        .contextMenu {
            Button("Ripristina", systemImage: "arrow.uturn.backward") { restoring = version }
                .disabled(version.matches(deck))
            Button("Elimina…", systemImage: "trash", role: .destructive) { deleting = version }
        }
    }
}
