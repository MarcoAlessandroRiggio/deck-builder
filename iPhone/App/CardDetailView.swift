import DeckCore
import SwiftUI

/// Una carta: immagine intera, regole, copie per zona e tag.
struct CardDetailView: View {
    let deckID: UUID
    let slug: String
    @Environment(PhoneModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @Environment(\.dismiss) private var dismiss
    @State private var askingTag = false
    @State private var tagName = ""

    var body: some View {
        NavigationStack {
            if let card = model.catalog[slug], let deck = model.library.deck(deckID) {
                List {
                    Section {
                        CardImageView(card: card, size: .full)
                            .frame(maxWidth: .infinity)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                        LabeledContent("Tipo", value: card.typeline)
                        if let rarity = card.rarity { LabeledContent("Rarità", value: rarity) }
                        if let rules = card.engine.rules, !rules.isEmpty { Text(rules).font(.callout) }
                    }
                    Section("Copie") {
                        ForEach(Zone.allowed(for: card)) { zone in
                            let full = deck.room(for: card, in: zone) == 0
                            LabeledContent(zone.label) {
                                CopiesControl(
                                    name: "\(card.name) in \(zone.label)", count: deck.count(of: slug, in: zone),
                                    canAdd: !full, canRemove: deck.count(of: slug, in: zone) > 0,
                                    add: { change { $0.searchAdjust(card, in: zone, by: 1) } },
                                    remove: { change { $0.adjust(slug, in: zone, by: -1) } })
                            }
                        }
                    }
                    Section("Tag") {
                        ForEach(deck.tagSuggestions(among: model.library.decks), id: \.self) { tag in
                            Toggle(tag, isOn: Binding(
                                get: { deck.cardTags[slug]?.contains(tag) == true },
                                set: { on in change { $0.setTag(tag, on: [slug], enabled: on) } }))
                        }
                        Button("Nuovo tag…", systemImage: "plus") {
                            tagName = ""
                            askingTag = true
                        }
                    }
                    Section {
                        Link("Apri le FAQ", destination: card.pageURL)
                    }
                }
                .navigationTitle(card.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Fine") { dismiss() } }
                }
                .alert("Nuovo tag", isPresented: $askingTag) {
                    TextField("Es. Rimozioni", text: $tagName).accessibilityLabel("Nome del tag")
                    Button("Annulla", role: .cancel) {}
                    Button("Aggiungi") {
                        let tag = tagName.trimmingCharacters(in: .whitespaces)
                        if !tag.isEmpty { change { $0.setTag(tag, on: [slug], enabled: true) } }
                    }
                }
            } else {
                ContentUnavailableView("Carta non trovata", systemImage: "questionmark.square.dashed")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Fine") { dismiss() } }
                    }
            }
        }
    }

    private func change(_ body: (inout Deck) -> Void) {
        model.library.update(deckID, undo: undoManager, body)
    }
}
