import DeckCore
import SwiftUI

/// Popup per aggiungere carte: ricerca, anteprime e quantità sotto ogni carta.
struct CardSearchSheet: View {
    let deckID: UUID
    /// Quello della finestra principale, così ⌘Z annulla anche dopo la chiusura del popup.
    let undo: UndoManager?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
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
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 16)], spacing: 20) {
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
        .frame(width: 860, height: 640)
        .onAppear { searching = true }
    }

    private func header(_ results: [Card]) -> some View {
        VStack(spacing: 10) {
            TextField("Cerca carta, testo, sottotipo", text: $filter.text)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .focused($searching)
                // Invio aggiunge il risultato migliore, per inserire le carte da tastiera.
                .onSubmit {
                    if let card = best(in: results) { adjust(card, by: 1) }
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
                .frame(height: 250)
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
            if let deck = model.deck(deckID) {
                Text("Spellbook \(deck.total(in: .spellbook)) · Atlas \(deck.total(in: .atlas)) · Collection \(deck.total(in: .collection))")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            // Esc chiude; Invio resta alla ricerca.
            Button("Fine") { dismiss() }.keyboardShortcut(.cancelAction)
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
            Picker("Set", selection: $filter.set) {
                Text("Tutti").tag(String?.none)
                ForEach(model.catalog.sets, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            Divider()
            Button("Azzera filtri") { filter = CardFilter() }
        } label: {
            Image(systemName: filter.type == nil && filter.rarity == nil && filter.cost == nil && filter.set == nil
                ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Filtri")
    }

    /// Nome esatto, poi nome che inizia col testo, poi il primo risultato.
    private func best(in results: [Card]) -> Card? {
        let query = CardCatalog.normalize(filter.text)
        guard !query.isEmpty else { return nil }
        return results.first { CardCatalog.normalize($0.name) == query }
            ?? results.first { CardCatalog.normalize($0.name).hasPrefix(query) }
            ?? results.first
    }

    private func adjust(_ card: Card, by delta: Int) {
        let zone = destination.zone(for: card)
        model.hoverSlug = card.slug
        model.update(deckID, undo: undo) { deck in
            // Vale anche per l'Invio dalla ricerca.
            if delta > 0, deck.room(for: card, in: zone) == 0 { return }
            if delta > 0 { deck.add(card, to: zone) } else { deck.adjust(card.slug, in: zone, by: delta) }
        }
    }
}
