import Foundation
import Testing

@testable import DeckCore

@MainActor private func library() -> DeckLibrary {
    DeckLibrary(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
}

private func deck(_ name: String, _ card: String = "a", count: Int = 2) -> Deck {
    var deck = Deck(name: name)
    deck.adjust(card, in: .spellbook, by: count)
    return deck
}

/// Passa dal file, come nell'app.
private func written(_ archive: DeckArchive) throws -> DeckArchive { try .read(archive.encoded()) }

@MainActor @Suite struct DeckArchiveTests {
    @Test func everythingComesBackOnAnEmptyDevice() throws {
        let old = library()
        var full = deck("Fuoco")
        full.notes = "note ⚔️"
        full.setTag("Mana", on: ["a"], enabled: true)
        full.setFolder("Torneo")
        full.shared = true
        full.pso = ["1": PSOLink(deckID: "d", revision: "r", fingerprint: "f")]
        full.unknownFields = ["futuro": .number(1)]
        full.entries[0].unknownFields = ["foil": .bool(true)]
        old.insert(full)
        old.insert(deck("Acqua", "b"))
        old.saveVersion(of: full.id)
        old.update(full.id) { $0.adjust("a", in: .spellbook, by: 1) }

        let new = library()
        let result = new.restore(try written(old.archive()))
        #expect(result == ArchiveRestore(added: ["Fuoco", "Acqua"]))
        let restored = try #require(new.decks.first { $0.name == "Fuoco" })
        #expect(restored.hasSameContent(as: old.deck(full.id)!))
        #expect(restored.folder == "Torneo" && restored.unknownFields == full.unknownFields)
        #expect(restored.entries[0].unknownFields == ["foil": .bool(true)])
        // È un mazzo nuovo e personale: l'originale, anche se condiviso, non cambia per nessuno.
        #expect(restored.id != full.id && restored.shared == nil && restored.pso == nil)
        let version = try #require(new.versions(of: restored.id).first)
        #expect(new.versions(of: restored.id).count == 1 && version.entries == full.entries)
        #expect(version.id != old.versions(of: full.id)[0].id)
    }

    @Test func restoringTwiceOrWhatIsAlreadyThereAddsNothing() throws {
        let library = library()
        library.insert(deck("Fuoco"))
        let archive = try written(library.archive())
        #expect(library.restore(archive) == ArchiveRestore(present: 1))
        library.update(library.decks[0].id) { $0.adjust("a", in: .spellbook, by: 1) }
        // Il mazzo di adesso resta com'è; quello di prima torna accanto, una volta sola.
        #expect(library.restore(archive).added == ["Fuoco (ripristinato)"])
        #expect(library.restore(archive) == ArchiveRestore(present: 1))
        #expect(library.decks.map { $0.count(of: "a") } == [3, 2])
    }

    @Test func anUnreadableDeckDoesNotLoseTheOthers() throws {
        var object = try #require(try JSONSerialization.jsonObject(
            with: DeckArchive(decks: [deck("Fuoco"), deck("Acqua")], versions: []).encoded()) as? [String: Any])
        var decks = try #require(object["decks"] as? [[String: Any]])
        decks[0]["entries"] = [["card": "a", "zone": "zona-nuova", "count": 1]]
        object["decks"] = decks
        object["versions"] = nil
        object["exportedAt"] = nil
        let archive = try DeckArchive.read(JSONSerialization.data(withJSONObject: object))
        #expect(archive.unreadable == 1)
        #expect(library().restore(archive) == ArchiveRestore(added: ["Acqua"], unreadable: 1))
    }

    @Test func otherFilesAreRefused() throws {
        #expect(throws: ArchiveError.notAnArchive) { try DeckArchive.read(Data("ciao".utf8)) }
        // Un mazzo solo, preso dalla cartella dei dati.
        #expect(throws: ArchiveError.notAnArchive) { try DeckArchive.read(JSONEncoder().encode(deck("x"))) }
        var newer = DeckArchive(decks: [], versions: [])
        newer.format = 2
        #expect(throws: ArchiveError.newer) { try written(newer) }
    }

    @Test func theSummarySaysWhatHappened() {
        #expect(ArchiveRestore(added: ["a"]).summary == "1 mazzo ripristinato.")
        #expect(ArchiveRestore(added: ["a", "b"], present: 1, unreadable: 2).summary
            == "2 mazzi ripristinati. 1 c’era già, uguale. 2 elementi non si leggono: forse serve una versione più recente dell’app.")
        #expect(DeckArchive.fileName(at: Date(timeIntervalSince1970: 0), timeZone: .gmt) == "Mazzi Deck Builder 1970-01-01.json")
    }
}
