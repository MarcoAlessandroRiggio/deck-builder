import Foundation
import Testing
@testable import DeckCore

/// Esempio "get-vanilla" della test suite SigV4 di AWS.
@Test func signsRequestsAsAWSExpects() {
    var request = URLRequest(url: URL(string: "https://example.amazonaws.com/")!)
    request.httpMethod = "GET"
    AWSSigner.sign(
        &request,
        credentials: AWSCredentials(
            accessKeyID: "AKIDEXAMPLE", secretAccessKey: "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY"),
        region: "us-east-1", service: "service", date: Date(timeIntervalSince1970: 1_440_938_160))
    #expect(request.value(forHTTPHeaderField: "Authorization") == "AWS4-HMAC-SHA256 "
        + "Credential=AKIDEXAMPLE/20150830/us-east-1/service/aws4_request, SignedHeaders=host;x-amz-date, "
        + "Signature=5fa00fa31553b73ebf1942676e86291e8372ff2a2260956d9b8aae1d763fbf31")
}

private let mine = RemoteDeck.partition(user: "io")
private let shared = RemoteDeck.sharedPartition

private func deck(_ name: String, at seconds: Double, shared isShared: Bool = false) -> Deck {
    var deck = Deck(name: name)
    deck.updatedAt = Date(timeIntervalSince1970: seconds)
    deck.shared = isShared ? true : nil
    return deck
}

private func plan(_ local: [Deck], _ remote: [RemoteDeck], deletions: [UUID: Date] = [:]) throws -> SyncPlan {
    try SyncPlan(local: local, deletions: deletions, remote: remote, user: "io")
}

@Test func newDecksGoToTheirPartitionAndNothingHappensWhenAligned() throws {
    let own = deck("Mio", at: 10)
    let common = deck("Comune", at: 10, shared: true)
    let first = try plan([own, common], [])
    #expect(Set(first.uploads.map(\.partition)) == [mine, shared])
    let second = try plan([own, common], first.uploads)
    #expect(second.uploads.isEmpty && second.downloads.isEmpty && second.removals.isEmpty)
}

@Test func theNewestChangeWins() throws {
    let old = deck("Vecchio", at: 10)
    var new = old
    new.name = "Nuovo"
    new.updatedAt = Date(timeIntervalSince1970: 20)
    let pull = try plan([old], [RemoteDeck(deck: new, partition: mine)])
    #expect(pull.downloads == [new] && pull.uploads.isEmpty)
    let push = try plan([new], [RemoteDeck(deck: old, partition: mine)])
    #expect(try push.uploads == [RemoteDeck(deck: new, partition: mine)] && push.downloads.isEmpty)
}

@Test func deletionsTravelBothWaysWithoutLosingLaterChanges() throws {
    let local = deck("Mazzo", at: 10)
    let item = try RemoteDeck(deck: local, partition: mine)
    let here = try plan([], [item], deletions: [local.id: Date(timeIntervalSince1970: 20)])
    #expect(here.uploads == [RemoteDeck(partition: mine, id: local.id, version: 20_000, body: nil)])
    #expect(here.downloads.isEmpty)
    let there = try plan([local], here.uploads)
    #expect(there.removals == [local.id] && there.uploads.isEmpty)
    // Modificato altrove dopo l'eliminazione: torna.
    let older = try plan([], [item], deletions: [local.id: Date(timeIntervalSince1970: 5)])
    #expect(older.downloads == [local] && older.uploads.isEmpty)
    // Già eliminato in tabella: niente da fare su un Mac che non l'aveva.
    let fresh = try plan([], here.uploads)
    #expect(fresh.downloads.isEmpty && fresh.removals.isEmpty && fresh.uploads.isEmpty)
}

@Test func changingSharingMovesTheDeckBetweenPartitions() throws {
    let own = deck("Mazzo", at: 10)
    var common = own
    common.shared = true
    common.updatedAt = Date(timeIntervalSince1970: 20)
    let share = try plan([common], [RemoteDeck(deck: own, partition: mine)])
    #expect(share.uploads.map(\.partition) == [shared, mine])
    #expect(share.uploads.map(\.isDeleted) == [false, true])

    // Un altro mio Mac, fermo alla versione personale, riceve quella condivisa.
    let otherMac = try plan([own], share.uploads)
    #expect(otherMac.downloads == [common] && otherMac.removals.isEmpty)
    // Chi vede solo la parte condivisa la perde quando torna personale.
    var back = common
    back.shared = nil
    back.updatedAt = Date(timeIntervalSince1970: 30)
    let unshare = try plan([back], share.uploads)
    let seenByOthers = unshare.uploads.filter { $0.partition == shared }
    let friend = try SyncPlan(local: [common], deletions: [:], remote: seenByOthers, user: "amico")
    #expect(friend.removals == [common.id])
}

@Test func unreadableDecksAreLeftAlone() throws {
    let local = deck("Mazzo", at: 10)
    let broken = RemoteDeck(partition: mine, id: local.id, version: 99_000, body: "{}")
    let result = try plan([local], [broken])
    #expect(result.downloads.isEmpty && result.uploads.isEmpty && result.removals.isEmpty)
    let skipped = try SyncPlan(
        local: [], deletions: [:], remote: [RemoteDeck(deck: local, partition: mine)], ignored: [local.id], user: "io")
    #expect(skipped.downloads.isEmpty)
}

@Test func decksSavedBeforeSharingStillLoad() throws {
    let old = #"{"id":"11111111-1111-1111-1111-111111111111","name":"x","notes":"","entries":[],"tags":[],"cardTags":{},"published":{},"updatedAt":0}"#
    let deck = try JSONDecoder().decode(Deck.self, from: Data(old.utf8))
    #expect(deck.shared == nil && deck.pso == nil)
}

/// Prova sulla tabella vera, solo con DECKBUILDER_AWS_TEST=1 e le credenziali nell'ambiente.
/// Scrive nella partizione `USER#integration-test`.
@Test(.enabled(if: ProcessInfo.processInfo.environment["DECKBUILDER_AWS_TEST"] != nil))
func writesAndReadsTheRealTable() async throws {
    let env = ProcessInfo.processInfo.environment
    let table = DeckTable(credentials: AWSCredentials(
        accessKeyID: try #require(env["AWS_ACCESS_KEY_ID"]),
        secretAccessKey: try #require(env["AWS_SECRET_ACCESS_KEY"]), sessionToken: env["AWS_SESSION_TOKEN"]))
    let user = try await table.userName()
    #expect(!user.isEmpty)
    let partition = RemoteDeck.partition(user: "integration-test")
    let item = try RemoteDeck(deck: deck("Prova città ⚔️", at: 20), partition: partition)
    let written = try await table.put(item)
    var older = item
    older.version -= 1
    let rejected = try await table.put(older)
    let read = try await table.items(in: partition)
    #expect(written && !rejected)
    #expect(read.contains(item))
}

@Test func fieldsFromANewerAppSurviveALoadAndSave() throws {
    let newer = #"{"id":"11111111-1111-1111-1111-111111111111","name":"x","notes":"","entries":[],"tags":[],"# +
        #""cardTags":{},"published":{},"updatedAt":0,"sleeves":{"color":"red","count":3,"on":true,"x":null},"# +
        #""rating":[1,2.5,"a"],"folder":"Prove"}"#
    var deck = try JSONDecoder().decode(Deck.self, from: Data(newer.utf8))
    #expect(deck.folder == "Prove")
    #expect(Set(deck.unknownFields.keys) == ["sleeves", "rating"])

    deck.name = "y"  // una modifica qui
    let saved = try JSONEncoder().encode(deck)
    let json = try #require(JSONSerialization.jsonObject(with: saved) as? [String: Any])
    #expect(json["name"] as? String == "y")
    let sleeves = try #require(json["sleeves"] as? [String: Any])
    #expect(sleeves["color"] as? String == "red" && sleeves["count"] as? Int == 3 && sleeves["on"] as? Bool == true)
    #expect(sleeves["x"] is NSNull)
    #expect((json["rating"] as? [Any])?.count == 3)
    // E ricaricato è lo stesso mazzo, con gli stessi campi.
    #expect(try JSONDecoder().decode(Deck.self, from: saved) == deck)
    // La tabella conserva il corpo intero.
    let item = try RemoteDeck(deck: deck, partition: "USER#a")
    #expect(item.deck?.unknownFields == deck.unknownFields)
}
