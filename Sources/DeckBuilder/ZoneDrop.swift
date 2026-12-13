import AppKit
import DeckCore
import SwiftUI
import UniformTypeIdentifiers

/// Rilascio di una carta direttamente su una zona: una copia, oppure tutte tenendo premuto ⌘.
/// Il testo trascinato è `DeckEntry.id`.
private struct ZoneDropModifier: ViewModifier {
    /// La zona di arrivo per la voce trascinata; nil se lì non può andare.
    let zone: @MainActor (String) -> Zone?
    let deck: Deck
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.accentColor.opacity(0.1))
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.plainText], delegate: ZoneDropDelegate(
                accepts: {
                    guard let entryID = model.draggingEntry, let zone = zone(entryID) else { return false }
                    return deck.canDrag(entryID, to: zone, catalog: model.catalog)
                },
                move: { entryID, copies in
                    guard let zone = zone(entryID) else { return }
                    model.update(deck.id, undo: undoManager) { deck in
                        deck.drag(entryID, to: zone, catalog: model.catalog, copies: copies)
                    }
                },
                targeted: $targeted))
    }
}

private struct ZoneDropDelegate: DropDelegate {
    let accepts: () -> Bool
    let move: @MainActor (String, Int?) -> Void
    @Binding var targeted: Bool

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.plainText]) }

    func dropEntered(info: DropInfo) { targeted = accepts() }

    func dropExited(info: DropInfo) { targeted = false }

    // nil lascia il comportamento standard; una zona non valida mostra il divieto.
    func dropUpdated(info: DropInfo) -> DropProposal? {
        accepts() ? nil : DropProposal(operation: .forbidden)
    }

    func performDrop(info: DropInfo) -> Bool {
        targeted = false
        guard accepts() else { return false }
        // Il tasto va letto ora: il testo arriva più tardi.
        let copies: Int? = NSEvent.modifierFlags.contains(.command) ? nil : 1
        let move = self.move
        for provider in info.itemProviders(for: [.plainText]) {
            _ = provider.loadObject(ofClass: String.self) { entryID, _ in
                guard let entryID else { return }
                Task { @MainActor in move(entryID, copies) }
            }
        }
        return true
    }
}

extension View {
    func zoneDrop(_ zone: Zone, deck: Deck) -> some View {
        modifier(ZoneDropModifier(zone: { _ in zone }, deck: deck))
    }

    /// Quando la zona dipende dalla carta (il «Mazzo»: Spellbook o Atlas).
    func zoneDrop(_ zone: @escaping @MainActor (String) -> Zone?, deck: Deck) -> some View {
        modifier(ZoneDropModifier(zone: zone, deck: deck))
    }
}
