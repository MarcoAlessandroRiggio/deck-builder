import AppKit
import DeckCore
import SwiftUI

/// Area dove lasciare le carte di Spellbook e Atlas per spostarle in Collection.
/// Il testo trascinato è `DeckEntry.id`.
struct CollectionDropZone: View {
    let deck: Deck
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @State private var targeted = false

    var body: some View {
        let count = deck.total(in: .collection)

        Label {
            Text("Trascina qui per spostare in Collection (\(count)/\(DeckRules.maximumCollection))")
                .lineLimit(2)
        } icon: {
            Image(systemName: "tray.and.arrow.down")
        }
        .font(.callout)
        .foregroundStyle(targeted ? Color.accentColor : Color.secondary)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(targeted ? Color.accentColor.opacity(0.12) : Color.clear, in: .rect(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(
                    targeted ? Color.accentColor : Color.secondary.opacity(0.5),
                    style: StrokeStyle(lineWidth: 1, dash: [5]))
        }
        .contentShape(.rect)
        .dropDestination(for: String.self) { ids, _ in
            // Con ⌥ si sposta una sola copia.
            let copies = NSEvent.modifierFlags.contains(.option) ? 1 : nil
            var accepted = false
            model.update(deck.id, undo: undoManager) { deck in
                for id in ids where deck.moveToCollection(id, copies: copies) { accepted = true }
            }
            return accepted
        } isTargeted: {
            targeted = $0
        }
        .help("Trascina una carta per spostarne tutte le copie; con ⌥ una sola")
        .padding(8)
        .background(.bar)
    }
}
