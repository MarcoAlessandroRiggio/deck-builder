import DeckCore
import SwiftUI

/// Il sottomenu «Cartella» di un mazzo, nella lista (tocco prolungato) e nel menu «Altro» del mazzo.
struct FolderMenu: View {
    let deck: Deck
    /// Chiede il nome di una cartella nuova: la finestra la mostra la vista che contiene il menu.
    let newFolder: () -> Void
    @Environment(PhoneModel.self) private var model
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        Menu("Cartella", systemImage: "folder") {
            ForEach(AvatarGroup.folderNames(for: deck, among: model.library.decks), id: \.self) { name in
                Toggle(name, isOn: Binding(
                    get: { deck.folder == name },
                    set: { on in set(on ? name : nil) }))
            }
            Button("Nuova cartella…", systemImage: "folder.badge.plus", action: newFolder)
            if deck.folder != nil {
                Button("Togli dalla cartella", systemImage: "folder.badge.minus") { set(nil) }
            }
        }
    }

    private func set(_ name: String?) {
        model.library.update(deck.id, undo: undoManager) { $0.setFolder(name) }
    }
}
