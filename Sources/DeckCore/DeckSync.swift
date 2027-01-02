import Foundation

/// Un mazzo come sta in tabella. I mazzi eliminati restano come segnaposto, senza contenuto.
public struct RemoteDeck: Equatable, Sendable {
    public static let sharedPartition = "SHARED"
    public static func partition(user: String) -> String { "USER#\(user)" }
    private static let teamPrefix = "TEAM#"
    public static func partition(team: String) -> String { teamPrefix + team }

    /// Dove sta un mazzo in tabella, secondo con chi è condiviso.
    static func partition(of deck: Deck, user: String) -> String {
        switch deck.audience {
        case .personal: partition(user: user)
        case .everyone: sharedPartition
        case .team(let team): partition(team: team)
        }
    }

    private static func audience(of partition: String) -> DeckAudience {
        if partition == sharedPartition { return .everyone }
        return partition.hasPrefix(teamPrefix) ? .team(String(partition.dropFirst(teamPrefix.count))) : .personal
    }

    public var partition: String
    public var id: UUID
    /// Millisecondi dell'ultima modifica.
    public var version: Int
    /// JSON del mazzo; nil se eliminato.
    public var body: String?

    public var isDeleted: Bool { body == nil }

    public init(partition: String, id: UUID, version: Int, body: String?) {
        self.partition = partition
        self.id = id
        self.version = version
        self.body = body
    }

    public static func version(of date: Date) -> Int { Int((date.timeIntervalSince1970 * 1000).rounded()) }

    public init(deck: Deck, partition: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        self.init(
            partition: partition, id: deck.id, version: Self.version(of: deck.updatedAt),
            body: String(decoding: try encoder.encode(deck), as: UTF8.self))
    }

    /// Il mazzo contenuto; la condivisione dipende dalla partizione in cui si trova.
    public var deck: Deck? {
        guard let body, var deck = try? JSONDecoder().decode(Deck.self, from: Data(body.utf8)), deck.id == id
        else { return nil }
        deck.audience = Self.audience(of: partition)
        return deck
    }

    var attributes: [String: Attribute] {
        var attributes: [String: Attribute] = [
            "pk": .string(partition), "sk": .string(id.uuidString), "ver": .number(String(version)),
        ]
        if let body { attributes["body"] = .string(body) }
        return attributes
    }

    init?(attributes: [String: Attribute]) {
        guard case .string(let partition) = attributes["pk"], case .string(let key) = attributes["sk"],
            let id = UUID(uuidString: key), case .number(let number) = attributes["ver"], let version = Int(number)
        else { return nil }
        var body: String?
        if case .string(let value) = attributes["body"] { body = value }
        self.init(partition: partition, id: id, version: version, body: body)
    }
}

/// Cosa fare per allineare i mazzi locali e la tabella. Vince la modifica più recente.
public struct SyncPlan: Sendable {
    /// Da scrivere in tabella.
    public var uploads: [RemoteDeck] = []
    /// Mazzi nuovi o più recenti da salvare in locale.
    public var downloads: [Deck] = []
    /// Mazzi locali eliminati (o non più condivisi) altrove.
    public var removals: [UUID] = []

    /// - Parameters:
    ///   - deletions: mazzi eliminati qui e non ancora comunicati.
    ///   - ignored: mazzi da non toccare (per esempio il cui file locale non si legge).
    ///   - user: utente collegato.
    ///   - teams: i team di cui fa parte. Un mazzo di un altro team si toglie da qui: non è più suo.
    public init(
        local: [Deck], deletions: [UUID: Date], remote: [RemoteDeck], ignored: Set<UUID> = [], user: String,
        teams: Set<String> = []
    ) throws {
        let remoteByID = Dictionary(grouping: remote, by: \.id)
        let localByID = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        for id in Set(remoteByID.keys).union(localByID.keys).sorted(by: { $0.uuidString < $1.uuidString })
        where !ignored.contains(id) {
            let items = remoteByID[id] ?? []
            // La versione più recente; a parità, quella non eliminata (è un cambio di condivisione).
            let latest = items.max { ($0.version, $0.isDeleted ? 0 : 1) < ($1.version, $1.isDeleted ? 0 : 1) }

            if let deck = localByID[id] {
                if let team = deck.team, !teams.contains(team) {
                    // Uscito dal team: là non si può più scrivere, e ricaricarlo altrove ne farebbe un doppione. Se
                    // intanto il mazzo è passato dove si può ancora vedere, si prende quello.
                    if let latest, !latest.isDeleted {
                        if let other = latest.deck { downloads.append(other) }
                    } else {
                        removals.append(id)
                    }
                    continue
                }
                let version = RemoteDeck.version(of: deck.updatedAt)
                if let latest, latest.version > version {
                    if latest.isDeleted {
                        removals.append(id)
                    } else if let newer = latest.deck {
                        downloads.append(newer)
                    }  // contenuto illeggibile (app più recente?): non si tocca nulla
                    continue
                }
                let target = RemoteDeck.partition(of: deck, user: user)
                if !items.contains(where: { $0.partition == target && $0.version == version && !$0.isDeleted }) {
                    uploads.append(try RemoteDeck(deck: deck, partition: target))
                }
                // Cambiata la condivisione: la vecchia copia va segnata come eliminata.
                for item in items where item.partition != target && !item.isDeleted {
                    uploads.append(RemoteDeck(partition: item.partition, id: id, version: version, body: nil))
                }
            } else if let latest, !latest.isDeleted {
                if let deleted = deletions[id], RemoteDeck.version(of: deleted) >= latest.version {
                    for item in items where !item.isDeleted {
                        uploads.append(RemoteDeck(
                            partition: item.partition, id: id, version: RemoteDeck.version(of: deleted), body: nil))
                    }
                } else if let deck = latest.deck {
                    downloads.append(deck)
                }
            }
        }
    }
}
