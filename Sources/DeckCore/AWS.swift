import CryptoKit
import Foundation

/// Il minimo di AWS che serve all'app (firma SigV4, STS e DynamoDB), senza l'SDK.
public struct AWSCredentials: Codable, Equatable, Sendable {
    public var accessKeyID: String
    public var secretAccessKey: String
    /// Solo per credenziali temporanee.
    public var sessionToken: String?

    public init(accessKeyID: String, secretAccessKey: String, sessionToken: String? = nil) {
        self.accessKeyID = accessKeyID
        self.secretAccessKey = secretAccessKey
        self.sessionToken = sessionToken
    }
}

/// https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_sigv.html
/// Basta per richieste senza query string, le sole che l'app usa.
public enum AWSSigner {
    public static func sign(
        _ request: inout URLRequest, credentials: AWSCredentials, region: String, service: String, date: Date = .now
    ) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let stamp = formatter.string(from: date)
        let day = String(stamp.prefix(8))

        request.setValue(stamp, forHTTPHeaderField: "X-Amz-Date")
        if let token = credentials.sessionToken { request.setValue(token, forHTTPHeaderField: "X-Amz-Security-Token") }

        var headers = ["host": request.url?.host() ?? ""]
        for (name, value) in request.allHTTPHeaderFields ?? [:] where name.lowercased() != "authorization" {
            headers[name.lowercased()] = value.trimmingCharacters(in: .whitespaces)
        }
        let names = headers.keys.sorted()
        let signed = names.joined(separator: ";")
        let path = request.url?.path(percentEncoded: true) ?? ""
        let canonical = [
            request.httpMethod ?? "GET",
            path.isEmpty ? "/" : path,
            "",
            names.map { "\($0):\(headers[$0]!)\n" }.joined(),
            signed,
            hex(SHA256.hash(data: request.httpBody ?? Data())),
        ].joined(separator: "\n")

        let scope = "\(day)/\(region)/\(service)/aws4_request"
        let toSign = ["AWS4-HMAC-SHA256", stamp, scope, hex(SHA256.hash(data: Data(canonical.utf8)))]
            .joined(separator: "\n")
        var key = SymmetricKey(data: Data("AWS4\(credentials.secretAccessKey)".utf8))
        for part in [day, region, service, "aws4_request"] {
            key = SymmetricKey(data: HMAC<SHA256>.authenticationCode(for: Data(part.utf8), using: key))
        }
        let signature = hex(HMAC<SHA256>.authenticationCode(for: Data(toSign.utf8), using: key))
        request.setValue(
            "AWS4-HMAC-SHA256 Credential=\(credentials.accessKeyID)/\(scope), SignedHeaders=\(signed), Signature=\(signature)",
            forHTTPHeaderField: "Authorization")
    }

    private static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}

public struct AWSError: LocalizedError, Sendable {
    public var code: String
    public var message: String
    public var errorDescription: String? { message.isEmpty ? code : "\(code): \(message)" }

    /// La tabella non accetta questo elemento (di solito supera i 400 KB): riprovare non serve, ma gli altri possono
    /// passare. Ogni altro errore (rete, accesso, troppe richieste) riguarda tutti.
    var rejectsItem: Bool { code == "ValidationException" || code == "HTTP 413" }
}

/// La sincronizzazione è finita, ma la tabella ha rifiutato alcuni mazzi (o loro versioni).
public struct SyncRejected: LocalizedError, Equatable, Sendable {
    public var names: [String]

    public var errorDescription: String? {
        "La tabella non accetta \(names.map { "«\($0)»" }.joined(separator: ", ")): forse le note sono troppo lunghe. "
            + "Gli altri mazzi sono sincronizzati."
    }
}

/// La tabella dei mazzi creata dal repository deck-builder-infra.
public struct DeckTable: Sendable {
    public var credentials: AWSCredentials
    public var region: String
    public var table: String
    /// Si sostituisce nei test.
    var transport: @Sendable (URLRequest) async throws -> (Data, Int) = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    public init(credentials: AWSCredentials, region: String = "eu-central-1", table: String = "deckbuilder-decks") {
        self.credentials = credentials
        self.region = region
        self.table = table
    }

    /// Nome dell'utente IAM delle chiavi: decide la partizione dei mazzi personali.
    public func userName() async throws -> String {
        let data = try await send(
            service: "sts", body: Data("Action=GetCallerIdentity&Version=2011-06-15".utf8),
            headers: ["Content-Type": "application/x-www-form-urlencoded", "Accept": "application/json"])
        struct Response: Decodable {
            struct Outer: Decodable {
                struct Result: Decodable { var Arn: String }
                var GetCallerIdentityResult: Result
            }
            var GetCallerIdentityResponse: Outer
        }
        let arn = try JSONDecoder().decode(Response.self, from: data).GetCallerIdentityResponse.GetCallerIdentityResult.Arn
        return String(arn.split(separator: "/").last ?? "")
    }

    public func items(in partition: String) async throws -> [RemoteDeck] {
        try await records(in: partition).decks
    }

    /// I mazzi e le versioni di una partizione, con una sola lettura.
    public func records(in partition: String) async throws -> (
        decks: [RemoteDeck], versions: [RemoteVersion]
    ) {
        var items: [RemoteDeck] = []
        var versions: [RemoteVersion] = []
        var next: [String: Attribute]?
        repeat {
            struct Query: Encodable {
                var TableName: String
                var KeyConditionExpression = "pk = :pk"
                var ExpressionAttributeValues: [String: Attribute]
                var ExclusiveStartKey: [String: Attribute]?
                var ConsistentRead = true
            }
            struct Page: Decodable {
                var Items: [[String: Attribute]]
                var LastEvaluatedKey: [String: Attribute]?
            }
            let query = Query(
                TableName: table, ExpressionAttributeValues: [":pk": .string(partition)], ExclusiveStartKey: next)
            let page = try JSONDecoder().decode(Page.self, from: try await dynamo("Query", query))
            items += page.Items.compactMap(RemoteDeck.init(attributes:))
            versions += page.Items.compactMap(RemoteVersion.init(attributes:))
            next = page.LastEvaluatedKey
        } while next != nil
        return (items, versions)
    }

    /// Scrive solo se in tabella non c'è una versione più recente. Restituisce false in quel caso.
    @discardableResult
    public func put(_ item: RemoteDeck) async throws -> Bool {
        try await put(item.attributes, version: item.version)
    }

    @discardableResult
    public func put(_ item: RemoteVersion) async throws -> Bool {
        try await put(item.attributes, version: item.version)
    }

    private func put(_ attributes: [String: Attribute], version: Int) async throws -> Bool {
        struct Put: Encodable {
            var TableName: String
            var Item: [String: Attribute]
            var ConditionExpression = "attribute_not_exists(pk) OR #v <= :v"
            var ExpressionAttributeNames = ["#v": "ver"]
            var ExpressionAttributeValues: [String: Attribute]
        }
        let put = Put(
            TableName: table, Item: attributes, ExpressionAttributeValues: [":v": .number(String(version))])
        do {
            _ = try await dynamo("PutItem", put)
            return true
        } catch let error as AWSError where error.code == "ConditionalCheckFailedException" {
            return false
        }
    }

    private func dynamo(_ action: String, _ body: some Encodable) async throws -> Data {
        try await send(
            service: "dynamodb", body: JSONEncoder().encode(body),
            headers: ["Content-Type": "application/x-amz-json-1.0", "X-Amz-Target": "DynamoDB_20120810.\(action)"])
    }

    private func send(service: String, body: Data, headers: [String: String]) async throws -> Data {
        var request = URLRequest(url: URL(string: "https://\(service).\(region).amazonaws.com/")!)
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = 20
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        AWSSigner.sign(&request, credentials: credentials, region: region, service: service)
        let (data, status) = try await transport(request)
        guard status == 200 else {
            // DynamoDB risponde {"__type": "…#Codice", "message": "…"}; STS {"Error": {"Code", "Message"}}.
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let inner = json?["Error"] as? [String: Any]
            let type = (json?["__type"] as? String)?.split(separator: "#").last.map(String.init)
            throw AWSError(
                code: type ?? inner?["Code"] as? String ?? "HTTP \(status)",
                message: (json?["message"] ?? json?["Message"] ?? inner?["Message"]) as? String ?? "")
        }
        return data
    }
}

/// Valore di un attributo DynamoDB, nei soli tipi usati qui.
enum Attribute: Codable, Equatable {
    case string(String), number(String), bool(Bool)

    private enum Key: String, CodingKey { case S, N, BOOL }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Key.self)
        if let value = try box.decodeIfPresent(String.self, forKey: .S) {
            self = .string(value)
        } else if let value = try box.decodeIfPresent(String.self, forKey: .N) {
            self = .number(value)
        } else {
            self = .bool(try box.decode(Bool.self, forKey: .BOOL))
        }
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: Key.self)
        switch self {
        case .string(let value): try box.encode(value, forKey: .S)
        case .number(let value): try box.encode(value, forKey: .N)
        case .bool(let value): try box.encode(value, forKey: .BOOL)
        }
    }
}
