import Foundation

/// Importa un mazzo pubblico di Curiosa (sorcerytcg.com) dal suo link.
///
/// I termini del sito vietano l'accesso automatico: il proprietario del progetto ha scelto di
/// leggere comunque la sola pagina pubblica indicata dall'utente. Restare entro questi limiti:
/// una richiesta per ogni importazione chiesta dall'utente, niente `/api/` (escluse da robots.txt),
/// niente richieste in blocco, nessun tentativo di aggirare un rifiuto.
public enum Curiosa {
    public enum Failure: LocalizedError, Equatable {
        case notFound
        case http(Int)
        case unreadable

        public var errorDescription: String? {
            switch self {
            case .notFound: "Mazzo non trovato: controlla il link e che il mazzo sia pubblico."
            case .http(let status): "Curiosa ha risposto con errore \(status). Riprova più tardi."
            case .unreadable: "Non riesco a leggere la lista: la pagina di Curiosa potrebbe essere cambiata."
            }
        }
    }

    /// Identificativo del mazzo, se il testo è il link di un mazzo.
    public static func deckID(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme == "https",
            ["sorcerytcg.com", "www.sorcerytcg.com", "curiosa.io", "www.curiosa.io"].contains(url.host() ?? "")
        else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count == 2, parts[0] == "decks",
            parts[1].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
        else { return nil }
        return parts[1]
    }

    static let maxPageBytes = 8_000_000

    public static func fetch(deckID: String, catalog: CardCatalog) async throws -> Decklist.ImportResult {
        var request = URLRequest(url: URL(string: "https://sorcerytcg.com/decks/\(deckID)")!)
        request.setValue("DeckBuilder/0.1", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { throw Failure.notFound }
        guard status == 200 else { throw Failure.http(status) }
        // Una pagina di mazzo pesa poche centinaia di KB: oltre il tetto non è quella che ci aspettiamo.
        guard data.count <= maxPageBytes else { throw Failure.unreadable }
        return try parse(html: String(decoding: data, as: UTF8.self), deckID: deckID, catalog: catalog)
    }

    private struct Entry: Decodable {
        struct CardRef: Decodable {
            var name: String
            var slug: String
        }
        var board: String
        var quantity: Int
        var card: CardRef
    }

    public static func parse(html: String, deckID: String, catalog: CardCatalog) throws -> Decklist.ImportResult {
        // I dati della pagina sono spezzati in più chiamate `self.__next_f.push([1,"…"])`.
        var payload = ""
        for match in html.matches(of: /self\.__next_f\.push\(\[1,("(?:[^"\\]|\\.)*")\]\)/) {
            payload += (try? JSONDecoder().decode(String.self, from: Data(String(match.1).utf8))) ?? ""
        }
        guard let json = array(after: "\"decklist\":", in: payload),
            let entries = try? JSONDecoder().decode([Entry].self, from: json), !entries.isEmpty
        else { throw Failure.unreadable }

        var deck = Deck(name: name(of: deckID, in: payload) ?? "Mazzo da Curiosa")
        var problems: [String] = []
        for entry in entries where entry.quantity > 0 {
            guard let card = catalog[entry.card.slug] ?? catalog.card(named: entry.card.name) else {
                problems.append("\(entry.quantity) \(entry.card.name)")
                continue
            }
            let zone: Zone
            switch entry.board.lowercased() {
            case "main", "avatar": zone = Zone.natural(for: card)
            case "sideboard", "side", "collection": zone = .collection
            case "maybeboard", "maybe", "considering": zone = .maybeboard
            default:
                problems.append("\(entry.quantity) \(entry.card.name) (sezione \(entry.board))")
                continue
            }
            deck.add(card, to: zone, count: entry.quantity)
        }
        return Decklist.ImportResult(deck: deck, unknown: problems)
    }

    /// L'array JSON che segue `key`, delimitato contando le parentesi fuori dalle stringhe.
    private static func array(after key: String, in text: String) -> Data? {
        guard let found = text.range(of: key) else { return nil }
        let bytes = text[found.upperBound...].utf8
        guard bytes.first == UInt8(ascii: "[") else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var result: [UInt8] = []
        for byte in bytes {
            result.append(byte)
            if inString {
                if escaped { escaped = false }
                else if byte == UInt8(ascii: "\\") { escaped = true }
                else if byte == UInt8(ascii: "\"") { inString = false }
            } else if byte == UInt8(ascii: "\"") {
                inString = true
            } else if byte == UInt8(ascii: "[") || byte == UInt8(ascii: "{") {
                depth += 1
            } else if byte == UInt8(ascii: "]") || byte == UInt8(ascii: "}") {
                depth -= 1
                if depth == 0 { return Data(result) }
            }
        }
        return nil
    }

    private static func name(of deckID: String, in payload: String) -> String? {
        guard let id = payload.range(
            of: "\\{\"id\":\"\(deckID)\",\"createdAt\":\"[^\"]*\",\"updatedAt\":\"[^\"]*\",\"name\":",
            options: .regularExpression),
            let literal = payload[id.upperBound...].prefixMatch(of: /"(?:[^"\\]|\\.)*"/)
        else { return nil }
        return try? JSONDecoder().decode(String.self, from: Data(String(literal.0).utf8))
    }
}
