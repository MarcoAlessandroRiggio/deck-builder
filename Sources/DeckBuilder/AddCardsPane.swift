import DeckCore
import SwiftUI

/// Aggiunta di carte dentro la finestra del mazzo: ricerca e anteprime a sinistra, il mazzo a destra
/// (`DeckSidePane`), così si vede sempre cosa c'è già.
struct AddCardsPane: View {
    let deckID: UUID
    /// Quello della finestra principale.
    let undo: UndoManager?
    @Environment(AppModel.self) private var model
    @State private var filter = CardFilter()
    @State private var destination = Destination.deck
    @FocusState private var searching: Bool

    enum Destination: String, CaseIterable, Identifiable {
        case deck = "Mazzo", collection = "Collection", maybeboard = "Maybeboard"
        var id: String { rawValue }

        func zone(for card: Card) -> Zone {
            switch self {
            case .deck: Zone.natural(for: card)
            case .collection: .collection
            case .maybeboard: .maybeboard
            }
        }
    }

    var body: some View {
        let results = model.catalog.search(filter)

        VStack(spacing: 0) {
            header(results)
            Divider()
            if results.isEmpty {
                ContentUnavailableView.search(text: filter.text)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    // Quante colonne stanno: la larghezza dipende dalla finestra.
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 16)], spacing: 20) {
                        ForEach(results) { card in cell(card) }
                    }
                    .padding(16)
                }
                // Cambiando ricerca si riparte dall'alto.
                .id(filter.text)
            }
            Divider()
            footer(count: results.count)
        }
        .onAppear { searching = true }
    }

    private func header(_ results: [Card]) -> some View {
        VStack(spacing: 10) {
            TextField("Cerca carta, testo, sottotipo", text: $filter.text)
                .accessibilityLabel("Cerca carta")
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .focused($searching)
                // Invio aggiunge il risultato migliore, per inserire le carte da tastiera.
                .onSubmit {
                    if let card = CardCatalog.best(in: results, for: filter.text) { adjust(card, by: 1) }
                    searching = true
                }
            HStack(spacing: 4) {
                ForEach(Element.allCases) { element in
                    Toggle(isOn: Binding(
                        get: { filter.elements.contains(element) },
                        set: { on in
                            if on { filter.elements.insert(element) } else { filter.elements.remove(element) }
                        })
                    ) {
                        element.icon.foregroundStyle(element.color).frame(width: 18)
                    }
                    .toggleStyle(.button)
                    .help(element.label)
                    .accessibilityLabel(element.label)
                }
                filterMenu
                Spacer()
                Picker("Aggiungi a", selection: $destination) {
                    ForEach(Destination.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
        .padding(16)
    }

    private func cell(_ card: Card) -> some View {
        let zone = destination.zone(for: card)
        let copies = model.deck(deckID)?.count(of: card.slug, in: zone) ?? 0
        let full = model.deck(deckID)?.room(for: card, in: zone) == 0
        let limit = DeckRules.copyLimit(for: card).map { "Massimo \($0) per le carte \(card.rarity ?? "")" } ?? ""

        return VStack(spacing: 8) {
            CardImage(card: card, maxPixels: 420)
                // Altezza fissa: i siti sono orizzontali e i bottoni devono restare allineati.
                .frame(height: 220)
                .help(card.name)
            Text(card.name).font(.callout).lineLimit(1)
            if copies == 0, full {
                // Le copie consentite sono già in un'altra zona.
                Button("Limite raggiunto") {}
                    .disabled(true)
                    .help(limit)
            } else if copies == 0 {
                Button("Aggiungi", systemImage: "plus") { adjust(card, by: 1) }
                    .accessibilityLabel("Aggiungi \(card.name)")
            } else if zone == .avatar {
                Label("Avatar scelto", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                HStack(spacing: 10) {
                    Button("Togli una copia di \(card.name)", systemImage: "minus") { adjust(card, by: -1) }
                    Text("\(copies)").font(.headline).monospacedDigit().frame(minWidth: 22)
                    Button("Aggiungi una copia di \(card.name)", systemImage: "plus") { adjust(card, by: 1) }
                        .disabled(full)
                        .help(full ? limit : "")
                }
                .labelStyle(.iconOnly)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func footer(count: Int) -> some View {
        HStack {
            Text("\(count) carte").foregroundStyle(.secondary)
            Spacer()
        }
        .padding(12)
    }

    private var filterMenu: some View {
        Menu {
            Picker("Tipo", selection: $filter.type) {
                Text("Tutti").tag(String?.none)
                ForEach(model.catalog.types, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            Picker("Rarità", selection: $filter.rarity) {
                Text("Tutte").tag(String?.none)
                ForEach(["Ordinary", "Exceptional", "Elite", "Unique"], id: \.self) { Text($0).tag(String?.some($0)) }
            }
            Picker("Costo", selection: $filter.cost) {
                Text("Tutti").tag(Int?.none)
                ForEach(0..<8, id: \.self) { Text($0 == 7 ? "7+" : "\($0)").tag(Int?.some($0)) }
            }
            Picker("Forza", selection: $filter.power) {
                Text("Tutte").tag(Int?.none)
                ForEach(0..<8, id: \.self) { Text($0 == 7 ? "7+" : "\($0)").tag(Int?.some($0)) }
            }
            Picker("Set", selection: $filter.set) {
                Text("Tutti").tag(String?.none)
                ForEach(model.catalog.sets, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            Divider()
            Button("Azzera filtri") { filter = CardFilter() }
        } label: {
            Image(systemName: filter.type == nil && filter.rarity == nil && filter.cost == nil && filter.power == nil && filter.set == nil
                ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Filtri")
    }

    private func adjust(_ card: Card, by delta: Int) {
        let zone = destination.zone(for: card)
        model.hoverSlug = card.slug
        let before = model.deck(deckID)?.count(of: card.slug, in: zone) ?? 0
        model.update(deckID, undo: undo) { deck in
            // Vale anche per l'Invio dalla ricerca.
            deck.searchAdjust(card, in: zone, by: delta)
        }
        // Si evidenzia solo se la copia è entrata davvero (il limite può impedirlo).
        if delta > 0, (model.deck(deckID)?.count(of: card.slug, in: zone) ?? 0) > before {
            model.lastAdded = DeckEntry(card: card.slug, zone: zone, count: 1).id
            model.additions += 1
        }
    }
}

/// Il mazzo in forma compatta, a destra della ricerca: zone, totali e copie con − / +.
struct DeckSidePane: View {
    let deckID: UUID
    let undo: UndoManager?
    @Environment(AppModel.self) private var model

    private static let zones: [Zone] = [.avatar, .spellbook, .atlas, .collection, .maybeboard]

    var body: some View {
        if let deck = model.deck(deckID) {
            ScrollViewReader { proxy in
                List {
                    ForEach(Self.zones) { zone in
                        let groups = deck.groups(in: [zone], by: .zone, catalog: model.catalog)
                        let items = groups.flatMap(\.items)
                        if zone != .avatar || !items.isEmpty {
                            Section {
                                ForEach(items) { item in row(item, deck: deck) }
                                if items.isEmpty {
                                    Text("Vuoto").foregroundStyle(.secondary)
                                }
                            } header: {
                                HStack {
                                    Text(zone.label)
                                    Spacer()
                                    Text(zone == .collection
                                        ? "\(deck.total(in: zone))/\(DeckRules.maximumCollection)"
                                        : "\(deck.total(in: zone))")
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                }
                .onChange(of: model.additions) {
                    if let id = model.lastAdded { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                }
            }
            .accessibilityLabel("Carte del mazzo")
        }
    }

    private func row(_ item: DeckGroup.Item, deck: Deck) -> some View {
        let entry = item.entry
        let full = item.card.map { deck.room(for: $0, in: entry.zone) == 0 } ?? false
        let latest = model.lastAdded == entry.id
        return HStack(spacing: 6) {
            Text("\(entry.count)").monospacedDigit().frame(width: 18, alignment: .trailing)
            Text(item.name).lineLimit(1)
            Spacer(minLength: 4)
            if entry.zone != .avatar {
                Button("Togli una copia di \(item.name)", systemImage: "minus") { change(entry, by: -1) }
                Button("Aggiungi una copia di \(item.name)", systemImage: "plus") { change(entry, by: 1) }
                    .disabled(full)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .listRowBackground(latest ? Color.green.opacity(0.18) : nil)
        .id(entry.id)
        .accessibilityElement(children: .contain)
    }

    private func change(_ entry: DeckEntry, by delta: Int) {
        model.update(deckID, undo: undo) { $0.adjust(entry.card, in: entry.zone, by: delta) }
        if delta > 0 {
            model.lastAdded = entry.id
            model.additions += 1
        }
    }
}
