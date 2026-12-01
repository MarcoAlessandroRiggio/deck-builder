import DeckCore
import SwiftUI

struct DeckListPane: View {
    let deck: Deck
    let grouping: Grouping
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @State private var selected: Set<String> = []
    @State private var tagTargets: [String] = []
    @State private var askingTag = false
    @State private var renamingTag: String?
    @State private var tagName = ""

    var body: some View {
        // Prima colonna Avatar e Spellbook; seconda Atlas, Collection e Maybeboard, sempre presenti.
        let main = deck.sections(by: grouping, catalog: model.catalog).main
        let sideGrouping = grouping == .tag ? .zone : grouping
        let side = [Zone.atlas, .collection, .maybeboard].map { zone in
            (zone: zone, groups: deck.groups(in: [zone], by: sideGrouping, catalog: model.catalog))
        }
        let items = (main + side.flatMap(\.groups)).flatMap(\.items)

        Group {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("Mazzo vuoto", systemImage: "rectangle.stack.badge.plus")
                } description: {
                    Text("Aggiungi le prime carte.")
                } actions: {
                    Button("Aggiungi carte") { model.sheet = .addCards }.buttonStyle(.borderedProminent)
                }
            } else {
                HSplitView {
                    column(main, all: items, empty: "Trascina qui le carte dello Spellbook")
                        .zoneDrop(.spellbook, deck: deck)
                        .frame(minWidth: 240, maxWidth: .infinity, maxHeight: .infinity)
                    sideColumn(side, all: items)
                        .frame(minWidth: 240, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        // La selezione blocca l'anteprima; senza selezione torna a seguire il mouse.
        .onChange(of: selected) {
            let slugs = items.filter { selected.contains($0.id) }.map(\.entry.card)
            if let pinned = model.pinnedSlug, slugs.contains(pinned) { return }
            model.pinnedSlug = slugs.first
        }
        // Sbloccando dall'ispettore si toglie anche l'evidenziazione.
        .onChange(of: model.pinnedSlug) {
            if model.pinnedSlug == nil, !selected.isEmpty { selected = [] }
        }
        // Righe sparite (rimosse, spostate o raggruppate diversamente) non restano selezionate.
        .onChange(of: items.map(\.id)) { _, ids in selected.formIntersection(ids) }
        .onExitCommand { selected = [] }
        .onDisappear { model.pinnedSlug = nil }
        .alert("Nuovo tag", isPresented: $askingTag) {
            TextField("Es. Rimozioni", text: $tagName)
            Button("Annulla", role: .cancel) {}
            Button("Aggiungi") {
                let tag = tagName.trimmingCharacters(in: .whitespaces)
                if !tag.isEmpty { change { $0.setTag(tag, on: tagTargets, enabled: true) } }
            }
        }
        .alert("Rinomina tag", isPresented: Binding(
            get: { renamingTag != nil }, set: { if !$0 { renamingTag = nil } })
        ) {
            TextField("Nome", text: $tagName)
            Button("Annulla", role: .cancel) {}
            Button("Rinomina") {
                if let old = renamingTag { change { $0.renameTag(old, to: tagName) } }
            }
        }
    }

    /// La selezione è condivisa: i menu agiscono sulle righe scelte in qualunque colonna.
    private func column(
        _ groups: [DeckGroup], all items: [DeckGroup.Item], empty: String, zoneTitle: String? = nil
    ) -> some View {
        List(selection: $selected) {
            ForEach(groups) { group in
                // Nei riquadri di zona il titolo c'è già: non va ripetuto.
                if group.title == zoneTitle {
                    ForEach(group.items) { item in
                        row(item).tag(item.id)
                    }
                } else {
                    Section {
                        ForEach(group.items) { item in
                            row(item).tag(item.id)
                        }
                    } header: {
                        header(group)
                    }
                }
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            menu(for: items.filter { ids.contains($0.id) })
        }
        .onDeleteCommand { remove(items.filter { selected.contains($0.id) }.map(\.entry)) }
        .overlay {
            if groups.isEmpty { Text(empty).foregroundStyle(.secondary).allowsHitTesting(false) }
        }
    }

    /// La seconda colonna: le altezze seguono il contenuto, con la precedenza ad Atlas e Collection.
    private func sideColumn(
        _ side: [(zone: Zone, groups: [DeckGroup])], all items: [DeckGroup.Item]
    ) -> some View {
        GeometryReader { geometry in
            let heights = ZoneHeights.share(
                geometry.size.height - 2,  // le due linee di separazione
                atlas: wantedHeight(.atlas, side[0].groups),
                collection: wantedHeight(.collection, side[1].groups),
                minimum: 90)
            VStack(spacing: 0) {
                zoneArea(.atlas, side[0].groups, all: items).frame(height: heights.atlas)
                Divider()
                zoneArea(.collection, side[1].groups, all: items).frame(height: heights.collection)
                Divider()
                zoneArea(.maybeboard, side[2].groups, all: items).frame(height: heights.maybeboard)
            }
        }
    }

    /// Altezza che serve a un riquadro per mostrare tutto senza scorrere.
    private func wantedHeight(_ zone: Zone, _ groups: [DeckGroup]) -> Double {
        let rows = groups.reduce(0) { $0 + $1.items.count }
        let sections = groups.filter { $0.title != zone.label }.count
        return Double(34 + 20 + 26 * rows + 28 * sections)
    }

    /// Un riquadro della seconda colonna: resta visibile anche vuoto, per potervi trascinare.
    private func zoneArea(_ zone: Zone, _ groups: [DeckGroup], all items: [DeckGroup.Item]) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(zone.label).font(.headline)
                Text(zone == .collection
                    ? "\(deck.total(in: zone))/\(DeckRules.maximumCollection)" : "\(deck.total(in: zone))")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            Divider()
            column(groups, all: items, empty: "Trascina qui", zoneTitle: zone.label)
        }
        .frame(maxWidth: .infinity)
        .zoneDrop(zone, deck: deck)
    }

    @ViewBuilder
    private func header(_ group: DeckGroup) -> some View {
        let label = HStack {
            Text(group.title)
            Text("\(group.count)").foregroundStyle(.secondary).monospacedDigit()
            Spacer()
        }
        .contentShape(.rect)

        if grouping == .tag, deck.tags.contains(group.title),
            group.items.allSatisfy({ $0.entry.zone == .spellbook }) {
            label
                // Trascinando una carta sull'intestazione le si assegna il tag.
                .dropDestination(for: String.self) { ids, _ in
                    let slugs = deck.entries.filter { ids.contains($0.id) }.map(\.card)
                    change { $0.setTag(group.title, on: slugs, enabled: true) }
                    return !slugs.isEmpty
                }
                .contextMenu {
                    Button("Rinomina tag…") {
                        tagName = group.title
                        renamingTag = group.title
                    }
                    Button("Elimina tag", role: .destructive) { change { $0.deleteTag(group.title) } }
                }
        } else {
            label
        }
    }

    private func row(_ item: DeckGroup.Item) -> some View {
        // Al limite di copie per rarità la freccia in su si spegne.
        let full = item.card.map { deck.room(for: $0, in: item.entry.zone) == 0 } ?? false
        let increment = { change { $0.adjust(item.entry.card, in: item.entry.zone, by: 1) } }

        return HStack(spacing: 8) {
            Text("\(item.entry.count)").monospacedDigit().frame(width: 20, alignment: .trailing)
            Stepper(
                "Copie di \(item.name)", onIncrement: full ? nil : increment,
                onDecrement: { change { $0.adjust(item.entry.card, in: item.entry.zone, by: -1) } })
            .labelsHidden()
            .controlSize(.small)
            .disabled(item.entry.zone == .avatar)
            if let card = item.card {
                Text(card.name).lineLimit(1)
            } else {
                Label(item.name, systemImage: "questionmark.diamond")
            }
            if grouping != .tag || item.entry.zone != .spellbook {
                ForEach(deck.cardTags[item.entry.card] ?? [], id: \.self) { tag in
                    Text(tag)
                        .font(.caption2)
                        .lineLimit(1)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: .capsule)
                }
            }
            Spacer(minLength: 4)
            if let card = item.card {
                Thresholds(card: card)
                CostBadge(card: card)
            }
        }
        .previewOnHover(item.entry.card)
        // itemProvider, e non draggable: sulle righe di una List non ostacola la selezione col clic.
        .itemProvider {
            model.draggingEntry = item.entry.id
            return NSItemProvider(object: item.entry.id as NSString)
        }
    }

    @ViewBuilder
    private func menu(for items: [DeckGroup.Item]) -> some View {
        if !items.isEmpty {
            let slugs = Array(Set(items.map(\.entry.card)))
            Menu("Tag") {
                ForEach(allTags, id: \.self) { tag in
                    let tagged = slugs.allSatisfy { deck.cardTags[$0]?.contains(tag) == true }
                    Toggle(tag, isOn: Binding(
                        get: { tagged },
                        set: { on in change { $0.setTag(tag, on: slugs, enabled: on) } }))
                }
                if !allTags.isEmpty { Divider() }
                Button("Nuovo tag…") {
                    tagTargets = slugs
                    tagName = ""
                    askingTag = true
                }
            }
            Menu("Sposta in") {
                ForEach(Zone.allCases) { zone in
                    if items.allSatisfy({ $0.card.map { Zone.allowed(for: $0).contains(zone) } == true }) {
                        Button(zone.label) { change { deck in items.forEach { deck.move($0.entry, to: zone, catalog: model.catalog) } } }
                    }
                }
            }
            Divider()
            Button("Rimuovi dal mazzo", role: .destructive) { remove(items.map(\.entry)) }
        }
    }

    /// Prima i tag del mazzo, poi quelli già usati altrove, per riusarli.
    private var allTags: [String] {
        let others = Set(model.decks.flatMap(\.tags)).subtracting(deck.tags)
        return deck.tags + others.sorted()
    }

    private func remove(_ entries: [DeckEntry]) {
        let ids = Set(entries.map(\.id))
        change { $0.entries.removeAll { ids.contains($0.id) } }
        selected = []
    }

    private func change(_ body: (inout Deck) -> Void) {
        model.update(deck.id, undo: undoManager, body)
    }
}
