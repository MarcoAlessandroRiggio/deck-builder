import Foundation

/// Una voce dello storico di un giocatore: un cambiamento di vita o l'inizio di un turno.
public struct CounterEvent: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        /// `before` e `after` sono la vita.
        case life
        /// Inizio di un turno: `before` e `after` sono il mana disponibile prima e dopo.
        case turnStart
    }

    public var id: UUID
    public var kind: Kind
    public var before: Int
    public var after: Int
    public var date: Date

    public init(id: UUID = UUID(), kind: Kind, before: Int, after: Int, date: Date) {
        self.id = id
        self.kind = kind
        self.before = before
        self.after = after
        self.date = date
    }

    public var delta: Int { after - before }

    /// La differenza con il segno, come si legge nello storico: `+2`, `−3` (con il segno meno tipografico).
    public var deltaText: String {
        delta < 0 ? "\u{2212}\(-delta)" : "+\(delta)"
    }
}

/// Il contatore di un giocatore: vita (da 20 a 0, Death's Door), mana corrente e totale, e storico.
public struct PlayerCounter: Codable, Equatable, Sendable {
    /// La vita iniziale, che è anche il massimo.
    public static let startingLife = 20
    public static let maxMana = 99
    /// Una variazione di vita si scrive nello storico quando la vita resta ferma per tanto tempo: i tocchi più
    /// vicini di così fra loro (qualunque segno) sono un cambiamento solo, con la differenza netta.
    public static let settleDelay: TimeInterval = 1.5

    /// Una variazione di vita non ancora nello storico: la vita di partenza e l'ora dell'ultimo tocco.
    public struct PendingChange: Codable, Equatable, Sendable {
        public var before: Int
        public var date: Date
    }

    public private(set) var life: Int
    /// La variazione in corso: si chiude con `settle` quando la vita sta ferma abbastanza.
    public private(set) var pending: PendingChange?
    public private(set) var manaAvailable: Int
    public private(set) var manaTotal: Int
    /// Dalla più vecchia alla più recente.
    public private(set) var history: [CounterEvent]

    public init() {
        life = Self.startingLife
        manaAvailable = 0
        manaTotal = 0
        history = []
    }

    /// A 0 l'Avatar è a Death's Door e la vita non cambia più (si esce solo annullando).
    public var isAtDeathsDoor: Bool { life == 0 }

    /// Il numero del turno in corso: quanti ne sono iniziati (0 prima del primo).
    public var turn: Int { history.count { $0.kind == .turnStart } }

    /// Quanta vita si è tolta (negativa) o aggiunta con i tocchi di fila non ancora nello storico; `nil` se non ce ne
    /// sono. Vale 0 se i tocchi si annullano.
    public var pendingDelta: Int? { pending.map { life - $0.before } }

    public var canUndo: Bool { pending != nil || !history.isEmpty }

    /// L'ora dell'ultima cosa successa a questo giocatore (anche se ancora non nello storico).
    public var lastActivity: Date? { pending?.date ?? history.last?.date }

    /// Si può ancora guadagnare vita: non a Death's Door e non al massimo (20).
    public var canGainLife: Bool { !isAtDeathsDoor && life < Self.startingLife }

    /// Una riga dello storico come si mostra: la voce e il turno in cui è avvenuta (0 prima del primo turno).
    public struct HistoryLine: Equatable, Sendable, Identifiable {
        public var event: CounterEvent
        public var turn: Int
        public var id: UUID { event.id }
    }

    /// Lo storico dalla voce più recente, ognuna con il suo turno.
    public var historyNewestFirst: [HistoryLine] {
        var turn = 0
        return history.map { event in
            if event.kind == .turnStart { turn += 1 }
            return HistoryLine(event: event, turn: turn)
        }
        .reversed()
    }

    /// Cambia la vita di `delta`, fra 0 e 20, senza cambiarla a Death's Door. Il cambiamento resta «in corso» finché la
    /// vita non sta ferma per `settleDelay` (vedi `settle`): i tocchi ravvicinati diventano una voce sola, con la
    /// differenza netta (+2 e −1 fanno +1; se tornano al punto di partenza non si scrive nulla).
    /// Una partita salvata da una versione senza massimo può avere più di 20: lì un `+` non fa nulla e un `−` scende
    /// normalmente.
    public mutating func adjustLife(by delta: Int, at date: Date = .now) {
        guard delta != 0, !isAtDeathsDoor else { return }
        let new = min(max(0, life + delta), max(Self.startingLife, life))
        guard new != life else { return }
        // Se è passato abbastanza tempo dall'ultimo tocco (l'app era in background), quella variazione è chiusa.
        settle(at: date)
        pending = PendingChange(before: pending?.before ?? life, date: date)
        life = new
    }

    /// Scrive nello storico la variazione in corso se la vita è ferma da `settleDelay` (o subito con `force`).
    /// Se la vita è tornata a com'era, non scrive nulla.
    public mutating func settle(at now: Date = .now, force: Bool = false) {
        guard let change = pending, force || now.timeIntervalSince(change.date) >= Self.settleDelay else { return }
        pending = nil
        guard change.before != life else { return }
        history.append(CounterEvent(kind: .life, before: change.before, after: life, date: change.date))
    }

    /// Annulla l'ultima cosa: la variazione di vita in corso, se c'è; altrimenti toglie l'ultima voce e rimette il valore
    /// di prima (la vita, o il mana disponibile per un inizio di turno).
    public mutating func undoLast() {
        // Una variazione ancora in corso si annulla per prima: la vita torna a com'era prima dei tocchi.
        if let change = pending {
            life = change.before
            pending = nil
            return
        }
        guard let last = history.popLast() else { return }
        switch last.kind {
        case .life: life = last.before
        case .turnStart: manaAvailable = last.before
        }
    }

    /// Inizia un turno: il mana disponibile torna al totale e lo storico riceve un separatore.
    public mutating func startTurn(at date: Date = .now) {
        settle(force: true)
        history.append(CounterEvent(kind: .turnStart, before: manaAvailable, after: manaTotal, date: date))
        manaAvailable = manaTotal
    }

    /// Cambia il mana corrente (`−1` dopo una magia, `+1` per un mana in più): non scende sotto 0 e può superare il
    /// totale.
    public mutating func adjustMana(by delta: Int) {
        manaAvailable = min(max(0, manaAvailable + delta), Self.maxMana)
    }

    /// Riporta il mana corrente al totale.
    public mutating func resetMana() {
        manaAvailable = manaTotal
    }

    /// Cambia il mana totale (un sito in più o in meno): il corrente cambia della stessa quantità, perché un sito
    /// giocato dà mana già in questo turno.
    public mutating func adjustManaTotal(by delta: Int) {
        let total = min(max(0, manaTotal + delta), Self.maxMana)
        manaAvailable = min(max(0, manaAvailable + total - manaTotal), Self.maxMana)
        manaTotal = total
    }
}

/// La partita sul telefono: due giocatori, l'avversario (`players[0]`) nella metà in alto.
/// Slegato dai mazzi: si salva solo sul telefono e non si sincronizza.
public struct LifeCounter: Codable, Equatable, Sendable {
    public var players: [PlayerCounter]
    /// L'orologio da scacchi, facoltativo: manca se non si è mai acceso in questa partita (e nelle partite salvate da
    /// versioni che non l'avevano).
    public var clock: ChessClock?

    public init() {
        players = [PlayerCounter(), PlayerCounter()]
    }

    /// Il giro in corso: quante volte si è premuto *Nuovo turno*. Nelle partite salvate da versioni in cui ogni
    /// giocatore iniziava il suo turno, vale il conto più alto.
    public var round: Int { players.map(\.turn).max() ?? 0 }

    /// *Nuovo turno*: un tocco solo per giro, all'inizio del proprio turno. Il mana torna al totale per entrambi, così
    /// chi tiene il telefono non deve toccare nulla quando il turno passa all'avversario. Le due voci hanno la stessa
    /// ora: è ciò che le riconosce come un unico giro.
    public mutating func startRound(at date: Date = .now) {
        for index in players.indices { players[index].startTurn(at: date) }
    }

    public var canUndo: Bool { players.contains(where: \.canUndo) }

    /// Chiude le variazioni di vita ferme da abbastanza tempo (o tutte, con `force`, per mostrare lo storico).
    public mutating func settle(at now: Date = .now, force: Bool = false) {
        for index in players.indices { players[index].settle(at: now, force: force) }
    }

    /// L'ora dell'ultima variazione ancora in corso fra i due giocatori: chi la guarda sa quando richiamare `settle`.
    public var pendingDate: Date? { players.compactMap(\.pending?.date).max() }

    /// Annulla l'ultima cosa successa nella partita, di chiunque sia; un giro si annulla per entrambi. A parità di ora
    /// si annulla prima il cambiamento di vita, che è arrivato dopo il giro.
    public mutating func undoLast() {
        if players.allSatisfy({ $0.pending == nil }), let date = sharedRoundDate(players.map(\.history.last)) {
            for index in players.indices where players[index].history.last?.date == date { players[index].undoLast() }
            return
        }
        let latest = players.indices.filter { players[$0].canUndo }.max { a, b in
            guard let x = players[a].lastActivity, let y = players[b].lastActivity else { return false }
            if x != y { return x < y }
            // A parità di ora, ciò che è in corso o è un cambio di vita è arrivato dopo il giro.
            return players[a].pending == nil && players[a].history.last?.kind == .turnStart
                && (players[b].pending != nil || players[b].history.last?.kind == .life)
        }
        if let latest { players[latest].undoLast() }
    }

    /// L'ora del giro, se tutte le voci sono inizi di turno della stessa ora.
    private func sharedRoundDate(_ events: [CounterEvent?]) -> Date? {
        guard let first = events.first, let date = first?.date,
              events.allSatisfy({ $0?.kind == .turnStart && $0?.date == date }) else { return nil }
        return date
    }

    /// Una riga dello storico unico: il giocatore (indice in `players`, `nil` se riguarda entrambi) e la sua riga.
    public struct HistoryLine: Equatable, Sendable, Identifiable {
        public var player: Int?
        public var line: PlayerCounter.HistoryLine
        public var id: UUID { line.id }
    }

    /// Le voci di entrambi i giocatori, dalla più recente. A parità di ora, l'ordine in cui sono avvenute per ogni
    /// giocatore resta quello del suo storico. Un giro (*Nuovo turno*) è una riga sola, senza giocatore.
    public var historyNewestFirst: [HistoryLine] {
        let turnDates = players.map { Set($0.history.filter { $0.kind == .turnStart }.map(\.date)) }
        let rounds = turnDates.dropFirst().reduce(turnDates.first ?? []) { $0.intersection($1) }
        let all = players.indices.flatMap { index in
            players[index].historyNewestFirst.enumerated().compactMap { (offset, line) in
                let isRound = line.event.kind == .turnStart && rounds.contains(line.event.date)
                if isRound && index > 0 { return nil as (line: HistoryLine, offset: Int)? }
                return (line: HistoryLine(player: isRound ? nil : index, line: line), offset: offset)
            }
        }
        return all.sorted { a, b in
            let (da, db) = (a.line.line.event.date, b.line.line.event.date)
            if da != db { return da > db }
            // Il giro sta sotto ciò che gli è successo dopo, nella stessa ora.
            let (pa, pb) = (a.line.player ?? players.count, b.line.player ?? players.count)
            if pa != pb { return pa < pb }
            return a.offset < b.offset
        }
        .map(\.line)
    }

    /// Ricomincia, con l'orologio pieno se è acceso (`settings`).
    public mutating func newGame(clock settings: ChessClock.Settings? = nil) {
        self = LifeCounter()
        clock = settings.map(ChessClock.init(settings:))
    }

    /// Applica le scelte sull'orologio (`nil` se è spento). A partita cominciata tempo e incremento nuovi valgono dalla
    /// prossima; spegnerlo lo mette in pausa, così uno spegnimento per sbaglio non fa perdere i tempi.
    public mutating func applyClock(_ settings: ChessClock.Settings?, at now: Date = .now) {
        guard let settings else {
            clock?.pause(at: now)
            return
        }
        if clock?.hasStarted != true { clock = ChessClock(settings: settings) }
    }

    /// Lo stato salvato, o una partita nuova se manca o non si legge.
    public static func restored(from data: Data?) -> LifeCounter {
        guard let data, var counter = try? JSONDecoder().decode(LifeCounter.self, from: data),
              counter.players.count == 2 else { return LifeCounter() }
        if counter.clock?.isValid == false { counter.clock = nil }
        return counter
    }

    public func encoded() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }
}
