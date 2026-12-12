import DeckCore
import SwiftUI

/// Anteprima del mazzo a immagini: una pila per carta, divise secondo il raggruppamento scelto.
struct DeckGalleryView: View {
    let deck: Deck
    let grouping: Grouping
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager

    private static let margin: CGFloat = 20
    private static let cardSpacing: CGFloat = 14

    var body: some View {
        let sections = deck.gallerySections(by: grouping, catalog: model.catalog)

        if deck.entries.isEmpty {
            ContentUnavailableView {
                Label("Mazzo vuoto", systemImage: "rectangle.stack.badge.plus")
            } description: {
                Text("Aggiungi le prime carte.")
            } actions: {
                Button("Aggiungi carte") { model.startAdding() }.buttonStyle(.borderedProminent)
            }
        } else {
            GeometryReader { geometry in
                let available = max(geometry.size.width - 2 * Self.margin, 150)
                ScrollView {
                    // Le sezioni piccole si affiancano; quelle grandi occupano tutta la riga.
                    FlowLayout(horizontalSpacing: 40, verticalSpacing: 28) {
                        ForEach(sections) { section in
                            VStack(alignment: .leading, spacing: 12) {
                                Text("\(section.title) (\(section.group.count))")
                                    .textCase(.uppercase)
                                    .font(.headline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                if section.group.items.isEmpty {
                                    emptyTarget
                                } else {
                                    grid(section.group, available: available)
                                }
                            }
                            .fixedSize()
                            .zoneDrop(section.zone, deck: deck)
                        }
                    }
                    .frame(width: available, alignment: .leading)
                    .padding(Self.margin)
                }
            }
            .onExitCommand { model.pinnedSlug = nil }
            .onDisappear { model.pinnedSlug = nil }
        }
    }

    @ViewBuilder
    private func menu(for entry: DeckEntry, card: Card) -> some View {
        if entry.zone != .avatar {
            Button("Aggiungi una copia") { change { $0.adjust(entry.card, in: entry.zone, by: 1) } }
                .disabled(deck.room(for: card, in: entry.zone) == 0)
            Button("Togli una copia") { change { $0.adjust(entry.card, in: entry.zone, by: -1) } }
            Menu("Sposta in") {
                ForEach(Zone.allowed(forAll: [card]).filter { $0 != entry.zone }) { zone in
                    Button(zone.label) { change { $0.move(entry, to: zone, catalog: model.catalog) } }
                }
            }
            Divider()
        }
        Button("Rimuovi dal mazzo", role: .destructive) { change { $0.removeEntries([entry.id]) } }
    }

    private func change(_ body: (inout Deck) -> Void) {
        model.update(deck.id, undo: undoManager, body)
    }

    private var emptyTarget: some View {
        Text("Trascina qui")
            .foregroundStyle(.secondary)
            .frame(width: 150, height: 100)
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5]))
            }
    }

    private func grid(_ group: DeckGroup, available: CGFloat) -> some View {
        // I siti sono orizzontali: una sezione di soli siti usa colonne più larghe.
        let onlySites = group.items.allSatisfy { $0.card?.engine.type == "Site" }
        let width: CGFloat = onlySites ? 210 : 150
        // Tante colonne quante le carte, fin dove arriva la finestra.
        let fitting = Int((available + Self.cardSpacing) / (width + Self.cardSpacing))
        let columns = max(1, min(group.items.count, fitting))

        return LazyVGrid(
            columns: Array(
                repeating: GridItem(.fixed(width), spacing: Self.cardSpacing, alignment: .top), count: columns),
            alignment: .leading, spacing: 18
        ) {
            ForEach(group.items) { item in
                if let card = item.card {
                    CardStack(card: card, count: item.entry.count, width: width)
                        .onDrag {
                            model.draggingEntry = item.entry.id
                            model.draggingTag = nil
                            return NSItemProvider(object: item.entry.id as NSString)
                        }
                        // Le stesse azioni dell'elenco, per chi non trascina.
                        .contextMenu { menu(for: item.entry, card: card) }
                } else {
                    Label(item.name, systemImage: "questionmark.diamond")
                }
            }
        }
        .frame(width: CGFloat(columns) * width + CGFloat(columns - 1) * Self.cardSpacing)
    }
}

/// Copie sovrapposte, con il numero sulla carta in primo piano.
private struct CardStack: View {
    let card: Card
    let count: Int
    let width: CGFloat
    @Environment(AppModel.self) private var model

    private static let maximumLayers = 4

    var body: some View {
        // Proporzioni di una carta, ruotata per i siti.
        let ratio: CGFloat = 63.0 / 88.0
        let height = card.engine.type == "Site" ? width * ratio : width / ratio
        let layers = min(max(count, 1), Self.maximumLayers)
        // Ogni copia dietro lascia vedere la fascia in alto.
        let step = (width * 0.19).rounded()
        let pinned = model.pinnedSlug == card.slug

        // Un vero bottone: risponde a clic, tastiera e accessibilità.
        Button {
            model.pinnedSlug = pinned ? nil : card.slug
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .top) {
                    ForEach(0..<layers, id: \.self) { layer in
                        CardImage(card: card, maxPixels: 440)
                            .frame(width: width, height: height)
                            .shadow(color: .black.opacity(0.35), radius: 3, y: -1)
                            .offset(y: CGFloat(layer) * step)
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: width, height: height + CGFloat(layers - 1) * step, alignment: .top)
                .overlay(alignment: .bottomTrailing) {
                    if count > 1 {
                        Text("x\(count)")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.75), in: .rect(cornerRadius: 6))
                            .padding(8)
                    }
                }
                .overlay(alignment: .bottom) {
                    if pinned {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.accentColor, lineWidth: 3)
                            .frame(height: height)
                    }
                }
                Text(card.name).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: width)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Come nell'elenco: il mouse mostra la carta, il clic la blocca o la libera.
        .onHover { if $0 { model.hoverSlug = card.slug } }
        .help(card.name)
        .accessibilityLabel("\(card.name), \(count) copie")
    }
}
