import DeckCore
import SwiftUI

/// Le scelte della sezione Confronto: stanno nel modello, così restano passando a un mazzo e tornando.
struct Comparison {
    enum Source { case deck, text }

    var deckID: UUID?
    var source = Source.deck
    var otherID: UUID?
    var text = ""
    var showEqual = false
    /// La lista letta dal link di Curiosa.
    var downloaded: Decklist.ImportResult?
}

/// Confronta un mazzo con un altro mazzo, una lista incollata o un link di Curiosa (che non si salvano).
struct CompareView: View {
    @Environment(AppModel.self) private var model
    @State private var download: Task<Void, Never>?
    @State private var failure: String?
    @AppStorage("showInspector") private var showInspector = true

    var body: some View {
        let deck = model.comparison.deckID.flatMap(model.deck)
        let others = model.decks.filter { $0.id != deck?.id }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let other = other(among: others)

        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 24) {
                mine
                theirs(others)
            }
            .padding(20)
            Divider()
            if let deck, let other {
                result(DeckDiff(deck, other, catalog: model.catalog), mine: deck.name)
            } else {
                ContentUnavailableView {
                    Label("Scegli cosa confrontare", systemImage: "arrow.left.arrow.right")
                } description: {
                    Text("A sinistra un tuo mazzo, a destra un altro mazzo, una lista o un link di Curiosa.")
                }
                .frame(maxHeight: .infinity)
            }
        }
        .inspector(isPresented: $showInspector) {
            InspectorPane()
                .inspectorColumnWidth(min: 230, ideal: 280, max: 380)
        }
        .navigationTitle("Confronto")
        .navigationSubtitle(deck?.name ?? "")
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
            model.comparison.downloaded = nil
        }
        .onDisappear { download?.cancel() }
    }

    private var mine: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 8) {
            Text("Il mio mazzo").font(.headline)
            deckPicker($model.comparison.deckID, decks: model.decks)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func theirs(_ others: [Deck]) -> some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 8) {
            Text("L’altra lista").font(.headline)
            Picker("Con", selection: $model.comparison.source) {
                Text("Un mio mazzo").tag(Comparison.Source.deck)
                Text("Una lista o un link").tag(Comparison.Source.text)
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
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
        let link = Curiosa.deckID(from: model.comparison.text)
        let unknown = (link == nil ? pasted : model.comparison.downloaded)?.unknown ?? []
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

    private var pasted: Decklist.ImportResult {
        Decklist.parse(model.comparison.text, name: "", catalog: model.catalog)
    }

    /// La lista con cui confrontare; nil finché non c'è nulla di utile.
    private func other(among others: [Deck]) -> Deck? {
        switch model.comparison.source {
        case .deck:
            return others.first { $0.id == model.comparison.otherID }
        case .text:
            let list = Curiosa.deckID(from: model.comparison.text) == nil
                ? pasted.deck : model.comparison.downloaded?.deck
            return list?.entries.isEmpty == false ? list : nil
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
    private func result(_ diff: DeckDiff, mine: String) -> some View {
        @Bindable var model = model
        HStack {
            Text(diff.isIdentical
                ? "Le due liste sono uguali."
                : "Nell’altra lista: \(diff.added) in più, \(diff.removed) in meno.")
                .font(.headline)
            Spacer()
            Toggle("Mostra le carte uguali", isOn: $model.comparison.showEqual)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        List {
            ForEach(diff.visibleSections(includingEqual: model.comparison.showEqual)) { section in
                Section {
                    ForEach(section.rows) { row in
                        columns(Text(row.name), "\(row.mine)", "\(row.theirs)", delta: row.delta)
                            .contentShape(.rect)
                            .onHover { if $0 { model.hoverSlug = row.card } }
                    }
                } header: {
                    columns(Text(section.zone.label), "Qui", "Altra", delta: nil)
                }
            }
        }
        .listStyle(.inset)
        Text("Il Maybeboard non si confronta.").font(.caption).foregroundStyle(.secondary).padding(8)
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
