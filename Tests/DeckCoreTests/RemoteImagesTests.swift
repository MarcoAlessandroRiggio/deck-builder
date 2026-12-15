import Foundation
import Testing
@testable import DeckCore

private func printing(
    _ slug: String, set: String, code: String, finish: String = "Standard", product: String = "Booster"
) -> Card.Printing {
    Card.Printing(
        slug: slug, set: .init(name: set, code: code), meta: .init(finish: finish, product: product, typeline: nil))
}

private func card(_ name: String, printings: [Card.Printing]) -> Card {
    Card(
        name: name, slug: name.lowercased(),
        engine: .init(
            type: "Minion", category: "Spell", rarity: "Ordinary", rules: nil, cost: 1, attack: nil, defense: nil,
            life: nil, water: 0, earth: 0, fire: 0, air: 0, elements: [], subtypes: [], keywords: []),
        printings: printings)
}

private let base = "https://raw.githubusercontent.com/doppiam/sorcery-tcg-cards-db/main/data/imgs"

@Test func theUrlFollowsTheSetFolderProductAndFinish() {
    let images = RemoteImages()
    let beta = printing("002-abundance-b-s", set: "Beta", code: "002")
    #expect(images.url(for: beta, size: .full)?.absoluteString == "\(base)/full/Beta/b_s/bet-abundance-b-s.png")
    #expect(images.url(for: beta, size: .thumbnail)?.absoluteString == "\(base)/thumbs/Beta/b_s/bet-abundance-b-s.jpg")

    let foil = printing("006-abaddon_succubus-b-f", set: "Gothic", code: "006", finish: "Foil")
    #expect(images.url(for: foil, size: .thumbnail)?.absoluteString
        == "\(base)/thumbs/Gothic/b_f/got-abaddon_succubus-b-f.jpg")
}

@Test func everyKnownSetHasItsFolderAndPrefix() {
    let images = RemoteImages()
    let expected: [(String, String, String, String)] = [
        ("001", "Alpha", "Alpha", "alp"), ("004", "Arthurian Legends", "Arthurian_Legends", "art"),
        ("005", "Dragonlord", "Dragonlord", "dra"),
        ("008", "Frost Mage Vs. Lavamancer", "Frost_Mage_Vs._Lavamancer", "fro"),
        ("999", "Promo", "Promotional", "pro"),
    ]
    for (code, name, folder, prefix) in expected {
        let p = printing("\(code)-x_card-pd-s", set: name, code: code, product: "PreconstructedDeck")
        let url = images.url(for: p, size: .full)?.absoluteString
        #expect(url == "\(base)/full/\(folder)/pd_s/\(prefix)-x_card-pd-s.png", "set \(name)")
    }
}

@Test func unknownSetsAndMalformedSlugsHaveNoUrl() {
    let images = RemoteImages()
    #expect(images.url(for: printing("042-x-b-s", set: "Futuro", code: "042"), size: .full) == nil)
    #expect(images.url(for: printing("002-abundance", set: "Beta", code: "002"), size: .full) == nil)
    #expect(images.url(for: printing("001-abundance-b-s", set: "Beta", code: "002"), size: .full) == nil)
    #expect(images.url(for: printing("002--b-s", set: "Beta", code: "002"), size: .full) == nil)
}

@Test func aCardTriesItsPreferredPrintingFirst() {
    let foil = printing("002-abundance-b-f", set: "Beta", code: "002", finish: "Foil")
    let standard = printing("001-abundance-b-s", set: "Alpha", code: "001")
    let box = printing("999-abundance-d-s", set: "Promo", code: "999", product: "Dust")
    let urls = RemoteImages().urls(for: card("Abundance", printings: [foil, box, standard]), size: .thumbnail)
        .map(\.lastPathComponent)
    #expect(urls.first == "alp-abundance-b-s.jpg")
    #expect(urls.count == 3)
    let another = RemoteImages(base: URL(string: "https://example.test/imgs")!)
    #expect(another.urls(for: card("A", printings: [standard]), size: .full).first?.absoluteString
        == "https://example.test/imgs/full/Alpha/b_s/alp-abundance-b-s.png")
}

// MARK: Scaricamento

/// Risposte finte per indirizzo, con il conteggio delle richieste. Ogni test usa indirizzi suoi.
private final class StubProtocol: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var responses: [URL: (Int, Data)] = [:]
    nonisolated(unsafe) static var requests: [URL: Int] = [:]

    static func count(_ url: URL) -> Int { lock.withLock { requests[url, default: 0] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let (status, data) = Self.lock.withLock { () -> (Int, Data) in
            Self.requests[url, default: 0] += 1
            return Self.responses[url] ?? (404, Data())
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private func store(_ name: String) throws -> (RemoteImageStore, URL) {
    let folder = FileManager.default.temporaryDirectory.appending(path: "remote-images-\(name)-\(UUID())")
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubProtocol.self]
    return (RemoteImageStore(folder: folder, session: URLSession(configuration: configuration), retryAfter: 3600), folder)
}

private func stub(_ url: URL, _ status: Int, _ data: Data) {
    StubProtocol.lock.withLock { StubProtocol.responses[url] = (status, data) }
}

private let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3])

@Test func anImageIsDownloadedOnceAndThenReadFromDisk() async throws {
    let (store, folder) = try store("once")
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = URL(string: "https://stub.test/once/full/Beta/b_s/bet-a-b-s.png")!
    stub(url, 200, png)

    let first = await store.file(for: [url])
    #expect(first != nil)
    #expect(try Data(contentsOf: first!) == png)
    let second = await store.file(for: [url])
    #expect(second == first)
    #expect(StubProtocol.count(url) == 1)
    #expect(await store.size() == png.count)
}

@Test func aMissingImageFallsBackToTheNextOneAndIsNotAskedAgain() async throws {
    let (store, folder) = try store("fallback")
    defer { try? FileManager.default.removeItem(at: folder) }
    let missing = URL(string: "https://stub.test/fallback/thumbs/Beta/b_s/missing.jpg")!
    let present = URL(string: "https://stub.test/fallback/full/Beta/b_s/present.png")!
    stub(present, 200, png)

    #expect(await store.file(for: [missing, present]) != nil)
    #expect(await store.file(for: [missing]) == nil)
    #expect(StubProtocol.count(missing) == 1)
}

@Test func errorsAndNonImagesAreNeverKept() async throws {
    let (store, folder) = try store("errors")
    defer { try? FileManager.default.removeItem(at: folder) }
    let server = URL(string: "https://stub.test/errors/full/Beta/b_s/server.png")!
    let page = URL(string: "https://stub.test/errors/full/Beta/b_s/page.png")!
    stub(server, 500, png)
    stub(page, 200, Data("<html>errore</html>".utf8))

    #expect(await store.file(for: [server]) == nil)
    #expect(await store.file(for: [page]) == nil)
    #expect(await store.size() == 0)
    // un errore temporaneo non è un "manca": non si insiste subito, ma non resta segnato per sempre
    #expect(await store.file(for: [server]) == nil)
    #expect(StubProtocol.count(server) == 1)
}

@Test func clearingTheCacheRemovesTheFiles() async throws {
    let (store, folder) = try store("clear")
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = URL(string: "https://stub.test/clear/full/Beta/b_s/x.png")!
    stub(url, 200, png)
    #expect(await store.file(for: [url]) != nil)
    await store.clear()
    #expect(await store.size() == 0)
    #expect(await store.file(for: [url]) != nil)
    #expect(StubProtocol.count(url) == 2)
}

@Test func onlyPngAndJpegAreRecognizedAsImages() {
    #expect(RemoteImageStore.isImage(png))
    #expect(RemoteImageStore.isImage(Data([0xFF, 0xD8, 0xFF, 0xE0])))
    #expect(!RemoteImageStore.isImage(Data("version https://git-lfs".utf8)))
    #expect(!RemoteImageStore.isImage(Data()))
}

@Test func imageIndexFindsFilesInSubfoldersByLowercasedSlug() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "indice-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let nested = root.appending(path: "Alpha/B")
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    for name in ["001-Abundance-b-f.PNG", "002-bolt-b-s.jpg", "note.txt", ".nascosto.png"] {
        try Data([0]).write(to: nested.appending(path: name))
    }
    let index = ImageIndex(folder: root)
    // Il testo e i file nascosti non contano; maiuscole ed estensione non importano.
    #expect(index.count == 2)
    #expect(ImageIndex().count == 0)
    #expect(ImageIndex(folder: root.appending(path: "non-esiste")).count == 0)
}
