import DeckCore
import SwiftUI

/// Confronta un mazzo con un altro mazzo, una lista incollata o un link di Curiosa (che non si salvano).
struct CompareView: View {
    @Environment(AppModel.self) private var model
    @State private var download: Task<Void, Never>?
    @State private var failure: String?
    @AppStorage("showInspector") private var showInspector = true

    var body: some View {
        let comparison = model.comparison
        let mine = comparison.mine(among: model.decks)
        let others = comparison.candidates(among: model.decks)
        let versions = comparison.deckID.map { model.library.versions(of: $0) } ?? []
        let diff = comparison.diff(among: model.decks, versions: versions, catalog: model.catalog)
        let deck = comparison.base(among: model.decks, versions: versions)
        let other = comparison.other(among: model.decks, versions: versions, catalog: model.catalog)

        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 24) {
                myDeck
                theirs(others, versions)
            }
            .padding(20)
            Divider()
            if let diff, let deck, let other {
                result(diff, deck, other)
            } else {
                ContentUnavailableView {
                    Label("Scegli cosa confrontare", systemImage: "arrow.left.arrow.right")
                } description: {
                    Text("A sinistra un tuo mazzo, a destra un altro mazzo, una lista o un link di Curiosa.")
                }
                .frame(maxHeight: .infinity)
            }
        }
        // L'anteprima serve alle righe delle carte: nelle analytics lascia tutto lo spazio alle due colonne.
        .inspector(isPresented: Binding(
            get: { showInspector && model.comparison.page == .cards }, set: { showInspector = $0 })
        ) {
            InspectorPane()
                .inspectorColumnWidth(min: 230, ideal: 280, max: 380)
        }
        .navigationTitle("Confronto")
        .navigationSubtitle(mine?.name ?? "")
        .toolbar {
            Button("Anteprima carta", systemImage: "sidebar.trailing") { showInspector.toggle() }
                .help("Mostra o nascondi l’anteprima della carta")
        }
        .onAppear {
            if model.decks.count < 2 { model.comparison.source = .text }
        }
        .onChange(of: model.comparison.text) {
            download?.cancel()
            download = nil
            failure = nil
            model.comparison.textChanged()
        }
        .onDisappear { download?.cancel() }
    }

    private var myDeck: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 8) {
            Text("Il mio mazzo").font(.headline)
            deckPicker($model.comparison.deckID, decks: model.decks)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func theirs(_ others: [Deck], _ versions: [DeckVersion]) -> some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 8) {
            Text("L’altra lista").font(.headline)
            Picker("Con", selection: $model.comparison.source) {
                Text("Un mio mazzo").tag(Comparison.Source.deck)
                Text("Una lista o un link").tag(Comparison.Source.text)
                Text("Due versioni").tag(Comparison.Source.version)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            switch model.comparison.source {
            case .deck:
                if others.isEmpty {
                    Text("Non ci sono altri mazzi.").foregroundStyle(.secondary)
                } else {
                    deckPicker($model.comparison.otherID, decks: others)
                }
            case .text:
                pasteField
            case .version:
                if versions.isEmpty {
                    Text("Questo mazzo non ha versioni salvate.").foregroundStyle(.secondary)
                } else {
                    versionPicker("Da", $model.comparison.fromVersionID, versions)
                    versionPicker("A", $model.comparison.toVersionID, versions)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func versionPicker(_ title: String, _ selection: Binding<UUID?>, _ versions: [DeckVersion]) -> some View {
        // Una versione che non c'è più vale come la lista attuale.
        let chosen = Binding(
            get: { versions.contains { $0.id == selection.wrappedValue } ? selection.wrappedValue : nil },
            set: { selection.wrappedValue = $0 })
        return Picker(title, selection: chosen) {
            Text("Lista attuale").tag(UUID?.none)
            ForEach(versions) { Text($0.title).tag(UUID?.some($0.id)) }
        }
    }

    private func deckPicker(_ selection: Binding<UUID?>, decks: [Deck]) -> some View {
        // Un mazzo sparito dall'elenco (eliminato, o scelto a sinistra) torna «Scegli…».
        let chosen = Binding(
            get: { decks.contains { $0.id == selection.wrappedValue } ? selection.wrappedValue : nil },
            set: { selection.wrappedValue = $0 })
        return Picker("Mazzo", selection: chosen) {
            Text("Scegli un mazzo…").tag(UUID?.none)
            ForEach(decks) { Text($0.name).tag(UUID?.some($0.id)) }
        }
        .labelsHidden()
    }

    @ViewBuilder
    private var pasteField: some View {
        @Bindable var model = model
        let link = model.comparison.link
        let unknown = model.comparison.unknown(catalog: model.catalog)
        TextEditor(text: $model.comparison.text)
            .accessibilityLabel("Link o lista da confrontare")
            .font(.body.monospaced())
            .frame(height: 100)
            .border(.separator)
        if let link, model.comparison.downloaded == nil {
            HStack {
                Button("Leggi il link di Curiosa") { load(link) }
                    .disabled(download != nil)
                if download != nil { ProgressView().controlSize(.small) }
            }
        }
        if let failure {
            Text(failure).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        } else if !unknown.isEmpty {
            Text("Non riconosciuto, quindi escluso dal confronto: \(unknown.joined(separator: " · "))")
                .foregroundStyle(.red)
                .lineLimit(3)
        }
    }

    private func load(_ deckID: String) {
        failure = nil
        download = Task {
            do {
                let result = try await Curiosa.fetch(deckID: deckID, catalog: model.catalog)
                try Task.checkCancellation()
                model.comparison.downloaded = result
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
            if !Task.isCancelled { download = nil }
        }
    }

    @ViewBuilder
    private func result(_ diff: DeckDiff, _ deck: Deck, _ other: Deck) -> some View {
        @Bindable var model = model
        HStack {
            Picker("Mostra", selection: $model.comparison.page) {
                Text("Carte").tag(Comparison.Page.cards)
                Text("Analytics").tag(Comparison.Page.analytics)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            if model.comparison.page == .cards {
                Text(diff.isIdentical
                    ? "Le due liste sono uguali."
                    : "Nella seconda lista: \(diff.added) in più, \(diff.removed) in meno.")
                    .font(.headline)
            }
            Spacer()
            if model.comparison.page == .cards {
                Toggle("Mostra le carte uguali", isOn: $model.comparison.showEqual)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        if model.comparison.page == .cards {
            cardsList(diff)
        } else {
            analytics(deck, other)
        }
    }

    private func cardsList(_ diff: DeckDiff) -> some View {
        VStack(spacing: 0) {
            List {
                ForEach(diff.visibleSections(includingEqual: model.comparison.showEqual)) { section in
                    Section {
                        ForEach(section.rows) { row in
                            columns(Text(row.name), "\(row.mine)", "\(row.theirs)", delta: row.delta)
                                .contentShape(.rect)
                                .onHover { if $0 { model.hoverSlug = row.card } }
                        }
                    } header: {
                        columns(
                            Text(section.zone.label), model.comparison.source == .version ? "Da" : "Qui",
                            model.comparison.source == .version ? "A" : "Altra", delta: nil)
                    }
                }
            }
            .listStyle(.inset)
            Text("Il Maybeboard non si confronta.").font(.caption).foregroundStyle(.secondary).padding(8)
        }
    }

    /// La schermata Analytics di ciascuna lista, in due colonne larghe uguali: il confronto si fa a occhio.
    private func analytics(_ deck: Deck, _ other: Deck) -> some View {
        ScrollView {
            HStack(alignment: .top, spacing: 24) {
                analyticsColumn(model.comparison.source == .version ? "Da" : "Il mio mazzo", deck)
                analyticsColumn(model.comparison.source == .version ? "A" : "L’altra lista", other)
            }
            .padding(20)
        }
    }

    private func analyticsColumn(_ title: String, _ deck: Deck) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(deck.name).font(.title3.bold())
            Text(title).font(.caption).foregroundStyle(.secondary)
            DeckStatsView(deck: deck)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
    }

    private func columns(_ name: Text, _ mine: String, _ theirs: String, delta: Int?) -> some View {
        HStack {
            name.frame(maxWidth: .infinity, alignment: .leading)
            Text(mine).frame(width: 44, alignment: .trailing)
            Text(theirs).frame(width: 44, alignment: .trailing)
            Text(delta.map { $0 == 0 ? "" : $0 > 0 ? "+\($0)" : "−\(-$0)" } ?? "")
                .foregroundStyle((delta ?? 0) > 0 ? .green : .red)
                .bold()
                .frame(width: 40, alignment: .trailing)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}
