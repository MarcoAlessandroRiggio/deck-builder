import Foundation

/// Dove stanno le immagini delle carte scaricabili al volo: il repository `sorcery-tcg-cards-db`,
/// che raccoglie quelle del Drive ufficiale. Per ogni stampa ci sono un PNG a piena risoluzione (`full`)
/// e una miniatura JPG di 300 px di larghezza (`thumbs`).
///
/// Il nome del file si ricava dallo slug della stampa dell'API: `002-abundance-b-s` diventa
/// `Beta/b_s/bet-abundance-b-s.png` (cartella del set, `<prodotto>_<finitura>`, prefisso del set al posto
/// del codice numerico).
public struct RemoteImages: Sendable {
    public enum Size: String, Sendable {
        case thumbnail, full

        var folder: String { self == .full ? "full" : "thumbs" }
        var fileExtension: String { self == .full ? "png" : "jpg" }
    }

    /// Radice del repository dati. Va cambiata qui se le immagini si spostano.
    public static let defaultBase = URL(
        string: "https://raw.githubusercontent.com/doppiam/sorcery-tcg-cards-db/main/data/imgs")!

    /// Codice del set nell'API → cartella e prefisso nel repository.
    private static let sets: [String: (folder: String, prefix: String)] = [
        "001": ("Alpha", "alp"),
        "002": ("Beta", "bet"),
        "004": ("Arthurian_Legends", "art"),
        "005": ("Dragonlord", "dra"),
        "006": ("Gothic", "got"),
        "008": ("Frost_Mage_Vs._Lavamancer", "fro"),
        "999": ("Promotional", "pro"),
    ]

    public var base: URL

    public init(base: URL = RemoteImages.defaultBase) {
        self.base = base
    }

    /// L'indirizzo dell'immagine di una stampa; nil se il set o lo slug non sono quelli noti.
    public func url(for printing: Card.Printing, size: Size) -> URL? {
        guard let set = Self.sets[printing.set.code] else { return nil }
        // codice-nome-prodotto-finitura: il nome non ha trattini, ma per sicurezza si tiene tutto il mezzo.
        let parts = printing.slug.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 4, parts.first == printing.set.code, !parts.contains("") else { return nil }
        let name = parts[1..<(parts.count - 2)].joined(separator: "-")
        let (product, finish) = (parts[parts.count - 2], parts[parts.count - 1])
        let file = "\(set.prefix)-\(name)-\(product)-\(finish).\(size.fileExtension)"
        return base.appending(path: size.folder).appending(path: set.folder)
            .appending(path: "\(product)_\(finish)").appending(path: file)
    }

    /// Gli indirizzi possibili per una carta, dalla stampa preferita alle altre (come per le immagini locali).
    public func urls(for card: Card, size: Size) -> [URL] {
        card.preferredPrintings.compactMap { url(for: $0, size: size) }
    }
}

/// Scarica le immagini al primo bisogno e le tiene su disco: dopo, non serve più la rete.
public actor RemoteImageStore {
    private let folder: URL
    private let session: URLSession
    private let retryAfter: TimeInterval

    private struct Outcome: Sendable {
        var file: URL?
        var notFound = false
    }
    private var missing: Set<URL> = []
    private var failedAt: [URL: Date] = [:]
    private var inFlight: [URL: Task<Outcome, Never>] = [:]

    public init(folder: URL, session: URLSession = .shared, retryAfter: TimeInterval = 60) {
        self.folder = folder
        self.session = session
        self.retryAfter = retryAfter
    }

    /// Il file locale della prima immagine disponibile fra `urls`; nil se nessuna lo è (o manca la rete).
    public func file(for urls: [URL]) async -> URL? {
        for url in urls {
            if let file = await file(at: url) { return file }
        }
        return nil
    }

    /// Toglie le immagini scaricate.
    public func clear() {
        try? FileManager.default.removeItem(at: folder)
        missing = []
        failedAt = [:]
    }

    /// Spazio occupato dalle immagini scaricate, in byte.
    public func size() -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    private func cacheFile(for url: URL) -> URL {
        // size/set/prodotto_finitura/nome: l'ultima parte basta a distinguere le immagini.
        folder.appending(path: url.pathComponents.suffix(4).joined(separator: "_"))
    }

    private func file(at url: URL) async -> URL? {
        let local = cacheFile(for: url)
        if FileManager.default.fileExists(atPath: local.path) { return local }
        if missing.contains(url) { return nil }
        if let failed = failedAt[url], Date.now.timeIntervalSince(failed) < retryAfter { return nil }
        if let running = inFlight[url] { return await running.value.file }

        let session = session
        let folder = folder
        let task = Task { await Self.download(url, to: local, folder: folder, session: session) }
        inFlight[url] = task
        let outcome = await task.value
        inFlight[url] = nil
        if outcome.file == nil {
            if outcome.notFound { missing.insert(url) } else { failedAt[url] = .now }
        }
        return outcome.file
    }

    private static func download(
        _ url: URL, to local: URL, folder: URL, session: URLSession
    ) async -> Outcome {
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse else { return Outcome() }
            if http.statusCode == 404 { return Outcome(notFound: true) }
            // Un errore del server o una pagina di testo non devono finire fra le immagini.
            guard http.statusCode == 200, data.count <= maxImageBytes, isImage(data) else { return Outcome() }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: local, options: .atomic)
            return Outcome(file: local)
        } catch {
            return Outcome()
        }
    }

    /// Un'immagine di carta pesa meno di un MB: oltre questo tetto non è una carta e non si tiene.
    static let maxImageBytes = 15_000_000

    /// PNG o JPEG, dai primi byte.
    static func isImage(_ data: Data) -> Bool {
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47]
        let jpeg: [UInt8] = [0xFF, 0xD8, 0xFF]
        return data.starts(with: png) || data.starts(with: jpeg)
    }
}
