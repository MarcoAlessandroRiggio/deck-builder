import Foundation
#if os(macOS)
import Security
#endif

/// Una versione pubblicata dalla CI: il tag è `build-N`, l'app sta nell'allegato `DeckBuilder.zip`.
public struct AppUpdate: Equatable, Sendable {
    public static let assetName = "DeckBuilder.zip"

    public var build: Int
    /// Indirizzo API dell'allegato.
    public var asset: URL

    public init(build: Int, asset: URL) {
        self.build = build
        self.asset = asset
    }

    /// nil se la risposta di GitHub non è una versione installabile.
    public static func decode(_ data: Data) throws -> AppUpdate? {
        struct Release: Decodable {
            struct Asset: Decodable {
                var name: String
                var url: URL
            }
            var tag_name: String
            var assets: [Asset]
        }
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard release.tag_name.hasPrefix("build-"), let build = Int(release.tag_name.dropFirst(6)),
            let asset = release.assets.first(where: { $0.name == assetName })
        else { return nil }
        return AppUpdate(build: build, asset: asset.url)
    }
}

public enum UpdateError: LocalizedError, Equatable {
    case refused, notFound, http(Int), notWritable, invalidPackage(String)

    public var errorDescription: String? {
        switch self {
        case .refused: "GitHub rifiuta la richiesta, forse perché ne ha ricevute troppe: riprova fra un’ora."
        case .notFound: "Nessuna versione trovata: non ce ne sono ancora, o il repository non è più pubblico."
        case .http(let code): "GitHub ha risposto \(code)."
        case .notWritable: "Non posso sostituire l’app dove si trova: spostala in Applicazioni e riaprila."
        case .invalidPackage(let reason): "L’aggiornamento scaricato non è valido: \(reason)."
        }
    }
}

/// Le release del repository, che è pubblico: si leggono senza accesso (60 richieste l'ora per indirizzo).
public struct UpdateSource: Sendable {
    public static let host = "api.github.com"
    static let latestURL = URL(string: "https://\(host)/repos/MarcoAlessandroRiggio/deck-builder/releases/latest")!

    public init() {}

    func request(_ url: URL, accept: String) throws -> URLRequest {
        // L'app si scarica solo da GitHub, qualunque indirizzo dica la risposta.
        guard url.scheme == "https", url.host() == Self.host else {
            throw UpdateError.invalidPackage("indirizzo inatteso")
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        return request
    }

    public func latest() async throws -> AppUpdate? {
        var request = try request(Self.latestURL, accept: "application/vnd.github+json")
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request, delegate: SecureRedirect())
        try check(response)
        guard data.count <= Self.maxReleaseBytes else { throw UpdateError.invalidPackage("risposta troppo grande") }
        return try AppUpdate.decode(data)
    }

    /// Tetti di dimensione: l'app pesa qualche decina di MB, la descrizione della release pochi KB.
    static let maxZipBytes = 300_000_000
    static let maxReleaseBytes = 2_000_000

    /// Scarica lo zip in un file temporaneo.
    public func download(_ update: AppUpdate) async throws -> URL {
        var request = try request(update.asset, accept: "application/octet-stream")
        request.timeoutInterval = 120
        let (file, response) = try await URLSession.shared.download(for: request, delegate: SecureRedirect())
        try check(response)
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
        guard size <= Self.maxZipBytes else {
            try? FileManager.default.removeItem(at: file)
            throw UpdateError.invalidPackage("lo zip è troppo grande")
        }
        let zip = FileManager.default.temporaryDirectory.appending(path: "DeckBuilder-\(update.build).zip")
        try? FileManager.default.removeItem(at: zip)
        try FileManager.default.moveItem(at: file, to: zip)
        return zip
    }

    private func check(_ response: URLResponse) throws {
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return
        case 401, 403, 429: throw UpdateError.refused
        case 404: throw UpdateError.notFound
        case let code: throw UpdateError.http(code)
        }
    }
}

/// Il download rimanda a un indirizzo firmato su un altro host: si segue solo se è https.
final class SecureRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(Self.allowed(request))
    }

    static func allowed(_ request: URLRequest) -> URLRequest? { request.url?.scheme == "https" ? request : nil }
}

/// Le ricerche automatiche che falliscono non disturbano, ma se va avanti da giorni bisogna dirlo: altrimenti si resta
/// su una versione vecchia senza saperlo.
public struct UpdateWatch: Codable, Equatable, Sendable {
    public static let patience: TimeInterval = 7 * 86_400

    /// Ultima ricerca riuscita; alla prima che fallisce, se non ce ne sono state, si conta da lì.
    public private(set) var since: Date?
    private var warnedAt: Date?

    public init() {}

    public mutating func succeeded(at now: Date) {
        since = now
        warnedAt = nil
    }

    /// Da quanti giorni non si riesce, se è ora di avvisare (al massimo una volta ogni `patience`).
    public mutating func failed(at now: Date) -> Int? {
        guard let since, since <= now else {
            since = now
            return nil
        }
        guard now.timeIntervalSince(since) >= Self.patience,
            warnedAt.map({ now.timeIntervalSince($0) >= Self.patience }) ?? true
        else { return nil }
        warnedAt = now
        return Int(now.timeIntervalSince(since) / 86_400)
    }
}

#if os(macOS)
/// Sostituisce l'app scaricata a quella installata. Solo su Mac: su iPhone gli aggiornamenti passano da
/// TestFlight o dall'installazione da Xcode.
public enum UpdateInstaller {
    /// Sostituisce `app` con quella contenuta nello zip, se è la stessa app, più recente e integra.
    public static func install(zip: URL, over app: URL, bundleID: String, newerThan build: Int) throws {
        let files = FileManager.default
        guard files.isWritableFile(atPath: app.deletingLastPathComponent().path), !app.path.contains("/AppTranslocation/")
        else { throw UpdateError.notWritable }

        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: folder) }
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path], failure: "lo zip non si apre")

        let new = folder.appending(path: "DeckBuilder.app")
        guard let data = try? Data(contentsOf: new.appending(path: "Contents/Info.plist")),
            let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { throw UpdateError.invalidPackage("manca l’app") }
        guard info["CFBundleIdentifier"] as? String == bundleID else {
            throw UpdateError.invalidPackage("è un’altra app")
        }
        guard let newBuild = (info["CFBundleVersion"] as? String).flatMap(Int.init), newBuild > build else {
            throw UpdateError.invalidPackage("non è più recente")
        }
        try run("/usr/bin/codesign", ["--verify", "--strict", new.path], failure: "la firma non torna")
        // Una firma valida non basta: dev'essere dello stesso autore dell'app installata. Le copie firmate ad hoc
        // (senza team) non hanno un autore da confrontare.
        if let team = teamIdentifier(of: app),
            !satisfies(new, requirement: requirement(bundleID: bundleID, team: team)) {
            throw UpdateError.invalidPackage("è firmata da un altro autore")
        }

        _ = try files.replaceItemAt(app, withItemAt: new)
    }

    /// Stesso identificativo e certificato Apple dello stesso team: regge anche al rinnovo del certificato.
    static func requirement(bundleID: String, team: String) -> String {
        "identifier \"\(bundleID)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
    }

    static func teamIdentifier(of app: URL) -> String? {
        guard let code = staticCode(app) else { return nil }
        var information: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &information) == errSecSuccess else { return nil }
        return (information as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }

    static func satisfies(_ app: URL, requirement text: String) -> Bool {
        var requirement: SecRequirement?
        guard let code = staticCode(app),
            SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement
        else { return false }
        return SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    private static func staticCode(_ app: URL) -> SecStaticCode? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess else { return nil }
        return code
    }

    private static func run(_ tool: String, _ arguments: [String], failure: String) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.invalidPackage(failure) }
    }
}
#endif
