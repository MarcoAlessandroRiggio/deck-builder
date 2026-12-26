import DeckCore
import SwiftUI

enum DeckViewMode: String {
    case list, gallery
}

/// Una carta scelta per vederne il dettaglio.
struct CardSelection: Identifiable {
    let slug: String
    var id: String { slug }
}

/// Un mazzo: una zona per volta, come elenco o come immagini.
struct DeckView: View {
    let deckID: UUID
    @Environment(PhoneModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @AppStorage("grouping") private var grouping: Grouping = .type
    @AppStorage("deckViewMode") private var viewMode = DeckViewMode.list
    @State private var zone: Zone = .spellbook
    @State private var adding = false
    @State private var selection: CardSelection?
    @State private var renaming = false
    @State private var newName = ""
    @State private var showingOdds = false
    @State private var comparing = false
    @State private var showingVersions = false
    @State private var showingNotes = false
    @State private var renamingTag: String?
    @State private var tagName = ""
    @State private var askingFolder = false
    @State private var folderName = ""

    private static let zones: [Zone] = [.spellbook, .atlas, .collection, .maybeboard]

    var body: some View {
        if let deck = model.library.deck(deckID) {
            let groups = groups(in: deck)
            VStack(spacing: 0) {
                zoneBar(deck)
                if groups.isEmpty {
                    ContentUnavailableView {
                        Label("\(zone.label) vuoto", systemImage: "rectangle.stack.badge.plus")
                    } description: {
                        Text("Aggiungi le prime carte.")
                    } actions: {
                        Button("Aggiungi carte") { adding = true }.buttonStyle(.borderedProminent)
                    }
                } else if viewMode == .gallery {
                    GalleryView(groups: groups) { selection = CardSelection(slug: $0) }
                } else {
                    list(groups, deck: deck)
                }
            }
            #if DEBUG
            // Solo per provare: PHONE_ZONE, PHONE_VIEW=gallery, PHONE_SEARCH=1, PHONE_CARD=<slug>, PHONE_ODDS=1, PHONE_COMPARE=1,
            // PHONE_VERSIONS=1 (=save salva prima una versione).
            .task {
                let env = ProcessInfo.processInfo.environment
                if let raw = env["PHONE_ZONE"], let z = Zone(rawValue: raw) { zone = z }
                if env["PHONE_VIEW"] == "gallery" { viewMode = .gallery }
                if env["PHONE_VIEW"] == "list" { viewMode = .list }
                if env["PHONE_SEARCH"] != nil { adding = true }
                if let slug = env["PHONE_CARD"] { selection = CardSelection(slug: slug) }
                if env["PHONE_ODDS"] != nil { showingOdds = true }
                if env["PHONE_COMPARE"] != nil { comparing = true }
                if let versions = env["PHONE_VERSIONS"] {
                    if versions == "save" { model.library.saveVersion(of: deckID, name: "Prova") }
                    showingVersions = true
                }
            }
            #endif
            .navigationTitle(deck.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar(deck) }
            .toolbar {
                if let version = model.library.versions(of: deck.id).label(for: deck) {
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 0) {
                            Text(deck.name).font(.headline)
                            Text(version).font(.caption2).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .sheet(isPresented: $adding) { CardSearchView(deckID: deckID) }
            .sheet(item: $selection) { CardDetailView(deckID: deckID, slug: $0.slug) }
            .sheet(isPresented: $showingOdds) { ThresholdOddsView(deckID: deckID) }
            .sheet(isPresented: $comparing) {
                NavigationStack {
                    CompareView(deckID: deckID)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { comparing = false } } }
                }
            }
            .sheet(isPresented: $showingNotes) { notes(deck) }
            .sheet(isPresented: $showingVersions) { VersionsView(deckID: deckID) }
            .alert("Nuova cartella", isPresented: $askingFolder) {
                TextField("Es. Torneo", text: $folderName).accessibilityLabel("Nome della cartella")
                Button("Annulla", role: .cancel) {}
                Button("Crea") { change { $0.setFolder(folderName) } }
            }
            .alert("Rinomina tag", isPresented: Binding(
                get: { renamingTag != nil }, set: { if !$0 { renamingTag = nil } })
            ) {
                TextField("Nome", text: $tagName).accessibilityLabel("Nuovo nome del tag")
                Button("Annulla", role: .cancel) {}
                Button("Rinomina") {
                    if let old = renamingTag { change { $0.renameTag(old, to: tagName) } }
                }
            }
            .alert("Rinomina mazzo", isPresented: $renaming) {
                TextField("Nome", text: $newName).accessibilityLabel("Nome del mazzo")
                Button("Annulla", role: .cancel) {}
                Button("Rinomina") {
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { change { $0.name = name } }
                }
            }
        } else {
            ContentUnavailableView("Mazzo non trovato", systemImage: "questionmark.folder")
        }
    }

    // MARK: Sezioni

    private func groups(in deck: Deck) -> [DeckGroup] {
        let catalog = model.catalog
        switch zone {
        case .spellbook, .avatar:
            return deck.sections(by: grouping, catalog: catalog).main
        case .atlas:
            return deck.groups(in: [.atlas], by: grouping == .tag ? .zone : grouping, catalog: catalog)
        case .maybeboard:
            return DeckGroup.separatedByKind(deck.groups(in: [.maybeboard], by: .zone, catalog: catalog))
        case .collection:
            return deck.groups(in: [.collection], by: .zone, catalog: catalog)
        }
    }

    private func zoneBar(_ deck: Deck) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Self.zones) { item in
                    let total = deck.total(in: item)
                    Button {
                        zone = item
                    } label: {
                        Text("\(item.label) \(total)")
                            .font(.subheadline.weight(zone == item ? .semibold : .regular))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(zone == item ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.12), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(item.label), \(total) carte")
                    .accessibilityAddTraits(zone == item ? .isSelected : [])
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    // MARK: Elenco

    private func list(_ groups: [DeckGroup], deck: Deck) -> some View {
        List {
            ForEach(groups) { group in
                Section {
                    ForEach(group.items) { item in row(item, deck: deck) }
                } header: {
                    // Nei riquadri di zona il titolo c'è già.
                    if group.title != zone.label {
                        // Nella vista per tag il titolo ha il menu per rinominarlo o eliminarlo.
                        if let tag = deck.tagDestination(of: group, grouping: grouping)?.name {
                            Menu("\(group.title) · \(group.count)") {
                                Button("Rinomina tag…", systemImage: "pencil") {
                                    tagName = tag
                                    renamingTag = tag
                                }
                                Button("Elimina tag", systemImage: "trash", role: .destructive) {
                                    change { $0.deleteTag(tag) }
                                }
                            }
                        } else {
                            Text("\(group.title) · \(group.count)")
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private func row(_ item: DeckGroup.Item, deck: Deck) -> some View {
        let entry = item.entry
        let full = item.card.map { deck.room(for: $0, in: entry.zone) == 0 } ?? false
        return HStack(spacing: 8) {
            if entry.zone == .avatar {
                Text("1").font(.body.monospacedDigit()).frame(width: 110)
            } else {
                CopiesControl(
                    name: item.name, count: entry.count, canAdd: !full,
                    add: { change { $0.adjust(entry.card, in: entry.zone, by: 1) } },
                    remove: { change { $0.adjust(entry.card, in: entry.zone, by: -1) } })
            }
            Button { selection = CardSelection(slug: entry.card) } label: {
                HStack(spacing: 6) {
                    Text(item.name).lineLimit(1)
                    Spacer(minLength: 4)
                    if let card = item.card {
                        Thresholds(card: card)
                        CostBadge(card: card)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Mostra la carta")
        }
        .swipeActions(edge: .trailing) {
            Button("Rimuovi", systemImage: "trash", role: .destructive) {
                change { $0.removeEntries([entry.id]) }
            }
        }
        .contextMenu { moveMenu(item, deck: deck) }
    }

    @ViewBuilder
    private func moveMenu(_ item: DeckGroup.Item, deck: Deck) -> some View {
        if item.entry.zone != .avatar {
            Section("Sposta in") {
                ForEach(Zone.moveTargets(for: item.card, from: item.entry.zone)) { target in
                    Button(target.label) {
                        change { $0.move(item.entry, to: target, catalog: model.catalog) }
                    }
                }
            }
        }
    }

    // MARK: Barra

    @ToolbarContentBuilder
    private func toolbar(_ deck: Deck) -> some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button("Aggiungi carte", systemImage: "plus") { adding = true }
        }
        ToolbarItem(placement: .secondaryAction) {
            Menu("Altro", systemImage: "ellipsis.circle") {
                Picker("Vista", selection: $viewMode) {
                    Label("Elenco", systemImage: "list.bullet").tag(DeckViewMode.list)
                    Label("Immagini", systemImage: "square.grid.2x2").tag(DeckViewMode.gallery)
                }
                Picker("Raggruppa per", selection: $grouping) {
                    ForEach(Grouping.allCases) { Text($0.label).tag($0) }
                }
                Button("Probabilità di soglia", systemImage: "percent") { showingOdds = true }
                Button("Confronta con…", systemImage: "arrow.left.arrow.right") { comparing = true }
                Button("Versioni", systemImage: "clock.arrow.circlepath") { showingVersions = true }
                Divider()
                Button("Annulla", systemImage: "arrow.uturn.backward") { undoManager?.undo() }
                    .disabled(undoManager?.canUndo != true)
                Button("Ripristina", systemImage: "arrow.uturn.forward") { undoManager?.redo() }
                    .disabled(undoManager?.canRedo != true)
                Divider()
                Button("Rinomina…", systemImage: "pencil") {
                    newName = deck.name
                    renaming = true
                }
                FolderMenu(deck: deck) {
                    folderName = ""
                    askingFolder = true
                }
                Button("Note del mazzo…", systemImage: "note.text") { showingNotes = true }
                if deck.shared == true {
                    Button("Rendi personale (sparisce agli altri)", systemImage: "person") {
                        change { $0.shared = nil }
                    }
                } else if model.cloudUser != nil {
                    Button("Condividi", systemImage: "person.2") { change { $0.shared = true } }
                }
                Button("Copia la lista", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = Decklist.export(deck, catalog: model.catalog)
                }
            }
        }
    }

    private func notes(_ deck: Deck) -> some View {
        NavigationStack {
            TextEditor(text: Binding(
                get: { model.library.deck(deckID)?.notes ?? "" },
                // Il campo di testo ha già il suo annullamento.
                set: { text in model.library.update(deckID, undo: nil) { $0.notes = text } }))
                .padding(.horizontal)
                .accessibilityLabel("Note del mazzo")
                .navigationTitle("Note")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Fine") { showingNotes = false } }
                }
        }
    }

    private func change(_ body: (inout Deck) -> Void) {
        model.library.update(deckID, undo: undoManager, body)
    }
}
