import Foundation

// Dati e decisioni per la Deck API di Play Sorcery Online (https://playsorcery.online/developers).
// Le richieste sono in `PSOClient.swift`. L'app comanda: PSO si aggiorna solo quando lo chiede l'utente.

/// Una carta come la descrive PSO, in lettura e in scrittura (in scrittura basta `name` o `variantSlug`).
public struct PSOCard: Codable, Hashable, Sendable {
    public var cardId: String?
    public var name: String?
    /// La stampa scelta.
    public var variantSlug: String?
    public var foil: Bool?
    public var quantity: Int
    /// `avatar`, `spellbook`, `atlas` o `collection`; senza, PSO sceglie in base al tipo.
    public var zone: String?

    public init(
        cardId: String? = nil, name: String? = nil, variantSlug: String? = nil, foil: Bool? = nil,
        quantity: Int, zone: String? = nil
    ) {
        self.cardId = cardId
        self.name = name
        self.variantSlug = variantSlug
        self.foil = foil
        self.quantity = quantity
        self.zone = zone
    }
}

/// Un mazzo su PSO. Nell'elenco `cards` manca.
public struct PSODeck: Decodable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// `constructed`, `draft` o `sealed`.
    public var kind: String
    /// Cambia a ogni modifica; serve per scrivere senza sovrascrivere ciò che è cambiato su PSO.
    public var revision: String
    public var editable: Bool?
    public var visibility: String?
    public var url: URL?
    public var cards: [PSOCard]?
    /// Date di PSO, come testo così come arrivano: il formato non è documentato.
    public var createdAt: String?
    public var updatedAt: String?

    /// Si possono modificare solo i Constructed.
    public var isWritable: Bool { kind == "constructed" && editable != false }
}

public struct PSODeckList: Decodable, Sendable {
    public var decks: [PSODeck]
}

/// Il corpo per creare o sostituire un mazzo.
public struct PSODeckBody: Encodable, Equatable, Sendable {
    public var title: String
    /// Solo alla creazione: poi non si invia, così resta quella scelta su PSO.
    public var visibility: String?
    public var cards: [PSOCard]
}

public enum PSOError: LocalizedError, Equatable, Sendable {
    case unknownCards([String])
    case tooManyCards(Int)
    case missingCards
    case relink, conflict, notFound
    case server(String)

    public var errorDescription: String? {
        switch self {
        case .unknownCards(let slugs):
            "Carte non presenti nel catalogo: \(slugs.joined(separator: ", ")). Aggiorna il catalogo."
        case .tooManyCards(let count): "PSO accetta al massimo \(PSOSync.maxCards) carte, il mazzo ne ha \(count)."
        case .missingCards: "PSO non ha restituito le carte del mazzo."
        case .relink: "Il collegamento con PSO non è più valido: ricollega l’account nelle Impostazioni."
        case .conflict: "Il mazzo è cambiato su PSO."
        case .notFound: "Non trovato su PSO."
        case .server(let message): message
        }
    }
}

/// Il collegamento fra un mazzo dell'app e uno su un account PSO.
public struct PSOLink: Codable, Hashable, Sendable {
    public var deckID: String
    /// La revisione di PSO vista all'ultimo allineamento; vuota se i due mazzi non sono mai stati uguali.
    public var revision: String
    /// L'impronta di ciò che c'era nell'app all'ultimo allineamento.
    public var fingerprint: String

    public init(deckID: String, revision: String, fingerprint: String) {
        self.deckID = deckID
        self.revision = revision
        self.fingerprint = fingerprint
    }

    /// Dopo una scrittura o una lettura: `deck` è ciò che ora coincide con `remote`.
    public static func synced(with remote: PSODeck, deck: Deck, catalog: CardCatalog) -> PSOLink {
        PSOLink(deckID: remote.id, revision: remote.revision, fingerprint: PSOSync.fingerprint(deck, catalog: catalog))
    }

    /// Collega un mazzo che su PSO c'è già (`remote` con le carte). Se è diverso da quello dell'app il
    /// collegamento resta in conflitto: sarà l'utente a dire quale vale.
    public static func adopting(_ remote: PSODeck, deck: Deck, catalog: CardCatalog) -> PSOLink {
        PSOSync.matches(remote, deck, catalog: catalog)
            ? synced(with: remote, deck: deck, catalog: catalog)
            : PSOLink(deckID: remote.id, revision: "", fingerprint: "")
    }
}

/// Come sta un mazzo rispetto a un account PSO.
public enum PSOStatus: Equatable, Sendable {
    case notLinked, upToDate, localChanged, remoteChanged, conflict, missing, readOnly

    public enum Action: Equatable, Sendable {
        /// `ask`: scegliere se sovrascrivere PSO o portare qui quella versione.
        case create, update, ask, nothing
    }

    public var action: Action {
        switch self {
        case .notLinked, .missing: .create
        case .localChanged: .update
        case .remoteChanged, .conflict: .ask
        case .upToDate, .readOnly: .nothing
        }
    }

    public var text: String {
        switch self {
        case .notLinked: "Non ancora su PSO"
        case .upToDate: "Aggiornato"
        case .localChanged: "Modificato qui"
        case .remoteChanged: "Modificato su PSO"
        case .conflict: "Diverso su PSO e qui"
        case .missing: "Non più su PSO"
        case .readOnly: "Su PSO non è modificabile"
        }
    }
}

public enum PSOSync {
    public static let maxCards = 200

    /// Il titolo su PSO: il nome del mazzo con il numero della versione (PSO non ha un campo descrizione).
    public static func title(_ name: String, version: Int?) -> String {
        version.map { "\(name) · v\($0)" } ?? name
    }

    private static func versionSuffix(_ title: String) -> Range<String.Index>? {
        title.range(of: " · v[0-9]+$", options: .regularExpression)
    }

    /// Il nome del mazzo senza il numero di versione.
    public static func baseName(_ title: String) -> String {
        versionSuffix(title).map { String(title[..<$0.lowerBound]) } ?? title
    }

    /// Il numero di versione scritto nel titolo.
    public static func versionNumber(in title: String) -> Int? {
        versionSuffix(title).flatMap { Int(title[$0].drop { !$0.isNumber }) }
    }

    /// Cambia solo se cambia ciò che PSO riceve: nome e carte, senza Maybeboard, tag e note.
    public static func fingerprint(_ deck: Deck, catalog: CardCatalog) -> String {
        Decklist.hash(deck.name + "\n" + Decklist.export(deck, catalog: catalog))
    }

    /// `remote` è l'elenco dei mazzi dell'account, nil se non è stato letto.
    public static func status(
        of deck: Deck, account: String, remote: [PSODeck]?, catalog: CardCatalog
    ) -> PSOStatus {
        guard let link = deck.pso?[account] else { return .notLinked }
        let found = remote?.first { $0.id == link.deckID }
        if remote != nil, found == nil { return .missing }
        if let found, !found.isWritable { return .readOnly }
        if link.revision.isEmpty { return .conflict }
        let changedHere = fingerprint(deck, catalog: catalog) != link.fingerprint
        let changedThere = found.map { $0.revision != link.revision } ?? false
        return switch (changedHere, changedThere) {
        case (false, false): .upToDate
        case (true, false): .localChanged
        case (false, true): .remoteChanged
        case (true, true): .conflict
        }
    }

    /// I mazzi di PSO a cui `deck` si può collegare: modificabili e non già collegati a un mazzo dell'app.
    /// Prima quelli con lo stesso nome.
    public static func linkCandidates(
        for deck: Deck, account: String, remote: [PSODeck], library: [Deck]
    ) -> [PSODeck] {
        let taken = Set(library.compactMap { $0.pso?[account]?.deckID })
        let free = remote.filter { $0.isWritable && !taken.contains($0.id) }
        let name = CardCatalog.normalize(deck.name)
        return free.filter { CardCatalog.normalize(baseName($0.title)) == name }
            + free.filter { CardCatalog.normalize(baseName($0.title)) != name }
    }

    /// Ciò che si invia a PSO. Con `current` (il mazzo letto da PSO, per un aggiornamento) le carte che
    /// restano tengono la stampa scelta là; le copie in più vanno sulla prima stampa. La doc non prevede
    /// un campo per il foil in scrittura, quindi non si invia.
    public static func body(
        for deck: Deck, current: PSODeck?, version: Int? = nil, catalog: CardCatalog
    ) throws -> PSODeckBody {
        if current != nil, current?.cards == nil { throw PSOError.missingCards }
        let entries = deck.entries.filter { $0.zone != .maybeboard }
        let unknown = entries.filter { catalog[$0.card] == nil }.map(\.card)
        if !unknown.isEmpty { throw PSOError.unknownCards(unknown.sorted()) }
        let total = entries.reduce(0) { $0 + $1.count }
        if total > maxCards { throw PSOError.tooManyCards(total) }

        // Le stampe presenti su PSO, per carta e per parte (mazzo o Collection).
        var printings: [String: [(slug: String, quantity: Int)]] = [:]
        for card in current?.cards ?? [] {
            guard let variant = card.variantSlug, let known = card.name.flatMap(catalog.card(named:)) else { continue }
            let key = key(known.slug, collection: card.zone == Zone.collection.rawValue)
            if let i = printings[key]?.firstIndex(where: { $0.slug == variant }) {
                printings[key]?[i].quantity += card.quantity
            } else {
                printings[key, default: []].append((variant, card.quantity))
            }
        }

        let order: [Zone] = [.avatar, .spellbook, .atlas, .collection]
        let sorted = entries.sorted {
            let a = (order.firstIndex(of: $0.zone) ?? 0, catalog[$0.card]?.name ?? "")
            let b = (order.firstIndex(of: $1.zone) ?? 0, catalog[$1.card]?.name ?? "")
            return a < b
        }
        var cards: [PSOCard] = []
        for entry in sorted {
            let zone = entry.zone == .collection ? Zone.collection.rawValue : nil
            let known = printings[key(entry.card, collection: entry.zone == .collection)] ?? []
            guard !known.isEmpty else {
                cards.append(PSOCard(name: catalog[entry.card]?.name, quantity: entry.count, zone: zone))
                continue
            }
            var left = entry.count
            var kept: [PSOCard] = []
            for printing in known where left > 0 {
                let quantity = min(left, printing.quantity)
                kept.append(PSOCard(variantSlug: printing.slug, quantity: quantity, zone: zone))
                left -= quantity
            }
            if left > 0 { kept[0].quantity += left }
            cards += kept
        }
        return PSODeckBody(title: title(deck.name, version: version), visibility: current == nil ? "private" : nil, cards: cards)
    }

    /// Porta in `deck` la versione di PSO: cambiano nome e carte, restano Maybeboard, tag e note.
    /// Se `unknown` non è vuoto mancano delle carte: va detto all'utente prima di salvare.
    public static func applying(
        _ remote: PSODeck, to deck: Deck, catalog: CardCatalog
    ) throws -> Decklist.ImportResult {
        // Senza carte (la voce dell'elenco) il mazzo si svuoterebbe.
        guard let cards = remote.cards else { throw PSOError.missingCards }
        var result = deck
        result.name = baseName(remote.title)
        result.entries = []
        var unknown: [String] = []
        for item in cards where item.quantity > 0 {
            guard let card = item.name.flatMap(catalog.card(named:)) else {
                unknown.append(item.name ?? item.cardId ?? item.variantSlug ?? "?")
                continue
            }
            let zone = item.zone.flatMap(Zone.init(rawValue:)) ?? Zone.natural(for: card)
            result.adjust(card.slug, in: zone, by: item.quantity)
        }
        result.entries += deck.entries.filter { $0.zone == .maybeboard }
        return Decklist.ImportResult(deck: result, unknown: unknown)
    }

    /// `deck` con la versione di PSO e collegato all'account. Con carte sconosciute non cambia nulla.
    public static func taking(
        _ remote: PSODeck, account: String, into deck: Deck, catalog: CardCatalog
    ) throws -> Deck {
        let result = try applying(remote, to: deck, catalog: catalog)
        if !result.unknown.isEmpty { throw PSOError.unknownCards(result.unknown.sorted()) }
        var taken = result.deck
        taken.setPSOLink(
            remote.isWritable ? .synced(with: remote, deck: taken, catalog: catalog) : nil, for: account)
        return taken
    }

    /// Se nome e carte sono gli stessi (le stampe non contano).
    public static func matches(_ remote: PSODeck, _ deck: Deck, catalog: CardCatalog) -> Bool {
        guard let result = try? applying(remote, to: deck, catalog: catalog), result.unknown.isEmpty else {
            return false
        }
        return result.deck.name == deck.name && Set(result.deck.entries) == Set(deck.entries)
    }

    private static func key(_ slug: String, collection: Bool) -> String {
        "\(collection ? "collection" : "deck")/\(slug)"
    }
}

extension Deck {
    public mutating func setPSOLink(_ link: PSOLink?, for account: String) {
        var links = pso ?? [:]
        links[account] = link
        pso = links.isEmpty ? nil : links
    }
}
