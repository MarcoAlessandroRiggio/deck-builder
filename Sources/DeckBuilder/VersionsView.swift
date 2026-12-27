import DeckCore
import SwiftUI

/// Le versioni salvate di un mazzo: si salvano a mano, si confrontano, si ripristinano e si eliminano.
struct VersionsSheet: View {
    /// Il gestore di annullamento della finestra principale, non del foglio.
    let undo: UndoManager?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var deleting: DeckVersion?

    var body: some View {
        if let deck = model.selectedDeck {
            let versions = model.library.versions(of: deck.id)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Versioni di “\(deck.name)”").font(.title2.bold())
                    Spacer()
                    Button("Salva versione") { model.library.saveVersion(of: deck.id) }
                        .disabled(versions.saving(deck) == nil)
                }
                if versions.isEmpty {
                    ContentUnavailableView(
                        "Nessuna versione", systemImage: "clock.arrow.circlepath",
                        description: Text("Salva la lista di adesso per poterla confrontare. Il Maybeboard non ne fa parte."))
                } else {
                    List(versions) { row($0, deck, versions) }
                }
                HStack {
                    Button("Confronta due versioni…") { compare(deck.id, from: versions.first?.id, to: nil) }
                        .disabled(versions.isEmpty)
                    Spacer()
                    Button("Chiudi") { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
            .padding(20)
            .frame(width: 560, height: 460)
            .confirmationDialog(
                "Eliminare la versione?",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                presenting: deleting
            ) { version in
                Button("Elimina", role: .destructive) { model.library.delete(version) }
            } message: { version in
                Text("La versione del \(version.title) sarà eliminata anche dagli altri dispositivi.")
            }
        }
    }

    private func row(_ version: DeckVersion, _ deck: Deck, _ versions: [DeckVersion]) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(version.title).bold()
                    if version.matches(deck) {
                        Text("lista attuale").font(.caption).foregroundStyle(.green)
                    }
                }
                Text(version.summary).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Ripristina") { model.library.restore(version, undo: undo) }
                .disabled(version.matches(deck))
                .help("Rimette Avatar, Spellbook, Atlas e Collection di questa versione; si può annullare")
            Menu("Altro", systemImage: "ellipsis.circle") {
                Button("Confronta con la lista attuale") { compare(deck.id, from: version.id, to: nil) }
                if let previous = versions.previous(of: version) {
                    Button("Cosa è cambiato dalla precedente") { compare(deck.id, from: previous.id, to: version.id) }
                }
                Button("Elimina…", role: .destructive) { deleting = version }
            }
            .labelStyle(.iconOnly)
            .fixedSize()
        }
    }

    private func compare(_ deck: UUID, from: UUID?, to: UUID?) {
        model.compare(deck, from: from, to: to)
        dismiss()
    }
}
