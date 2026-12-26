import AuthenticationServices
import DeckCore
import SwiftUI

extension AppModel {
    /// La sincronizzazione con PSO richiede il server configurato e l'accesso con Discord.
    var psoReady: Bool { allowsCloud && usesDiscord && cloudUser != nil && PSOConfig.standard.server != nil }

    func psoClient() throws -> PSOClient {
        guard psoReady, let server = PSOConfig.standard.server else { throw DiscordError.notConfigured }
        let account: CloudAccount
        if let current = cloudAccount {
            account = current
        } else if let session = Keychain.loadDiscord() {
            account = CloudAccount(session: session) { try Keychain.saveDiscord($0) }
            cloudAccount = account
        } else {
            throw DiscordError.loginAgain
        }
        return PSOClient(server: server) { try await account.accessToken(renew: $0) }
    }

    func loadPSOAccounts() async throws {
        guard psoReady else {
            psoAccounts = []
            psoLoaded = false
            return
        }
        psoAccounts = try await psoClient().accounts()
        psoLoaded = true
    }

    func setPSOLink(_ link: PSOLink?, for account: String, deck: UUID) {
        update(deck, undo: nil) { $0.setPSOLink(link, for: account) }
    }

    /// Il collegamento dopo un allineamento: la lista che PSO ha (`synced`) diventa o segna una versione.
    func linkPSO(_ link: PSOLink, for account: String, synced: Deck) {
        setPSOLink(link, for: account, deck: synced.id)
        library.recordPSO(link, account: account, deck: synced)
    }
}

/// Account PSO collegati, nelle Impostazioni.
struct PSOSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuthentication
    @State private var busy = false
    @State private var failure = ""

    var body: some View {
        Section("Account Play Sorcery Online") {
            ForEach(model.psoAccounts) { account in
                LabeledContent(account.name) {
                    Button("Scollega") { run { try await model.psoClient().unlink(account.id) } }
                        .accessibilityLabel("Scollega l'account \(account.name)")
                        .disabled(busy)
                }
            }
            HStack {
                Button("Collega account PSO…") { run(link) }.disabled(busy)
                if busy { ProgressView().controlSize(.small) }
            }
            Text("Si accede a PSO nel browser. Per un secondo account, accedi con il suo Discord.")
                .font(.caption).foregroundStyle(.secondary)
            if !failure.isEmpty { Text(failure).font(.caption).foregroundStyle(.red) }
        }
        .task { run {} }
    }

    private func link() async throws {
        let client = try model.psoClient()
        let authorization = try await client.authorizationURL()
        // Sessione a parte: si può scegliere ogni volta con quale account accedere.
        let callback = try await webAuthentication.authenticate(
            using: authorization, callbackURLScheme: PSOConfig.callbackScheme, preferredBrowserSession: .ephemeral)
        _ = try await client.completeLink(callback: callback, authorization: authorization)
    }

    /// Esegue l'azione e poi rilegge l'elenco degli account.
    private func run(_ action: @escaping () async throws -> Void) {
        busy = true
        failure = ""
        Task {
            defer { busy = false }
            do {
                try await action()
                try await model.loadPSOAccounts()
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                // Finestra chiusa dalla persona: niente da segnalare.
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

/// Lo stato del mazzo su ogni account collegato, con le azioni possibili.
struct PSOAccountsView: View {
    let deck: Deck
    /// Il gestore di annullamento della finestra principale, non del foglio.
    let undo: UndoManager?
    @Environment(AppModel.self) private var model
    /// Account -> i suoi mazzi su PSO; assente finché non sono stati letti.
    @State private var remote: [String: [PSODeck]] = [:]
    @State private var failures: [String: String] = [:]
    @State private var busy: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(model.psoAccounts) { row($0) }
            let outdated = model.psoAccounts.filter { status($0)?.action == .update }
            if outdated.count > 1 {
                Button("Aggiorna tutti") { outdated.forEach { push($0) } }.disabled(!busy.isEmpty)
            }
        }
        .task(id: model.psoAccounts) {
            for account in model.psoAccounts { run(account) {} }
        }
    }

    private func status(_ account: PSOAccount) -> PSOStatus? {
        remote[account.id].map {
            PSOSync.status(of: deck, account: account.id, remote: $0, catalog: model.catalog)
        }
    }

    @ViewBuilder
    private func row(_ account: PSOAccount) -> some View {
        let status = status(account)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(account.name).bold()
                Text(status?.text ?? "").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if busy.contains(account.id) {
                    ProgressView().controlSize(.small)
                } else if let status {
                    actions(status, account)
                } else {
                    Button("Riprova") { run(account) {} }
                }
            }
            if let failure = failures[account.id] {
                Text(failure).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func actions(_ status: PSOStatus, _ account: PSOAccount) -> some View {
        switch status.action {
        case .create:
            let candidates = PSOSync.linkCandidates(
                for: deck, account: account.id, remote: remote[account.id] ?? [], library: model.decks)
            if status == .notLinked && !candidates.isEmpty {
                Menu("Collega a…") {
                    ForEach(candidates) { candidate in
                        Button(candidate.title) { adopt(candidate.id, account) }
                    }
                }
                .fixedSize()
                .help("Usa un mazzo che c’è già su PSO")
            }
            Button(status == .missing ? "Carica di nuovo" : "Carica") { upload(account) }
        case .update:
            Button("Aggiorna") { push(account) }
        case .ask:
            Button("Sovrascrivi PSO") { push(account, overwrite: true) }
            Button("Porta qui") { take(account) }
                .help("Sostituisce nome e carte con quelli di PSO. Maybeboard, tag e note restano; si può annullare.")
        case .nothing:
            EmptyView()
        }
        if deck.pso?[account.id] != nil {
            Menu("Altro", systemImage: "ellipsis.circle") {
                Button("Dimentica il collegamento") { model.setPSOLink(nil, for: account.id, deck: deck.id) }
            }
            .labelStyle(.iconOnly)
            .fixedSize()
        }
    }

    private func upload(_ account: PSOAccount) {
        let deck = deck
        run(account) {
            let link = try await model.psoClient().upload(
                deck, to: account.id, version: model.library.versionNumber(for: deck), catalog: model.catalog)
            model.linkPSO(link, for: account.id, synced: deck)
        }
    }

    private func push(_ account: PSOAccount, overwrite: Bool = false) {
        let deck = deck
        run(account) {
            let result = try await model.psoClient().push(
                deck, to: account.id, overwrite: overwrite, version: model.library.versionNumber(for: deck),
                catalog: model.catalog)
            switch result {
            case .done(let link): model.linkPSO(link, for: account.id, synced: deck)
            // Si rilegge l'elenco: lo stato dirà cosa fare.
            case .needsChoice, .missing: break
            }
        }
    }

    private func adopt(_ remoteID: String, _ account: PSOAccount) {
        let id = deck.id
        run(account) {
            let found = try await model.psoClient().deck(remoteID, of: account.id)
            guard let current = model.deck(id) else { return }
            // Con liste diverse il collegamento non ha revisione, e non si segna nessuna versione.
            model.linkPSO(
                .adopting(found, deck: current, catalog: model.catalog), for: account.id, synced: current)
        }
    }

    private func take(_ account: PSOAccount) {
        let id = deck.id
        guard let remoteID = deck.pso?[account.id]?.deckID else { return }
        run(account) {
            let found = try await model.psoClient().deck(remoteID, of: account.id)
            guard let current = model.deck(id) else { return }
            let taken = try PSOSync.taking(found, account: account.id, into: current, catalog: model.catalog)
            // La lista che si sta per sostituire resta in una versione.
            model.library.preserveList(of: id)
            model.update(id, undo: undo) { $0 = taken }
            if let link = taken.pso?[account.id] { model.library.recordPSO(link, account: account.id, deck: taken) }
        }
    }

    /// Esegue l'azione e poi rilegge i mazzi dell'account.
    private func run(_ account: PSOAccount, _ action: @escaping () async throws -> Void) {
        guard !busy.contains(account.id) else { return }
        busy.insert(account.id)
        failures[account.id] = nil
        Task {
            defer { busy.remove(account.id) }
            do {
                try await action()
            } catch {
                failures[account.id] = error.localizedDescription
            }
            do {
                remote[account.id] = try await model.psoClient().decks(of: account.id)
            } catch {
                remote[account.id] = nil
                failures[account.id] = error.localizedDescription
            }
        }
    }
}

struct PSOImportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var account = ""
    @State private var decks: [PSODeck] = []
    @State private var busy = false
    @State private var failure = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Importa da Play Sorcery Online").font(.title2.bold())
            if model.psoAccounts.isEmpty {
                Text(!model.psoReady
                    ? "Serve l’accesso con Discord: fallo nelle Impostazioni (⌘,), poi collega un account PSO."
                    : busy ? "Leggo gli account…" : "Collega un account PSO nelle Impostazioni (⌘,).")
                    .foregroundStyle(.secondary)
                SettingsLink { Text("Apri Impostazioni…") }
            } else {
                Picker("Account", selection: $account) {
                    ForEach(model.psoAccounts) { Text($0.name).tag($0.id) }
                }
                List(decks) { deck in
                    HStack {
                        Text(deck.title)
                        if !deck.isWritable { Text("sola lettura").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        if model.decks.contains(where: { $0.pso?[account]?.deckID == deck.id }) {
                            Text("Già nell’app").font(.caption).foregroundStyle(.secondary)
                        } else {
                            Button("Importa") { importDeck(deck.id) }.disabled(busy)
                        }
                    }
                }
                .frame(height: 300)
            }
            if !failure.isEmpty {
                Text(failure).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("Chiudi") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 500)
        .task {
            await run {
                try await model.loadPSOAccounts()
                account = model.psoAccounts.first?.id ?? ""
            }
        }
        .task(id: account) {
            decks = []
            guard !account.isEmpty else { return }
            await run { decks = try await model.psoClient().decks(of: account) }
        }
    }

    private func importDeck(_ id: String) {
        let account = account
        Task {
            await run {
                let found = try await model.psoClient().deck(id, of: account)
                let deck = try PSOSync.taking(
                    found, account: account, into: Deck(name: found.title), catalog: model.catalog)
                model.insert(deck)
                if let link = deck.pso?[account] {
                    model.library.recordPSO(
                        link, account: account, deck: deck, number: PSOSync.versionNumber(in: found.title))
                }
                dismiss()
            }
        }
    }

    private func run(_ action: () async throws -> Void) async {
        busy = true
        failure = ""
        defer { busy = false }
        do { try await action() } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}
