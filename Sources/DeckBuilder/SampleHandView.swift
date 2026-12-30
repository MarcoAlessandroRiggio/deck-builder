import DeckCore
import SwiftUI
import UniformTypeIdentifiers

/// La mano di prova: siti sopra, incantesimi sotto, cimitero ed esilio a destra. Le carte si spostano trascinandole o dal
/// menu contestuale. Le regole e le misure sono in `DeckCore`.
struct SampleHandSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var hand: SampleHand?
    /// Le carte scelte per il mulligan; nil se non si sta scegliendo.
    @State private var chosen: Set<Int>?
    @State private var enlarged: Card?
    /// La carta che si sta trascinando: passando su un riquadro il testo trascinato non si può ancora leggere.
    @State private var dragged: Int?

    private static let margin = 20.0
    private static let sectionSpacing = 22.0
    private static let headerHeight = 28.0
    private static let headerSpacing = 10.0
    private static let pilesWidth = 196.0
    /// Il lato lungo delle carte nel cimitero e nell'esilio.
    private static let pileSide = 100.0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                GeometryReader { area in
                    let side = side(in: area.size)
                    ScrollView {
                        VStack(alignment: .leading, spacing: Self.sectionSpacing) {
                            section("Siti", .atlas, side: side,
                                empty: hand?.hasDrawn(from: .atlas) == true ? "Nessun sito in mano." : "Nessun sito nell’Atlas.")
                            section("Incantesimi", .spellbook, side: side,
                                empty: hand?.hasDrawn(from: .spellbook) == true
                                    ? "Nessun incantesimo in mano." : "Nessun incantesimo nello Spellbook.")
                        }
                        .padding(Self.margin)
                    }
                }
                .modifier(drop(on: .hand))
                Divider()
                VStack(spacing: 0) {
                    pile(.cemetery)
                    Divider()
                    pile(.banished)
                }
                .frame(width: Self.pilesWidth)
            }
            Divider()
            commands
                .controlSize(.large)
                .padding(.horizontal, Self.margin).padding(.vertical, 12)
        }
        // Un foglio si apre alla larghezza minima, non a quella ideale; la finestra dell'app è sempre più larga di così.
        .frame(minWidth: 1000, maxWidth: .infinity, minHeight: 500, idealHeight: 660, maxHeight: .infinity)
        .overlay { if let enlarged { enlargement(enlarged) } }
        .onAppear(perform: deal)
    }

    /// Lo spazio delle sole carte: tolti margini e titoli delle due sezioni.
    private func side(in area: CGSize) -> Double {
        HandLayout.side(
            sites: hand?.cards(from: .atlas).count ?? 0, spells: hand?.cards(from: .spellbook).count ?? 0,
            width: area.width - 2 * Self.margin,
            height: area.height - 2 * Self.margin - Self.sectionSpacing
                - 2 * (Self.headerHeight + Self.headerSpacing))
    }

    private func section(_ title: String, _ zone: Zone, side: Double, empty: String) -> some View {
        let cards = hand?.cards(from: zone) ?? []
        let size = Self.size(of: zone, side: side)
        let remaining = hand?.remaining(zone) ?? 0
        return VStack(alignment: .leading, spacing: Self.headerSpacing) {
            HStack(spacing: 8) {
                Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Text("\(cards.count)").font(.title3).foregroundStyle(.secondary)
                Spacer()
                Text("\(remaining) nel mazzo").foregroundStyle(.secondary).monospacedDigit()
                Button("Pesca", systemImage: "plus") { hand?.draw(zone) }
                    .disabled(remaining == 0 || chosen != nil)
                    .accessibilityLabel("Pesca dai \(zone == .atlas ? "siti" : "incantesimi")")
            }
            .frame(height: Self.headerHeight)
            if cards.isEmpty {
                Text(empty).foregroundStyle(.secondary)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: size.width, maximum: size.width), spacing: HandLayout.spacing)],
                    alignment: .leading, spacing: HandLayout.spacing
                ) {
                    ForEach(cards) { held in card(held, size: size) }
                }
            }
        }
    }

    /// Cimitero o esilio: tutte le carte, in piccolo, nell'ordine in cui ci sono finite.
    private func pile(_ place: SampleHand.Place) -> some View {
        let cards = hand?.cards(in: place) ?? []
        return VStack(alignment: .leading, spacing: Self.headerSpacing) {
            HStack(spacing: 8) {
                Text(place.label).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Text("\(cards.count)").font(.title3).foregroundStyle(.secondary)
            }
            .frame(height: Self.headerHeight)
            if cards.isEmpty {
                Text("Trascina qui").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    let width = Self.pileSide * HandLayout.ratio
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.fixed(width), spacing: 8, alignment: .top), count: 2),
                        alignment: .leading, spacing: 8
                    ) {
                        // Larghi tutti uguali: un sito è più basso, così le colonne restano due.
                        ForEach(cards) { held in
                            card(held, size: Self.size(of: held.zone, side: held.zone == .atlas ? width : Self.pileSide), corner: 5)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, 12).padding(.top, Self.margin).padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(drop(on: place))
    }

    private static func size(of zone: Zone, side: Double) -> CGSize {
        zone == .atlas
            ? CGSize(width: side, height: side * HandLayout.ratio) : CGSize(width: side * HandLayout.ratio, height: side)
    }

    private func drop(on place: SampleHand.Place) -> HeldDrop {
        HeldDrop(
            accepts: {
                guard chosen == nil, let dragged, let old = hand?.place(of: dragged) else { return false }
                return old != place
            },
            move: { hand?.move($0, to: place) })
    }

    private func card(_ held: SampleHand.Held, size: CGSize, corner: Double = 10) -> some View {
        let card = model.catalog[held.card]
        let isChosen = chosen?.contains(held.id) == true
        let isLatest = chosen == nil && hand?.latest.contains(held.id) == true
        func press() {
            if let current = chosen {
                chosen = SampleHand.toggling(held.id, in: current)
            } else {
                enlarged = card
            }
        }
        return Group {
            if let card {
                CardImage(card: card)
            } else {
                Text(held.card).padding(10).frame(maxWidth: .infinity, maxHeight: .infinity).background(.quaternary)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(.rect(cornerRadius: corner))
        .opacity(isChosen ? 0.45 : 1)
        .overlay {
            if isChosen || isLatest {
                RoundedRectangle(cornerRadius: corner).strokeBorder(Color.accentColor, lineWidth: 3)
            }
        }
        .overlay(alignment: .topTrailing) {
            if isChosen {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.title).symbolRenderingMode(.palette).foregroundStyle(.white, Color.accentColor)
                    .padding(8)
            }
        }
        .contentShape(.rect)
        // Un pulsante si terrebbe il gesto e la carta non si trascinerebbe.
        .onTapGesture(perform: press)
        .onDrag {
            dragged = held.id
            return NSItemProvider(object: HeldDrop.text(held.id) as NSString)
        }
        .contextMenu {
            if chosen == nil {
                // Le stesse mosse del trascinamento, per chi non trascina.
                let place = hand?.place(of: held.id)
                ForEach(SampleHand.Place.allCases.filter { $0 != place }, id: \.self) { target in
                    Button(target.command) { hand?.move(held.id, to: target) }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, press)
        .accessibilityLabel(card?.name ?? held.card)
        .accessibilityValue(isLatest ? "Appena pescata" : "")
        .accessibilityHint(chosen == nil ? "Ingrandisce la carta" : "Sceglie la carta da cambiare")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    @ViewBuilder private var commands: some View {
        HStack {
            if let chosen {
                Text("Scegli fino a \(SampleHand.mulliganLimit) carte da cambiare").foregroundStyle(.secondary)
                Spacer()
                Button("Annulla") { self.chosen = nil }.keyboardShortcut(.cancelAction)
                Button(chosen.count == 1 ? "Cambia 1 carta" : "Cambia \(chosen.count) carte") {
                    hand?.mulligan(chosen)
                    self.chosen = nil
                }
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            } else {
                // Con una carta ingrandita Esc chiude quella.
                Button("Chiudi") { dismiss() }.keyboardShortcut(enlarged == nil ? .cancelAction : nil)
                Spacer()
                Button("Mulligan…") { chosen = [] }
                    .disabled(hand?.canMulligan != true)
                    .help("Cambia fino a \(SampleHand.mulliganLimit) carte, una volta sola, prima di pescare o di spostare carte")
                Button("Nuova mano", systemImage: "arrow.clockwise", action: deal)
                    .keyboardShortcut(enlarged == nil ? .defaultAction : nil)
                    .disabled(hand.map { !$0.hasDrawn(from: .atlas) && !$0.hasDrawn(from: .spellbook) } ?? true)
            }
        }
    }

    private func enlargement(_ card: Card) -> some View {
        Button { enlarged = nil } label: {
            CardImage(card: card)
                .padding(28)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.75))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .accessibilityHint("Chiude l’ingrandimento")
    }

    private func deal() {
        hand = model.selectedDeck.map(SampleHand.init(deck:))
        chosen = nil
    }
}

/// Il rilascio di una carta sulla mano, sul cimitero o sull'esilio.
private struct HeldDrop: ViewModifier {
    let accepts: @MainActor () -> Bool
    let move: @MainActor (Int) -> Void
    @State private var targeted = false

    /// Il testo trascinato: riconoscibile, così un testo di un'altra app non sposta nulla.
    nonisolated static func text(_ id: Int) -> String { "mano-di-prova/\(id)" }

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.accentColor.opacity(0.1))
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .padding(4)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.plainText], delegate: HeldDropDelegate(accepts: accepts, move: move, targeted: $targeted))
    }
}

private struct HeldDropDelegate: DropDelegate {
    let accepts: @MainActor () -> Bool
    let move: @MainActor (Int) -> Void
    @Binding var targeted: Bool

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.plainText]) }

    func dropEntered(info: DropInfo) { targeted = accepts() }

    func dropExited(info: DropInfo) { targeted = false }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: accepts() ? .move : .forbidden) }

    func performDrop(info: DropInfo) -> Bool {
        targeted = false
        guard accepts(), let provider = info.itemProviders(for: [.plainText]).first else { return false }
        let move = self.move
        _ = provider.loadObject(ofClass: String.self) { text, _ in
            guard let text, let id = text.split(separator: "/").last.flatMap({ Int($0) }), text == HeldDrop.text(id)
            else { return }
            Task { @MainActor in move(id) }
        }
        return true
    }
}
