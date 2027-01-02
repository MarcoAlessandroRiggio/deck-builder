import Foundation

/// Una versione come sta in tabella: stessa partizione del suo mazzo, con `sk` = `<mazzo>#v#<versione>`. Le app
/// che non conoscono le versioni scartano queste chiavi perché non sono un UUID. Le eliminate restano come
/// segnaposto, senza contenuto.
public struct RemoteVersion: Equatable, Sendable {
    public var partition: String
    public var deckID: UUID
    public var id: UUID
    /// Millisecondi dell'ultima modifica.
    public var version: Int
    public var body: String?

    public var isDeleted: Bool { body == nil }
    public var key: String { Self.key(deck: deckID, version: id) }

    public static func key(deck: UUID, version: UUID) -> String { "\(deck.uuidString)#v#\(version.uuidString)" }

    public init(partition: String, deckID: UUID, id: UUID, version: Int, body: String?) {
        self.partition = partition
        self.deckID = deckID
        self.id = id
        self.version = version
        self.body = body
    }

    public init(_ value: DeckVersion, partition: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        self.init(
            partition: partition, deckID: value.deckID, id: value.id,
            version: RemoteDeck.version(of: value.updatedAt),
            body: String(decoding: try encoder.encode(value), as: UTF8.self))
    }

    public var value: DeckVersion? {
        guard let body, let value = try? JSONDecoder().decode(DeckVersion.self, from: Data(body.utf8)),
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
        let parts = key.components(separatedBy: "#v#")
        guard parts.count == 2, let deckID = UUID(uuidString: parts[0]), let id = UUID(uuidString: parts[1])
        else { return nil }
        var body: String?
        if case .string(let value) = attributes["body"] { body = value }
        self.init(partition: partition, deckID: deckID, id: id, version: version, body: body)
    }
}

/// Cosa fare per allineare le versioni. Per ciascuna vince la modifica più recente; la partizione è quella del mazzo, così condividendolo le versioni lo seguono.
public struct VersionSyncPlan: Sendable {
    public var uploads: [RemoteVersion] = []
    /// Versioni nuove o cambiate da salvare in locale.
    public var downloads: [DeckVersion] = []
    /// Versioni locali eliminate (o non più condivise) altrove.
    public var removals: [DeckVersion] = []

    /// - Parameters:
    ///   - decks: i mazzi dopo il loro allineamento.
    ///   - deletions: versioni eliminate qui e non ancora comunicate, per chiave.
    ///   - ignored: mazzi da non toccare.
    ///   - left: mazzi tolti da qui perché si è usciti dal loro team.
    public init(
        local: [DeckVersion], decks: [Deck], deletions: [String: Date], remote: [RemoteVersion],
        ignored: Set<UUID> = [], left: Set<UUID> = [], user: String
    ) throws {
        let mine = RemoteDeck.partition(user: user)
        let remoteByKey = Dictionary(grouping: remote, by: \.key)
        let localByKey = Dictionary(
            local.map { (RemoteVersion.key(deck: $0.deckID, version: $0.id), $0) }, uniquingKeysWith: { a, _ in a })
        let partitions = Dictionary(
            decks.map { ($0.id, RemoteDeck.partition(of: $0, user: user)) }, uniquingKeysWith: { a, _ in a })

        for key in Set(remoteByKey.keys).union(localByKey.keys).sorted() {
            let items = remoteByKey[key] ?? []
            let live = items.filter { !$0.isDeleted }
            let latest = items.max { ($0.version, $0.isDeleted ? 0 : 1) < ($1.version, $1.isDeleted ? 0 : 1) }
            guard let deckID = localByKey[key]?.deckID ?? items.first?.deckID, !ignored.contains(deckID)
            else { continue }

            if let here = localByKey[key] {
                // Le versioni restano al team, come il mazzo: qui non devono diventare personali.
                if left.contains(deckID), partitions[deckID] == nil, live.isEmpty {
                    removals.append(here)
                    continue
                }
                let version = RemoteDeck.version(of: here.updatedAt)
                if let latest, latest.isDeleted,
                    latest.version > version || (partitions[deckID] == nil && live.isEmpty && latest.version >= version)
                {
                    removals.append(here)
                    continue
                }
                // La copia più recente fra qui e la tabella.
                let there = live.max { $0.version < $1.version }
                let other = there?.value
                if there != nil, other == nil { continue }  // contenuto illeggibile: non si tocca nulla
                var newest = here
                if let other, RemoteDeck.version(of: other.updatedAt) > version { newest = other }
                if newest != here { downloads.append(newest) }
                // Senza mazzo (eliminato) le versioni restano dove sono.
                let target = partitions[deckID] ?? live.first?.partition ?? mine
                let wanted = RemoteDeck.version(of: newest.updatedAt)
                if !live.contains(where: { $0.partition == target && $0.version == wanted }) {
                    uploads.append(try RemoteVersion(newest, partition: target))
                }
                for item in live where item.partition != target {
                    uploads.append(RemoteVersion(
                        partition: item.partition, deckID: deckID, id: item.id, version: wanted, body: nil))
                }
            } else if let latest, !latest.isDeleted {
                if let deleted = deletions[key], RemoteDeck.version(of: deleted) >= latest.version {
                    for item in live {
                        uploads.append(RemoteVersion(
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
