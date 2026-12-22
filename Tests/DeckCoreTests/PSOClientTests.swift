import Foundation
import Testing
@testable import DeckCore

private let butcher = Card(
    name: "Pudge Butcher", slug: "pudge_butcher",
    engine: .init(
        type: "Minion", category: "Spell", rarity: "Ordinary", rules: nil, cost: 2, attack: nil, defense: nil,
        life: nil, water: 0, earth: 0, fire: 0, air: 0, elements: [], subtypes: [], keywords: []),
    printings: [])
private let catalog = CardCatalog(cards: [butcher])
private let account = "247563860746305536"

/// Un server finto: risponde in ordine e ricorda le richieste.
private final class Server: @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [(Int, String)]
    private(set) var requests: [URLRequest] = []
    private(set) var renewals: [Bool] = []

    init(_ answers: [(Int, String)]) {
        self.answers = answers
    }

    var client: PSOClient {
        PSOClient(server: URL(string: "https://pso.example/")!, token: { renew in
            self.lock.withLock { self.renewals.append(renew) }
            return "token"
        }, transport: { request in
            self.lock.withLock {
                self.requests.append(request)
                let (status, body) = self.answers.removeFirst()
                return (Data(body.utf8), status)
            }
        })
    }
}

private func remote(revision: String, copies: Int = 2) -> String {
    #"{"id":"abc","title":"Prova","kind":"constructed","revision":"\#(revision)","editable":true,"#
        + #""cards":[{"name":"Pudge Butcher","quantity":\#(copies),"zone":"spellbook","variantSlug":"bet"}]}"#
}

private func deck(linkedAt revision: String? = nil, copies: Int = 2) -> Deck {
    var deck = Deck(name: "Prova")
    deck.add(butcher, count: copies)
    if let revision {
        deck.setPSOLink(
            PSOLink(deckID: "abc", revision: revision, fingerprint: PSOSync.fingerprint(deck, catalog: catalog)),
            for: account)
    }
    return deck
}

@Test func theFirstUploadCreatesAPrivateDeck() async throws {
    let server = Server([(201, remote(revision: "1"))])
    let result = try await server.client.push(deck(), to: account, catalog: catalog)
    #expect(result == .done(PSOLink(
        deckID: "abc", revision: "1", fingerprint: PSOSync.fingerprint(deck(), catalog: catalog))))
    let request = try #require(server.requests.first)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.absoluteString == "https://pso.example/accounts/\(account)/decks")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer token")
    let body = try #require(request.httpBody.flatMap { String(data: $0, encoding: .utf8) })
    #expect(body.contains(#""visibility":"private""#))
}

@Test func anUpdateSendsTheRevisionItRead() async throws {
    let server = Server([(200, remote(revision: "1")), (200, remote(revision: "2", copies: 3))])
    let result = try await server.client.push(deck(linkedAt: "1", copies: 3), to: account, catalog: catalog)
    guard case .done(let link) = result else { Issue.record("non caricato"); return }
    #expect(link.revision == "2")
    #expect(server.requests.map(\.httpMethod) == ["GET", "PUT"])
    #expect(server.requests.last?.value(forHTTPHeaderField: "If-Match") == "\"1\"")
}

@Test func aDeckChangedOnPSOIsNotWrittenWithoutAsking() async throws {
    let server = Server([(200, remote(revision: "5", copies: 4))])
    let result = try await server.client.push(deck(linkedAt: "1", copies: 3), to: account, catalog: catalog)
    #expect(result == .needsChoice)
    #expect(server.requests.map(\.httpMethod) == ["GET"])

    let forced = Server([(200, remote(revision: "5", copies: 4)), (200, remote(revision: "6", copies: 3))])
    let written = try await forced.client.push(
        deck(linkedAt: "1", copies: 3), to: account, overwrite: true, catalog: catalog)
    #expect(written != .needsChoice)
    #expect(forced.requests.last?.value(forHTTPHeaderField: "If-Match") == "\"5\"")
}

@Test func aConflictWhileWritingAsksAndAMissingDeckIsReported() async throws {
    let conflict = Server([(200, remote(revision: "1")), (409, #"{"error":"conflict"}"#)])
    let first = try await conflict.client.push(deck(linkedAt: "1", copies: 3), to: account, catalog: catalog)
    #expect(first == .needsChoice)

    let missing = Server([(404, #"{"error":"not_found"}"#)])
    let second = try await missing.client.push(deck(linkedAt: "1"), to: account, catalog: catalog)
    #expect(second == .missing)
}

@Test func aRefusedDiscordTokenIsRenewedOnce() async throws {
    let server = Server([(401, #"{"error":"discord"}"#), (200, #"{"accounts":[{"id":"1","name":"Aadu"}]}"#)])
    let accounts = try await server.client.accounts()
    #expect(accounts.map(\.name) == ["Aadu"])
    #expect(server.renewals == [false, true])

    let dead = Server([(401, "{}"), (401, "{}")])
    await #expect(throws: DiscordError.loginAgain) { try await dead.client.accounts() }
    let relink = Server([(401, #"{"error":"relink"}"#)])
    await #expect(throws: PSOError.relink) { try await relink.client.decks(of: account) }
}

@Test func theLinkIsCompletedOnlyForTheSameAttempt() async throws {
    let authorization = URL(string: "https://playsorceryonline.com/oauth/authorize?state=mio")!
    let server = Server([(200, #"{"id":"1","name":"Aadu"}"#)])
    let other = URL(string: "deckbuilder-pso:/callback?code=c&state=altro")!
    await #expect(throws: PSOError.self) {
        try await server.client.completeLink(callback: other, authorization: authorization)
    }
    #expect(server.requests.isEmpty)
    let callback = URL(string: "deckbuilder-pso:/callback?code=c&state=mio")!
    let account = try await server.client.completeLink(callback: callback, authorization: authorization)
    #expect(account.name == "Aadu")
}

@Test func takingThePSOVersionLinksItAndNeverDropsUnknownCards() throws {
    let decoded = try JSONDecoder().decode(PSODeck.self, from: Data(remote(revision: "9", copies: 4).utf8))
    let taken = try PSOSync.taking(decoded, account: account, into: deck(), catalog: catalog)
    #expect(taken.count(of: butcher.slug) == 4)
    #expect(PSOSync.status(of: taken, account: account, remote: [decoded], catalog: catalog) == .upToDate)
    #expect(throws: PSOError.unknownCards(["Pudge Butcher"])) {
        try PSOSync.taking(decoded, account: account, into: deck(), catalog: CardCatalog())
    }
}

@Test func undoingACardChangeKeepsALaterUpload() {
    let before = deck()
    var after = before
    after.add(butcher)
    var uploaded = after
    uploaded.setPSOLink(PSOLink(deckID: "abc", revision: "1", fingerprint: "x"), for: account)
    #expect(Deck.restoring(before, undoing: after, from: uploaded).pso == uploaded.pso)
    // Annullando il passaggio che ha portato qui la versione di PSO torna anche il collegamento di prima.
    #expect(Deck.restoring(before, undoing: uploaded, from: uploaded).pso == nil)
}

@Test func idsFromOutsideCannotChangeTheRequestPath() async throws {
    let server = Server([(200, remote(revision: "1")), (200, remote(revision: "1"))])
    for bad in ["..", ".", ""] {
        await #expect(throws: PSOError.self) { _ = try await server.client.deck(bad, of: account) }
        await #expect(throws: PSOError.self) { _ = try await server.client.decks(of: bad) }
    }
    #expect(server.requests.isEmpty)
    // Gli altri caratteri non cambiano il percorso: restano dentro il loro segmento.
    _ = try await server.client.deck("../x?y", of: account)
    #expect(server.requests.first?.url?.absoluteString
        == "https://pso.example/accounts/\(account)/decks/..%2Fx%3Fy")
    _ = try await server.client.deck("mdVuxFMk7MkV", of: account)
    #expect(server.requests.last?.url?.path == "/accounts/\(account)/decks/mdVuxFMk7MkV")
}

@Test func onlyPSOPagesOpenForTheAuthorization() async throws {
    for good in [
        "https://playsorcery.online/oauth/authorize?state=a", "https://www.playsorcery.online/x",
        "https://playsorceryonline.com/oauth/authorize?state=a",
    ] {
        #expect(PSOClient.isAuthorizationPage(URL(string: good)!))
    }
    for bad in [
        "http://playsorceryonline.com/x", "https://playsorceryonline.com.evil.example/x",
        "https://evilplaysorceryonline.com/x", "https://playsorcery.online.evil.example/x",
        "https://evilplaysorcery.online/x", "file:///etc/hosts", "deckbuilder-pso:/x",
    ] {
        #expect(!PSOClient.isAuthorizationPage(URL(string: bad)!))
    }
    let server = Server([(200, #"{"url":"https://evil.example/login"}"#)])
    await #expect(throws: PSOError.self) { _ = try await server.client.authorizationURL() }
}
