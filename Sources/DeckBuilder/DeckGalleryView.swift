import DeckCore
import SwiftUI

/// Anteprima del mazzo a immagini: una pila per carta, divise secondo il raggruppamento scelto.
struct DeckGalleryView: View {
    let deck: Deck
    let grouping: Grouping
    @Environment(AppModel.self) private var model

    private static let margin: CGFloat = 20
    private static let cardSpacing: CGFloat = 14

    private struct GallerySection: Identifiable {
        let id: String
        let title: String
        let group: DeckGroup
        /// Zona che riceve le carte rilasciate sulla sezione.
        let zone: Zone
    }

    var body: some View {
        let sections = sections()

        if deck.entries.isEmpty {
            ContentUnavailableView {
                Label("Mazzo vuoto", systemImage: "rectangle.stack.badge.plus")
            } description: {
                Text("Aggiungi le prime carte.")
            } actions: {
                Button("Aggiungi carte") { model.sheet = .addCards }.buttonStyle(.borderedProminent)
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

    private func sections() -> [GallerySection] {
        let parts = deck.sections(by: grouping, catalog: model.catalog)
        let main = parts.main.map {
            GallerySection(
                id: "main/\($0.id)", title: $0.title, group: $0, zone: $0.items.first?.entry.zone ?? .spellbook)
        }
        let side = parts.side.map { group in
            // In colonna unica, "Fuoco" dell'Atlas va distinto da "Fuoco" dello Spellbook.
            let inAtlas = group.items.allSatisfy { $0.entry.zone == .atlas }
            let needsPrefix = inAtlas && grouping != .zone && grouping != .tag
            return GallerySection(
                id: "side/\(group.id)", title: needsPrefix ? "Atlas · \(group.title)" : group.title, group: group,
                zone: group.items.first?.entry.zone ?? .atlas)
        }
        // Le zone vuote restano visibili, per potervi trascinare.
        let empty = [Zone.spellbook, .atlas, .collection, .maybeboard]
            .filter { deck.total(in: $0) == 0 }
            .map { zone in
                GallerySection(
                    id: "empty/\(zone.rawValue)", title: zone.label,
                    group: DeckGroup(title: zone.label, items: []), zone: zone)
            }
        return main + side + empty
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
