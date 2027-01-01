import Foundation

/// Gli avvisi in tempo reale: `deck-builder-infra` pubblica su AppSync Events che cosa è cambiato in tabella, e chi è
/// collegato si sincronizza subito. Il messaggio porta solo identificativo e versione: i dati si leggono dalla tabella.
/// Il protocollo: https://docs.aws.amazon.com/appsync/latest/eventapi/event-api-websocket-protocol.html
public struct LiveEndpoint: Codable, Equatable, Sendable {
    /// L'indirizzo che si firma.
    public var host: String
    /// Quello a cui ci si collega.
    public var realtime: String

    public init(host: String, realtime: String) {
        self.host = host
        self.realtime = realtime
    }

    var url: URL? { URL(string: "wss://\(realtime)/event/realtime") }
}

/// Un elemento cambiato: `id` è la chiave in tabella (mazzo, o `<mazzo>#v#<versione>`).
public struct LiveChange: Codable, Equatable, Sendable {
    public var id: String
    public var ver: Int
}

enum LiveMessage: Equatable {
    /// Collegati: senza messaggi per questo tempo il collegamento è da considerare caduto.
    case connected(timeout: Duration)
    case subscribed(String)
    case refused(String)
    case changes([LiveChange])
    /// Il segno di vita del server, e ciò che non conosciamo.
    case other

    init(_ text: String) {
        guard let json = try? JSONDecoder().decode([String: JSONValue].self, from: Data(text.utf8)),
            case .string(let type) = json["type"]
        else {
            self = .other
            return
        }
        switch type {
        case "connection_ack":
            guard case .number(let value) = json["connectionTimeoutMs"], value > 0, value < 86_400_000 else {
                self = .connected(timeout: .seconds(300))
                return
            }
            self = .connected(timeout: .milliseconds(Int(value)))
        case "subscribe_success":
            if case .string(let id) = json["id"] { self = .subscribed(id) } else { self = .other }
        case "data":
            self = .changes(Self.changes(in: json["event"]))
        case "connection_error", "subscribe_error", "error":
            var reason = type
            if case .array(let errors) = json["errors"], case .object(let first) = errors.first,
                case .string(let kind) = first["errorType"]
            {
                reason = kind
            }
            self = .refused(reason)
        default: self = .other
        }
    }

    /// `event` è il testo pubblicato, da solo o in un elenco. Un avviso che non si legge resta un avviso: elenco vuoto.
    private static func changes(in event: JSONValue?) -> [LiveChange] {
        let texts: [JSONValue] = if case .array(let list) = event { list } else { event.map { [$0] } ?? [] }
        struct Notice: Decodable { var changes: [LiveChange] }
        var all: [LiveChange] = []
        for text in texts {
            guard case .string(let value) = text,
                let notice = try? JSONDecoder().decode(Notice.self, from: Data(value.utf8))
            else { return [] }
            all += notice.changes
        }
        return all
    }
}

public enum LiveProtocol {
    static let shared = "/decks/shared"
    static func channels(user: String) -> [String] { ["/decks/\(user)", shared] }

    /// L'autorizzazione firmata: per collegarsi (`channel` nil) o per ascoltare un canale.
    static func authorization(
        channel: String?, endpoint: LiveEndpoint, credentials: AWSCredentials, region: String = "eu-central-1",
        date: Date = .now
    ) -> [String: String] {
        var request = URLRequest(url: URL(string: "https://\(endpoint.host)/event")!)
        request.httpMethod = "POST"
        request.httpBody = Data((channel.map { #"{"channel":"\#($0)"}"# } ?? "{}").utf8)
        request.setValue("application/json, text/javascript", forHTTPHeaderField: "accept")
        request.setValue("amz-1.0", forHTTPHeaderField: "content-encoding")
        request.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "content-type")
        AWSSigner.sign(&request, credentials: credentials, region: region, service: "appsync", date: date)
        // I nomi come nella documentazione: il server non dice se le maiuscole contano.
        let names = [
            "x-amz-date": "x-amz-date", "x-amz-security-token": "X-Amz-Security-Token", "authorization": "Authorization",
        ]
        var headers = ["host": endpoint.host]
        for (name, value) in request.allHTTPHeaderFields ?? [:] {
            headers[names[name.lowercased()] ?? name.lowercased()] = value
        }
        return headers
    }

    /// I sottoprotocolli con cui aprire il collegamento: l'autorizzazione passa di qui, perché un browser non può
    /// aggiungere intestazioni.
    static func subprotocols(_ authorization: [String: String]) -> [String] {
        ["header-\(DiscordAuthorization.base64URL(Data(json(authorization).utf8)))", "aws-appsync-event-ws"]
    }

    static func subscribe(id: String, channel: String, authorization: [String: String]) -> String {
        struct Message: Encodable {
            var type = "subscribe"
            var id: String
            var channel: String
            var authorization: [String: String]
        }
        return json(Message(id: id, channel: channel, authorization: authorization))
    }

    /// Quanto aspettare prima di riprovare: da 1 secondo a 5 minuti, con una parte casuale perché i dispositivi non
    /// tornino tutti insieme. `chance` va da 0 a 1.
    public static func retryDelay(attempt: Int, chance: Double) -> Duration {
        let longest = min(300, pow(2, Double(min(attempt, 20))))
        return .milliseconds(Int(longest * (0.5 + chance / 2) * 1000))
    }

    private static func json(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: (try? encoder.encode(value)) ?? Data(), as: UTF8.self)
    }
}

/// Un collegamento aperto. Dopo `close` chi aspetta in `receive` riceve un errore.
public protocol LiveSocket: Sendable {
    func send(_ text: String) async throws
    func receive() async throws -> String
    func close()
}

/// Il WebSocket di sistema, uguale su Mac e iPhone.
public struct SystemSocket: LiveSocket {
    private let task: URLSessionWebSocketTask

    public init(url: URL, protocols: [String]) {
        task = URLSession.shared.webSocketTask(with: url, protocols: protocols)
        task.resume()
    }

    public func send(_ text: String) async throws { try await task.send(.string(text)) }

    public func receive() async throws -> String {
        switch try await task.receive() {
        case .string(let text): return text
        case .data(let data): return String(decoding: data, as: UTF8.self)
        @unknown default: return ""
        }
    }

    public func close() { task.cancel(with: .goingAway, reason: nil) }
}

enum LiveError: LocalizedError, Equatable {
    case refused(String)
    var errorDescription: String? {
        switch self {
        case .refused(let reason): "Gli aggiornamenti in tempo reale non sono disponibili (\(reason))."
        }
    }
}

/// Un solo collegamento, dall'apertura alla caduta. Chi lo usa decide se e quando riprovare.
struct LiveConnection: Sendable {
    var open: @Sendable (URL, [String]) -> any LiveSocket

    /// Finisce solo con un errore, o se il task è annullato. `ready` quando tutti i canali sono attivi.
    @MainActor
    func run(
        endpoint: LiveEndpoint, credentials: AWSCredentials, user: String,
        ready: @MainActor () -> Void, changed: @MainActor ([LiveChange]) -> Void
    ) async throws {
        guard let url = endpoint.url else { throw LiveError.refused("indirizzo") }
        func authorize(_ channel: String?) -> [String: String] {
            LiveProtocol.authorization(channel: channel, endpoint: endpoint, credentials: credentials)
        }
        let socket = open(url, LiveProtocol.subprotocols(authorize(nil)))
        // Se il server tace troppo a lungo si chiude da qui: `receive` da solo aspetterebbe per sempre.
        var watchdog = Self.watchdog(socket, after: .seconds(30))
        defer {
            watchdog.cancel()
            socket.close()
        }
        try await withTaskCancellationHandler {
            try await socket.send(#"{"type":"connection_init"}"#)
            var timeout = Duration.seconds(30)
            var waiting = Set<String>()
            while true {
                let message = LiveMessage(try await socket.receive())
                try Task.checkCancellation()
                switch message {
                case .connected(let limit):
                    for (index, channel) in LiveProtocol.channels(user: user).enumerated() {
                        let id = "decks-\(index)"
                        waiting.insert(id)
                        try await socket.send(
                            LiveProtocol.subscribe(id: id, channel: channel, authorization: authorize(channel)))
                    }
                    timeout = limit
                case .subscribed(let id):
                    if waiting.remove(id) != nil, waiting.isEmpty { ready() }
                case .refused(let reason): throw LiveError.refused(reason)
                case .changes(let changes): changed(changes)
                case .other: break
                }
                watchdog.cancel()
                watchdog = Self.watchdog(socket, after: timeout)
            }
        } onCancel: {
            socket.close()
        }
    }

    private static func watchdog(_ socket: any LiveSocket, after timeout: Duration) -> Task<Void, Never> {
        Task {
            try? await Task.sleep(for: timeout)
            if !Task.isCancelled { socket.close() }
        }
    }
}
