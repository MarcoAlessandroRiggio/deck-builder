import Foundation
import Testing

@testable import DeckCore

/// Il server dei team finto: risponde con gli esiti dati, in ordine, e ricorda le richieste.
private actor Server {
    private(set) var requests: [URLRequest] = []
    private var answers: [(Int, String)]
    init(_ answers: [(Int, String)]) { self.answers = answers }

    func answer(_ request: URLRequest) -> (Data, Int) {
        requests.append(request)
        let (status, text) = answers.removeFirst()
        return (Data(text.utf8), status)
    }
}

private func client(_ server: Server, url: String = "https://team.test/") -> TeamsClient {
    TeamsClient(server: URL(string: url)!, token: { $0 ? "nuovo" : "vecchio" }) { await server.answer($0) }
}

private let rossi = #"{"people":[{"name":"Anna","role":"grandmaster"},{"name":"Bruno","role":"arcimago"}],"teams":[{"id":"r","name":"Rossi","members":["Anna"]}]}"#

@Suite struct TeamsTests {
    @Test func rolesAndTeamsAreRead() async throws {
        let server = Server([(200, rossi)])
        let overview = try await client(server).overview()
        // Un ruolo sconosciuto non dà nulla in più.
        #expect(overview.people.map(\.role) == [.grandmaster, .apprendice])
        #expect(overview.people.map(\.role.label) == ["Grandmaster", "Apprendice"])
        let team = try #require(overview.teams.first)
        #expect(!team.canToggle("Anna") && team.canToggle("Bruno"), "l'ultimo membro non si toglie")
        #expect(await server.requests.first?.httpMethod == "GET")
    }

    @Test func aChangeIsSentAsJSON() async throws {
        let changes: [(TeamChange, String)] = [
            (.create(name: "Blu", people: ["Anna"]), #"{"action":"create","name":"Blu","people":["Anna"]}"#),
            (.rename(team: "r", name: "Blu"), #"{"action":"rename","name":"Blu","team":"r"}"#),
            (.add(team: "r", person: "Bruno"), #"{"action":"add","people":["Bruno"],"team":"r"}"#),
            (.remove(team: "r", person: "Bruno"), #"{"action":"remove","people":["Bruno"],"team":"r"}"#),
            (.delete(team: "r"), #"{"action":"delete","team":"r"}"#),
        ]
        for (change, body) in changes {
            let server = Server([(200, rossi)])
            _ = try await client(server).apply(change)
            let request = try #require(await server.requests.first)
            #expect(request.httpMethod == "POST")
            #expect(String(decoding: request.httpBody ?? Data(), as: UTF8.self) == body)
        }
    }

    @Test func aRefusedTokenIsRenewedOnce() async throws {
        let server = Server([(401, "{}"), (200, rossi)])
        _ = try await client(server).overview()
        #expect(await server.requests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer vecchio", "Bearer nuovo"])
        await #expect(throws: DiscordError.loginAgain) { try await client(Server([(401, "{}"), (401, "{}")])).overview() }
    }

    @Test func theTokenNeverTravelsInTheClear() async {
        let server = Server([])
        await #expect(throws: TeamsError.self) { try await client(server, url: "http://team.test/").overview() }
        #expect(await server.requests.isEmpty)
    }

    @MainActor @Test func aRefusedChangeKeepsWhatWasThereAndSaysWhy() async {
        let editor = TeamsEditor(client: client(Server([
            (200, rossi), (400, #"{"message":"Il team ha ancora dei mazzi."}"#), (200, #"{"people":[],"teams":[]}"#),
        ])))
        await editor.load()
        let refused = await editor.apply(.delete(team: "r"))
        #expect(!refused && editor.error == "Il team ha ancora dei mazzi." && editor.overview?.teams.count == 1)
        let accepted = await editor.apply(.delete(team: "r"))
        #expect(accepted && editor.error == nil && editor.overview?.teams.isEmpty == true && !editor.isWorking)
    }

    @Test func aDeckIsSharedWithOneThingAtATime() {
        var deck = Deck(name: "x")
        #expect(deck.audience == .personal && !deck.isShared)
        deck.audience = .everyone
        #expect(deck.shared == true && deck.team == nil && deck.isShared)
        deck.audience = .team("r")
        #expect(deck.shared == nil && deck.team == "r" && deck.isShared)
        deck.audience = .personal
        #expect(deck.shared == nil && deck.team == nil)
    }

    @Test func everyoneIsOfferedOnlyToWhatIsAlreadyThere() {
        let teams = [TeamMembership(id: "r", name: "Rossi"), TeamMembership(id: "b", name: "Blu")]
        #expect(DeckAudience.personal.choices(among: teams) == [.personal, .team("b"), .team("r")])
        #expect(DeckAudience.everyone.choices(among: teams) == [.personal, .team("b"), .team("r"), .everyone])
        #expect(DeckAudience.personal.choices(among: []).isEmpty)
        #expect(DeckAudience.team("r").label(choosing: .personal, among: teams) == "Nessuno (sparisce agli altri)")
        #expect(DeckAudience.personal.label(choosing: .personal, among: teams) == "Nessuno")
        #expect(DeckAudience.team("z").choices(among: []) == [.personal, .team("z")])
        #expect(DeckAudience.team("r").label(among: teams) == "Rossi" && DeckAudience.team("z").label(among: teams) == "Altro team")
    }
}
