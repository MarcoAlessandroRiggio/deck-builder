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
