import Foundation
import Observation

/// Dove sta la sessione Discord: nelle app è il Portachiavi, nei test è finto.
public protocol DiscordSessionStore: Sendable {
    func load() -> DiscordSession?
    func save(_ session: DiscordSession) throws
    func delete()
}

/// Scrive la sessione di un accesso solo finché quell'accesso è in uso. Un rinnovo che finisce dopo che la persona ha
/// cambiato utente (o si è scollegata) altrimenti rimetterebbe al suo posto la sessione di prima.
private final class SessionWriter: @unchecked Sendable {
    private let lock = NSLock()
    private let store: any DiscordSessionStore
    private var latest: DiscordSession
    private var active: Bool

    init(store: any DiscordSessionStore, session: DiscordSession, active: Bool) {
        self.store = store
        latest = session
        self.active = active
    }

    func save(_ session: DiscordSession) throws {
        try lock.withLock {
            latest = session
            if active { try store.save(session) }
        }
    }

    func activate() throws {
        try lock.withLock {
            try store.save(latest)
            active = true
        }
    }

    func stop() { lock.withLock { active = false } }
}

/// L'accesso con Discord e la sincronizzazione di un'installazione: chi è collegato, il cambio di utente, quando
/// allineare i mazzi e com'è andata. Lo usano sia l'app Mac sia quella per iPhone.
@MainActor @Observable
public final class CloudSession {
    /// L'utente collegato; nil se la sincronizzazione non è configurata.
    public private(set) var user: String? { didSet { if isEnabled { defaults.set(user, forKey: "cloudUser") } } }
    /// L'accesso è stato fatto con Discord (chi non l'ha fatto non sincronizza).
    public private(set) var usesDiscord = false { didSet { if isEnabled { defaults.set(usesDiscord, forKey: "cloudDiscord") } } }
    /// La sessione Discord è scaduta o revocata: serve rifare l'accesso.
    public private(set) var needsLogin = false
    public private(set) var error: String?
    public private(set) var lastSync: Date?
    public private(set) var isSyncing = false
    /// Collegato agli avvisi in tempo reale: le modifiche fatte altrove arrivano da sole.
    public private(set) var isLive = false
    /// Il ruolo dell'utente collegato; nil finché il server non l'ha detto.
    public private(set) var role: AppRole?
    /// I team dell'utente, anche senza connessione: gli ultimi detti dal server.
    public private(set) var teams: [TeamMembership] = [] {
        didSet { if isEnabled, teams != oldValue { defaults.set(try? JSONEncoder().encode(teams), forKey: "cloudTeams") } }
    }
    /// Dove gestire i team; c'è solo per un Grandmaster. Il ruolo lo ricontrolla il server a ogni richiesta.
    public private(set) var teamsAdmin: URL?
    /// Un accesso che aspetta la conferma: i mazzi di questa installazione sono di un altro utente.
    public private(set) var accountSwitch: AccountSwitch?
    /// Falso nelle istanze di prova: non toccano mai la tabella vera, il Portachiavi né le preferenze.
    public let isEnabled: Bool
    /// Chiamato quando la sincronizzazione può aver cambiato i mazzi, anche se alla fine è fallita.
    @ObservationIgnored public var didSync: (@MainActor () -> Void)?

    private typealias Access = (account: CloudAccount, writer: SessionWriter)
    @ObservationIgnored private var access: Access?
    @ObservationIgnored private var pendingSignIn: (access: Access, user: String)?
    @ObservationIgnored private var scheduled: Task<Void, Never>?
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private let library: DeckLibrary
    @ObservationIgnored private let store: any DiscordSessionStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let client: DiscordClient
    @ObservationIgnored private let table: @Sendable (AWSCredentials) -> DeckTable
    @ObservationIgnored private let delay: Duration
    @ObservationIgnored private let live: LiveConnection
    @ObservationIgnored private let liveRetry: @Sendable (Int) -> Duration
    @ObservationIgnored private var listener: Task<Void, Never>?
    /// L'app vuole gli avvisi (è aperta, o in primo piano su iPhone).
    @ObservationIgnored private var wantsLive = false

    /// `client`, `table`, `delay`, `socket` e `liveRetry` si sostituiscono nei test.
    public init(
        library: DeckLibrary, store: any DiscordSessionStore, isEnabled: Bool, defaults: UserDefaults = .standard,
        client: DiscordClient = DiscordClient(),
        table: @escaping @Sendable (AWSCredentials) -> DeckTable = { DeckTable(credentials: $0) },
        delay: Duration = .seconds(3),
        socket: @escaping @Sendable (URL, [String]) -> any LiveSocket = { SystemSocket(url: $0, protocols: $1) },
        liveRetry: @escaping @Sendable (Int) -> Duration = {
            LiveProtocol.retryDelay(attempt: $0, chance: .random(in: 0...1))
        }
    ) {
        self.library = library
        self.store = store
        self.isEnabled = isEnabled
        self.defaults = defaults
        self.client = client
        self.table = table
        self.delay = delay
        live = LiveConnection(open: socket)
        self.liveRetry = liveRetry
        if isEnabled {
            user = defaults.string(forKey: "cloudUser")
            usesDiscord = defaults.bool(forKey: "cloudDiscord")
            teams = defaults.data(forKey: "cloudTeams").flatMap { try? JSONDecoder().decode([TeamMembership].self, from: $0) } ?? []
        }
        library.didChange = { [weak self] in self?.scheduleSync() }
    }

    // MARK: Accesso

    /// Completa l'accesso con Discord, controlla di poter leggere i propri mazzi e fa il primo allineamento. Se i mazzi
    /// di questa installazione sono di un altro utente si ferma e chiede conferma (`accountSwitch`). Finché l'accesso
    /// nuovo non è completo, quello di prima resta com'è.
    public func signIn(_ authorization: DiscordAuthorization, callback: URL) async throws {
        guard isEnabled else { throw DiscordError.notConfigured }
        let new = makeAccess(try await client.signIn(authorization, callback: callback), active: false)
        let lease = try await new.account.lease()
        _ = try await table(lease.credentials).items(in: RemoteDeck.partition(user: lease.user))
        await finishRunningSync()
        if case .confirm(let previous) = SyncOwner.decision(
            saved: library.syncOwner, signingIn: lease.user, hasDecks: !library.decks.isEmpty)
        {
            pendingSignIn = (new, lease.user)
            accountSwitch = AccountSwitch(previous: previous, new: lease.user)
            return
        }
        try use(new, user: lease.user)
        await sync()
    }

    /// La persona ha confermato: i mazzi di questa installazione passano al nuovo utente.
    public func confirmAccountSwitch() async {
        guard let pending = pendingSignIn else { return }
        pendingSignIn = nil
        accountSwitch = nil
        await finishRunningSync()
        do {
            try use(pending.access, user: pending.user)
        } catch {
            self.error = error.localizedDescription
            library.log.failed("Accesso", error)
            return
        }
        library.adoptOwner(pending.user)
        await sync()
    }

    /// La persona ha annullato: resta l'accesso di prima, se c'era.
    public func cancelAccountSwitch() {
        pendingSignIn = nil
        accountSwitch = nil
    }

    /// Toglie l'accesso da questo dispositivo. Non revoca il token: la revoca scollegherebbe anche gli altri.
    public func disconnect() {
        scheduled?.cancel()
        stopListener()
        access?.writer.stop()
        access = nil
        if isEnabled { store.delete() }
        user = nil
        usesDiscord = false
        needsLogin = false
        error = nil
        lastSync = nil
        learn(nil)
    }

    /// Il token Discord, per i servizi che controllano chi chiede (PSO, CardTrader). Con `renew` ne chiede uno nuovo.
    public func accessToken(renew: Bool) async throws -> String {
        try await currentAccount().accessToken(renew: renew)
    }

    /// Una sincronizzazione cominciata con l'utente di prima può ancora portare qui i suoi mazzi e segnarli come suoi:
    /// di chi sono si decide solo quando è finita.
    private func finishRunningSync() async {
        while let running { await running.value }
    }

    private func use(_ new: Access, user: String) throws {
        access?.writer.stop()
        do {
            try new.writer.activate()
        } catch {
            try? access?.writer.activate()
            throw error
        }
        access = new
        if self.user != user { learn(nil) }
        self.user = user
        usesDiscord = true
        needsLogin = false
        error = nil
        stopListener()
        if wantsLive { startListening() }
    }

    private func learn(_ lease: CloudLease?) {
        role = lease?.role
        teamsAdmin = lease?.teamsAdmin
        teams = lease?.teams ?? []
    }

    /// Il Grandmaster ha cambiato i team: i propri si rileggono subito, senza aspettare che scadano le credenziali.
    public func refreshTeams() async {
        guard isEnabled, user != nil else { return }
        await access?.account.forgetLease()
        await sync()
    }

    #if DEBUG
    /// Team inventati, solo nelle istanze di prova.
    public func pretend(teams: [TeamMembership]) { if !isEnabled { self.teams = teams } }
    #endif

    private func makeAccess(_ session: DiscordSession, active: Bool) -> Access {
        let writer = SessionWriter(store: store, session: session, active: active)
        return (CloudAccount(session: session, client: client) { try writer.save($0) }, writer)
    }

    private func currentAccount() throws -> CloudAccount {
        if let access { return access.account }
        guard isEnabled, let session = store.load() else { throw DiscordError.loginAgain }
        let restored = makeAccess(session, active: true)
        access = restored
        return restored.account
    }

    // MARK: Sincronizzazione

    /// Dopo una modifica aspetta qualche secondo, per non scrivere a ogni clic.
    public func scheduleSync() {
        guard isEnabled, user != nil else { return }
        scheduled?.cancel()
        scheduled = Task {
            try? await Task.sleep(for: delay)
            // In un task a parte: una modifica successiva annulla l'attesa, non la richiesta in corso.
            if !Task.isCancelled { Task { await sync() } }
        }
    }

    public func sync() async {
        guard isEnabled, let user else { return }
        guard running == nil else { return scheduleSync() }
        isSyncing = true
        let task = Task {
            await align(user)
            running = nil
            isSyncing = false
        }
        running = task
        await task.value
    }

    // MARK: Avvisi in tempo reale

    /// Da chiamare all'avvio e tornando sull'app: si collega agli avvisi, o riprova subito se il collegamento era caduto.
    /// Senza collegamento tutto funziona lo stesso, sincronizzando quando si torna sull'app.
    public func startListening() {
        wantsLive = true
        guard isEnabled, let user, !isLive else { return }
        stopListener()
        listener = Task { await listen(user) }
    }

    /// Su iPhone, quando l'app va in secondo piano: iOS chiuderebbe comunque il collegamento.
    public func stopListening() {
        wantsLive = false
        stopListener()
    }

    private func stopListener() {
        listener?.cancel()
        listener = nil
        isLive = false
    }

    private func listen(_ user: String) async {
        var attempt = 0
        while !Task.isCancelled {
            var connected: ContinuousClock.Instant?
            do {
                let lease = try await currentAccount().lease()
                // Avvisi spenti dal server, o sessione di un altro: lo dirà la sincronizzazione.
                guard !Task.isCancelled, lease.user == user, let endpoint = lease.events else { return }
                try await live.run(
                    endpoint: endpoint, credentials: lease.credentials, user: user,
                    ready: {
                        guard !Task.isCancelled else { return }
                        connected = .now
                        isLive = true
                        library.log.succeeded("Tempo reale")
                        // Gli avvisi passati mentre non si era collegati sono persi.
                        Task { await sync() }
                    },
                    changed: { changes in
                        guard !Task.isCancelled, changes.isEmpty || !changes.allSatisfy(library.knows) else { return }
                        Task { await sync() }
                    })
            } catch {
                guard !Task.isCancelled else { return }
                isLive = false
                if error as? DiscordError == .loginAgain { return }
                // La rete che manca e un collegamento che cade (stop, 24 ore) sono normali; un rifiuto del server no.
                if error is LiveError || (error as? URLError)?.code == .badServerResponse { library.log.failed("Tempo reale", error) }
            }
            if let connected, connected.duration(to: .now) > .seconds(60) { attempt = 0 }
            try? await Task.sleep(for: liveRetry(attempt))
            attempt += 1
        }
    }

    private func align(_ user: String) async {
        do {
            let lease = try await currentAccount().lease()
            guard self.user == user else { return }
            // La sessione è di qualcun altro (o il proprietario ha cambiato il nome in elenco): non si tocca nulla.
            guard lease.user == user else { throw DiscordError.loginAgain }
            learn(lease)
            // Anche se un mazzo è stato rifiutato gli altri sono allineati.
            defer { didSync?() }
            try await library.sync(
                table: table(lease.credentials), user: user, teams: lease.teams.map { Set($0.map(\.id)) })
            // Scollegato mentre si sincronizzava: l'esito non riguarda più nessun account.
            guard self.user == user else { return }
            lastSync = .now
            error = nil
            needsLogin = false
            library.log.succeeded("Sincronizzazione")
        } catch {
            guard self.user == user else { return }
            if error as? DiscordError == .loginAgain {
                needsLogin = true
                access = nil
            }
            self.error = error.localizedDescription
            library.log.failed("Sincronizzazione", error)
        }
    }
}
