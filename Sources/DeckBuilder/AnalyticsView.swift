import Charts
import DeckCore
import SwiftUI

/// Analisi di un mazzo: si parte scegliendo quale.
struct AnalyticsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let deck = model.analyticsDeckID.flatMap(model.deck)

        Group {
            if let deck {
                ScrollView {
                    DeckStatsView(deck: deck)
                        .frame(maxWidth: 720, alignment: .leading)
                        .padding(20)
                        .frame(maxWidth: .infinity)
                }
            } else {
                ContentUnavailableView {
                    Label("Scegli un mazzo", systemImage: "chart.bar.xaxis")
                } description: {
                    Text(model.decks.isEmpty
                        ? "Crea o importa un mazzo per analizzarlo."
                        : "Le statistiche partono dal mazzo selezionato.")
                } actions: {
                    if !model.decks.isEmpty {
                        deckPicker($model.analyticsDeckID).labelsHidden().fixedSize()
                    }
                }
            }
        }
        .navigationTitle("Analytics")
        .navigationSubtitle(deck?.name ?? "")
        .toolbar {
            if deck != nil {
                deckPicker($model.analyticsDeckID).help("Mazzo da analizzare")
            }
        }
    }

    private func deckPicker(_ selection: Binding<UUID?>) -> some View {
        Picker("Mazzo", selection: selection) {
            Text("Seleziona un mazzo").tag(UUID?.none)
            ForEach(model.decks) { Text($0.name).tag(UUID?.some($0.id)) }
        }
    }
}

struct DeckStatsView: View {
    let deck: Deck
    @Environment(AppModel.self) private var model

    var body: some View {
        let stats = DeckStats(deck: deck, catalog: model.catalog)
        let issues = DeckRules.issues(for: deck, catalog: model.catalog)

        VStack(alignment: .leading, spacing: 16) {
            section("Controlli Constructed") {
                if issues.isEmpty {
                    Label("Nessun problema", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
                ForEach(issues, id: \.self) { issue in
                    Label(issue, systemImage: "exclamationmark.triangle")
                }
            }
            section("Curva di mana (media \(stats.averageCost.formatted(.number.precision(.fractionLength(1)))))") {
                Chart(0..<8, id: \.self) { cost in
                    BarMark(
                        x: .value("Costo", cost == 7 ? "7+" : "\(cost)"),
                        y: .value("Carte", stats.manaCurve[cost] ?? 0))
                }
                .frame(height: 200)
            }
            section("Elementi") {
                Grid(alignment: .trailing, horizontalSpacing: 24, verticalSpacing: 6) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        Text("Carte")
                        Text("Soglia max")
                        Text("Dai siti")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    ForEach(Element.allCases) { element in
                        GridRow {
                            Label {
                                Text(element.label)
                            } icon: {
                                element.icon.foregroundStyle(element.color)
                            }
                            .fixedSize()
                            Text("\(stats.elementCards[element] ?? 0)")
                            Text("\(stats.maxThreshold[element] ?? 0)")
                            Text("\(stats.siteThreshold[element] ?? 0)")
                        }
                        .monospacedDigit()
                    }
                }
            }
            section("Probabilità di soglia") {
                ThresholdOddsView(deck: deck, catalog: model.catalog)
            }
            section("Tipi nello Spellbook") {
                ForEach(stats.types.sorted { $0.key < $1.key }, id: \.key) { type, count in
                    LabeledContent(type, value: "\(count)")
                }
            }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
        } label: {
            Text(title).font(.headline)
        }
    }
}
