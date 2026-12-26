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
    /// Il numero della versione, anche nei segnaposto: così non si riusa.
    public var number: Int?

    public var isDeleted: Bool { body == nil }
    public var key: String { Self.key(deck: deckID, version: id) }

    public static func key(deck: UUID, version: UUID) -> String { "\(deck.uuidString)#v#\(version.uuidString)" }

    public init(partition: String, deckID: UUID, id: UUID, version: Int, body: String?, number: Int? = nil) {
        self.partition = partition
        self.deckID = deckID
        self.id = id
        self.version = version
        self.body = body
        self.number = number
    }

    public init(_ value: DeckVersion, partition: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        self.init(
            partition: partition, deckID: value.deckID, id: value.id,
            version: RemoteDeck.version(of: value.updatedAt),
            body: String(decoding: try encoder.encode(value), as: UTF8.self), number: value.number)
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
        if let number { attributes["num"] = .number(String(number)) }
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
        var count: Int?
        if case .number(let value) = attributes["num"] { count = Int(value) }
        self.init(partition: partition, deckID: deckID, id: id, version: version, body: body, number: count)
    }
}

/// Cosa fare per allineare le versioni. Per ciascuna vince la modifica più recente, ma i riferimenti a PSO si
/// sommano; la partizione è quella del mazzo, così condividendolo le versioni lo seguono.
public struct VersionSyncPlan: Sendable {
    public var uploads: [RemoteVersion] = []
    /// Versioni nuove o cambiate da salvare in locale.
    public var downloads: [DeckVersion] = []
    /// Versioni locali eliminate (o non più condivise) altrove.
    public var removals: [DeckVersion] = []
    /// Il numero più alto mai usato in ciascun mazzo.
    public var highest: [UUID: Int] = [:]

    /// Una versione che resta, prima di controllare i numeri.
    private struct Kept {
        var here: DeckVersion?
        var merged: DeckVersion
        var live: [RemoteVersion]
        var target: String
    }

    /// - Parameters:
    ///   - decks: i mazzi dopo il loro allineamento.
    ///   - deletions: versioni eliminate qui e non ancora comunicate, per chiave.
    ///   - ignored: mazzi da non toccare.
    ///   - numbers: il numero più alto usato qui in ciascun mazzo.
    public init(
        local: [DeckVersion], decks: [Deck], deletions: [String: Date], remote: [RemoteVersion],
        ignored: Set<UUID> = [], numbers: [UUID: Int] = [:], user: String
    ) throws {
        let mine = RemoteDeck.partition(user: user)
        let remoteByKey = Dictionary(grouping: remote, by: \.key)
        let localByKey = Dictionary(
            local.map { (RemoteVersion.key(deck: $0.deckID, version: $0.id), $0) }, uniquingKeysWith: { a, _ in a })
        let shared = Dictionary(decks.map { ($0.id, $0.shared == true) }, uniquingKeysWith: { a, _ in a })

        var highest = numbers
        func use(_ number: Int?, in deck: UUID) {
            if let number { highest[deck] = max(highest[deck] ?? 0, number) }
        }
        for version in local { use(version.number, in: version.deckID) }
        for item in remote { use(item.value?.number ?? item.number, in: item.deckID) }

        var kept: [Kept] = []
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
                // La copia più recente fra qui e la tabella, con i riferimenti PSO di entrambe.
                let there = live.max { $0.version < $1.version }
                let other = there?.value
                if there != nil, other == nil { continue }  // contenuto illeggibile: non si tocca nulla
                var winner = here
                if let other, RemoteDeck.version(of: other.updatedAt) > version { winner = other }
                var merged = winner
                var changed = merged.addLinks((here.pso ?? []) + (other?.pso ?? []))
                if merged.number == nil { merged.number = here.number ?? other?.number }
                // Stessa data e numeri diversi (numerate da due dispositivi): per tutti vale il più basso.
                if let other, let a = here.number, let b = other.number, a != b,
                    RemoteDeck.version(of: other.updatedAt) == version
                {
                    merged.number = min(a, b)
                    changed = true
                }
                if changed { merged.updatedAt = merged.updatedAt.addingTimeInterval(0.001) }
                // Senza mazzo (eliminato) le versioni restano dove sono.
                let target = shared[deckID].map { $0 ? RemoteDeck.sharedPartition : mine }
                    ?? live.first?.partition ?? mine
                kept.append(Kept(here: here, merged: merged, live: live, target: target))
            } else if let latest, !latest.isDeleted {
                if let deleted = deletions[key], RemoteDeck.version(of: deleted) >= latest.version {
                    for item in live {
                        uploads.append(RemoteVersion(
                            partition: item.partition, deckID: deckID, id: item.id,
                            version: RemoteDeck.version(of: deleted), body: nil,
                            number: item.value?.number ?? item.number))
                    }
                } else if let value = latest.value {
                    kept.append(Kept(here: nil, merged: value, live: live, target: latest.partition))
                }
            }
        }

        // Numeri mancanti o doppi: si sistemano mazzo per mazzo.
        for (deckID, group) in Dictionary(grouping: kept.map(\.merged), by: \.deckID) {
            for changed in group.numbering(after: highest[deckID] ?? 0) {
                if let i = kept.firstIndex(where: { $0.merged.id == changed.id && $0.merged.deckID == deckID }) {
                    kept[i].merged = changed
                }
                use(changed.number, in: deckID)
            }
        }
        self.highest = highest

        for item in kept {
            let merged = item.merged
            if merged != item.here { downloads.append(merged) }
            let wanted = RemoteDeck.version(of: merged.updatedAt)
            // Una versione che qui non c'era si ricarica solo se è cambiata.
            if item.here == nil, item.live.contains(where: { $0.value == merged }) { continue }
            if !item.live.contains(where: { $0.partition == item.target && $0.version == wanted }) {
                uploads.append(try RemoteVersion(merged, partition: item.target))
            }
            guard item.here != nil else { continue }
            for copy in item.live where copy.partition != item.target {
                uploads.append(RemoteVersion(
                    partition: copy.partition, deckID: merged.deckID, id: copy.id, version: wanted, body: nil,
                    number: merged.number))
            }
        }
    }
}
