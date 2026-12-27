import Charts
import DeckCore
import SwiftUI

/// Calcolatore: probabilità di avere soglia e mana con un certo numero di siti in gioco, e tabella delle
/// probabilità per le soglie del mazzo. I calcoli sono in `ThresholdOdds` e `ThresholdTable`.
struct ThresholdOddsView: View {
    let deck: Deck
    let catalog: CardCatalog
    @State private var requirement = ThresholdRequirement()
    @State private var sites = 3
    @State private var mulligan = 0
    /// Il calcolatore parte chiuso: di solito basta la tabella.
    @State private var showsCalculator = false
    /// La tabella si calcola fuori dal thread principale: con il mulligan può volerci un attimo.
    @State private var table: ThresholdTable?

    var body: some View {
        let profile = AtlasProfile(deck: deck, catalog: catalog)
        let inPlay = ThresholdOdds.sitesInPlay(sites, for: profile)
        let byMulligan = ThresholdOdds.probabilities(
            of: requirement, sites: inPlay, in: profile, mulligans: Array(0...ThresholdOdds.maxMulligan))
        let odds = byMulligan[mulligan]
        let textSites = ThresholdOdds.textSites(in: deck, catalog: catalog)

        let result = VStack(alignment: .leading, spacing: 8) {
            Stepper("Siti in gioco: \(inPlay)", value: $sites, in: ThresholdOdds.siteRange(for: profile))
                .monospacedDigit()
            Text(odds.formatted(.percent.precision(.fractionLength(1))))
                .font(.system(size: 34, weight: .semibold).monospacedDigit())
                .accessibilityLabel("Probabilità \(odds.formatted(.percent.precision(.fractionLength(1))))")
            Text("di avere soglia e mana con \(inPlay) siti in gioco")
                .font(.caption).foregroundStyle(.secondary)
            Text(Self.comparison(byMulligan))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }

        return VStack(alignment: .leading, spacing: 12) {
            Button {
                showsCalculator.toggle()
            } label: {
                Label("Calcolatore e grafico", systemImage: showsCalculator ? "chevron.down" : "chevron.right")
                    .font(.body.weight(.semibold))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(showsCalculator ? "Aperto" : "Chiuso")

            if showsCalculator {
                VStack(alignment: .leading, spacing: 12) {
                    Text(ThresholdOdds.modelSummary(textSites: textSites.map(\.name)))
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    ElementTableView(stats: DeckStats(deck: deck, catalog: catalog))
                    Divider()

                    // Con poco spazio (per esempio due colonne nel Confronto) il risultato va sotto il requisito.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 32) {
                            requirementEditor
                            result
                        }
                        VStack(alignment: .leading, spacing: 16) {
                            requirementEditor
                            result
                        }
                    }

                    if let range = ThresholdOdds.chartRange(for: profile) {
                        let values = ThresholdOdds.probabilities(
                            of: requirement, sites: Array(range), in: profile, mulligan: mulligan)
                        Chart(Array(zip(range, values)), id: \.0) { count, value in
                            BarMark(x: .value("Siti in gioco", "\(count)"), y: .value("Probabilità", value))
                                .foregroundStyle(count == inPlay ? Color.accentColor : Color.accentColor.opacity(0.45))
                        }
                        .chartYScale(domain: 0...1)
                        .chartYAxis {
                            AxisMarks(values: [0, 0.25, 0.5, 0.75, 1]) { value in
                                AxisGridLine()
                                AxisValueLabel { Text((value.as(Double.self) ?? 0).formatted(.percent)) }
                            }
                        }
                        .chartXAxisLabel("Siti in gioco")
                        .frame(height: 160)
                    } else {
                        Text("L'Atlas è vuoto.").foregroundStyle(.secondary)
                    }
                }
            }

            Picker("Mulligan", selection: $mulligan) {
                ForEach(0...ThresholdOdds.maxMulligan, id: \.self) { Text(ThresholdOdds.mulliganLabel($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .help("Siti della mano iniziale cambiati al più al mulligan: solo quelli che non servono")

            if let table, table.mulligan == mulligan {
                // Occupa la larghezza della pagina; scorre di lato solo quando è stretta (Confronto), e lì ha una
                // larghezza fissa: a quella ideale i titoli delle righe spingerebbero fuori le percentuali.
                ViewThatFits(in: .horizontal) {
                    ThresholdTableView(table: table) { choose($0) }
                        .frame(minWidth: ThresholdTableView.minWidth, idealWidth: ThresholdTableView.minWidth)
                    ScrollView(.horizontal) {
                        ThresholdTableView(table: table) { choose($0) }
                            .frame(width: ThresholdTableView.minWidth)
                            // Senza, dentro lo scorrimento la griglia resta vuota.
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .task(id: TableKey(deck: deck, cards: catalog.cards.count, mulligan: mulligan)) {
            let (deck, catalog, mulligan) = (deck, catalog, mulligan)
            let computed = await Task.detached(priority: .userInitiated) {
                ThresholdTable(deck: deck, catalog: catalog, mulligan: mulligan)
            }.value
            if !Task.isCancelled { table = computed }
        }
    }

    private struct TableKey: Hashable {
        var deck: Deck
        var cards: Int
        var mulligan: Int
    }

    /// «Senza mulligan 40% · 1 sito 45% · …»: la stessa probabilità per ogni numero di siti cambiati.
    static func comparison(_ values: [Double]) -> String {
        values.enumerated().map { count, value in
            "\(count == 0 ? "Senza mulligan" : ThresholdOdds.mulliganLabel(count)) "
                + value.formatted(.percent.precision(.fractionLength(1)))
        }.joined(separator: " · ")
    }

    /// Una soglia scelta dalla tabella va nel calcolatore, che si apre per mostrarla.
    private func choose(_ chosen: ThresholdRequirement) {
        requirement = chosen
        showsCalculator = true
    }

    private var requirementEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                let cards = ThresholdOdds.spellbookCards(in: deck, catalog: catalog)
                Menu("Da una carta") {
                    ForEach(cards) { card in
                        Button(card.name) { requirement = ThresholdRequirement(card: card) }
                    }
                }
                .fixedSize()
                .disabled(cards.isEmpty)
                Button("Azzera") { requirement = ThresholdRequirement() }
                    .disabled(requirement.isEmpty)
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                ForEach(Element.allCases) { element in
                    GridRow {
                        Label {
                            Text(element.label)
                        } icon: {
                            element.icon.foregroundStyle(element.color)
                        }
                        Stepper(value: $requirement[element], in: 0...ThresholdOdds.maxThreshold) {
                            Text("\(requirement[element])").monospacedDigit()
                        }
                        .accessibilityLabel("Soglia \(element.label)")
                    }
                }
                GridRow {
                    Label("Costo", systemImage: "circle")
                    Stepper(value: $requirement.cost, in: 0...ThresholdOdds.maxCost) {
                        Text("\(requirement.cost)").monospacedDigit()
                    }
                    .accessibilityLabel("Costo")
                }
            }
        }
    }
}

/// Tabella a colori: una colonna per numero di siti in gioco, una riga per soglia. Risaltano in arancio i punti
/// deboli (`ThresholdTable.weakness`); il resto resta tenue. Un clic su una riga porta la soglia nel calcolatore.
struct ThresholdTableView: View {
    let table: ThresholdTable
    let choose: (ThresholdRequirement) -> Void
    /// Sotto questa larghezza le dieci colonne non lasciano spazio ai titoli delle righe.
    static let minWidth: CGFloat = 660

    var body: some View {
        if table.rows.isEmpty {
            Text(table.sites.isEmpty ? "L'Atlas è vuoto." : "Lo Spellbook è vuoto.").foregroundStyle(.secondary)
        } else {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    Text("Soglia").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                    ForEach(table.sites, id: \.self) { count in
                        VStack(spacing: 0) {
                            Text("\(count)").font(.caption.weight(.semibold))
                            Text(count == 1 ? "sito" : "siti").font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(width: 50)
                        .padding(.vertical, 6)
                    }
                }
                ForEach(table.rows) { row in
                    Divider()
                    GridRow {
                        title(row)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, row.kind == .threshold ? 7 : 9)
                            .contentShape(.rect)
                            .onTapGesture { if row.kind != .castAtCost { choose(row.requirement) } }
                            .help(row.kind == .castAtCost ? "" : "Usa questa soglia nel calcolatore")
                        ForEach(Array(row.values.enumerated()), id: \.offset) { index, value in
                            cell(value)
                                .accessibilityLabel(
                                    "\(table.sites[index]) siti: \(value.map(Self.percent) ?? "non applicabile")")
                        }
                    }
                }
            }
            .background(.quaternary.opacity(0.4))
            .clipShape(.rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary) }
        }
    }

    @ViewBuilder
    private func title(_ row: ThresholdTable.Row) -> some View {
        switch row.kind {
        case .allThresholds:
            VStack(alignment: .leading, spacing: 2) {
                Text("Tutte le soglie insieme").font(.body.weight(.semibold)).foregroundStyle(Color.accentColor)
                HStack(spacing: 4) {
                    pips(row.requirement)
                    Text("· la più alta di ogni elemento")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        case .castAtCost:
            VStack(alignment: .leading, spacing: 2) {
                Text("Si lanciano al loro costo?").font(.body.weight(.semibold)).foregroundStyle(Color.accentColor)
                Text("Carte che costano quanto i siti in gioco, pesate per copie")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .threshold:
            HStack(spacing: 8) {
                pips(row.requirement)
                Text(row.requirement.label)
            }
        }
    }

    /// Un simbolo per punto di soglia, nei colori degli elementi.
    private func pips(_ requirement: ThresholdRequirement) -> some View {
        HStack(spacing: 1) {
            ForEach(Element.allCases) { element in
                ForEach(0..<requirement[element], id: \.self) { _ in
                    element.icon.foregroundStyle(element.color)
                }
            }
        }
        .font(.caption2)
        .accessibilityLabel(requirement.label)
    }

    private func cell(_ value: Double?) -> some View {
        Text(value.map(Self.percent) ?? "—")
            .font(.callout.weight(value == nil ? .regular : .medium).monospacedDigit())
            .foregroundStyle((value ?? 0) == 0 ? .secondary : .primary)
            .frame(width: 50)
            .frame(maxHeight: .infinity)
            // Senza, la cella chiede tutta l'altezza possibile e con i separatori la griglia non la disegna.
            .gridCellUnsizedAxes(.vertical)
            .background(Self.tint(value))
    }

    private static func tint(_ value: Double?) -> Color {
        guard let value, value > 0 else { return .clear }
        let weakness = ThresholdTable.weakness(value)
        return weakness > 0 ? Color.orange.opacity(0.12 + 0.4 * weakness) : Color.accentColor.opacity(0.14)
    }

    static func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.significantDigits(1...2)))
    }
}
