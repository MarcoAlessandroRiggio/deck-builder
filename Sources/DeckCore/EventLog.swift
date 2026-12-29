import Foundation

/// Il registro locale: avvii, errori e quando si risolvono, una riga per volta in un file di testo che resta sul
/// dispositivo. Serve a capire dopo che cosa non andava: la persona lo esporta e lo manda a chi la aiuta.
@MainActor
public final class EventLog {
    public let file: URL
    /// Oltre questa misura (in byte) si tiene solo la metà più recente.
    private let limit: Int
    /// Gli errori in corso, per area: finché sono gli stessi non si ripetono a ogni tentativo.
    private var failing: [String: (text: String, date: Date)] = [:]
    static let repeatAfter: TimeInterval = 6 * 3600

    public init(folder: URL, limit: Int = 200_000) {
        file = folder.appending(path: "registro.txt")
        self.limit = limit
    }

    /// Versione dell'app e sistema: la prima cosa da sapere leggendo il resto.
    public func started(bundle: Bundle = .main) {
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        record("Avvio", "build \(build), sistema \(ProcessInfo.processInfo.operatingSystemVersionString)")
    }

    public func failed(_ area: String, _ error: any Error, at date: Date = .now) {
        // Annullata dalla persona o da una richiesta più nuova: non è un guasto.
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        let details = error as NSError
        failed(area, "\(error.localizedDescription) [\(details.domain) \(details.code)]", at: date)
    }

    public func failed(_ area: String, _ text: String, at date: Date = .now) {
        if let last = failing[area], last.text == text, date.timeIntervalSince(last.date) < Self.repeatAfter { return }
        failing[area] = (text, date)
        record(area, text, at: date)
    }

    /// Si scrive solo se prima falliva.
    public func succeeded(_ area: String, at date: Date = .now) {
        if failing.removeValue(forKey: area) != nil { record(area, "di nuovo a posto", at: date) }
    }

    public func record(_ area: String, _ text: String, at date: Date = .now) {
        var data = (try? Data(contentsOf: file)) ?? Data()
        data.append(Data("\(date.formatted(.iso8601)) \(area): \(Self.clean(text))\n".utf8))
        if data.count > limit {
            let recent = data.suffix(limit / 2)
            // Da una riga intera.
            data = recent.firstIndex(of: UInt8(ascii: "\n")).map { Data(recent[($0 + 1)...]) } ?? Data()
        }
        // Il registro non deve mai disturbare: se il disco è pieno si perde la riga.
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// Una riga sola, corta e senza segreti: AWS, per esempio, in un errore di firma ripete il token di sessione.
    nonisolated static func clean(_ text: String) -> String {
        let line = text.replacing(NSHomeDirectory(), with: "~")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacing(/A[KS]IA[A-Z0-9]{12,}/, with: "‹nascosto›")
            .replacing(/[A-Za-z0-9+\/=_%]{28,}/, with: "‹nascosto›")
        return line.count > 500 ? line.prefix(500) + "…" : line
    }
}
