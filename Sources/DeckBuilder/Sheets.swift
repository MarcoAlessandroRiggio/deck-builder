import DeckCore
import SwiftUI

struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private static let defaultName = "Mazzo importato"
    @State private var name = defaultName
    @State private var text = ""
    @State private var download: Task<Void, Never>?
    /// Mazzo letto dal link ma con carte da segnalare: serve una seconda conferma.
    @State private var downloaded: Decklist.ImportResult?
    @State private var failure: String?
    /// La lista letta dal testo: si rifà solo quando il testo cambia, non a ogni ridisegno (a ogni tasto).
    @State private var parsed: Decklist.ImportResult?

    var body: some View {
        let link = Curiosa.deckID(from: text)
        let result = downloaded ?? parsed ?? Decklist.parse("", name: name, catalog: model.catalog)
        let count = result.deck.cardCount

        VStack(alignment: .leading, spacing: 10) {
            Text("Importa mazzo").font(.title2.bold())
            Text("Incolla il link di un mazzo di Curiosa, oppure una lista con una carta per riga (“Sideboard” apre la Collection).")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField(link == nil ? "Nome del mazzo" : "Nome del mazzo (vuoto: quello di Curiosa)", text: $name)
                .accessibilityLabel("Nome del mazzo")
            TextEditor(text: $text)
                .accessibilityLabel("Link o lista da importare")
                .font(.body.monospaced())
                .frame(height: 260)
                .border(.separator)
            if let failure {
                Text(failure).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            } else if !result.unknown.isEmpty {
                Text("Non riconosciuto: \(result.unknown.joined(separator: " · "))")
                    .foregroundStyle(.red)
                    .lineLimit(3)
            }
            HStack {
                if download != nil {
                    ProgressView().controlSize(.small)
                    Text("Carico il mazzo…").foregroundStyle(.secondary)
                } else if link != nil && downloaded == nil {
                    Text("Link di Curiosa riconosciuto").foregroundStyle(.secondary)
                } else {
                    Text("\(count) carte riconosciute").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Annulla", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Importa") {
                    if let link, downloaded == nil {
                        load(link)
                    } else {
                        insert(result.deck)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(download != nil || (link == nil && result.deck.entries.isEmpty))
            }
        }
        .padding(20)
        .frame(width: 520)
        .onChange(of: text) {
            download?.cancel()
            download = nil
            downloaded = nil
            failure = nil
            // Il nome si applica all'importazione (`insert`): la lettura non ne dipende.
            parsed = Curiosa.deckID(from: text) == nil ? Decklist.parse(text, name: name, catalog: model.catalog) : nil
            // Con un link il nome arriva dalla pagina, a meno che non se ne scriva uno.
            if Curiosa.deckID(from: text) != nil, name == Self.defaultName { name = "" }
        }
        .onDisappear { download?.cancel() }
    }

    private func load(_ deckID: String) {
        failure = nil
        download = Task {
            do {
                let result = try await Curiosa.fetch(deckID: deckID, catalog: model.catalog)
                try Task.checkCancellation()
                if result.unknown.isEmpty {
                    insert(result.deck)
                } else {
                    downloaded = result
                }
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
            if !Task.isCancelled { download = nil }
        }
    }

    private func insert(_ deck: Deck) {
        var deck = deck
        deck.name = Names.chosen(name, fallback: deck.name)
        model.insert(deck)
        dismiss()
    }
}

/// Con un account PSO collegato il mazzo si carica da qui (`PSOAccountsView`). Il caricamento manuale
/// (incolla in "Import a deck") resta per chi non lo ha, e l'app tiene il conto per account.
struct PublishSheet: View {
    /// Il gestore di annullamento della finestra principale.
    let undo: UndoManager?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var copied = false
    @State private var showManual = false
    @State private var failure = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let deck = model.selectedDeck {
                Text("Carica su Play Sorcery Online").font(.title2.bold())
                if model.psoReady && !model.psoLoaded {
                    // Finché non si sa se ci sono account collegati non si mostra il caricamento manuale come
                    // fosse l'unica via.
                    if failure.isEmpty {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("Controllo gli account PSO…").foregroundStyle(.secondary)
                        }
                    } else {
                        Text(failure).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                        Button("Riprova") { Task { await load() } }
                    }
                    DisclosureGroup("Caricamento manuale", isExpanded: $showManual) { manual(deck) }
                } else if model.psoAccounts.isEmpty {
                    if model.psoReady {
                        Text("Collega un account PSO nelle Impostazioni (⌘,) per caricare con un clic.")
                            .foregroundStyle(.secondary)
                    }
                    if !failure.isEmpty { Text(failure).font(.caption).foregroundStyle(.red) }
                    manual(deck)
                } else {
                    PSOAccountsView(deck: deck, undo: undo)
                    Divider()
                    DisclosureGroup("Caricamento manuale", isExpanded: $showManual) { manual(deck) }
                }
            }
            HStack {
                Spacer()
                Button("Chiudi") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
        .task { await load() }
    }

    private func load() async {
        failure = ""
        do { try await model.loadPSOAccounts() } catch { failure = error.localizedDescription }
    }

    @ViewBuilder
    private func manual(_ deck: Deck) -> some View {
        let fingerprint = Decklist.fingerprint(deck, catalog: model.catalog)
        VStack(alignment: .leading, spacing: 12) {
            Text("1. Copia la lista.  2. Su PSO apri Decks ▸ Import a deck e incolla.  3. Ripeti per ogni account e spunta quelli fatti.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(copied ? "Lista copiata" : "Copia lista", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    model.copyList(of: deck)
                    copied = true
                }
                .buttonStyle(.borderedProminent)
                Button("Apri PSO nel browser", systemImage: "safari") {
                    openURL(URL(string: "https://playsorcery.online/decks")!)
                }
            }
            Divider()
            if model.accounts.isEmpty {
                Text("Aggiungi i nomi dei tuoi account nelle Impostazioni (⌘,) per tenere traccia dei caricamenti.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                SettingsLink { Text("Apri Impostazioni…") }
            } else {
                ForEach(model.accounts, id: \.self) { account in
                    HStack {
                        Toggle(account, isOn: Binding(
                            get: { deck.published[account] == fingerprint },
                            set: { done in
                                model.update(deck.id, undo: nil) { $0.published[account] = done ? fingerprint : nil }
                            }))
                        Spacer()
                        Text(PublishStatus.text(saved: deck.published[account], current: fingerprint))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// Versioni messe da parte prima di una sincronizzazione o di un'eliminazione.
struct RecoverSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var backups: [DeckBackup] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recupera mazzo").font(.title2.bold())
            Text("Versioni sostituite dalla sincronizzazione e mazzi eliminati su questo Mac. Il recupero crea una copia personale.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            List(backups) { backup in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(backup.deck.name)
                        Text("\(backup.reason == .deleted ? "Eliminato" : "Sostituito") · \(backup.savedAt.formatted(date: .abbreviated, time: .shortened)) · \(backup.deck.cardCount) carte")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Recupera") {
                        model.recover(backup)
                        dismiss()
                    }
                    .accessibilityLabel("Recupera \(backup.deck.name)")
                }
            }
            .frame(height: 300)
            .overlay {
                if backups.isEmpty { Text("Nessuna versione da recuperare").foregroundStyle(.secondary) }
            }
            HStack {
                Spacer()
                Button("Chiudi") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 500)
        .onAppear { backups = model.backups() }
    }
}

struct SampleHandSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var hand: SampleHand?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Mano di prova").font(.title2.bold())
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(Array((hand?.hand ?? []).enumerated()), id: \.offset) { _, slug in
                        if let card = model.catalog[slug] { CardImage(card: card, maxPixels: 420) }
                    }
                }
            }
            HStack {
                Button("Nuova mano") { deal() }
                Button("Pesca dall'Atlas (\(hand?.remaining(.atlas) ?? 0))") { hand?.draw(.atlas) }
                    .disabled(hand?.remaining(.atlas) == 0)
                Button("Pesca dallo Spellbook (\(hand?.remaining(.spellbook) ?? 0))") { hand?.draw(.spellbook) }
                    .disabled(hand?.remaining(.spellbook) == 0)
                Spacer()
                Button("Chiudi") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 720, height: 560)
        .onAppear(perform: deal)
    }

    private func deal() { hand = model.selectedDeck.map(SampleHand.init) }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var newAccount = ""
    @AppStorage("remoteImages") private var downloadImages = true
    @State private var cacheSize = 0

    var body: some View {
        Form {
            Section("Carte") {
                LabeledContent("Catalogo locale", value: "\(model.catalog.cards.count) carte")
                Button("Aggiorna ora") { Task { await model.syncCards() } }.disabled(model.isSyncing)
                if !model.syncMessage.isEmpty { Text(model.syncMessage).font(.caption).foregroundStyle(.secondary) }
            }
            Section("Immagini") {
                LabeledContent("Cartella", value: model.imageFolder?.lastPathComponent ?? "Non scelta")
                LabeledContent("Immagini trovate", value: "\(model.images.count)")
                Button("Scegli cartella…") { model.chooseImageFolder() }
                Link("Apri il Drive ufficiale", destination: URL(
                    string: "https://drive.google.com/drive/folders/17IrJkRGmIU9fDSTU2JQEU9JlFzb5liLJ")!)
                Toggle("Scarica le immagini mancanti", isOn: $downloadImages)
                Text("Quelle che non trovi nella cartella si scaricano da internet al primo uso (repository sorcery-tcg-cards-db) e restano su disco.")
                    .font(.caption).foregroundStyle(.secondary)
                if downloadImages || cacheSize > 0 {
                    LabeledContent("Immagini scaricate", value: cacheSize.formatted(.byteCount(style: .file)))
                    Button("Elimina le immagini scaricate") {
                        Task {
                            await model.remoteImages.clear()
                            cacheSize = await model.remoteImages.size()
                        }
                    }
                    .disabled(cacheSize == 0)
                }
            }
            CloudSettings()
            UpdateSettings()
            LogSettings()
            if model.psoReady { PSOSettings() }
            // Le etichette servono solo a chi carica a mano.
            if model.psoAccounts.isEmpty {
                Section("Account Play Sorcery Online (caricamento manuale)") {
                    ForEach(model.accounts, id: \.self) { account in
                        LabeledContent(account) {
                            Button("Rimuovi") { model.accounts.removeAll { $0 == account } }
                                .accessibilityLabel("Rimuovi l'account \(account)")
                        }
                    }
                    HStack {
                        TextField("Nome account", text: $newAccount).onSubmit(addAccount).accessibilityLabel("Nome account")
                        Button("Aggiungi", action: addAccount)
                    }
                    Text("Solo un'etichetta: non servono password né chiavi.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .task { cacheSize = await model.remoteImages.size() }
        .frame(width: 460, height: 760)
    }

    private func addAccount() {
        model.accounts = Names.adding(newAccount, to: model.accounts)
        newAccount = ""
    }
}

/// Il registro degli errori, da mandare a chi aiuta quando qualcosa non va.
struct LogSettings: View {
    @Environment(AppModel.self) private var model
    @State private var failure = ""

    var body: some View {
        Section("Registro") {
            Button("Esporta registro…", action: export)
            if !failure.isEmpty { Text(failure).font(.caption).foregroundStyle(.red) }
            Text("Avvii ed errori di questo Mac, con i nomi dei mazzi coinvolti; password e token non ci sono. Non parte da solo: lo mandi tu, se serve aiuto.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Deck Builder - registro.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            // Il pannello ha già chiesto se sostituire un file che c'era.
            try Data(contentsOf: model.library.log.file).write(to: url, options: .atomic)
            failure = ""
        } catch {
            failure = error.localizedDescription
        }
    }
}
