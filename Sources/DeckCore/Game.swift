import Foundation

/// Una partita giocata con un mazzo, ricavata dal registro che PSO lascia scaricare (*Log Events* ▸ *Download .txt*).
/// Il mazzo lo sceglie la persona. Sta fuori da `Deck`.
public struct Game: Codable, Identifiable, Hashable, Sendable {
    public enum Outcome: String, CaseIterable, Sendable {
        case win, loss, draw

        public var label: String {
            switch self {
            case .win: "Vinta"
            case .loss: "Persa"
            case .draw: "Pari"
            }
        }
    }

    public var id: UUID
    public var deckID: UUID
    public var playedAt: Date
    public var updatedAt: Date
    /// `win`, `loss` o `draw`: testo, così un valore nuovo non rende illeggibile la partita.
    public var result: String?
    /// Chi ha registrato la partita e contro chi.
    public var player: String
    public var opponent: String
    public var avatar: String?
    public var opponentAvatar: String?
    public var wentFirst: Bool?
    public var turns: Int?
    public var life: Int?
    public var opponentLife: Int?
    /// Secondi di registrazione.
    public var duration: Int?
    public var link: URL?
    public var note: String?

    public var outcome: Outcome? {
        get { result.flatMap(Outcome.init(rawValue:)) }
        set { result = newValue?.rawValue }
    }

    public init(
        id: UUID = UUID(), deckID: UUID, playedAt: Date, player: String, opponent: String, updatedAt: Date = .now
    ) {
        self.id = id
        self.deckID = deckID
        self.playedAt = playedAt
        self.player = player
        self.opponent = opponent
        self.updatedAt = updatedAt
    }

    /// La stessa registrazione importata due volte.
    public func isSameMatch(as other: Game) -> Bool {
        playedAt == other.playedAt && player == other.player && opponent == other.opponent
    }

    /// Il link di un replay di PSO, o nil: solo https e solo i due domini di PSO.
    public static func replayLink(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
            url.scheme == "https", url.user() == nil, let host = url.host()?.lowercased(),
            ["playsorceryonline.com", "playsorcery.online"].contains(host), url.path().hasPrefix("/replays/")
        else { return nil }
        return url
    }
}

/// Ciò che si legge da un registro.
public struct GameLog: Equatable, Sendable {
    public var playedAt: Date?
    public var player: String
    public var opponent: String
    public var outcome: Game.Outcome?
    public var avatar: String?
    public var opponentAvatar: String?
    public var wentFirst: Bool?
    public var turns: Int?
    public var life: Int?
    public var opponentLife: Int?
    public var duration: Int?

    public struct NotALog: LocalizedError, Equatable {
        public var errorDescription: String? {
            "Non sembra un registro di PSO: in Log Events usa Download .txt o Copy log."
        }
    }

    /// Legge il testo di *Download .txt*. Senza i nomi dei due giocatori non è un registro.
    public init(_ text: String, timeZone: TimeZone = .current) throws {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        func header(_ name: String) -> String? {
            lines.prefix(8).first { $0.hasPrefix(name + ": ") }.map { String($0.dropFirst(name.count + 2)) }
        }
        guard let players = header("Players"), let recorder = header("Recorded by") else { throw NotALog() }
        // Il nome di chi registra si toglie intero: un nome può contenere « vs ».
        if players.hasPrefix(recorder + " vs ") {
            opponent = String(players.dropFirst(recorder.count + 4))
        } else if players.hasSuffix(" vs " + recorder) {
            opponent = String(players.dropLast(recorder.count + 4))
        } else {
            throw NotALog()
        }
        player = recorder
        playedAt = header("Date").flatMap { Self.date($0, timeZone: timeZone) }
        outcome = switch header("Result")?.lowercased() {
        case "win", "won": .win
        case "loss", "lose", "lost": .loss
        case "draw", "tie": .draw
        default: nil
        }

        var lives: [String: Int] = [:]
        // I nomi più lunghi prima: uno può essere l'inizio dell'altro.
        let names = [player, opponent].sorted { $0.count > $1.count }
        for line in lines {
            if line.hasPrefix("--- ") {
                if let match = line.firstMatch(of: /Turn (\d+):/), let turn = Int(match.1) {
                    turns = max(turns ?? 0, turn)
                }
                for name in names {
                    let prefix = NSRegularExpression.escapedPattern(for: name)
                    if let range = line.range(of: "[(,] ?\(prefix) -?[0-9]+", options: .regularExpression),
                        let value = line[range].split(separator: " ").last.flatMap({ Int($0) })
                    {
                        lives[name] = value
                    }
                }
                continue
            }
            guard let space = line.firstIndex(of: " "), let time = Self.seconds(line[..<space]) else { continue }
            duration = max(duration ?? 0, time)
            let rest = line[line.index(after: space)...]
            guard let actor = names.first(where: { rest.hasPrefix($0 + " ") }) else { continue }
            let action = String(rest.dropFirst(actor.count + 1))

            if action.hasSuffix(" goes first.") {
                wentFirst = action.hasSuffix("\(player) goes first.")
            } else if action.hasPrefix("tapped "), action.hasSuffix(" to play a site") {
                let name = String(action.dropFirst("tapped ".count).dropLast(" to play a site".count))
                if actor == player { avatar = name } else { opponentAvatar = name }
            } else if action.hasPrefix("changed ") {
                for name in names where action.hasPrefix("changed \(name)'s life ") {
                    if let value = action.split(separator: " ").last.flatMap({ Int($0) }) { lives[name] = value }
                }
            }
        }
        life = lives[player]
        opponentLife = lives[opponent]
    }

    /// `mm:ss` o `h:mm:ss`.
    private static func seconds(_ text: Substring) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Int($0) }
        guard (2...3).contains(parts.count), numbers.count == parts.count else { return nil }
        return numbers.reduce(0) { $0 * 60 + $1 }
    }

    /// La data è scritta come la scrive il browser: giorno/mese con le 24 ore, o all'americana con AM/PM.
    private static func date(_ text: String, timeZone: TimeZone) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.isLenient = false
        for format in ["dd/MM/yyyy, HH:mm:ss", "M/d/yyyy, h:mm:ss a", "dd.MM.yyyy, HH:mm:ss", "yyyy-MM-dd, HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    /// La partita da salvare nel mazzo scelto.
    public func game(deck: UUID, at date: Date = .now) -> Game {
        var game = Game(
            deckID: deck, playedAt: playedAt ?? date, player: player, opponent: opponent, updatedAt: date)
        game.outcome = outcome
        game.avatar = avatar
        game.opponentAvatar = opponentAvatar
        game.wentFirst = wentFirst
        game.turns = turns
        game.life = life
        game.opponentLife = opponentLife
        game.duration = duration
        return game
    }
}

/// Vinte, perse e pari.
public struct GameRecord: Equatable, Sendable {
    public var wins = 0, losses = 0, draws = 0

    public init(_ games: [Game]) {
        wins = games.count { $0.outcome == .win }
        losses = games.count { $0.outcome == .loss }
        draws = games.count { $0.outcome == .draw }
    }

    public var text: String {
        var parts = ["\(wins) vinte", "\(losses) perse"]
        if draws > 0 { parts.append("\(draws) pari") }
        return parts.joined(separator: " · ")
    }
}

/// Le partite di un mazzo.
public struct GameGroup: Identifiable, Equatable, Sendable {
    public var deckID: UUID
    /// Dalla più recente.
    public var games: [Game]

    public var id: UUID { deckID }
    public var record: GameRecord { GameRecord(games) }

    /// Il bilancio contro ciascun Avatar avversario.
    public var byOpponentAvatar: String {
        Dictionary(grouping: games, by: { $0.opponentAvatar ?? "Avatar ignoto" })
            .sorted { $0.key < $1.key }
            .map { avatar, games in
                let record = GameRecord(games)
                let draws = record.draws > 0 ? "-\(record.draws)" : ""
                return "\(avatar) \(record.wins)-\(record.losses)\(draws)"
            }
            .joined(separator: " · ")
    }

    /// Per mazzo, nell'ordine dato, poi quelli che non ci sono più.
    public static func group(_ games: [Game], decks: [UUID]) -> [GameGroup] {
        let order = Dictionary(decks.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return Dictionary(grouping: games, by: \.deckID)
            .map { deck, games in
                GameGroup(
                    deckID: deck,
                    games: games.sorted { ($0.playedAt, $0.id.uuidString) > ($1.playedAt, $1.id.uuidString) })
            }
            .sorted { (order[$0.deckID] ?? .max, $0.deckID.uuidString) < (order[$1.deckID] ?? .max, $1.deckID.uuidString) }
    }
}
