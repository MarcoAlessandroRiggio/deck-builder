import DeckCore
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 170, ideal: 200, max: 300)
        } detail: {
            switch model.selection {
            case .deck(let id) where model.deck(id) != nil:
                DeckEditorView(deckID: id).id(id)
            case .analytics:
                AnalyticsView()
            case .compare:
                CompareView()
            default:
                ContentUnavailableView {
                    Label("Nessun mazzo", systemImage: "rectangle.stack")
                } description: {
                    Text("Crea un mazzo o importa una lista.")
                } actions: {
                    Button("Nuovo mazzo") { model.newDeck() }.buttonStyle(.borderedProminent)
                    Button("Importa lista…") { model.sheet = .importList }
                    Button("Importa da Play Sorcery Online…") { model.sheet = .importPSO }
                }
            }
        }
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .importList: ImportSheet()
            case .importPSO: PSOImportSheet()
            case .recover: RecoverSheet()
            case .versions: VersionsSheet(undo: undoManager)
            case .publish: PublishSheet(undo: undoManager)
            case .sampleHand: SampleHandSheet()
            case .teams: if let client = model.teamsClient { TeamsSheet(client: client) { Task { await model.cloud.refreshTeams() } } }
            }
        }
        .onChange(of: undoManager, initial: true) { model.windowUndo = undoManager }
        // All'avvio e tornando all'app si prendono le modifiche fatte altrove.
        .task {
            #if DEBUG
            if let mode = TeamsClient.demoMode {
                model.cloud.pretend(teams: [.init(id: "a", name: "Team Rossi"), .init(id: "b", name: "Torneo di marzo")])
                if mode != "menu" { model.sheet = .teams }
            }
            #endif
            model.cloud.startListening()
            await model.cloud.sync()
            // Gli account PSO si leggono subito: la finestra di caricamento li trova già pronti.
            try? await model.loadPSOAccounts()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.cloud.startListening()
            Task { await model.cloud.sync() }
        }
        .alert("Attenzione", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @State private var renaming: Deck?
    @State private var newName = ""
    @State private var deleting: Deck?
    /// Gruppi di Avatar chiusi.
    @State private var collapsed = CollapsedGroups()
    private func row(_ deck: Deck, avatar: String) -> some View {
        Label(deck.name, systemImage: deck.isShared ? "person.2" : "rectangle.stack")
            .help(deck.isShared ? "Condiviso con: \(deck.audience.label(among: model.cloud.teams))" : "")
            .frame(maxWidth: .infinity, alignment: .leading)
            .tag(SidebarItem.deck(deck.id))
            .itemProvider {
                model.draggingDeck = deck.id
                // Un trascinamento di carte rimasto a metà non deve valere per questo.
                model.draggingEntry = nil
                return NSItemProvider(object: deck.id.uuidString as NSString)
            }
            // Rilasciare su un mazzo vale come rilasciare nella sua cartella (o fuori, se non ne ha).
            .folderDrop(avatar: avatar, folder: deck.folder)
            .contextMenu {
                Button("Rinomina…") {
                    newName = deck.name
                    renaming = deck
                }
                Button("Duplica") { model.duplicate(deck) }
                FolderMenu(deck: deck, undo: undoManager, model: model)
                ShareMenu(deck: deck, teams: model.cloud.teams) { audience in
                    model.update(deck.id, undo: undoManager) { $0.audience = audience }
                }
                Divider()
                Button("Sposta nel Cestino…", role: .destructive) { deleting = deck }
            }
    }

    private func folderRow(_ folder: DeckFolder) -> some View {
        Button {
            collapsed.toggle(folder.id)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.right")
                    .font(.caption2.bold())
                    .rotationEffect(.degrees(collapsed.contains(folder.id) ? 0 : 90))
                Label(folder.name, systemImage: "folder")
                Spacer()
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .folderDrop(avatar: folder.avatar, folder: folder.name)
        .accessibilityLabel("Cartella \(folder.name)")
        .accessibilityValue(collapsed.contains(folder.id) ? "chiusa" : "aperta")
        .contextMenu {
            if let deck = folder.decks.first {
                Button("Rinomina cartella…") { model.askRenameFolder(of: deck) }
                Button("Sciogli cartella (i mazzi restano)") { model.dissolveFolder(of: deck, undo: undoManager) }
            }
        }
    }

    var body: some View {
        @Bindable var model = model
        List(selection: $model.selection) {
            ForEach(AvatarGroup.group(model.decks, catalog: model.catalog)) { group in
                // Collasso manuale: le Section con isExpanded usano l'outline di SwiftUI, che va in crash
                // quando il contenuto di un gruppo cambia (es. un mazzo cambia Avatar).
                Section {
                    if !collapsed.contains(group.id) {
                        ForEach(group.rows(collapsed: collapsed)) { item in
                            switch item {
                            case .folder(let folder): folderRow(folder)
                            case .deck(let deck, let inFolder):
                                row(deck, avatar: group.id).padding(.leading, inFolder ? 18 : 0)
                            }
                        }
                    }
                } header: {
                    Button {
                        collapsed.toggle(group.id)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.right")
                                .font(.caption2.bold())
                                .rotationEffect(.degrees(collapsed.contains(group.id) ? 0 : 90))
                            Text(group.title)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // Rilasciare sull'Avatar toglie il mazzo dalla cartella.
                    .folderDrop(avatar: group.id, folder: nil)
                    .accessibilityLabel(group.title)
                    .accessibilityValue(collapsed.contains(group.id) ? "chiuso" : "aperto")
                    .accessibilityHint("Mostra o nasconde i mazzi del gruppo")
                    .accessibilityAddTraits(.isHeader)
                }
            }
            Section("Strumenti") {
                Label("Analytics", systemImage: "chart.bar.xaxis").tag(SidebarItem.analytics)
                Label("Confronto", systemImage: "arrow.left.arrow.right").tag(SidebarItem.compare)
                // Apre un foglio: non è una voce da selezionare.
                if model.canManageTeams {
                    Button { model.sheet = .teams } label: { Label("Team", systemImage: "person.3") }
                        .buttonStyle(.plain)
                        .help("Gestisci i team")
                }
            }
        }
        // Il mazzo appena scelto (nuovo, importato, duplicato) deve vedersi anche se il suo gruppo era chiuso.
        .onChange(of: model.selection) {
            guard let deck = model.selectedDeck else { return }
            collapsed.reveal(deck)
        }
        // All'avvio la cartella del mazzo già selezionato si apre, le altre restano chiuse.
        .onAppear {
            if let deck = model.selectedDeck { collapsed.reveal(deck) }
        }
        .toolbar {
            Button("Nuovo mazzo", systemImage: "plus") { model.newDeck() }
                .help("Nuovo mazzo")
        }
        .safeAreaInset(edge: .bottom) {
            if model.isSyncing {
                ProgressView("Aggiorno le carte…").controlSize(.small).padding(8)
            } else {
                SyncStatus()
            }
        }
        .alert("Rinomina mazzo", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Nome", text: $newName).accessibilityLabel("Nome del mazzo")
            Button("Annulla", role: .cancel) {}
            Button("Rinomina") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if let deck = renaming, !name.isEmpty {
                    model.update(deck.id, undo: undoManager) { $0.name = name }
                }
            }
        }
        // La cartella del mazzo aperto si apre quando cambia, così resta in vista (anche dai comandi di menu).
        .onChange(of: model.selectedDeck?.folder) {
            if let deck = model.selectedDeck { collapsed.reveal(deck) }
        }
        .alert("Nuova cartella", isPresented: Binding(
            get: { model.newFolderFor != nil }, set: { if !$0 { model.newFolderFor = nil } })
        ) {
            TextField("Es. Torneo", text: $model.folderName).accessibilityLabel("Nome della cartella")
            Button("Annulla", role: .cancel) {}
            Button("Crea") {
                if let deck = model.newFolderFor { model.setFolder(model.folderName, of: [deck], undo: undoManager) }
            }
        }
        .alert("Rinomina cartella", isPresented: Binding(
            get: { model.renamingFolderOf != nil }, set: { if !$0 { model.renamingFolderOf = nil } })
        ) {
            TextField("Nome", text: $model.folderName).accessibilityLabel("Nuovo nome della cartella")
            Button("Annulla", role: .cancel) {}
            Button("Rinomina") {
                // Un nome vuoto non scioglie la cartella: per quello c'è il comando apposta.
                if let deck = model.renamingFolderOf, !model.folderName.trimmingCharacters(in: .whitespaces).isEmpty {
                    model.setFolder(
                        model.folderName, of: AvatarGroup.folderMates(of: deck, among: model.decks), undo: undoManager)
                }
            }
        }
        .confirmationDialog(
            "Spostare “\(deleting?.name ?? "")” nel Cestino?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
        ) {
            Button("Sposta nel Cestino", role: .destructive) {
                if let deck = deleting { model.trash(deck) }
            }
        } message: {
            if let deck = deleting, deck.isShared {
                Text("Il mazzo è condiviso (\(deck.audience.label(among: model.cloud.teams))): sparirà anche agli altri.")
            }
        }
    }
}

/// Il sottomenu «Cartella» di un mazzo, per il menu contestuale e per la barra dei menu.
struct FolderMenu: View {
    let deck: Deck
    let undo: UndoManager?
    /// Passato a mano: nella barra dei menu non c'è l'ambiente della finestra.
    let model: AppModel

    var body: some View {
        Menu("Cartella") {
            let names = AvatarGroup.folderNames(for: deck, among: model.decks)
            ForEach(names, id: \.self) { name in
                Toggle(name, isOn: Binding(
                    get: { deck.folder == name },
                    set: { on in model.setFolder(on ? name : nil, of: [deck], undo: undo) }))
            }
            if !names.isEmpty { Divider() }
            Button("Nuova cartella…") { model.askNewFolder(for: deck) }
            if deck.folder != nil {
                Button("Togli dalla cartella") { model.setFolder(nil, of: [deck], undo: undo) }
                Divider()
                Button("Rinomina cartella…") { model.askRenameFolder(of: deck) }
                Button("Sciogli cartella (i mazzi restano)") { model.dissolveFolder(of: deck, undo: undo) }
            }
        }
    }
}
