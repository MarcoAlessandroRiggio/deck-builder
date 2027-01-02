import DeckCore
import SwiftUI

/// La lista dei mazzi, divisi per Avatar come nell'app Mac.
struct DeckListView: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @State private var path: [UUID] = []
    @State private var showingSettings = false
    @State private var showingCounter = false
    @State private var showingPrices = false
    @State private var deleting: Deck?
    /// Cartelle chiuse.
    @State private var collapsed = CollapsedGroups()
    @State private var newFolderFor: Deck?
    @State private var renamingFolder: DeckFolder?
    @State private var folderName = ""

    var body: some View {
        NavigationStack(path: $path) {
            let groups = AvatarGroup.group(model.library.decks, catalog: model.catalog)
            List {
                ForEach(groups) { group in
                    Section(group.title) {
                        ForEach(group.rows(collapsed: collapsed)) { item in
                            switch item {
                            case .folder(let folder): folderRow(folder)
                            case .deck(let deck, let inFolder): link(deck).padding(.leading, inFolder ? 20 : 0)
                            }
                        }
                    }
                }
                Section("Strumenti") {
                    if !groups.isEmpty {
                        NavigationLink {
                            CompareView(deckID: nil)
                        } label: {
                            Label("Confronto", systemImage: "arrow.left.arrow.right")
                        }
                    }
                    NavigationLink {
                        PricesView()
                    } label: {
                        Label("Prezzi", systemImage: "eurosign.circle")
                    }
                }
            }
            .overlay {
                if groups.isEmpty {
                    ContentUnavailableView {
                        Label("Nessun mazzo", systemImage: "rectangle.stack")
                    } description: {
                        Text("Crea un mazzo, oppure collega l'account nelle impostazioni per averli da sincronizzare.")
                    } actions: {
                        Button("Nuovo mazzo") { path.append(model.newDeck().id) }.buttonStyle(.borderedProminent)
                        Button("Prezzi delle carte") { showingPrices = true }
                    }
                }
            }
            .alert("Nuova cartella", isPresented: Binding(
                get: { newFolderFor != nil }, set: { if !$0 { newFolderFor = nil } })
            ) {
                TextField("Es. Torneo", text: $folderName).accessibilityLabel("Nome della cartella")
                Button("Annulla", role: .cancel) {}
                Button("Crea") {
                    if let deck = newFolderFor { setFolder(folderName, of: [deck]) }
                }
            }
            .alert("Rinomina cartella", isPresented: Binding(
                get: { renamingFolder != nil }, set: { if !$0 { renamingFolder = nil } })
            ) {
                TextField("Nome", text: $folderName).accessibilityLabel("Nuovo nome della cartella")
                Button("Annulla", role: .cancel) {}
                Button("Rinomina") {
                    // Un nome vuoto non scioglie la cartella: per quello c'è il comando apposta.
                    if let folder = renamingFolder, !folderName.trimmingCharacters(in: .whitespaces).isEmpty {
                        setFolder(folderName, of: folder.decks)
                    }
                }
            }
            .navigationTitle("Mazzi")
            .navigationDestination(for: UUID.self) { DeckView(deckID: $0) }
            .navigationDestination(isPresented: $showingPrices) { PricesView() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Impostazioni", systemImage: "gearshape") { showingSettings = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Contatore di vita", systemImage: "heart.text.square") { showingCounter = true }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Nuovo mazzo", systemImage: "plus") { path.append(model.newDeck().id) }
                }
            }
            .safeAreaInset(edge: .bottom) { SyncStatus() }
            .refreshable { await model.cloud.sync() }
            #if DEBUG
            // Solo per provare: PHONE_OPEN=<nome mazzo> apre quel mazzo; PHONE_SETTINGS=1 le impostazioni;
            // PHONE_COUNTER=1 il contatore di vita; PHONE_PRICES=1 i prezzi (con lo slug, quelli di quella carta).
            .task {
                let env = ProcessInfo.processInfo.environment
                if let name = env["PHONE_OPEN"], let deck = model.library.decks.first(where: { $0.name == name }) {
                    path = [deck.id]
                }
                if env["PHONE_TEAMS"] != nil {
                    model.cloud.pretend(teams: [.init(id: "a", name: "Team Rossi"), .init(id: "b", name: "Torneo di marzo")])
                }
                if env["PHONE_SETTINGS"] != nil { showingSettings = true }
                if env["PHONE_COUNTER"] != nil { showingCounter = true }
                if env["PHONE_PRICES"] != nil { showingPrices = true }
            }
            #endif
            .fullScreenCover(isPresented: $showingCounter) { CounterView() }
            .sheet(isPresented: $showingSettings) {
                NavigationStack { SettingsView() }
            }
            .confirmationDialog(
                "Eliminare il mazzo?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible, presenting: deleting
            ) { deck in
                Button("Elimina «\(deck.name)»", role: .destructive) { model.library.trash(deck) }
            } message: { deck in
                Text(deck.isShared
                    ? "È un mazzo condiviso: sparirà anche per gli altri alla prossima sincronizzazione."
                    : "Sparirà anche dagli altri dispositivi alla prossima sincronizzazione.")
            }
            .alert("Errore", isPresented: Binding(
                get: { model.library.errorMessage != nil }, set: { if !$0 { model.library.errorMessage = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(model.library.errorMessage ?? "")
            }
        }
    }

    private func link(_ deck: Deck) -> some View {
        NavigationLink(value: deck.id) { row(deck) }
            .swipeActions(edge: .trailing) {
                Button("Elimina", systemImage: "trash", role: .destructive) { deleting = deck }
                Button("Duplica", systemImage: "plus.square.on.square") {
                    _ = model.library.duplicate(deck)
                }
                .tint(.blue)
            }
            .contextMenu {
                FolderMenu(deck: deck) {
                    folderName = ""
                    newFolderFor = deck
                }
            }
    }

    private func folderRow(_ folder: DeckFolder) -> some View {
        Button {
            collapsed.toggle(folder.id)
        } label: {
            HStack {
                Label(folder.name, systemImage: "folder")
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(collapsed.contains(folder.id) ? 0 : 90))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cartella \(folder.name)")
        .accessibilityValue(collapsed.contains(folder.id) ? "chiusa" : "aperta")
        // Le stesse azioni anche con lo swipe: il menu da tocco prolungato non si scopre da solo.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Sciogli", systemImage: "folder.badge.minus") { setFolder(nil, of: folder.decks) }
            Button("Rinomina", systemImage: "pencil") {
                folderName = folder.name
                renamingFolder = folder
            }
            .tint(.blue)
        }
        .contextMenu {
            Button("Rinomina cartella…", systemImage: "pencil") {
                folderName = folder.name
                renamingFolder = folder
            }
            Button("Sciogli cartella (i mazzi restano)", systemImage: "folder.badge.minus") {
                setFolder(nil, of: folder.decks)
            }
        }
    }

    private func setFolder(_ name: String?, of decks: [Deck]) {
        for deck in decks { model.library.update(deck.id, undo: undoManager) { $0.setFolder(name) } }
    }

    private func row(_ deck: Deck) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(deck.name)
                Text("Spellbook \(deck.total(in: .spellbook)) · Atlas \(deck.total(in: .atlas))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if deck.isShared {
                let name = deck.audience.label(among: model.cloud.teams)
                // Non una `Label`: la `List` ci allineerebbe la riga di separazione.
                HStack(spacing: 4) {
                    Image(systemName: "person.2")
                    Text(name).lineLimit(1)
                }
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Condiviso con: \(name)")
            }
        }
    }
}

/// Stato della sincronizzazione in fondo all'elenco.
struct SyncStatus: View {
    @Environment(PhoneModel.self) private var model

    var body: some View {
        if model.cloud.user != nil {
            HStack(spacing: 6) {
                if model.cloud.isSyncing {
                    ProgressView().controlSize(.small)
                    Text("Sincronizzo…")
                } else if let error = model.cloud.error {
                    Label("Non sincronizzato: \(error)", systemImage: "exclamationmark.icloud").lineLimit(2)
                } else if let date = model.cloud.lastSync {
                    Label("Sincronizzato \(date.formatted(date: .omitted, time: .shortened))", systemImage: "checkmark.icloud")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
    }
}
