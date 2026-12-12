import Charts
import DeckCore
import SwiftUI

/// Calcolatore: probabilità di avere soglia e mana con un certo numero di siti in gioco, e tabella delle
/// probabilità per le soglie del mazzo. I calcoli sono in `ThresholdOdds` e `ThresholdTable`.
struct ThresholdOddsView: View {
    let deckID: UUID
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var requirement = ThresholdRequirement()
    @State private var sites = 3
    @State private var mulligan = 0
    /// La tabella si calcola fuori dal thread principale: con il mulligan può volerci un attimo.
    @State private var table: ThresholdTable?

    var body: some View {
        NavigationStack {
            Group {
                if let deck = model.library.deck(deckID) {
                    form(deck)
                        .task(id: TableKey(deck: deck, cards: model.catalog.cards.count, mulligan: mulligan)) {
                            let (catalog, mulligan) = (model.catalog, mulligan)
                            let computed = await Task.detached(priority: .userInitiated) {
                                ThresholdTable(deck: deck, catalog: catalog, mulligan: mulligan)
                            }.value
                            if !Task.isCancelled { table = computed }
                        }
                } else {
                    ContentUnavailableView("Mazzo non trovato", systemImage: "questionmark.folder")
                }
            }
            .navigationTitle("Probabilità di soglia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fine") { dismiss() } }
            }
        }
    }

    private struct TableKey: Hashable {
        var deck: Deck
        var cards: Int
        var mulligan: Int
    }

    private func form(_ deck: Deck) -> some View {
        let catalog = model.catalog
        let profile = AtlasProfile(deck: deck, catalog: catalog)
        let cards = ThresholdOdds.spellbookCards(in: deck, catalog: catalog)
        let inPlay = ThresholdOdds.sitesInPlay(sites, for: profile)
        let byMulligan = ThresholdOdds.probabilities(
            of: requirement, sites: inPlay, in: profile, mulligans: Array(0...ThresholdOdds.maxMulligan))
        let odds = byMulligan[mulligan]
        let percent = odds.formatted(.percent.precision(.fractionLength(1)))
        let textSites = ThresholdOdds.textSites(in: deck, catalog: catalog).map(\.name)

        return Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(percent).font(.system(size: 34, weight: .semibold).monospacedDigit())
                    Text("di avere soglia e mana con \(inPlay) siti in gioco")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                Stepper("Siti in gioco: \(inPlay)", value: $sites, in: ThresholdOdds.siteRange(for: profile))
                Picker("Mulligan", selection: $mulligan) {
                    ForEach(0...ThresholdOdds.maxMulligan, id: \.self) { count in
                        Text(count == 0 ? "No" : ThresholdOdds.mulliganLabel(count)).tag(count)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Siti cambiati al mulligan")
                ForEach(1...ThresholdOdds.maxMulligan, id: \.self) { count in
                    LabeledContent("Mulligan di \(ThresholdOdds.mulliganLabel(count))",
                                   value: byMulligan[count].formatted(.percent.precision(.fractionLength(1))))
                        .font(.footnote).foregroundStyle(count == mulligan ? .primary : .secondary)
                }
                if let range = ThresholdOdds.chartRange(for: profile) {
                    let values = ThresholdOdds.probabilities(
                        of: requirement, sites: Array(range), in: profile, mulligan: mulligan)
                    Chart(Array(zip(range, values)), id: \.0) { count, value in
                        BarMark(x: .value("Siti", "\(count)"), y: .value("Probabilità", value))
                            .foregroundStyle(count == inPlay ? Color.accentColor : Color.accentColor.opacity(0.45))
                    }
                    .chartYScale(domain: 0...1)
                    .chartYAxis {
                        AxisMarks(values: [0, 0.5, 1]) { value in
                            AxisGridLine()
                            AxisValueLabel { Text((value.as(Double.self) ?? 0).formatted(.percent)) }
                        }
                    }
                    .frame(height: 140)
                }
            } footer: {
                Text(ThresholdOdds.modelSummary(textSites: textSites))
            }

            Section("Requisito") {
                Menu("Da una carta") {
                    ForEach(cards) { card in
                        Button(card.name) { requirement = ThresholdRequirement(card: card) }
                    }
                }
                .disabled(cards.isEmpty)
                ForEach(Element.allCases) { element in
                    Stepper(value: $requirement[element], in: 0...ThresholdOdds.maxThreshold) {
                        Label {
                            Text("\(element.label): \(requirement[element])")
                        } icon: {
                            Image(systemName: element.symbol).foregroundStyle(element.color)
                        }
                    }
                }
                Stepper(value: $requirement.cost, in: 0...ThresholdOdds.maxCost) {
                    Label("Costo: \(requirement.cost)", systemImage: "circle")
                }
                Button("Azzera", role: .destructive) { requirement = ThresholdRequirement() }
                    .disabled(requirement.isEmpty)
            }

            Section {
                if let table, table.mulligan == mulligan {
                    ThresholdTableView(table: table) { requirement = $0 }
                        .listRowInsets(EdgeInsets())
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            } header: {
                Text("Probabilità per soglia")
            } footer: {
                Text("Una colonna per numero di siti in gioco"
                    + (mulligan > 0 ? ", con il mulligan di \(ThresholdOdds.mulliganLabel(mulligan))" : "")
                    + ". Tocca una soglia per usarla nel calcolatore.")
            }
        }
    }
}

/// Tabella a colori: una colonna per numero di siti in gioco, una riga per soglia. Più alta la probabilità,
/// più intenso il colore. Le colonne scorrono in orizzontale; i nomi delle soglie restano fermi.
struct ThresholdTableView: View {
    let table: ThresholdTable
    let choose: (ThresholdRequirement) -> Void
    private let cellWidth: CGFloat = 48
    private let header: CGFloat = 40

    var body: some View {
        if table.rows.isEmpty {
            Text(table.sites.isEmpty ? "L'Atlas è vuoto." : "Lo Spellbook è vuoto.")
                .foregroundStyle(.secondary).padding()
        } else {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Soglia").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(height: header)
                    ForEach(table.rows) { row in
                        Button { if row.kind != .castAtCost { choose(row.requirement) } } label: {
                            title(row).frame(maxWidth: .infinity, alignment: .leading).frame(height: height(row))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .allowsHitTesting(row.kind != .castAtCost)
                    }
                }
                .padding(.leading, 12)
                .frame(width: 150)
                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            ForEach(table.sites, id: \.self) { count in
                                VStack(spacing: 0) {
                                    Text("\(count)").font(.caption.weight(.semibold))
                                    Text(count == 1 ? "sito" : "siti").font(.caption2).foregroundStyle(.secondary)
                                }
                                .frame(width: cellWidth, height: header)
                            }
                        }
                        ForEach(table.rows) { row in
                            HStack(spacing: 0) {
                                ForEach(Array(row.values.enumerated()), id: \.offset) { index, value in
                                    cell(value).frame(height: height(row))
                                        .accessibilityLabel("\(table.sites[index]) siti: "
                                            + (value.map(Self.percent) ?? "non applicabile"))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func height(_ row: ThresholdTable.Row) -> CGFloat { row.kind == .threshold ? 40 : 58 }

    @ViewBuilder
    private func title(_ row: ThresholdTable.Row) -> some View {
        switch row.kind {
        case .allThresholds:
            VStack(alignment: .leading, spacing: 2) {
                Text("Tutte le soglie").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                pips(row.requirement)
            }
        case .castAtCost:
            VStack(alignment: .leading, spacing: 2) {
                Text("Al loro costo").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                Text("Carte che costano quanto i siti").font(.caption2).foregroundStyle(.secondary)
            }
        case .threshold:
            VStack(alignment: .leading, spacing: 1) {
                pips(row.requirement)
                Text(row.requirement.label).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }

    private func pips(_ requirement: ThresholdRequirement) -> some View {
        HStack(spacing: 1) {
            ForEach(Element.allCases) { element in
                ForEach(0..<requirement[element], id: \.self) { _ in
                    Image(systemName: element.symbol).foregroundStyle(element.color)
                }
            }
        }
        .font(.caption2)
        .accessibilityLabel(requirement.label)
    }

    private func cell(_ value: Double?) -> some View {
        Text(value.map(Self.percent) ?? "—")
            .font(.footnote.weight(value == nil ? .regular : .medium).monospacedDigit())
            .foregroundStyle(value == nil ? .secondary : .primary)
            .frame(width: cellWidth)
            .frame(maxHeight: .infinity)
            .background(value.map { Color.accentColor.opacity(0.06 + 0.6 * $0) } ?? .clear)
    }

    static func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.significantDigits(1...2)))
    }
}
