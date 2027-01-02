import Foundation
import Testing

@testable import DeckCore

/// I casi di `Tests/Shared/cases.json`, che prova anche il sito (`web/test/shared.test.ts`): `DeckCore` è il
/// riferimento e `expected` è ciò che risponde. Per aggiungere un caso si scrive l'ingresso, poi
/// `SHARED_CASES_WRITE=1 swift test --filter SharedCases` completa i risultati: vanno riletti prima del commit.
@Suite struct SharedCases {
    private typealias Object = [String: JSONValue]

    private static let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Shared/cases.json")

    @Test func deckCoreAnswersAsRecorded() throws {
        let data = try Data(contentsOf: Self.file)
        var sections = try JSONDecoder().decode(Object.self, from: data)
        let catalog = CardCatalog(cards: try sections["catalog"].read([Card].self))
        let library = CardCatalog(cards: try sections["library"].read([Card].self))
        let analyticsCatalog = CardCatalog(cards: try sections["analyticsCatalog"].read([Card].self))
        let answers: [String: (Object) throws -> JSONValue] = [
            "formats": format, "versionFormats": versionFormat, "restoring": restoring, "sync": sync,
            "versionSync": versionSync, "applying": applying,
            "operations": { try self.operations($0, catalog: catalog) },
            "rules": { try self.rules($0, catalog: catalog) },
            "fingerprints": { .string(DeckVersion.fingerprint(try $0["entries"].read())) },
            "searches": { try self.search($0, catalog: library) },
            "comparisons": { try self.comparison($0, catalog: library) }, "versionLists": versionList,
            "groupings": { try self.grouping($0, catalog: library) },
            "tagSuggestions": {
                .of(try $0["deck"].read(Deck.self).tagSuggestions(among: try $0["decks"].read()))
            },
            "exports": { .string(Decklist.export(try $0["deck"].read(), catalog: library)) },
            "imports": { try self.importing($0, catalog: library) },
            "moveTargets": {
                .of(Zone.moveTargets(for: catalog[try $0["card"].read()], from: try $0["from"].read()))
            },
            "hashes": { .string(Decklist.hash(try $0["text"].read())) },
            "analytics": { try self.analytics($0, catalog: analyticsCatalog) },
            "odds": { try self.odds($0, catalog: analyticsCatalog) },
            "thresholdTables": { try self.thresholdTable($0, catalog: analyticsCatalog) },
            "merlin": { try self.merlin($0, catalog: analyticsCatalog) },
            "hands": hand,
            "handSides": {
                .number(HandLayout.side(
                    sites: try $0["sites"].read(), spells: try $0["spells"].read(), width: try $0["width"].read(),
                    height: try $0["height"].read()))
            },
            "liveMessages": { self.liveMessage(LiveMessage(try $0["text"].read())) },
            "liveAuthorizations": {
                .of(LiveProtocol.authorization(
                    channel: try $0["channel"].read(String?.self),
                    endpoint: .init(host: "api.test", realtime: "rt.test"),
                    credentials: .init(accessKeyID: "AKID", secretAccessKey: "chiave", sessionToken: "sessione"),
                    date: Date(timeIntervalSince1970: 1_798_804_800)))
            },
            "psoBodies": { try self.psoBody($0, catalog: library) },
            "psoTakings": { try self.psoTaking($0, catalog: library) },
            "psoStatuses": { try self.psoStatus($0, catalog: library) },
            "psoCandidates": {
                .of(PSOSync.linkCandidates(
                    for: try $0["deck"].read(), account: try $0["account"].read(), remote: try $0["remote"].read(),
                    library: try $0["decks"].read()).map(\.id))
            },
        ]
        #expect(Set(sections.keys) == Set(answers.keys).union(["catalog", "library", "analyticsCatalog"]))
        let writing = ProcessInfo.processInfo.environment["SHARED_CASES_WRITE"] != nil
        for (section, answer) in answers {
            guard case .array(var cases) = sections[section] else {
                Issue.record("Manca la sezione \(section)")
                continue
            }
            #expect(!cases.isEmpty)
            for index in cases.indices {
                guard case .object(var values) = cases[index] else { throw CocoaError(.coderReadCorrupt) }
                let result = try answer(values)
                if writing {
                    values["expected"] = result
                    cases[index] = .object(values)
                } else {
                    #expect(values["expected"] == result, "\(section): \(values["name"] ?? .number(Double(index)))")
                }
            }
            sections[section] = .array(cases)
        }
        if writing { try write(sections) }
    }

    /// Un caso per riga: così le differenze si leggono.
    private func write(_ sections: Object) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        func text(_ value: JSONValue) throws -> String { String(decoding: try encoder.encode(value), as: UTF8.self) }
        let blocks = try sections.sorted { $0.key < $1.key }.map { name, value in
            guard case .array(let cases) = value else { throw CocoaError(.coderReadCorrupt) }
            return "\"\(name)\": [\n" + (try cases.map(text)).joined(separator: ",\n") + "\n]"
        }
        try Data("{\n\(blocks.joined(separator: ",\n"))\n}\n".utf8).write(to: Self.file)
    }

    // MARK: Formato

    private func format(_ input: Object) throws -> JSONValue {
        let partition = try input["shared"].read(Bool.self) ? RemoteDeck.sharedPartition : "USER#a"
        return .of(RemoteDeck(partition: partition, id: try input["id"].read(), version: 0, body: try input["body"].read()).deck)
    }

    private func versionFormat(_ input: Object) throws -> JSONValue {
        .of(RemoteVersion(
            partition: "USER#a", deckID: try input["deckID"].read(), id: try input["id"].read(), version: 0,
            body: try input["body"].read()).value)
    }

    // MARK: Modifiche e regole

    private func operations(_ input: Object, catalog: CardCatalog) throws -> JSONValue {
        struct Operation: Decodable {
            var op: String
            var card, entry, tag, name, from: String?
            var cards: [String]?
            var zone: Zone?
            var to: String?
            var by, count, copies: Int?
            var on, keep: Bool?
            var entries: [DeckEntry]?
        }
        var deck = try input["deck"].read(Deck.self)
        for step in try input["ops"].read([Operation].self) {
            switch step.op {
            case "adjust": deck.adjust(try need(step.card), in: try need(step.zone), by: try need(step.by))
            case "add":
                deck.add(try need(catalog[try need(step.card)]), to: step.zone, count: step.count ?? 1)
            case "move":
                let zone = try need(step.to.flatMap(Zone.init))
                if let entry = deck.entries.first(where: { $0.id == step.entry }) {
                    deck.move(entry, to: zone, catalog: catalog)
                }
            case "drag":
                let zone = try need(step.to.flatMap(Zone.init))
                deck.drag(try need(step.entry), to: zone, catalog: catalog, copies: step.copies)
            case "searchAdjust":
                deck.searchAdjust(try need(catalog[try need(step.card)]), in: try need(step.zone), by: try need(step.by))
            case "remove": deck.removeEntries(Set(try need(step.cards)))
            case "setFolder": deck.setFolder(step.name)
            case "addTag": deck.addTag(try need(step.tag))
            case "setTag":
                deck.setTag(try need(step.tag), on: try need(step.cards), enabled: try need(step.on))
            case "retag":
                deck.retag(try need(step.cards), from: step.from, to: step.to, keepSource: try need(step.keep))
            case "renameTag": deck.renameTag(try need(step.tag), to: try need(step.to))
            case "deleteTag": deck.deleteTag(try need(step.tag))
            case "restoreList":
                var version = DeckVersion(deck: deck)
                version.entries = try need(step.entries)
                deck.restoreList(from: version)
            default: Issue.record("Operazione sconosciuta: \(step.op)")
            }
        }
        return .of(deck)
    }

    /// Le carte trovate, in ordine, e quella che Invio aggiunge.
    private func search(_ input: Object, catalog: CardCatalog) throws -> JSONValue {
        struct Input: Decodable {
            var text, type, rarity, set: String?
            var elements: Set<Element>?
            var cost, power: Int?
        }
        let input = try input["filter"].read(Input.self)
        var filter = CardFilter()
        filter.text = input.text ?? ""
        (filter.type, filter.rarity, filter.set) = (input.type, input.rarity, input.set)
        (filter.elements, filter.cost, filter.power) = (input.elements ?? [], input.cost, input.power)
        let results = catalog.search(filter)
        return .object([
            "cards": .of(results.map(\.slug)), "best": .of(CardCatalog.best(in: results, for: filter.text)?.slug),
        ])
    }

    /// Le due liste scelte e le loro differenze.
    private func comparison(_ input: Object, catalog: CardCatalog) throws -> JSONValue {
        let decks = try input["decks"].read([Deck].self)
        let versions = try input["versions"].read([DeckVersion].self)
        var comparison = Comparison(deckID: try input["deckID"].read(UUID?.self))
        comparison.source = try need(
            ["deck": Comparison.Source.deck, "text": .text, "version": .version][try input["source"].read(String.self)])
        comparison.otherID = try input["otherID"].read(UUID?.self)
        comparison.fromVersionID = try input["from"].read(UUID?.self)
        comparison.toVersionID = try input["to"].read(UUID?.self)
        comparison.text = try input["text"].read()
        let diff = comparison.diff(among: decks, versions: versions, catalog: catalog)
        func plain(_ sections: [DeckDiff.Section]) -> JSONValue {
            .array(sections.map { section in
                .object(["zone": .of(section.zone), "rows": .array(section.rows.map {
                    .array([.string($0.card), .string($0.name), .of($0.mine), .of($0.theirs), .of($0.delta)])
                })])
            })
        }
        return .object([
            "base": .of(comparison.base(among: decks, versions: versions)?.entries),
            "other": .of(comparison.other(among: decks, versions: versions, catalog: catalog)?.entries),
            "candidates": .of(comparison.candidates(among: decks).map(\.id)),
            "unknown": .of(comparison.unknown(catalog: catalog)),
            "all": diff.map { plain($0.visibleSections(includingEqual: true)) } ?? .null,
            "changed": diff.map { plain($0.visibleSections(includingEqual: false)) } ?? .null,
            "counts": .of([diff?.added ?? 0, diff?.removed ?? 0]),
        ])
    }

    /// L'ordine delle versioni e quando se ne scrive una nuova.
    private func versionList(_ input: Object) throws -> JSONValue {
        let versions = try input["versions"].read([DeckVersion].self)
        let deck = try input["deck"].read(Deck.self)
        return .object([
            "order": .of(versions.newestFirst.map(\.id)),
            "previous": .of(versions.newestFirst.map { versions.previous(of: $0)?.id }),
            "matching": .of(versions.newestFirst.map { $0.matches(deck) }),
            "saving": .of(versions.saving(deck)?.entries),
            "preserving": .of(versions.preserving(deck)?.entries),
        ])
    }

    /// Le sezioni dell'elenco, della galleria e del mazzo accanto alla ricerca; dei tag, dove si può rilasciare.
    private func grouping(_ input: Object, catalog: CardCatalog) throws -> JSONValue {
        let deck = try input["deck"].read(Deck.self)
        let grouping = try need(Grouping(rawValue: try input["by"].read()))
        func plain(_ group: DeckGroup) -> JSONValue {
            .object(["title": .string(group.title), "count": .of(group.count), "items": .of(group.items.map(\.id))])
        }
        let parts = deck.sections(by: grouping, catalog: catalog)
        return .object([
            "main": .array(parts.main.map(plain)),
            "side": .array([Zone.atlas, .collection, .maybeboard].map { zone in
                let groups = deck.groups(in: [zone], by: grouping == .tag ? .zone : grouping, catalog: catalog)
                return .array((zone == .maybeboard ? DeckGroup.separatedByKind(groups) : groups).map(plain))
            }),
            "types": .array(deck.typeSections(catalog: catalog).map(plain)),
            "gallery": .array(deck.gallerySections(by: grouping, catalog: catalog).map {
                .object(["title": .string($0.title), "zone": .of($0.zone), "items": .of($0.group.items.map(\.id))])
            }),
            "tags": .array(parts.main.map { group in
                switch deck.tagDestination(of: group, grouping: grouping) {
                case nil: .null
                case .untagged: .object([:])
                case .tag(let name): .object(["name": .string(name)])
                }
            }),
        ])
    }

    private func importing(_ input: Object, catalog: CardCatalog) throws -> JSONValue {
        let result = Decklist.parse(try input["text"].read(), name: "Lista", catalog: catalog)
        return .object(["entries": .of(result.deck.entries), "unknown": .of(result.unknown)])
    }

    private func rules(_ input: Object, catalog: CardCatalog) throws -> JSONValue {
        let deck = try input["deck"].read(Deck.self)
        var room: Object = [:]
        for card in catalog.cards {
            room[card.slug] = .object(Dictionary(uniqueKeysWithValues: Zone.allCases.map {
                ($0.rawValue, .of(deck.room(for: card, in: $0)))
            }))
        }
        let drags = deck.entries.flatMap { entry in
            Zone.allCases.filter { deck.canDrag(entry.id, to: $0, catalog: catalog) }.map { "\(entry.id) \($0.rawValue)" }
        }
        let main = deck.entries.map { deck.mainZone(forEntry: $0.id, catalog: catalog) }
        return .object([
            "issues": .of(DeckRules.issues(for: deck, catalog: catalog)), "room": .object(room), "drags": .of(drags),
            "mainZones": .of(main),
        ])
    }

    private func restoring(_ input: Object) throws -> JSONValue {
        .of(Deck.restoring(
            try input["before"].read(), undoing: try input["after"].read(), from: try input["current"].read()))
    }

    // MARK: Analytics

    /// L'ordine delle somme cambia le ultime cifre: si confrontano le prime nove dopo la virgola.
    private func rounded(_ value: Double) -> Double { (value * 1e9).rounded() / 1e9 }

    private func analytics(_ input: Object, catalog: CardCatalog) throws -> JSONValue {
        let deck: Deck = try input["deck"].read()
        let stats = DeckStats(deck: deck, catalog: catalog)
        let courts = CourtIndex(deck: deck, catalog: catalog)
        let atlas = AtlasComposition(deck: deck, catalog: catalog)
        return .object([
            "curve": .array(stats.curveSlices.map { .array([.of($0.cost), .string($0.type), .of($0.count)]) }),
            "types": .array(stats.typeCounts.map { .array([.string($0.type), .of($0.count)]) }),
            "average": .number(rounded(stats.averageCost)),
            "elements": .array(Element.allCases.map {
                .of([stats.elementCards[$0] ?? 0, stats.maxThreshold[$0] ?? 0, stats.siteThreshold[$0] ?? 0])
            }),
            "atlas": .object([
                "total": .of(atlas.total), "multiple": .of(atlas.multiple), "none": .of(atlas.none),
                "fromText": .of(atlas.fromText),
                "rows": .array(atlas.rows.map {
                    .object([
                        "element": .string($0.element.rawValue), "sites": .of($0.sites), "asked": .of($0.asked),
                        "given": .of($0.given), "askedShare": .number(rounded($0.askedShare)),
                        "givenShare": .number(rounded($0.givenShare)), "short": .of($0.isShort),
                    ])
                }),
            ]),
            "courts": courts.map {
                .object([
                    "elites": .of($0.elites), "uniques": .of($0.uniques), "spells": .of($0.spells),
                    "tax": .number(rounded($0.tax)), "score": .of($0.score), "verdict": .string($0.verdict.label),
                ])
            } ?? .null,
            "spellbook": .of(ThresholdOdds.spellbookCards(in: deck, catalog: catalog).map(\.slug)),
            "textSites": .of(ThresholdOdds.textSites(in: deck, catalog: catalog).map(\.slug)),
        ])
    }

    private func odds(_ input: Object, catalog: CardCatalog) throws -> JSONValue {
        let threshold = try input["threshold"].read([String: Int].self)
        var requirement = ThresholdRequirement(cost: try input["cost"].read())
        for element in Element.allCases { requirement[element] = threshold[element.rawValue] ?? 0 }
        let values = ThresholdOdds.probabilities(
            of: requirement, sites: try input["sites"].read(),
            in: AtlasProfile(deck: try input["deck"].read(), catalog: catalog), mulligan: try input["mulligan"].read())
        return .object(["label": .string(requirement.label), "values": .of(values.map(rounded))])
    }

    private func thresholdTable(_ input: Object, catalog: CardCatalog) throws -> JSONValue {
        let table = ThresholdTable(
            deck: try input["deck"].read(), catalog: catalog, mulligan: try input["mulligan"].read())
        return .object([
            "sites": .of(table.sites),
            "rows": .array(table.rows.map { row in
                .object([
                    "kind": .string("\(row.kind)"), "label": .string(row.requirement.label),
                    "values": .of(row.values.map { $0.map(rounded) }),
                    "weakness": .of(row.values.map { $0.map { rounded(ThresholdTable.weakness($0)) } }),
                ])
            }),
        ])
    }

    private func merlin(_ input: Object, catalog: CardCatalog) throws -> JSONValue {
        let index = MerlinIndex(
            deck: try input["deck"].read(), catalog: catalog, sharePercent: try input["share"].read(),
            sites: try input["sites"].read())
        guard let index else { return .null }
        return .object([
            "sites": .of(index.sites), "access": .number(rounded(index.access)),
            "accessVerdict": .string(index.accessVerdict.label), "share": .number(rounded(index.share)),
            "goodShare": .number(index.goodShare), "shareVerdict": .string(index.shareVerdict.label),
            "magics": .of(index.magics), "spells": .of(index.spells), "inDeck": .of(index.inDeck),
            "score": .of(index.score), "verdict": .string(index.verdict.label),
        ])
    }

    // MARK: Play Sorcery Online

    /// Il risultato, oppure il messaggio dell'errore.
    /// `steps`: il nome di un mazzo da cui pescare, i numeri delle carte da cambiare, o una carta e dove spostarla.
    private func hand(_ input: Object) throws -> JSONValue {
        var hand = SampleHand(atlas: try input["atlas"].read(), spellbook: try input["spellbook"].read())
        for step in try input["steps"].read([JSONValue].self) {
            switch step {
            case .string: hand.draw(try JSONValue?.some(step).read())
            case .object(let move):
                hand.move(try move["move"].read(), to: try need(SampleHand.Place(rawValue: try move["to"].read())))
            default: hand.mulligan(try JSONValue?.some(step).read())
            }
        }
        func plain(_ place: SampleHand.Place) -> JSONValue {
            .of(hand.cards(in: place).map { "\($0.id) \($0.zone.rawValue)/\($0.card)" })
        }
        return .object([
            "cards": plain(.hand), "cemetery": plain(.cemetery), "banished": plain(.banished), "latest": .of(hand.latest.sorted()),
            "canMulligan": .bool(hand.canMulligan),
            "remaining": .of([hand.remaining(.atlas), hand.remaining(.spellbook)]),
        ])
    }

    private func outcome(_ work: () throws -> JSONValue) throws -> JSONValue {
        do { return try work() } catch let error as PSOError {
            return .object(["error": .string(error.localizedDescription)])
        }
    }

    private func psoBody(_ input: Object, catalog: CardCatalog) throws -> JSONValue {
        let deck: Deck = try input["deck"].read()
        let current = try input["current"].read(PSODeck?.self)
        return try outcome { .of(try PSOSync.body(for: deck, current: current, catalog: catalog)) }
    }

    /// Il mazzo con la versione di PSO, se i due sono uguali e il collegamento a quello che c'è già.
    private func psoTaking(_ input: Object, catalog: CardCatalog) throws -> JSONValue {
        let deck: Deck = try input["deck"].read()
        let remote: PSODeck = try input["remote"].read()
        let account: String = try input["account"].read()
        return .object([
            "taken": try outcome { .of(try PSOSync.taking(remote, account: account, into: deck, catalog: catalog)) },
            "matches": .of(PSOSync.matches(remote, deck, catalog: catalog)),
            "adopted": .of(PSOLink.adopting(remote, deck: deck, catalog: catalog)),
        ])
    }

    /// `revision` è quella dell'ultimo allineamento (nil: mai collegato); `changed` aggiunge una carta dopo.
    private func psoStatus(_ input: Object, catalog: CardCatalog) throws -> JSONValue {
        var deck: Deck = try input["deck"].read()
        let account: String = try input["account"].read()
        if let revision = try input["revision"].read(String?.self) {
            let fingerprint = PSOSync.fingerprint(deck, catalog: catalog)
            deck.setPSOLink(PSOLink(deckID: "r1", revision: revision, fingerprint: fingerprint), for: account)
        }
        if try input["changed"].read(Bool.self) { deck.adjust("blaze", in: .spellbook, by: 1) }
        let status = PSOSync.status(
            of: deck, account: account, remote: try input["remote"].read([PSODeck]?.self), catalog: catalog)
        return .object(["text": .string(status.text), "action": .string("\(status.action)")])
    }

    // MARK: Sincronizzazione

    /// In ingresso il contenuto è un oggetto, oppure un testo quando non deve potersi leggere.
    private func liveMessage(_ message: LiveMessage) -> JSONValue {
        switch message {
        case .connected(let timeout): .object(["connected": .of(Int(timeout / .milliseconds(1)))])
        case .subscribed(let id): .object(["subscribed": .string(id)])
        case .refused(let reason): .object(["refused": .string(reason)])
        case .changes(let changes): .object(["changes": .of(changes)])
        case .other: .object([:])
        }
    }

    private func body(_ value: JSONValue?) throws -> String? {
        switch value {
        case nil, .null: nil
        case .string(let text): text
        case .some(let value): String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        }
    }

    private func ids<Value: Decodable>(_ value: JSONValue?, as type: Value.Type) throws -> [UUID: Value] {
        let values = try value.read([String: Value].self)
        return Dictionary(uniqueKeysWithValues: try values.map { (try need(UUID(uuidString: $0.key)), $0.value) })
    }

    private func item(_ partition: String, _ key: String, _ version: Int, _ body: String?) throws -> JSONValue {
        let content = try body.map { try JSONDecoder().decode(JSONValue.self, from: Data($0.utf8)) }
        return .object([
            "pk": .string(partition), "sk": .string(key), "version": .of(version), "body": content ?? .null,
        ])
    }

    private func sync(_ input: Object) throws -> JSONValue {
        let remote = try input["remote"].read([Object].self).map {
            RemoteDeck(
                partition: try $0["partition"].read(), id: try $0["id"].read(), version: try $0["version"].read(),
                body: try body($0["body"]))
        }
        let plan = try SyncPlan(
            local: try input["local"].read(), deletions: try ids(input["deletions"], as: Date.self), remote: remote,
            ignored: try input["ignored"].read(), user: try input["user"].read(),
            teams: input["teams"] == nil ? [] : try input["teams"].read())
        return .object([
            "uploads": .array(try plan.uploads.map { try item($0.partition, $0.id.uuidString, $0.version, $0.body) }),
            "downloads": .of(plan.downloads), "removals": .of(plan.removals),
        ])
    }

    private func versionSync(_ input: Object) throws -> JSONValue {
        let remote = try input["remote"].read([Object].self).map {
            RemoteVersion(
                partition: try $0["partition"].read(), deckID: try $0["deckID"].read(), id: try $0["id"].read(),
                version: try $0["version"].read(), body: try body($0["body"]))
        }
        let plan = try VersionSyncPlan(
            local: try input["local"].read(), decks: try input["decks"].read(),
            deletions: try input["deletions"].read(), remote: remote, ignored: try input["ignored"].read(),
            left: input["left"] == nil ? [] : try input["left"].read(), user: try input["user"].read())
        return .object([
            "uploads": .array(try plan.uploads.map { try item($0.partition, $0.key, $0.version, $0.body) }),
            "downloads": .of(plan.downloads), "removals": .of(plan.removals),
        ])
    }

    private func applying(_ input: Object) throws -> JSONValue {
        var plan = try SyncPlan(local: [], deletions: [:], remote: [], user: "a")
        plan.downloads = try input["downloads"].read()
        plan.removals = try input["removals"].read()
        let local = try ids(input["local"], as: Date.self)
        let snapshot = try ids(input["snapshot"], as: Date.self)
        let deletions = try ids(input["deletions"], as: Date.self)
        return .object([
            "downloads": .of(plan.downloadsToApply(local: local, snapshot: snapshot, deletions: deletions).map(\.id)),
            "removals": .of(plan.removalsToApply(local: local, snapshot: snapshot)),
        ])
    }
}

/// Come `#require`, che dentro altre macro e con i `Bool?` dà avvisi.
private func need<Value>(_ value: Value?) throws -> Value {
    guard let value else { throw CocoaError(.coderValueNotFound) }
    return value
}

extension JSONValue {
    fileprivate static func of(_ value: some Encodable) -> JSONValue {
        // Un valore solo (o nil) non sta da sé in un JSON per tutte le versioni di Foundation: si passa da un elenco.
        guard let data = try? JSONEncoder().encode([value]),
            let list = try? JSONDecoder().decode([JSONValue].self, from: data), let first = list.first
        else { return .string("Risultato non codificabile") }
        return first
    }
}

extension JSONValue? {
    fileprivate func read<Value: Decodable>(_ type: Value.Type = Value.self) throws -> Value {
        let data = try JSONEncoder().encode([self ?? .null])
        return try need(try JSONDecoder().decode([Value].self, from: data).first)
    }
}
