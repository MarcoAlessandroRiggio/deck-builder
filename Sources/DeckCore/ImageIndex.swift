import Foundation

/// Indice delle immagini scaricate dal Drive ufficiale: il nome del file è lo slug della stampa,
/// es. `001-abundance-b-f.png`. Le sottocartelle sono incluse.
public struct ImageIndex: Sendable {
    private let files: [String: URL]

    public init() { files = [:] }

    public init(folder: URL) {
        var found: [String: URL] = [:]
        let enumerator = FileManager.default.enumerator(
            at: folder.resolvingSymlinksInPath(), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        while let url = enumerator?.nextObject() as? URL {
            if ["png", "jpg", "jpeg", "webp"].contains(url.pathExtension.lowercased()) {
                found[url.deletingPathExtension().lastPathComponent.lowercased()] = url
            }
        }
        files = found
    }

    public var count: Int { files.count }

    public func url(for card: Card) -> URL? {
        card.preferredPrintings.lazy.compactMap { files[$0.slug.lowercased()] }.first
    }
}
