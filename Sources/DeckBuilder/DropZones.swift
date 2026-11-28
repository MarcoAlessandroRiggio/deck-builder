import AppKit
import DeckCore
import SwiftUI

/// Aree dove lasciare le carte per spostarle di zona. Il testo trascinato è `DeckEntry.id`.
struct DropZones: View {
    let deck: Deck

    var body: some View {
        HStack(spacing: 8) {
            DropZone(
                deck: deck, zone: .spellbook, symbol: "book",
                count: "\(deck.total(in: .spellbook))")
            DropZone(
                deck: deck, zone: .atlas, symbol: "map",
                count: "\(deck.total(in: .atlas))")
            DropZone(
                deck: deck, zone: .collection, symbol: "tray.and.arrow.down",
                count: "\(deck.total(in: .collection))/\(DeckRules.maximumCollection)")
            DropZone(
                deck: deck, zone: .maybeboard, symbol: "questionmark.folder",
                count: "\(deck.total(in: .maybeboard))")
        }
        .padding(8)
        .background(.bar)
    }
}

private struct DropZone: View {
    let deck: Deck
    let zone: Zone
    let symbol: String
    let count: String
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @State private var targeted = false

    var body: some View {
        Label("\(zone.label) (\(count))", systemImage: symbol)
            .font(.callout)
            .lineLimit(1)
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
                    for id in ids where deck.drag(id, to: zone, catalog: model.catalog, copies: copies) {
                        accepted = true
                    }
                }
                return accepted
            } isTargeted: {
                targeted = $0
            }
            .help("Trascina qui una carta per spostarla in \(zone.label): tutte le copie, o una sola con ⌥")
    }
}
