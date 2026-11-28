import DeckCore
import SwiftUI

struct CatalogPane: View {
    let deck: Deck
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @State private var filter = CardFilter()
    @State private var selected: String?
    @FocusState private var searching: Bool

    var body: some View {
        let results = model.catalog.search(filter)
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                TextField("Cerca carta, testo, sottotipo", text: $filter.text)
                    .textFieldStyle(.roundedBorder)
                    .focused($searching)
                    // Invio aggiunge il risultato migliore, per inserire le carte da tastiera.
                    .onSubmit {
                        if let card = best(in: results) { add(card) }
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
                    Spacer()
                    filterMenu
                }
            }
            .padding(8)
            Divider()
            List(results, selection: $selected) { card in
                HStack(spacing: 6) {
                    CardRow(card: card, name: card.name)
                    Spacer(minLength: 4)
                    let copies = deck.count(of: card.slug)
                    if copies > 0 {
                        Text("\(copies)×").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Button("Aggiungi \(card.name)", systemImage: "plus.circle") { add(card) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
                .previewOnHover(card.slug)
            }
            .contextMenu(forSelectionType: String.self) { slugs in
                if let slug = slugs.first, let card = model.catalog[slug] {
                    ForEach(Zone.allowed(for: card)) { zone in
                        Button("Aggiungi a \(zone.label)") { add(card, to: zone) }
                    }
                }
            } primaryAction: { slugs in
                if let slug = slugs.first, let card = model.catalog[slug] { add(card) }
            }
            .onChange(of: selected) { if let selected { model.previewSlug = selected } }
            Divider()
            Text("\(results.count) carte").font(.caption).foregroundStyle(.secondary).padding(4)
        }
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

    private func add(_ card: Card, to zone: Zone? = nil) {
        model.previewSlug = card.slug
        model.update(deck.id, undo: undoManager) { $0.add(card, to: zone) }
    }
}
