import DeckCore
import SwiftUI

/// Confronta un mazzo con un altro mazzo, una lista incollata o un link di Curiosa (che non si salvano).
/// Le decisioni sono in `Comparison` e `DeckDiff`.
struct CompareView: View {
    @Environment(PhoneModel.self) private var model
    @State private var comparison: Comparison
    @State private var download: Task<Void, Never>?
    @State private var failure: String?

    init(deckID: UUID?) {
        _comparison = State(initialValue: Comparison(deckID: deckID))
    }

    var body: some View {
        let decks = model.library.decks
        let others = comparison.candidates(among: decks)
        let diff = comparison.diff(among: decks, catalog: model.catalog)
        let stats = comparison.stats(among: decks, catalog: model.catalog)

        List {
            Section("Il mio mazzo") {
                deckPicker($comparison.deckID, decks: decks)
            }
            Section("L'altra lista") {
                Picker("Con", selection: $comparison.source) {
                    Text("Un mio mazzo").tag(Comparison.Source.deck)
                    Text("Lista o link").tag(Comparison.Source.text)
                }
                .pickerStyle(.segmented)
                switch comparison.source {
                case .deck:
                    if others.isEmpty {
                        Text("Non ci sono altri mazzi.").foregroundStyle(.secondary)
                    } else {
                        deckPicker($comparison.otherID, decks: others)
                    }
                case .text:
                    pasteField
                }
            }
            if let diff, let stats {
                Section {
                    Picker("Mostra", selection: $comparison.page) {
                        Text("Carte").tag(Comparison.Page.cards)
                        Text("Analytics").tag(Comparison.Page.analytics)
                    }
                    .pickerStyle(.segmented)
                    if comparison.page == .cards {
                        Text(diff.isIdentical
                            ? "Le due liste sono uguali."
                            : "Nell'altra lista: \(diff.added) in più, \(diff.removed) in meno.")
                            .font(.headline)
                    }
                    Toggle(
                        comparison.page == .cards ? "Mostra le carte uguali" : "Mostra le misure uguali",
                        isOn: $comparison.showEqual)
                }
                if comparison.page == .analytics {
                    analytics(stats)
                } else {
                    cards(diff)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Confronto")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: comparison.text) {
            download?.cancel()
            download = nil
            failure = nil
            comparison.textChanged()
        }
        .onDisappear { download?.cancel() }
        #if DEBUG
        // Solo per provare: PHONE_COMPARE_TEXT=<lista> la incolla e passa alla lista.
        .task {
            if let text = ProcessInfo.processInfo.environment["PHONE_COMPARE_TEXT"] {
                comparison.source = .text
                comparison.text = text
            }
            if ProcessInfo.processInfo.environment["PHONE_COMPARE_PAGE"] == "analytics" {
                comparison.page = .analytics
            }
            if let name = ProcessInfo.processInfo.environment["PHONE_COMPARE_OTHER"],
                let deck = model.library.decks.first(where: { $0.name == name }) {
                comparison.otherID = deck.id
            }
        }
        #endif
    }

    @ViewBuilder
    private func cards(_ diff: DeckDiff) -> some View {
        ForEach(diff.visibleSections(includingEqual: comparison.showEqual)) { section in
            Section("\(section.zone.label) · qui \(section.mine), altra \(section.theirs)") {
                ForEach(section.rows) { row in
                    HStack {
                        Text(row.name)
                        Spacer()
                        Text("\(row.mine) → \(row.theirs)").foregroundStyle(.secondary)
                        Text(row.delta == 0 ? "" : row.delta > 0 ? "+\(row.delta)" : "−\(-row.delta)")
                            .bold()
                            .foregroundStyle(row.delta > 0 ? .green : .red)
                            .frame(width: 36, alignment: .trailing)
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .combine)
                }
            }
        }
        Section { Text("Il Maybeboard non si confronta.").font(.footnote).foregroundStyle(.secondary) }
    }

    @ViewBuilder
    private func analytics(_ stats: StatsComparison) -> some View {
        Section("Controlli Constructed") {
            issues("Qui", stats.mineIssues)
            issues("Altra", stats.theirIssues)
        }
        ForEach(stats.visibleSections(includingEqual: comparison.showEqual)) { section in
            Section(section.title) {
                ForEach(section.metrics) { metric in
                    HStack {
                        Text(metric.title)
                        Spacer()
                        Text("\(format(metric.mine, metric)) → \(format(metric.theirs, metric))")
                            .foregroundStyle(.secondary)
                        Text(change(metric))
                            .bold()
                            .foregroundStyle(metric.delta > 0 ? .green : .red)
                            .frame(width: 44, alignment: .trailing)
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder
    private func issues(_ side: String, _ issues: [String]) -> some View {
        if issues.isEmpty {
            Label("\(side): nessun problema", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        } else {
            ForEach(issues, id: \.self) {
                Label("\(side): \($0)", systemImage: "exclamationmark.triangle").font(.footnote)
            }
        }
    }

    private func format(_ value: Double, _ metric: StatsComparison.Metric) -> String {
        metric.isDecimal ? value.formatted(.number.precision(.fractionLength(1))) : "\(Int(value))"
    }

    private func change(_ metric: StatsComparison.Metric) -> String {
        guard !metric.isEqual else { return "" }
        let size = abs(metric.delta).formatted(.number.precision(.fractionLength(metric.isDecimal ? 1 : 0)))
        return (metric.delta > 0 ? "+" : "−") + size
    }

    private func deckPicker(_ selection: Binding<UUID?>, decks: [Deck]) -> some View {
        // Un mazzo sparito dall'elenco (eliminato, o scelto sopra) torna «Scegli…».
        let chosen = Binding(
            get: { decks.contains { $0.id == selection.wrappedValue } ? selection.wrappedValue : nil },
            set: { selection.wrappedValue = $0 })
        return Picker("Mazzo", selection: chosen) {
            Text("Scegli un mazzo…").tag(UUID?.none)
            ForEach(decks) { Text($0.name).tag(UUID?.some($0.id)) }
        }
    }

    @ViewBuilder
    private var pasteField: some View {
        TextEditor(text: $comparison.text)
            .accessibilityLabel("Link o lista da confrontare")
            .font(.body.monospaced())
            .frame(height: 120)
        if let link = comparison.link, comparison.downloaded == nil {
            HStack {
                Button("Leggi il link di Curiosa") { load(link) }.disabled(download != nil)
                if download != nil { ProgressView().controlSize(.small) }
            }
        }
        let unknown = comparison.unknown(catalog: model.catalog)
        if let failure {
            Text(failure).foregroundStyle(.red)
        } else if !unknown.isEmpty {
            Text("Non riconosciuto, quindi escluso dal confronto: \(unknown.joined(separator: " · "))")
                .foregroundStyle(.red)
                .font(.footnote)
        }
    }

    private func load(_ deckID: String) {
        failure = nil
        download = Task {
            do {
                let result = try await Curiosa.fetch(deckID: deckID, catalog: model.catalog)
                try Task.checkCancellation()
                comparison.downloaded = result
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
            if !Task.isCancelled { download = nil }
        }
    }
}
