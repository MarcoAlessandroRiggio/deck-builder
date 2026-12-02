import DeckCore
import SwiftUI

/// Le carte di una zona come immagini, divise nelle stesse sezioni dell'elenco.
struct GalleryView: View {
    let groups: [DeckGroup]
    let open: (String) -> Void

    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 160), spacing: 10)]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16, pinnedViews: []) {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(group.title) · \(group.count)")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(group.items) { item in
                                if let card = item.card {
                                    Button { open(card.slug) } label: {
                                        CardImageView(card: card)
                                            .overlay(alignment: .bottomTrailing) {
                                                if item.entry.count > 1 {
                                                    Text("×\(item.entry.count)")
                                                        .font(.caption.bold())
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(.black.opacity(0.7), in: .capsule)
                                                        .foregroundStyle(.white)
                                                        .padding(4)
                                                }
                                            }
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(card.name), \(item.entry.count) copie")
                                }
                            }
                        }
                    }
                }
            }
            .padding()
        }
    }
}
