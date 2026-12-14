import DeckCore
import SwiftUI

/// Confronta il mazzo aperto con un altro mazzo, una lista incollata o un link di Curiosa (che non si salvano).
struct DiffSheet: View {
    private enum Source { case deck, text }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var source = Source.deck
    @State private var otherID: UUID?
    @State private var text = ""
    @State private var showEqual = false
    @State private var download: Task<Void, Never>?
    /// La lista letta dal link di Curiosa.
    @State private var downloaded: Decklist.ImportResult?
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let deck = model.selectedDeck {
                content(deck)
            }
            HStack {
                Spacer()
                Button("Chiudi") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 560, height: 640)
        .onAppear {
            if !model.decks.contains(where: { $0.id != model.selectedDeck?.id }) { source = .text }
        }
        .onChange(of: text) {
            download?.cancel()
            download = nil
            downloaded = nil
            failure = nil
        }
        .onDisappear { download?.cancel() }
    }

    @ViewBuilder
    private func content(_ deck: Deck) -> some View {
        let others = model.decks.filter { $0.id != deck.id }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        Text("Confronta “\(deck.name)”").font(.title2.bold())
        Picker("Con", selection: $source) {
            Text("Un mio mazzo").tag(Source.deck)
            Text("Una lista o un link").tag(Source.text)
        }
        .pickerStyle(.segmented)

        switch source {
        case .deck:
            if others.isEmpty {
                Text("Non ci sono altri mazzi.").foregroundStyle(.secondary)
            } else {
                Picker("Mazzo", selection: $otherID) {
                    Text("Scegli…").tag(UUID?.none)
                    ForEach(others) { Text($0.name).tag(UUID?.some($0.id)) }
                }
            }
        case .text:
            pasteField
        }

        if let other = other(among: others) {
            result(DeckDiff(deck, other, catalog: model.catalog))
        } else {
            Spacer()
        }
    }

    @ViewBuilder
    private var pasteField: some View {
        let link = Curiosa.deckID(from: text)
        let unknown = (link == nil ? Decklist.parse(text, name: "", catalog: model.catalog) : downloaded)?.unknown ?? []
        TextEditor(text: $text)
            .accessibilityLabel("Link o lista da confrontare")
            .font(.body.monospaced())
            .frame(height: 120)
            .border(.separator)
        if let link, downloaded == nil {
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

    /// La lista con cui confrontare; nil finché non c'è nulla di utile.
    private func other(among others: [Deck]) -> Deck? {
        switch source {
        case .deck:
            return others.first { $0.id == otherID }
        case .text:
            let list = Curiosa.deckID(from: text) == nil
                ? Decklist.parse(text, name: "", catalog: model.catalog).deck : downloaded?.deck
            return list?.entries.isEmpty == false ? list : nil
        }
    }

    private func load(_ deckID: String) {
        failure = nil
        download = Task {
            do {
                let result = try await Curiosa.fetch(deckID: deckID, catalog: model.catalog)
                try Task.checkCancellation()
                downloaded = result
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
            if !Task.isCancelled { download = nil }
        }
    }

    @ViewBuilder
    private func result(_ diff: DeckDiff) -> some View {
        HStack {
            Text(diff.isIdentical
                ? "Le due liste sono uguali."
                : "Nell’altra lista: \(diff.added) in più, \(diff.removed) in meno.")
                .font(.headline)
            Spacer()
            Toggle("Mostra le carte uguali", isOn: $showEqual)
        }
        List {
            ForEach(diff.visibleSections(includingEqual: showEqual)) { section in
                SwiftUI.Section {
                    ForEach(section.rows) { row in
                        columns(Text(row.name), "\(row.mine)", "\(row.theirs)", delta: row.delta)
                    }
                } header: {
                    columns(Text(section.zone.label), "Qui", "Altra", delta: nil)
                }
            }
        }
        .listStyle(.inset)
        Text("Il Maybeboard non si confronta.").font(.caption).foregroundStyle(.secondary)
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
