import Foundation
import Testing

@testable import DeckCore

@MainActor
private func log(limit: Int = 200_000) -> EventLog {
    EventLog(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), limit: limit)
}

@MainActor
private func lines(_ log: EventLog) throws -> [String] {
    try String(contentsOf: log.file, encoding: .utf8).split(separator: "\n").map(String.init)
}

@MainActor @Test func theSameFailureIsWrittenOnceUntilItIsSolved() throws {
    let log = log()
    let start = Date(timeIntervalSince1970: 0)
    log.succeeded("Sync", at: start)  // non falliva: niente da dire
    log.failed("Sync", "rete assente", at: start)
    log.failed("Sync", "rete assente", at: start + 60)
    log.failed("Carte", "rete assente", at: start + 61)  // un'altra area
    log.failed("Sync", "accesso negato", at: start + 62)
    log.succeeded("Sync", at: start + 120)
    log.succeeded("Sync", at: start + 121)
    log.failed("Sync", "accesso negato", at: start + 180)
    #expect(try lines(log) == [
        "1970-01-01T00:00:00Z Sync: rete assente",
        "1970-01-01T00:01:01Z Carte: rete assente",
        "1970-01-01T00:01:02Z Sync: accesso negato",
        "1970-01-01T00:02:00Z Sync: di nuovo a posto",
        "1970-01-01T00:03:00Z Sync: accesso negato",
    ])
}

@MainActor @Test func aLastingFailureIsRepeatedEveryFewHours() throws {
    let log = log()
    let start = Date(timeIntervalSince1970: 0)
    for hour in 0...12 { log.failed("Sync", "rete assente", at: start + Double(hour) * 3600) }
    #expect(try lines(log).count == 3)
}

@MainActor @Test func cancelledRequestsAreNotFailures() throws {
    let log = log()
    log.failed("Sync", CancellationError())
    log.failed("Sync", URLError(.cancelled))
    #expect(!FileManager.default.fileExists(atPath: log.file.path))
    log.failed("Sync", AWSError(code: "AccessDenied", message: "no"))
    let written = try lines(log)
    #expect(written.count == 1 && written[0].contains("Sync: AccessDenied: no [DeckCore.AWSError"))
}

@MainActor @Test func theLogKeepsOnlyTheMostRecentLines() throws {
    let log = log(limit: 1000)
    for index in 0..<100 { log.record("Prova", "riga numero \(index)") }
    let written = try lines(log)
    #expect(try Data(contentsOf: log.file).count <= 1000)
    #expect(written.last?.hasSuffix("Prova: riga numero 99") == true)
    // La prima è intera.
    #expect(written.first?.contains("Z Prova: riga numero ") == true)
}

@Test func secretsAndPersonalPathsStayOutOfTheLog() {
    let session = "IQoJb3JpZ2luX2VjEDoaDGV1LWNlbnRyYWwtMSJH+MEUCIQ/abc=="
    let text = EventLog.clean("SignatureDoesNotMatch:\nx-amz-security-token:\(session)\nASIAABCDEFGHIJKLMNOP")
    #expect(text == "SignatureDoesNotMatch: x-amz-security-token:‹nascosto› ‹nascosto›")
    // Un token di Discord ha 30 caratteri; l'id di un mazzo invece si deve leggere.
    #expect(EventLog.clean("token \(String(repeating: "a1", count: 15))") == "token ‹nascosto›")
    #expect(EventLog.clean("0F8FAD5B-D9CB-469F-A165-70867728950E.json") == "0F8FAD5B-D9CB-469F-A165-70867728950E.json")
    #expect(EventLog.clean("\(NSHomeDirectory())/x") == "~/x")
    #expect(EventLog.clean(String(repeating: "parola ", count: 200)).count == 501)
}

@MainActor @Test func theLibraryWritesItsErrorsInTheLog() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let decks = folder.appending(path: "decks")
    try FileManager.default.createDirectory(at: decks, withIntermediateDirectories: true)
    try Data("rotto".utf8).write(to: decks.appending(path: "\(UUID().uuidString).json"))
    let library = DeckLibrary(folder: folder)
    library.errorMessage = "Salvataggio non riuscito: disco pieno"
    library.errorMessage = nil
    let written = try lines(library.log)
    #expect(written.count == 2)
    #expect(written[0].contains("Mazzi: Mazzi non leggibili") && written[1].contains("Mazzi: Salvataggio non riuscito"))
}
