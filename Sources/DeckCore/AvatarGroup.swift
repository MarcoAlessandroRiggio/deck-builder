import Foundation

/// I mazzi che condividono lo stesso Avatar.
public struct AvatarGroup: Identifiable, Sendable {
    public static let none = "Senza Avatar"

    /// Slug dell'Avatar; vuoto per i mazzi che non ne hanno.
    public var id: String
    public var title: String
    public var decks: [Deck]

    /// Gruppi in ordine alfabetico di Avatar, con i mazzi senza Avatar in fondo.
    /// Dentro ogni gruppo resta l'ordine ricevuto.
    public static func group(_ decks: [Deck], catalog: CardCatalog) -> [AvatarGroup] {
        Dictionary(grouping: decks) { deck in
            deck.entries.first { $0.zone == .avatar }?.card ?? ""
        }
        .map { slug, decks in
            AvatarGroup(id: slug, title: slug.isEmpty ? none : catalog[slug]?.name ?? slug, decks: decks)
        }
        .sorted { a, b in
            if a.id.isEmpty != b.id.isEmpty { return b.id.isEmpty }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }
}

/// Una cartella dell'utente dentro il gruppo di un Avatar. Esiste finché ha almeno un mazzo.
public struct DeckFolder: Identifiable, Sendable {
    public var avatar: String
    public var name: String
    public var decks: [Deck]

    public var id: String { Self.id(avatar: avatar, name: name) }

    static func id(avatar: String, name: String) -> String { "folder:\(avatar)/\(name)" }
}

/// Una riga della barra laterale sotto l'intestazione di un Avatar.
public enum DeckListRow: Identifiable, Sendable {
    case folder(DeckFolder)
    case deck(Deck, inFolder: Bool)

    public var id: String {
        switch self {
        case .folder(let folder): folder.id
        case .deck(let deck, _): deck.id.uuidString
        }
    }
}

extension AvatarGroup {
    /// Le cartelle del gruppo, in ordine alfabetico.
    public var folders: [DeckFolder] {
        Dictionary(grouping: decks.filter { $0.folder != nil }) { $0.folder ?? "" }
            .map { DeckFolder(avatar: id, name: $0.key, decks: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Prima le cartelle (con i loro mazzi, se aperte), poi i mazzi fuori dalle cartelle.
    public func rows(collapsed: CollapsedGroups) -> [DeckListRow] {
        folders.flatMap { folder in
            [DeckListRow.folder(folder)]
                + (collapsed.contains(folder.id) ? [] : folder.decks.map { .deck($0, inFolder: true) })
        } + decks.filter { $0.folder == nil }.map { .deck($0, inFolder: false) }
    }

    /// Se trascinare `deck` sul gruppo `avatar` (nella cartella `folder`, o fuori con nil) cambia qualcosa:
    /// le cartelle sono di un Avatar, quindi non si trascina fra gruppi diversi.
    public static func canDrop(_ deck: Deck, on avatar: String, folder: String?) -> Bool {
        id(of: deck) == avatar && deck.folder != folder
    }

    /// I mazzi nella stessa cartella di `deck` (stesso Avatar e stesso nome); vuoto se è fuori dalle cartelle.
    public static func folderMates(of deck: Deck, among decks: [Deck]) -> [Deck] {
        guard let folder = deck.folder else { return [] }
        return decks.filter { id(of: $0) == id(of: deck) && $0.folder == folder }
    }

    /// I nomi di cartella già usati per i mazzi con lo stesso Avatar di `deck`.
    public static func folderNames(for deck: Deck, among decks: [Deck]) -> [String] {
        let same = decks.filter { id(of: $0) == id(of: deck) }
        return Set(same.compactMap(\.folder)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
