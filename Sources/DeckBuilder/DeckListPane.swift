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
    @AppStorage("collectionSplit") private var storedSplit = ""
    @State private var dragStart: Double?

    var body: some View {
        // Prima colonna Avatar e Spellbook; seconda Atlas, Collection e Maybeboard, sempre presenti.
        let main = deck.sections(by: grouping, catalog: model.catalog).main
        let sideGrouping = grouping == .tag ? .zone : grouping
        let side = [Zone.atlas, .collection, .maybeboard].map { zone in
            let groups = deck.groups(in: [zone], by: sideGrouping, catalog: model.catalog)
            return (zone: zone, groups: zone == .maybeboard ? DeckGroup.separatedByKind(groups) : groups)
        }
        let items = (main + side.flatMap(\.groups)).flatMap(\.items)

        Group {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("Mazzo vuoto", systemImage: "rectangle.stack.badge.plus")
                } description: {
                    Text("Aggiungi le prime carte.")
                } actions: {
                    Button("Aggiungi carte") { model.startAdding() }.buttonStyle(.borderedProminent)
                }
            } else {
                // Tre colonne: Spellbook, Atlas, e Collection sopra Maybeboard. Se lo Spellbook non sta
                // nella prima, le sezioni che avanzano passano in cima alla seconda, sopra l'Atlas.
                GeometryReader { geometry in
                    let height = geometry.size.height
                    let flow = main.flowed(capacity: height - 16)
                    HSplitView {
                        column(flow.first, all: items, empty: "Trascina qui le carte dello Spellbook")
                            .zoneDrop(.spellbook, deck: deck)
                            .frame(minWidth: 200, idealWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
                        atlasColumn(
                            spill: flow.rest, atlas: side[0].groups, all: items, height: height
                        )
                        .frame(minWidth: 200, idealWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
                        outsideColumn(Array(side.dropFirst()), all: items)
                            .frame(minWidth: 200, idealWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(width: geometry.size.width, height: height)
                }
            }
        }
        // La selezione blocca l'anteprima; senza selezione torna a seguire il mouse.
        .onChange(of: selected) {
            let slugs = items.filter { selected.contains($0.id) }.map(\.entry.card)
            model.pinnedSlug = Selection.pinned(current: model.pinnedSlug, selected: slugs)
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
            TextField("Es. Rimozioni", text: $tagName).accessibilityLabel("Nome del tag")
            Button("Annulla", role: .cancel) {}
            Button("Aggiungi") {
                let tag = tagName.trimmingCharacters(in: .whitespaces)
                if !tag.isEmpty { change { $0.setTag(tag, on: tagTargets, enabled: true) } }
            }
        }
        .alert("Rinomina tag", isPresented: Binding(
            get: { renamingTag != nil }, set: { if !$0 { renamingTag = nil } })
        ) {
            TextField("Nome", text: $tagName).accessibilityLabel("Nuovo nome del tag")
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
                        row(item, in: group).tag(item.id)
                    }
                } else {
                    Section {
                        ForEach(group.items) { item in
                            row(item, in: group).tag(item.id)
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

    /// La seconda colonna: l'Atlas e, sopra, le sezioni dello Spellbook che non stanno nella prima.
    private func atlasColumn(
        spill: [DeckGroup], atlas: [DeckGroup], all items: [DeckGroup.Item], height: Double
    ) -> some View {
        VStack(spacing: 0) {
            if !spill.isEmpty {
                // Se non c'è posto per tutti e due, lo spazio segue le dimensioni: l'Atlas non resta con le briciole.
                let wanted = spill.reduce(16) { $0 + ZoneHeights.sectionHeight(rows: $1.items.count) }
                let spillHeight = ZoneHeights.stack(
                    height, first: wanted, second: ZoneHeights.wanted(for: .atlas, groups: atlas), minimum: 140)
                column(spill, all: items, empty: "")
                    .zoneDrop(.spellbook, deck: deck)
                    .frame(height: spillHeight)
                Divider()
            }
            zoneArea(.atlas, atlas, all: items)
        }
    }

    private static let handleHeight: Double = 7

    /// La terza colonna: Collection sopra Maybeboard. Le altezze seguono il contenuto, con la precedenza
    /// alla Collection, finché non si trascina la linea in mezzo (doppio clic per tornare).
    private func outsideColumn(
        _ areas: [(zone: Zone, groups: [DeckGroup])], all items: [DeckGroup.Item]
    ) -> some View {
        GeometryReader { geometry in
            let available = geometry.size.height - Self.handleHeight
            let collection = collectionHeight(available, wanted: ZoneHeights.wanted(for: .collection, groups: areas[0].groups))
            VStack(spacing: 0) {
                zoneArea(.collection, areas[0].groups, all: items).frame(height: collection)
                handle(available: available, collection: collection)
                zoneArea(.maybeboard, areas[1].groups, all: items).frame(height: available - collection)
            }
        }
    }

    /// Posizione scelta a mano, come frazione dell'altezza (così segue la finestra); nil = automatica.
    private var manualSplit: Double? {
        ZoneHeights.manualSplit(storedSplit)
    }

    private func collectionHeight(_ available: Double, wanted: Double) -> Double {
        ZoneHeights.collectionHeight(available: available, wanted: wanted, split: manualSplit)
    }

    /// Linea di separazione che si trascina.
    private func handle(available: Double, collection: Double) -> some View {
        Divider()
            .frame(height: Self.handleHeight)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
            .pointerStyle(.rowResize)
            .help("Trascina per ridimensionare; doppio clic per l’altezza automatica")
            .onTapGesture(count: 2) { storedSplit = "" }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        // Il punto di partenza si fissa una volta: la maniglia si muove con il trascinamento.
                        let start = dragStart ?? collection
                        dragStart = start
                        let height = ZoneHeights.dragged(
                            start: start, translation: drag.translation.height, available: available)
                        storedSplit = "\(height / available)"
                    }
                    .onEnded { _ in dragStart = nil })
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

    /// Dove finiscono le carte rilasciate sulla sezione: nella vista per tag, un tag o "Senza tag".
    private func tagTarget(_ group: DeckGroup) -> TagTarget? {
        deck.tagDestination(of: group, grouping: grouping).map { TagTarget(name: $0.name) }
    }

    /// Sposta le carte nel tag; con ⌥ ne restano anche nel tag d'origine.
    private func dropOnTag(_ ids: [String], _ target: TagTarget) -> Bool {
        let slugs = deck.cards(ofEntries: ids)
        guard !slugs.isEmpty else { return false }
        let source = model.draggingTag
        let keep = NSEvent.modifierFlags.contains(.option)
        change { $0.retag(slugs, from: source, to: target.name, keepSource: keep) }
        return true
    }

    @ViewBuilder
    private func header(_ group: DeckGroup) -> some View {
        let label = HStack {
            Text(group.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
            Text("\(group.wholeCount ?? group.count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            if group.continued { Text("segue").font(.caption).foregroundStyle(.secondary) }
            Spacer()
        }
        .textCase(nil)
        .padding(.top, 4)
        .contentShape(.rect)

        if let target = tagTarget(group) {
            label
                // Trascinando una carta sull'intestazione la si sposta in quel tag.
                .tagDrop(target, onDrop: dropOnTag)
                .contextMenu {
                    if let name = target.name {
                        Button("Rinomina tag…") {
                            tagName = name
                            renamingTag = name
                        }
                        Button("Elimina tag", role: .destructive) { change { $0.deleteTag(name) } }
                    }
                }
        } else {
            label
        }
    }

    private func row(_ item: DeckGroup.Item, in group: DeckGroup) -> some View {
        // Al limite di copie per rarità la freccia in su si spegne.
        let full = item.card.map { deck.room(for: $0, in: item.entry.zone) == 0 } ?? false
        let increment = { change { $0.adjust(item.entry.card, in: item.entry.zone, by: 1) } }

        return RowHover(selected: selected.contains(item.id)) { showsStepper in
            HStack(spacing: 8) {
                Text("\(item.entry.count)×").font(.body.monospacedDigit().weight(.medium))
                    .frame(width: 28, alignment: .trailing)
                if let card = item.card {
                    Text(card.name).lineLimit(1)
                } else {
                    Label(item.name, systemImage: "questionmark.diamond")
                }
                if grouping != .tag || item.entry.zone != .spellbook {
                    ForEach(deck.cardTags[item.entry.card] ?? [], id: \.self) { tag in
                        Text(tag)
                            .font(.caption)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: .capsule)
                    }
                }
                Spacer(minLength: 4)
                if let card = item.card {
                    Thresholds(card: card)
                    // Senza costo (siti, Avatar) resta lo spazio vuoto, così le soglie restano allineate.
                    if card.cost == nil { Color.clear.frame(width: 22, height: 22) } else { CostBadge(card: card) }
                }
                // Le frecce compaiono sulla riga sotto il mouse o selezionata; lo spazio resta, la riga non salta.
                Stepper(
                    "Copie di \(item.name)", onIncrement: full ? nil : increment,
                    onDecrement: { change { $0.adjust(item.entry.card, in: item.entry.zone, by: -1) } })
                .labelsHidden()
                .controlSize(.small)
                .disabled(item.entry.zone == .avatar)
                .accessibilityLabel("Copie di \(item.name)")
                .accessibilityValue("\(item.entry.count)")
                .opacity(showsStepper ? 1 : 0)
                .allowsHitTesting(showsStepper)
            }
            .frame(minHeight: ZoneHeights.rowHeight - 8)
        }
        .previewOnHover(item.entry.card)
        .tagDrop(tagTarget(group), onDrop: dropOnTag)
        // itemProvider, e non draggable: sulle righe di una List non ostacola la selezione col clic.
        .itemProvider {
            model.draggingEntry = item.entry.id
            model.draggingTag = tagTarget(group).flatMap(\.name)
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
            let movable = Zone.allowed(forAll: items.map(\.card))
            Menu("Sposta in") {
                ForEach(Zone.allCases) { zone in
                    if movable.contains(zone) {
                        Button(zone.label) { change { deck in items.forEach { deck.move($0.entry, to: zone, catalog: model.catalog) } } }
                    }
                }
            }
            Divider()
            Button("Rimuovi dal mazzo", role: .destructive) { remove(items.map(\.entry)) }
        }
    }

    /// Prima i tag del mazzo, poi quelli già usati altrove, per riusarli.
    private var allTags: [String] { deck.tagSuggestions(among: model.decks) }

    private func remove(_ entries: [DeckEntry]) {
        let ids = Set(entries.map(\.id))
        change { $0.removeEntries(ids) }
        selected = []
    }

    private func change(_ body: (inout Deck) -> Void) {
        model.update(deck.id, undo: undoManager, body)
    }
}

/// Destinazione di un rilascio nella vista per tag: un tag, o nessuno (le carte restano senza tag).
struct TagTarget {
    var name: String?
}

private struct TagDropModifier: ViewModifier {
    let target: TagTarget?
    let onDrop: ([String], TagTarget) -> Bool
    @State private var targeted = false

    func body(content: Content) -> some View {
        if let target {
            content
                .dropDestination(for: String.self) { ids, _ in onDrop(ids, target) } isTargeted: { targeted = $0 }
                .background(targeted ? Color.accentColor.opacity(0.2) : .clear, in: .rect(cornerRadius: 4))
        } else {
            content
        }
    }
}

extension View {
    fileprivate func tagDrop(_ target: TagTarget?, onDrop: @escaping ([String], TagTarget) -> Bool) -> some View {
        modifier(TagDropModifier(target: target, onDrop: onDrop))
    }
}

/// Una riga che sa se il mouse è sopra (o se è selezionata), per mostrare i comandi solo lì.
private struct RowHover<Content: View>: View {
    let selected: Bool
    @ViewBuilder let content: (Bool) -> Content
    @State private var hovering = false

    var body: some View {
        content(hovering || selected).onHover { hovering = $0 }
    }
}
