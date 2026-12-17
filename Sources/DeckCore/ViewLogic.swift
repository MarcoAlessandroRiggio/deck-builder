import Foundation

// Logica che le schermate usano per decidere cosa mostrare e cosa fare, tenuta fuori da SwiftUI
// così da poterla provare con i test.

// MARK: Sezioni

extension DeckGroup {
    /// Il Maybeboard raccoglie carte di ogni tipo: spell e siti stanno in due sezioni, vuote escluse.
    public static func separatedByKind(_ groups: [DeckGroup]) -> [DeckGroup] {
        let items = groups.flatMap(\.items)
        let isSite: (Item) -> Bool = { $0.card.map { Zone.natural(for: $0) == .atlas } == true }
        return [("Spell", items.filter { !isSite($0) }), ("Site", items.filter(isSite))]
            .filter { !$0.1.isEmpty }
            .map { DeckGroup(title: $0.0, items: $0.1) }
    }
}

/// Una sezione dell'anteprima a immagini.
public struct GallerySection: Identifiable, Sendable {
    public var id: String
    public var title: String
    public var group: DeckGroup
    /// Zona che riceve le carte rilasciate sulla sezione.
    public var zone: Zone
}

extension Deck {
    /// Le sezioni dell'anteprima a immagini: quelle del mazzo, poi le zone vuote
    /// (restano visibili, per potervi trascinare).
    public func gallerySections(by grouping: Grouping, catalog: CardCatalog) -> [GallerySection] {
        let parts = sections(by: grouping, catalog: catalog)
        let main = parts.main.map {
            GallerySection(
                id: "main/\($0.id)", title: $0.title, group: $0, zone: $0.items.first?.entry.zone ?? .spellbook)
        }
        let side = parts.side.map { group in
            // In colonna unica, "Fuoco" dell'Atlas va distinto da "Fuoco" dello Spellbook.
            let inAtlas = group.items.allSatisfy { $0.entry.zone == .atlas }
            let needsPrefix = inAtlas && grouping != .zone && grouping != .tag
            return GallerySection(
                id: "side/\(group.id)", title: needsPrefix ? "Atlas · \(group.title)" : group.title, group: group,
                zone: group.items.first?.entry.zone ?? .atlas)
        }
        let empty = [Zone.spellbook, .atlas, .collection, .maybeboard]
            .filter { total(in: $0) == 0 }
            .map { zone in
                GallerySection(
                    id: "empty/\(zone.rawValue)", title: zone.label,
                    group: DeckGroup(title: zone.label, items: []), zone: zone)
            }
        return main + side + empty
    }
}

// MARK: Altezze

extension ZoneHeights {
    /// Altezza di una riga dell'elenco e di un'intestazione di sezione con i suoi spazi.
    public static let rowHeight: Double = 30
    public static let sectionOverhead: Double = 54

    /// Altezza di una sezione dell'elenco: intestazione, spazi e righe.
    public static func sectionHeight(rows: Int) -> Double { sectionOverhead + rowHeight * Double(rows) }

    /// Altezza che serve a un riquadro per mostrare tutto senza scorrere. Il titolo della zona
    /// stessa non è ripetuto come sezione.
    public static func wanted(for zone: Zone, groups: [DeckGroup]) -> Double {
        let rows = groups.reduce(0) { $0 + $1.items.count }
        let sections = groups.filter { $0.title != zone.label }.count
        return 34 + 20 + rowHeight * Double(rows) + 32 * Double(sections)
    }

    /// Minimo che ciascuna delle due zone mantiene trascinando la linea di mezzo.
    public static let minimumDragged: Double = 48

    /// La frazione salvata, se valida (fra 0 e 1, esclusi); nil = altezza automatica.
    public static func manualSplit(_ stored: String) -> Double? {
        Double(stored).flatMap { 0 < $0 && $0 < 1 ? $0 : nil }
    }

    /// Altezza della Collection: quella scelta a mano, sempre dentro i limiti, oppure quella automatica.
    public static func collectionHeight(available: Double, wanted: Double, split: Double?) -> Double {
        guard let split else { return share(available, collection: wanted, minimum: 90).collection }
        let floor = min(minimumDragged, available / 2)
        return min(max(split * available, floor), available - floor)
    }

    /// Nuova altezza della Collection mentre si trascina la linea; `start` è l'altezza a inizio trascinamento.
    public static func dragged(start: Double, translation: Double, available: Double) -> Double {
        let floor = min(minimumDragged, available / 2)
        return min(max(start + translation, floor), available - floor)
    }
}

// MARK: Tag

/// Dove finiscono le carte rilasciate su una sezione della vista per tag.
public enum TagDestination: Equatable, Sendable {
    case tag(String)
    case untagged

    /// Il nome del tag; nil per "Senza tag".
    public var name: String? {
        if case .tag(let name) = self { name } else { nil }
    }
}

extension Deck {
    /// Dove si può rilasciare una carta su `group`: solo nella vista per tag e solo sulle sezioni dello
    /// Spellbook, che sono un tag del mazzo oppure "Senza tag".
    public func tagDestination(of group: DeckGroup, grouping: Grouping) -> TagDestination? {
        guard grouping == .tag, group.items.allSatisfy({ $0.entry.zone == .spellbook }) else { return nil }
        if tags.contains(group.title) { return .tag(group.title) }
        return group.title == Self.untagged ? .untagged : nil
    }

    /// Prima i tag del mazzo, poi quelli già usati negli altri mazzi, per riusarli.
    public func tagSuggestions(among decks: [Deck]) -> [String] {
        tags + Set(decks.flatMap(\.tags)).subtracting(tags).sorted()
    }

    /// Toglie dal mazzo le voci indicate (per `DeckEntry.id`).
    public mutating func removeEntries(_ ids: Set<String>) {
        entries.removeAll { ids.contains($0.id) }
    }

    /// Slug delle carte distinte che hanno le voci indicate.
    public func cards(ofEntries ids: [String]) -> [String] {
        entries.filter { ids.contains($0.id) }.map(\.card)
    }

    /// Aggiunge o toglie una copia dalla ricerca; non supera il limite di rarità.
    public mutating func searchAdjust(_ card: Card, in zone: Zone, by delta: Int) {
        if delta > 0, room(for: card, in: zone) == 0 { return }
        if delta > 0 { add(card, to: zone) } else { adjust(card.slug, in: zone, by: delta) }
    }
}

extension Zone {
    /// Zone in cui si possono spostare tutte le carte insieme; vuoto se una è sconosciuta.
    public static func allowed(forAll cards: [Card?]) -> [Zone] {
        allCases.filter { zone in cards.allSatisfy { $0.map { allowed(for: $0).contains(zone) } == true } }
    }
}

// MARK: Barra laterale

/// I gruppi di mazzi chiusi nella barra laterale. Le cartelle dell'utente partono chiuse, i gruppi di Avatar aperti:
/// `ids` tiene solo i gruppi che l'utente ha portato nello stato opposto a quello di partenza.
public struct CollapsedGroups: Equatable, Sendable {
    public private(set) var ids: Set<String> = []

    public init() {}

    private static func closedByDefault(_ id: String) -> Bool { id.hasPrefix("folder:") }

    public func contains(_ id: String) -> Bool { ids.contains(id) != Self.closedByDefault(id) }

    public mutating func toggle(_ id: String) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
    }

    private mutating func open(_ id: String) {
        if contains(id) { toggle(id) }
    }

    /// Un mazzo appena scelto (nuovo, importato, duplicato) deve vedersi anche se il suo gruppo era chiuso.
    public mutating func reveal(_ deck: Deck) {
        open(AvatarGroup.id(of: deck))
        if let folder = deck.folder {
            open(DeckFolder.id(avatar: AvatarGroup.id(of: deck), name: folder))
        }
    }
}

extension AvatarGroup {
    /// Slug dell'Avatar del mazzo; vuoto se non ne ha.
    public static func id(of deck: Deck) -> String {
        deck.entries.first { $0.zone == .avatar }?.card ?? ""
    }
}

// MARK: Anteprima e selezione

public enum Selection {
    /// Carta da tenere ferma nell'anteprima: la selezione blocca l'anteprima; se la carta già bloccata è
    /// ancora fra quelle scelte resta, altrimenti passa alla prima. Senza selezione si sblocca.
    public static func pinned(current: String?, selected slugs: [String]) -> String? {
        if let current, slugs.contains(current) { return current }
        return slugs.first
    }
}

// MARK: Ricerca

extension CardCatalog {
    /// Nome esatto, poi nome che inizia col testo, poi il primo risultato; nil senza testo.
    public static func best(in results: [Card], for text: String) -> Card? {
        let query = normalize(text)
        guard !query.isEmpty else { return nil }
        return results.first { normalize($0.name) == query }
            ?? results.first { normalize($0.name).hasPrefix(query) }
            ?? results.first
    }
}

// MARK: Import, account, pubblicazione

public enum Names {
    /// Nome scelto dall'utente, se non è vuoto; altrimenti resta quello di partenza.
    public static func chosen(_ typed: String, fallback: String) -> String {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? fallback : name
    }

    /// L'elenco con `typed` aggiunto, se non è vuoto né già presente.
    public static func adding(_ typed: String, to accounts: [String]) -> [String] {
        let name = typed.trimmingCharacters(in: .whitespaces)
        return name.isEmpty || accounts.contains(name) ? accounts : accounts + [name]
    }
}

public enum PublishStatus {
    public static func text(saved: String?, current: String) -> String {
        guard let saved else { return "Mai caricato" }
        return saved == current ? "Aggiornato" : "Modificato dopo il caricamento"
    }
}

// MARK: Sincronizzazione

extension SyncPlan {
    /// Mazzi scaricati da salvare davvero: salta quelli cambiati in locale mentre si sincronizzava
    /// (`snapshot` = date viste all'inizio) e quelli eliminati qui dopo l'ultima modifica remota.
    public func downloadsToApply(
        local: [UUID: Date], snapshot: [UUID: Date], deletions: [UUID: Date]
    ) -> [Deck] {
        downloads.filter { deck in
            guard local[deck.id] == snapshot[deck.id] else { return false }
            return snapshot[deck.id] != nil || (deletions[deck.id] ?? .distantPast) < deck.updatedAt
        }
    }

    /// Mazzi da togliere in locale: solo se non sono cambiati dall'inizio della sincronizzazione.
    public func removalsToApply(local: [UUID: Date], snapshot: [UUID: Date]) -> [UUID] {
        removals.filter { local[$0] != nil && local[$0] == snapshot[$0] }
    }
}

// MARK: Cambio di account

/// Cosa fare quando si accede con un utente: se i mazzi di questa installazione sono di un altro, caricarli nel
/// suo spazio è una scelta da confermare.
public enum SyncOwner {
    public enum Decision: Equatable, Sendable {
        case proceed
        /// I mazzi sono di `previous`: serve una conferma prima di caricarli per `signingIn`.
        case confirm(previous: String)
    }

    public static func decision(saved: String?, signingIn user: String, hasDecks: Bool) -> Decision {
        guard let saved, saved != user, hasDecks else { return .proceed }
        return .confirm(previous: saved)
    }
}

/// Un accesso in attesa di conferma: i mazzi di questa installazione sono di `previous`, e `new` vuole entrare.
public struct AccountSwitch: Equatable, Sendable {
    public var previous: String
    public var new: String

    public init(previous: String, new: String) {
        self.previous = previous
        self.new = new
    }
}

extension Array where Element == DeckGroup {
    /// Le sezioni che stanno nella prima colonna e quelle che passano alla seconda: una sezione troppo lunga si
    /// spezza (la seconda parte è `continued`, entrambe mostrano il totale dell'intera).
    public func flowed(capacity: Double) -> (first: [DeckGroup], rest: [DeckGroup]) {
        let taken = ColumnFlow.split(rows: map(\.items.count), capacity: capacity)
        var first: [DeckGroup] = []
        var rest: [DeckGroup] = []
        for (index, group) in enumerated() {
            guard index < taken.count else { rest.append(group); continue }
            let rows = taken[index]
            if rows == group.items.count {
                first.append(group)
            } else {
                first.append(group.part(0..<rows, continued: false))
                rest.append(group.part(rows..<group.items.count, continued: true))
            }
        }
        return (first, rest)
    }
}
