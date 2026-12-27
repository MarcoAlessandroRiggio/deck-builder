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

    /// Parte dal confronto fra due liste del mazzo: nil è quella attuale.
    init(deckID: UUID, from: UUID?, to: UUID?) {
        var comparison = Comparison()
        comparison.compareVersions(of: deckID, from: from, to: to)
        _comparison = State(initialValue: comparison)
    }

    var body: some View {
        let decks = model.library.decks
        let others = comparison.candidates(among: decks)
        let versions = comparison.deckID.map { model.library.versions(of: $0) } ?? []
        let diff = comparison.diff(among: decks, versions: versions, catalog: model.catalog)

        List {
            Section("Il mio mazzo") {
                deckPicker($comparison.deckID, decks: decks)
            }
            Section("L'altra lista") {
                Picker("Con", selection: $comparison.source) {
                    Text("Un mio mazzo").tag(Comparison.Source.deck)
                    Text("Lista o link").tag(Comparison.Source.text)
                    Text("Versioni").tag(Comparison.Source.version)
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
                case .version:
                    if versions.isEmpty {
                        Text("Questo mazzo non ha versioni salvate.").foregroundStyle(.secondary)
                    } else {
                        versionPicker("Da", $comparison.fromVersionID, versions)
                        versionPicker("A", $comparison.toVersionID, versions)
                    }
                }
            }
            if let diff {
                Section {
                    Text(diff.isIdentical
                        ? "Le due liste sono uguali."
                        : "Nella seconda lista: \(diff.added) in più, \(diff.removed) in meno.")
                        .font(.headline)
                    Toggle("Mostra le carte uguali", isOn: $comparison.showEqual)
                }
                cards(diff)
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
            Section("\(section.zone.label) · \(section.mine) → \(section.theirs)") {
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
