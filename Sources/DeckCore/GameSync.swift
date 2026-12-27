import Foundation

/// Una partita come sta in tabella: stessa partizione del suo mazzo, con `sk` = `<mazzo>#r#<partita>`. Le app
/// che non conoscono le partite scartano queste chiavi. Le eliminate restano come segnaposto, senza contenuto.
public struct RemoteGame: Equatable, Sendable {
    public var partition: String
    public var deckID: UUID
    public var id: UUID
    /// Millisecondi dell'ultima modifica.
    public var version: Int
    public var body: String?

    public var isDeleted: Bool { body == nil }
    public var key: String { Self.key(deck: deckID, game: id) }

    public static func key(deck: UUID, game: UUID) -> String { "\(deck.uuidString)#r#\(game.uuidString)" }

    public init(partition: String, deckID: UUID, id: UUID, version: Int, body: String?) {
        self.partition = partition
        self.deckID = deckID
        self.id = id
        self.version = version
        self.body = body
    }

    public init(_ value: Game, partition: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        self.init(
            partition: partition, deckID: value.deckID, id: value.id,
            version: RemoteDeck.version(of: value.updatedAt),
            body: String(decoding: try encoder.encode(value), as: UTF8.self))
    }

    public var value: Game? {
        guard let body, let value = try? JSONDecoder().decode(Game.self, from: Data(body.utf8)),
            value.id == id, value.deckID == deckID
        else { return nil }
        return value
    }

    var attributes: [String: Attribute] {
        var attributes: [String: Attribute] = [
            "pk": .string(partition), "sk": .string(key), "ver": .number(String(version)),
        ]
        if let body { attributes["body"] = .string(body) }
        return attributes
    }

    init?(attributes: [String: Attribute]) {
        guard case .string(let partition) = attributes["pk"], case .string(let key) = attributes["sk"],
            case .number(let number) = attributes["ver"], let version = Int(number)
        else { return nil }
        let parts = key.components(separatedBy: "#r#")
        guard parts.count == 2, let deckID = UUID(uuidString: parts[0]), let id = UUID(uuidString: parts[1])
        else { return nil }
        var body: String?
        if case .string(let value) = attributes["body"] { body = value }
        self.init(partition: partition, deckID: deckID, id: id, version: version, body: body)
    }
}

/// Cosa fare per allineare le partite: vince la modifica più recente e la partizione è quella del mazzo.
public struct GameSyncPlan: Sendable {
    public var uploads: [RemoteGame] = []
    public var downloads: [Game] = []
    public var removals: [Game] = []

    public init(
        local: [Game], decks: [Deck], deletions: [String: Date], remote: [RemoteGame],
        ignored: Set<UUID> = [], user: String
    ) throws {
        let mine = RemoteDeck.partition(user: user)
        let remoteByKey = Dictionary(grouping: remote, by: \.key)
        let localByKey = Dictionary(
            local.map { (RemoteGame.key(deck: $0.deckID, game: $0.id), $0) }, uniquingKeysWith: { a, _ in a })
        let shared = Dictionary(decks.map { ($0.id, $0.shared == true) }, uniquingKeysWith: { a, _ in a })

        for key in Set(remoteByKey.keys).union(localByKey.keys).sorted() {
            let items = remoteByKey[key] ?? []
            let live = items.filter { !$0.isDeleted }
            let latest = items.max { ($0.version, $0.isDeleted ? 0 : 1) < ($1.version, $1.isDeleted ? 0 : 1) }
            guard let deckID = localByKey[key]?.deckID ?? items.first?.deckID, !ignored.contains(deckID)
            else { continue }

            if let here = localByKey[key] {
                let version = RemoteDeck.version(of: here.updatedAt)
                if let latest, latest.isDeleted,
                    latest.version > version || (shared[deckID] == nil && live.isEmpty && latest.version >= version)
                {
                    removals.append(here)
                    continue
                }
                let there = live.max { $0.version < $1.version }
                var winner = here
                if let there, there.version > version {
                    guard let other = there.value else { continue }  // illeggibile: non si tocca nulla
                    winner = other
                    downloads.append(other)
                }
                let target = shared[deckID].map { $0 ? RemoteDeck.sharedPartition : mine }
                    ?? live.first?.partition ?? mine
                let wanted = RemoteDeck.version(of: winner.updatedAt)
                if !live.contains(where: { $0.partition == target && $0.version == wanted }) {
                    uploads.append(try RemoteGame(winner, partition: target))
                }
                for item in live where item.partition != target {
                    uploads.append(RemoteGame(
                        partition: item.partition, deckID: deckID, id: item.id, version: wanted, body: nil))
                }
            } else if let latest, !latest.isDeleted {
                if let deleted = deletions[key], RemoteDeck.version(of: deleted) >= latest.version {
                    for item in live {
                        uploads.append(RemoteGame(
                            partition: item.partition, deckID: deckID, id: item.id,
                            version: RemoteDeck.version(of: deleted), body: nil))
                    }
                } else if let value = latest.value {
                    downloads.append(value)
                }
            }
        }
    }
}
