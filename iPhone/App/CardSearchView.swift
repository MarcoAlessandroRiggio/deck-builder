import DeckCore
import SwiftUI

/// Cerca nel catalogo e aggiunge le carte al mazzo, alla Collection o al Maybeboard.
struct CardSearchView: View {
    let deckID: UUID
    @Environment(PhoneModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @Environment(\.dismiss) private var dismiss
    @State private var filter = CardFilter()
    @State private var destination = Destination.deck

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
        NavigationStack {
            let results = model.catalog.search(filter)
            let deck = model.library.deck(deckID)
            VStack(spacing: 0) {
                Picker("Aggiungi a", selection: $destination) {
                    ForEach(Destination.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding([.horizontal, .top])
                elementBar
                List(results) { card in
                    row(card, deck: deck)
                }
                .listStyle(.plain)
                .overlay {
                    if results.isEmpty {
                        ContentUnavailableView.search(text: filter.text)
                    }
                }
            }
            .navigationTitle("Aggiungi carte")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $filter.text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Cerca carta, testo, sottotipo")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fine") { dismiss() } }
                ToolbarItem(placement: .secondaryAction) { filterMenu }
            }
        }
    }

    private var elementBar: some View {
        HStack(spacing: 8) {
            ForEach(Element.allCases) { element in
                Toggle(isOn: Binding(
                    get: { filter.elements.contains(element) },
                    set: { if $0 { filter.elements.insert(element) } else { filter.elements.remove(element) } })
                ) {
                    Image(systemName: element.symbol).foregroundStyle(element.color)
                }
                .toggleStyle(.button)
                .accessibilityLabel(element.label)
            }
            Spacer()
            Text("\(model.catalog.search(filter).count) carte").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private var filterMenu: some View {
        Menu("Filtri", systemImage: filter.type == nil && filter.rarity == nil && filter.cost == nil && filter.power == nil && filter.set == nil
            ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") {
            Picker("Tipo", selection: $filter.type) {
                Text("Tutti i tipi").tag(String?.none)
                ForEach(model.catalog.types, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            Picker("Rarità", selection: $filter.rarity) {
                Text("Tutte le rarità").tag(String?.none)
                ForEach(["Ordinary", "Exceptional", "Elite", "Unique"], id: \.self) { Text($0).tag(String?.some($0)) }
            }
            Picker("Costo", selection: $filter.cost) {
                Text("Qualsiasi costo").tag(Int?.none)
                ForEach(0..<8, id: \.self) { Text($0 == 7 ? "7+" : "\($0)").tag(Int?.some($0)) }
            }
            Picker("Forza", selection: $filter.power) {
                Text("Qualsiasi forza").tag(Int?.none)
                ForEach(0..<8, id: \.self) { Text($0 == 7 ? "Forza 7+" : "Forza \($0)").tag(Int?.some($0)) }
            }
            Picker("Set", selection: $filter.set) {
                Text("Tutti i set").tag(String?.none)
                ForEach(model.catalog.sets, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            Button("Azzera i filtri", role: .destructive) { filter = CardFilter() }
        }
    }

    private func row(_ card: Card, deck: Deck?) -> some View {
        let zone = destination.zone(for: card)
        let count = deck?.count(of: card.slug, in: zone) ?? 0
        let full = deck?.room(for: card, in: zone) == 0
        return HStack(spacing: 10) {
            CardImageView(card: card)
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(card.name).lineLimit(1)
                Text(card.typeline).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    Thresholds(card: card)
                    CostBadge(card: card)
                }
            }
            Spacer(minLength: 4)
            CopiesControl(
                name: card.name, count: count, canAdd: !full, canRemove: count > 0,
                add: { adjust(card, zone: zone, by: 1) }, remove: { adjust(card, zone: zone, by: -1) })
        }
    }

    private func adjust(_ card: Card, zone: Zone, by delta: Int) {
        model.library.update(deckID, undo: undoManager) { $0.searchAdjust(card, in: zone, by: delta) }
    }
}
