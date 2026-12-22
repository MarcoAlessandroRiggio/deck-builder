import DeckCore
import SwiftUI

/// Cerca una carta nel catalogo per vederne i prezzi.
struct PricesView: View {
    @Environment(PhoneModel.self) private var model
    @State private var filter = CardFilter()
    #if DEBUG
    @State private var opened: Card?
    #endif

    var body: some View {
        let results = model.catalog.search(filter)
        List(results) { card in
            NavigationLink {
                CardPricesView(card: card)
            } label: {
                HStack(spacing: 10) {
                    CardImageView(card: card)
                        .frame(width: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(card.name).lineLimit(1)
                        Text(card.typeline).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if results.isEmpty {
                ContentUnavailableView.search(text: filter.text)
            }
        }
        .navigationTitle("Prezzi")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $filter.text, placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Cerca carta, testo, sottotipo")
        #if DEBUG
        // Solo per provare: PHONE_PRICES=<slug> apre i prezzi di quella carta.
        .navigationDestination(item: $opened) { CardPricesView(card: $0) }
        .task(id: model.catalog.cards.count) { opened = ProcessInfo.processInfo.environment["PHONE_PRICES"].flatMap { model.catalog[$0] } }
        #endif
    }
}

/// I prezzi di una carta, un'edizione e una finitura per volta. Ogni fonte si chiede per conto suo: se una non risponde, le altre
/// si vedono comunque.
struct CardPricesView: View {
    let card: Card
    @Environment(PhoneModel.self) private var model
    @State private var results: [PriceSource: PriceResult] = [:]
    @State private var loading: Set<PriceSource> = []
    @State private var wantsFoil = false
    /// Nil finché la persona non sceglie: si mostra l'edizione più economica.
    @State private var wantsSet: String?

    var body: some View {
        let all = PriceSource.allCases.flatMap { results[$0]?.entry?.quotes ?? [] }
        let choice = EditionChoice(all, wantsSet: wantsSet, wantsFoil: wantsFoil)
        List {
            Section {
                CardImageView(card: card, size: .full)
                    .frame(maxWidth: 220)
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            if let set = choice.set {
                Section {
                    if choice.sets.count > 1 {
                        Picker("Edizione", selection: Binding(get: { set }, set: { wantsSet = $0 })) {
                            ForEach(choice.sets, id: \.self) { Text($0) }
                        }
                    } else {
                        LabeledContent("Edizione", value: set)
                    }
                    Toggle("Foil", isOn: Binding(get: { choice.foil }, set: { wantsFoil = $0 }))
                        .disabled(!choice.canToggle)
                }
                Section {
                    ForEach(PriceSource.allCases) { source in
                        let quotes = choice.quotes.filter { $0.source == source }
                        ForEach(quotes) { row($0) }
                        // La fonte ha risposto ma non ha questa edizione: si dice, invece di farla sparire.
                        if quotes.isEmpty, !loading.contains(source), results[source]?.entry != nil {
                            LabeledContent(source.label, value: "non disponibile")
                        }
                    }
                }
            }
            Section("Fonti") {
                ForEach(PriceSource.allCases) { status($0) }
            }
        }
        .navigationTitle(card.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Aggiorna", systemImage: "arrow.clockwise") { Task { await load(force: true) } }
                .disabled(!loading.isEmpty)
        }
        .refreshable { await load(force: true) }
        .task { await load(force: false) }
    }

    /// Com'è andata con una fonte, il link per cercare sul suo sito e che cosa sono i suoi numeri.
    private func status(_ source: PriceSource) -> some View {
        let result = results[source]
        return VStack(alignment: .leading, spacing: 6) {
            // CardTrader non ha un indirizzo di ricerca da aprire: si va alla pagina del gioco.
            Link(source == .cardTrader ? "Apri CardTrader" : "Cerca su \(source.label)", destination: source.searchPage(for: card))
            if source == .cardTrader, let reason = model.cardTraderUnavailable {
                Text(reason).font(.caption).foregroundStyle(.secondary)
            }
            if loading.contains(source) {
                ProgressView("Chiedo i prezzi…").font(.caption)
            } else {
                if let error = result?.error {
                    Label(error, systemImage: "exclamationmark.triangle").font(.caption)
                } else if result?.entry?.quotes.isEmpty == true {
                    Text("Nessun prezzo trovato per questa carta.").font(.caption)
                }
                if let entry = result?.entry {
                    Text(note(source, entry)).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func note(_ source: PriceSource, _ entry: PriceCache.Entry) -> String {
        let date = (entry.quotes.first?.asOf ?? entry.date).formatted(date: .numeric, time: .shortened)
        return switch source {
        case .trollsOfTheRealm:
            "Prezzi di vendita del negozio, spedizione esclusa; singole Near Mint se non indicato. Letti il \(date)."
        case .cardmarket:
            "Valori di mercato, non singole offerte: il minimo vale per qualsiasi lingua e condizione. Listino del \(date)."
        case .cardTrader:
            "Offerte meno care dei venditori, spedizione esclusa; gradate e lotti non compaiono. Lette il \(date)."
        }
    }

    @ViewBuilder private func row(_ quote: PriceQuote) -> some View {
        let content = HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(quote.source.label)
                Text(detail(quote)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Text(quote.amount.map { price($0, quote) } ?? "—")
                .monospacedDigit()
                .foregroundStyle(quote.available ? .primary : .secondary)
        }
        if let url = quote.url {
            Link(destination: url) { content }.tint(.primary)
        } else {
            content
        }
    }

    private func price(_ amount: Decimal, _ quote: PriceQuote) -> String {
        amount.formatted(.currency(code: quote.currency))
    }

    private func detail(_ quote: PriceQuote) -> String {
        guard let label = quote.valueLabel else {
            return [quote.note, quote.available ? nil : "Esaurita", quote.title].compactMap { $0 }
                .joined(separator: " · ")
        }
        return [
            label, quote.low.map { "minimo \(price($0, quote))" },
            quote.average30.map { "media 30 gg \(price($0, quote))" },
        ].compactMap { $0 }.joined(separator: " · ")
    }

    private func load(force: Bool) async {
        await withTaskGroup { group in
            for source in PriceSource.allCases {
                group.addTask { await load(source, force: force) }
            }
        }
    }

    private func load(_ source: PriceSource, force: Bool) async {
        guard !loading.contains(source) else { return }
        loading.insert(source)
        defer { loading.remove(source) }
        let trader = model.cardTrader()
        // Senza server o accesso CardTrader non si chiede, e non si mostra ciò che era rimasto salvato.
        if source == .cardTrader, trader == nil {
            results[source] = nil
            return
        }
        let card = card
        let market = Cardmarket(folder: model.cardmarketFolder)
        results[source] = await PriceResult.load(source, slug: card.slug, cache: model.prices, force: force) {
            switch source {
            case .trollsOfTheRealm: try await TrollsOfTheRealm().quotes(for: card)
            case .cardmarket: try await market.quotes(for: card)
            case .cardTrader: try await trader?.quotes(for: card) ?? []
            }
        }
    }
}
