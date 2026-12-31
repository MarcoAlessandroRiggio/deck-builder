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
    /// I siti in gioco con cui si calcola l'indice di Merlino.
    @AppStorage("merlinSites") private var merlinSites = MerlinIndex.defaultSites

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
                Chart(stats.curveSlices, id: \.self) { slice in
                    BarMark(
                        x: .value("Costo", Self.costLabel(slice.cost)),
                        y: .value("Carte", slice.count))
                    .foregroundStyle(by: .value("Tipo", slice.type))
                }
                // Tutti i costi, anche quelli senza carte.
                .chartXScale(domain: (0..<8).map(Self.costLabel))
                .chartForegroundStyleScale(
                    domain: stats.typeCounts.map(\.type), range: stats.typeCounts.map { Self.typeColor($0.type) })
                .chartLegend(.hidden)
                .frame(height: 200)
                // Fa da legenda del grafico e dice quante carte ha ogni tipo nello Spellbook.
                FlowLayout(horizontalSpacing: 24, verticalSpacing: 6) {
                    ForEach(stats.typeCounts, id: \.type) { type, count in
                        HStack(spacing: 6) {
                            Circle().fill(Self.typeColor(type)).frame(width: 8, height: 8)
                            Text(type)
                            Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                .padding(.top, 4)
            }
            section("Atlas") {
                AtlasCompositionView(
                    atlas: AtlasComposition(deck: deck, catalog: model.catalog),
                    textSites: ThresholdOdds.textSites(in: deck, catalog: model.catalog).map(\.name))
            }
            section("Probabilità di soglia") {
                ThresholdOddsView(deck: deck, catalog: model.catalog)
            }
            if let merlin = MerlinIndex(
                deck: deck, catalog: model.catalog, sharePercent: merlinShare, sites: merlinSites) {
                section("Indice di Merlino") {
                    MerlinIndexView(index: merlin, share: $merlinShare, sites: $merlinSites)
                }
            }
            if let courts = CourtIndex(deck: deck, catalog: model.catalog) {
                section("Indice delle corti") { CourtIndexView(index: courts) }
            }
        }
    }

    /// Distanza dal bordo di un riquadro al suo contenuto: i titoli partono alla stessa altezza.
    private static let titleInset: CGFloat = 13

    private static func costLabel(_ cost: Int) -> String { cost == 7 ? "7+" : "\(cost)" }

    /// Colori dei tipi: niente verde, arancio e rosso, che nella pagina sono i colori dei giudizi.
    private static func typeColor(_ type: String) -> Color {
        switch type {
        case "Minion": .blue
        case "Magic": .purple
        case "Aura": .teal
        case "Artifact": .gray
        default: .brown
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // Il titolo sta fuori dal riquadro, allineato a ciò che il riquadro contiene.
            Text(title).font(.headline).padding(.leading, Self.titleInset)
            GroupBox {
                VStack(alignment: .leading, spacing: 6) { content() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
        }
    }
}

/// Per elemento: carte dello Spellbook che lo chiedono, soglia massima e soglia data dai siti.
struct ElementTableView: View {
    let stats: DeckStats

    var body: some View {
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
}

/// La composizione dell'Atlas: per elemento i siti che lo danno e, in quota, la soglia chiesta e quella data; sotto, i
/// siti che danno più elementi o nessuno. I calcoli sono in `AtlasComposition`.
private struct AtlasCompositionView: View {
    let atlas: AtlasComposition
    let textSites: [String]

    var body: some View {
        if atlas.total == 0 {
            Text("L'Atlas è vuoto.").foregroundStyle(.secondary)
        } else {
            Grid(alignment: .trailing, horizontalSpacing: 20, verticalSpacing: 6) {
                GridRow {
                    Text(atlas.total == 1 ? "1 sito" : "\(atlas.total) siti").gridColumnAlignment(.leading)
                    Text("Siti")
                    Text("Dell'Atlas")
                    Text("Soglia chiesta")
                    Text("Soglia data")
                    Text("").gridColumnAlignment(.leading)
                }
                .font(.caption).foregroundStyle(.secondary)
                ForEach(atlas.rows, id: \.element) { row in
                    GridRow {
                        Label {
                            Text(row.element.label)
                        } icon: {
                            row.element.icon.foregroundStyle(row.element.color)
                        }
                        .fixedSize()
                        Text("\(row.sites)")
                        Text(Self.percent(atlas.share(row.sites))).foregroundStyle(.secondary)
                        Text(Self.percent(row.askedShare))
                        Text(Self.percent(row.givenShare))
                        // Il posto resta anche senza segno, così le colonne non si spostano.
                        Label("Pochi siti", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange).fixedSize()
                            .opacity(row.isShort ? 1 : 0)
                            .accessibilityHidden(!row.isShort)
                    }
                    .monospacedDigit()
                }
                Divider()
                count("Più di un elemento", atlas.multiple)
                count("Nessuna soglia", atlas.none)
                if atlas.fromText > 0 { count("Soglia dal testo", atlas.fromText) }
            }
            Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func count(_ title: String, _ sites: Int) -> some View {
        GridRow {
            Text(title).fixedSize()
            Text("\(sites)")
            Text(Self.percent(atlas.share(sites))).foregroundStyle(.secondary)
        }
        .monospacedDigit()
    }

    private var note: String {
        "Soglia chiesta dallo Spellbook e data dai siti, in quota fra gli elementi. «Pochi siti»: la quota data è almeno "
            + "10 punti sotto a quella chiesta, o nessun sito dà l'elemento."
            + (textSites.isEmpty ? "" : " Dal testo, fuori dalle quote: \(textSites.joined(separator: ", ")).")
    }

    private static func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }
}

/// Lo schema comune degli indici: disegno, voto su 100 con il giudizio, barra, righe di dettaglio e nota.
private struct IndexCard<Icon: View, Rows: View>: View {
    let score: Int
    let label: String
    let mark: IndexMark
    let note: String
    @ViewBuilder let icon: Icon
    @ViewBuilder let rows: Rows

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Stesso riquadro per tutti i disegni, così i testi accanto partono allineati.
            icon.frame(width: 96, height: 96, alignment: .top)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(score)").font(.title.bold()).monospacedDigit()
                    Text("su 100").foregroundStyle(.secondary)
                    Spacer()
                    Label(label, systemImage: mark.symbol)
                        .font(.headline)
                        .foregroundStyle(mark.color)
                }
                ProgressView(value: Double(score), total: 100).tint(mark.color)
                rows
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Simbolo e colore di un giudizio, uguali in tutti gli indici.
private enum IndexMark {
    case good, borderline, bad

    var symbol: String {
        switch self {
        case .good: "checkmark.circle.fill"
        case .borderline: "exclamationmark.circle.fill"
        case .bad: "xmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .good: .green
        case .borderline: .orange
        case .bad: .red
        }
    }
}

/// Una riga di dettaglio di un indice: simbolo, voce, valore, spiegazione breve e l'eventuale comando.
private struct IndexRow<Accessory: View>: View {
    let symbol: String
    let tint: Color
    var symbolLabel = ""
    let title: String
    let value: String
    let detail: String
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: symbol).foregroundStyle(tint)
                .accessibilityLabel(symbolLabel)
                .accessibilityHidden(symbolLabel.isEmpty)
                .frame(width: 16)
            Text(title)
            Spacer()
            Text(value).monospacedDigit()
            // Larghezze fisse: valori e spiegazioni stanno in colonna in tutti gli indici.
            Text(detail).font(.caption).foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
            ZStack { accessory }.frame(width: 16)
        }
    }
}

/// L'indice di Merlino: il voto e le due condizioni da cui viene. Il calcolo è in `MerlinIndex`.
private struct MerlinIndexView: View {
    let index: MerlinIndex
    /// La soglia delle magic per «Giocabile», in percentuale.
    @Binding var share: Int
    /// I siti in gioco con cui si fanno i conti.
    @Binding var sites: Int

    var body: some View {
        IndexCard(score: index.score, label: index.verdict.label, mark: mark(index.verdict), note: note) {
            MerlinIcon()
        } rows: {
            condition(
                "Lanciare Merlin (\(index.sites) siti in gioco)", value: index.access,
                verdict: index.accessVerdict, good: MerlinIndex.goodAccess) {
                    Stepper("Siti in gioco", value: $sites, in: MerlinIndex.siteCounts)
                        .labelsHidden()
                        .controlSize(.mini)
                        .help("Siti in gioco con cui si calcola l'indice")
                }
            condition(
                "La prossima magia è una magic lanciabile", value: index.share,
                verdict: index.shareVerdict, good: index.goodShare) {
                    Stepper(
                        "Soglia delle magic per «Giocabile»", value: $share,
                        in: MerlinIndex.sharePercents, step: MerlinIndex.shareStep)
                        .labelsHidden()
                        .controlSize(.mini)
                        .help("Soglia delle magic per «Giocabile»")
                }
        }
    }

    private var note: String {
        "Magic nello Spellbook: \(index.magics) su \(index.spells)"
            + (index.inDeck ? " (Merlin escluso). " : ". Merlin non è nel mazzo: la stima è per se lo aggiungi. ")
            + "Vale la condizione più debole. Senza mulligan."
    }

    private func condition(
        _ title: String, value: Double, verdict: MerlinIndex.Verdict, good: Double,
        @ViewBuilder accessory: () -> some View
    ) -> some View {
        IndexRow(
            symbol: mark(verdict).symbol, tint: mark(verdict).color, symbolLabel: verdict.label, title: title,
            value: value.formatted(.percent.precision(.fractionLength(0))),
            detail: "bene da \(good.formatted(.percent))", accessory: accessory)
    }

    private func mark(_ verdict: MerlinIndex.Verdict) -> IndexMark {
        switch verdict {
        case .playable: .good
        case .borderline: .borderline
        case .unplayable: .bad
        }
    }
}

/// L'indice delle corti: il voto, le Unique ed Elite dello Spellbook e la tassa media. Il calcolo è in `CourtIndex`.
private struct CourtIndexView: View {
    let index: CourtIndex

    var body: some View {
        IndexCard(score: index.score, label: index.verdict.label, mark: mark, note: note) {
            CourtIcon()
        } rows: {
            // Il simbolo è la tassa di ogni carta: 2 per le Unique, 1 per le Elite.
            IndexRow(
                symbol: "2.circle.fill", tint: .secondary, title: "Unique nello Spellbook",
                value: "\(index.uniques)", detail: "+2 ciascuna") {}
            IndexRow(
                symbol: "1.circle.fill", tint: .secondary, title: "Elite nello Spellbook",
                value: "\(index.elites)", detail: "+1 ciascuna") {}
        }
    }

    private var note: String {
        "In media \(index.tax.formatted(.number.precision(.fractionLength(2)))) in più per magia: "
            + "mana con Court of Equity, vite con Mobbed Court. Contano le \(index.spells) carte dello Spellbook."
    }

    private var mark: IndexMark {
        switch index.verdict {
        case .sustainable: .good
        case .borderline: .borderline
        case .unsustainable: .bad
        }
    }
}
