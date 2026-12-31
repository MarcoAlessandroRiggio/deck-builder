import Foundation

/// L'orologio da scacchi del contatore: ogni giocatore ha il suo tempo, che scorre solo quando tocca a lui.
/// Il tempo si ricava dalle date e non da un conto dei secondi, quindi resta giusto anche con l'app chiusa o in
/// background. L'istante arriva sempre da fuori.
public struct ChessClock: Codable, Equatable, Sendable {
    /// Le scelte della persona; valgono per la partita che comincia.
    public struct Settings: Codable, Equatable, Sendable {
        public static let defaultMinutes = 20
        public static let defaultIncrement = 10
        /// I minuti per giocatore e i secondi di incremento fra cui scegliere.
        public static let minuteChoices = Array(stride(from: 5, through: 90, by: 5))
        public static let incrementChoices = [0, 5, 10, 15, 30, 60]

        /// Minuti per ogni giocatore.
        public var minutes: Int
        /// Secondi che riceve chi passa il turno.
        public var increment: Int

        public init(minutes: Int = defaultMinutes, increment: Int = defaultIncrement) {
            self.minutes = max(1, minutes)
            self.increment = max(0, increment)
        }
    }

    /// Che cosa mostrare nella fascia di un giocatore.
    public enum Status: Equatable, Sendable {
        /// Nessuno ha ancora cominciato: si tocca chi comincia.
        case ready
        /// Tocca a lui e il tempo scorre: toccando passa il turno.
        case running
        /// Toccava a lui quando si è messo in pausa.
        case paused
        /// Il suo tempo è finito.
        case expired
        /// Tocca all'altro.
        case waiting
    }

    /// Sotto questo tempo la fascia di chi gioca avvisa che manca poco.
    public static let lowTime: TimeInterval = 60

    public let settings: Settings
    /// Il tempo dei due giocatori all'ultimo cambio (partenza, passaggio, pausa).
    private var banked: [TimeInterval]
    /// A chi tocca, nell'ordine di `LifeCounter.players`; `nil` prima di cominciare.
    public private(set) var active: Int?
    /// Da quando scorre il tempo di `active`; `nil` se è fermo.
    private var runningSince: Date?

    public init(settings: Settings = Settings()) {
        self.settings = settings
        banked = Array(repeating: TimeInterval(settings.minutes * 60), count: 2)
    }

    public var hasStarted: Bool { active != nil }

    /// Quando finisce il tempo di chi gioca, se l'orologio scorre: chi la guarda sa quando richiamare `settle`.
    public var expiryDate: Date? {
        guard let active, let runningSince else { return nil }
        return runningSince.addingTimeInterval(banked[active])
    }

    /// Il tempo che resta a un giocatore. Se l'ora del telefono torna indietro il tempo non aumenta.
    public func remaining(_ player: Int, at now: Date = .now) -> TimeInterval {
        guard player == active, let runningSince else { return banked[player] }
        return max(0, banked[player] - max(0, now.timeIntervalSince(runningSince)))
    }

    public func isRunning(at now: Date = .now) -> Bool {
        runningSince != nil && !isExpired(at: now)
    }

    /// Il tempo di un giocatore è finito: l'orologio non riparte fino a una nuova partita.
    public func isExpired(at now: Date = .now) -> Bool {
        banked.indices.contains { remaining($0, at: now) <= 0 }
    }

    public func status(_ player: Int, at now: Date = .now) -> Status {
        if remaining(player, at: now) <= 0 { return .expired }
        guard let active else { return .ready }
        guard player == active else { return .waiting }
        return runningSince == nil ? .paused : .running
    }

    /// Tocca a lui e gli resta poco tempo (o niente).
    public func isLow(_ player: Int, at now: Date = .now) -> Bool {
        player == active && remaining(player, at: now) < Self.lowTime
    }

    /// Il tocco sulla fascia di un giocatore. Se l'orologio scorre, solo quella di chi gioca fa qualcosa: passa il
    /// turno e gli dà l'incremento. Se è fermo (all'inizio o in pausa) da lì riparte il tempo del giocatore toccato,
    /// senza incremento: così si corregge anche un turno passato per sbaglio.
    public mutating func tap(_ player: Int, at now: Date = .now) {
        guard banked.indices.contains(player), !isExpired(at: now) else { return }
        if runningSince == nil {
            active = player
        } else {
            guard player == active else { return }
            banked[player] = remaining(player, at: now) + TimeInterval(settings.increment)
            active = 1 - player
        }
        runningSince = now
    }

    public mutating func pause(at now: Date = .now) {
        guard let active, runningSince != nil else { return }
        banked[active] = remaining(active, at: now)
        runningSince = nil
    }

    /// Mette in pausa, o fa ripartire il tempo di chi stava giocando.
    public mutating func togglePause(at now: Date = .now) {
        guard active != nil, !isExpired(at: now) else { return }
        if runningSince == nil { runningSince = now } else { pause(at: now) }
    }

    /// Ferma l'orologio se il tempo di chi gioca è finito.
    public mutating func settle(at now: Date = .now) {
        if isExpired(at: now) { pause(at: now) }
    }

    /// `20:00`, `0:07`. I secondi si arrotondano per eccesso: `0:00` compare solo quando il tempo è davvero finito.
    public static func text(_ time: TimeInterval) -> String {
        let seconds = Int(max(0, time).rounded(.up))
        let rest = seconds % 60
        return "\(seconds / 60):\(rest < 10 ? "0" : "")\(rest)"
    }

    /// Un orologio salvato si usa solo se è intero, altrimenti la schermata leggerebbe un giocatore che non c'è.
    var isValid: Bool {
        banked.count == 2 && banked.allSatisfy(\.isFinite) && active.map(banked.indices.contains) ?? (runningSince == nil)
    }
}
