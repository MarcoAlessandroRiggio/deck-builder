import Foundation

/// Le scelte della schermata Confronto (Mac e iPhone) e la decisione su quale sia «l'altra lista».
public struct Comparison: Sendable {
    public enum Source: Sendable { case deck, text, version }
    public enum Page: Sendable { case cards, analytics }

    /// Il mazzo di partenza.
    public var deckID: UUID?
    public var source = Source.deck
    /// L'altro mazzo, con `source == .deck`.
    public var otherID: UUID?
    /// La versione del mazzo di partenza, con `source == .version`.
    public var versionID: UUID?
    /// Lista incollata o link di Curiosa, con `source == .text`.
    public var text = ""
    public var showEqual = false
    /// Cosa mostrare del confronto (Mac): le carte o le analytics dei due mazzi.
    public var page = Page.cards
    /// La lista letta dal link di Curiosa.
    public var downloaded: Decklist.ImportResult?

    public init(deckID: UUID? = nil) { self.deckID = deckID }

    /// L'identificativo Curiosa, se il testo è il link di un mazzo.
    public var link: String? { Curiosa.deckID(from: text) }

    /// Da chiamare quando il testo cambia: la lista scaricata non vale più.
    public mutating func textChanged() { downloaded = nil }

    public func mine(among decks: [Deck]) -> Deck? { decks.first { $0.id == deckID } }

    /// I mazzi scelti come altra lista: tutti tranne quello di partenza, in ordine alfabetico.
    public func candidates(among decks: [Deck]) -> [Deck] {
        decks.filter { $0.id != deckID }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// La lista del testo: quella scaricata se è un link, altrimenti il testo letto riga per riga.
    public func list(catalog: CardCatalog) -> Decklist.ImportResult? {
        link == nil ? Decklist.parse(text, name: "", catalog: catalog) : downloaded
    }

    /// Righe del testo (o carte del link) che non si sono riconosciute e restano fuori dal confronto.
    public func unknown(catalog: CardCatalog) -> [String] {
        source == .text ? list(catalog: catalog)?.unknown ?? [] : []
    }

    /// La lista con cui confrontare; nil finché non c'è nulla di utile.
    public func other(among decks: [Deck], versions: [DeckVersion] = [], catalog: CardCatalog) -> Deck? {
        switch source {
        case .version:
            return versions.first { $0.id == versionID && $0.deckID == deckID }.map { $0.asDeck(named: $0.title) }
        case .deck:
            return candidates(among: decks).first { $0.id == otherID }
        case .text:
            let deck = list(catalog: catalog)?.deck
            return deck?.entries.isEmpty == false ? deck : nil
        }
    }

    public func diff(among decks: [Deck], versions: [DeckVersion] = [], catalog: CardCatalog) -> DeckDiff? {
        guard let mine = mine(among: decks),
            let other = other(among: decks, versions: versions, catalog: catalog)
        else { return nil }
        return DeckDiff(mine, other, catalog: catalog)
    }
}
