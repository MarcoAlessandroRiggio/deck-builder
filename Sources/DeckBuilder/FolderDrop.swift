import DeckCore
import SwiftUI
import UniformTypeIdentifiers

/// Rilascio di un mazzo della barra laterale su una cartella (`folder`) o fuori dalle cartelle (nil),
/// sempre dentro il gruppo dello stesso Avatar.
private struct FolderDropModifier: ViewModifier {
    let avatar: String
    let folder: String?
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .background {
                if targeted { RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(0.3)) }
            }
            .onDrop(of: [.plainText], delegate: FolderDropDelegate(
                accepts: {
                    guard let id = model.draggingDeck, let deck = model.deck(id) else { return false }
                    return AvatarGroup.canDrop(deck, on: avatar, folder: folder)
                },
                move: { text in
                    // Si sposta solo ciò che è stato davvero rilasciato, non un trascinamento precedente.
                    guard let id = UUID(uuidString: text), let deck = model.deck(id),
                        AvatarGroup.canDrop(deck, on: avatar, folder: folder)
                    else { return }
                    model.setFolder(folder, of: [deck], undo: undoManager)
                },
                targeted: $targeted))
    }
}

private struct FolderDropDelegate: DropDelegate {
    let accepts: () -> Bool
    let move: @MainActor (String) -> Void
    @Binding var targeted: Bool

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.plainText]) }

    func dropEntered(info: DropInfo) { targeted = accepts() }

    func dropExited(info: DropInfo) { targeted = false }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: accepts() ? .move : .forbidden)
    }

    func performDrop(info: DropInfo) -> Bool {
        targeted = false
        guard accepts() else { return false }
        let move = self.move
        for provider in info.itemProviders(for: [.plainText]) {
            _ = provider.loadObject(ofClass: String.self) { text, _ in
                guard let text else { return }
                Task { @MainActor in move(text) }
            }
        }
        return true
    }
}

extension View {
    func folderDrop(avatar: String, folder: String?) -> some View {
        modifier(FolderDropModifier(avatar: avatar, folder: folder))
    }
}
