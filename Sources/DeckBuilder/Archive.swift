import AppKit
import DeckCore

/// Esportazione e ripristino di tutti i mazzi (menu File). Le regole sono in `DeckArchive`.
extension AppModel {
    func exportArchive() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = DeckArchive.fileName()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try library.archive().encoded().write(to: url, options: .atomic)
            if !library.unreadable.isEmpty {
                errorMessage = "Nell’archivio non ci sono \(library.unreadable.count) mazzi che non si leggono: i loro file restano nella cartella dei dati."
            }
        } catch {
            errorMessage = "Esportazione non riuscita: \(error.localizedDescription)"
        }
    }

    func restoreArchive() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Scegli un archivio di mazzi. Quelli che hai già non cambiano."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let result = library.restore(try .read(Data(contentsOf: url)))
            fixSelection()
            let alert = NSAlert()
            alert.messageText = "Ripristino finito"
            alert.informativeText = result.summary
            alert.runModal()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
