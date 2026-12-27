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
    /// La soglia scelta per l'indice di Merlino, in percentuale.
    @AppStorage("merlinSharePercent") private var merlinShare = MerlinIndex.defaultSharePercent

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
            if let merlin = MerlinIndex(deck: deck, catalog: model.catalog, sharePercent: merlinShare) {
                section("Indice di Merlino") {
                    MerlinIndexView(index: merlin)
                    Stepper(
                        "Soglia delle magic per «Giocabile»: \(MerlinIndex.sharePercent(merlinShare))%",
                        value: $merlinShare, in: MerlinIndex.sharePercents, step: MerlinIndex.shareStep)
                }
            }
            section("Tipi nello Spellbook") {
                ForEach(stats.typeCounts, id: \.type) { type, count in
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

/// L'indice di Merlino: il voto e le due condizioni da cui viene. Il calcolo è in `MerlinIndex`.
private struct MerlinIndexView: View {
    let index: MerlinIndex

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            MerlinIcon().frame(height: 96)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(index.score)").font(.title.bold()).monospacedDigit()
                    Text("su 100").foregroundStyle(.secondary)
                    Spacer()
                    Label(index.verdict.label, systemImage: symbol(index.verdict))
                        .font(.headline)
                        .foregroundStyle(color(index.verdict))
                }
                ProgressView(value: Double(index.score), total: 100).tint(color(index.verdict))
                condition(
                    "Lanciare Merlin (\(MerlinIndex.referenceSites) siti in gioco)", value: index.access,
                    verdict: index.accessVerdict, good: MerlinIndex.goodAccess)
                condition(
                    "La prossima magia è una magic lanciabile", value: index.share,
                    verdict: index.shareVerdict, good: index.goodShare)
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var note: String {
        "Magic nello Spellbook: \(index.magics) su \(index.spells)"
            + (index.inDeck ? " (Merlin escluso). " : ". Merlin non è nel mazzo: la stima è per se lo aggiungi. ")
            + "Vale la condizione più debole. Senza mulligan."
    }

    private func condition(
        _ title: String, value: Double, verdict: MerlinIndex.Verdict, good: Double
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: symbol(verdict)).foregroundStyle(color(verdict))
                .accessibilityLabel(verdict.label)
            Text(title)
            Spacer()
            Text(value.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
            Text("(bene da \(good.formatted(.percent)))").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func symbol(_ verdict: MerlinIndex.Verdict) -> String {
        switch verdict {
        case .playable: "checkmark.circle.fill"
        case .borderline: "exclamationmark.circle.fill"
        case .unplayable: "xmark.circle.fill"
        }
    }

    private func color(_ verdict: MerlinIndex.Verdict) -> Color {
        switch verdict {
        case .playable: .green
        case .borderline: .orange
        case .unplayable: .red
        }
    }
}
