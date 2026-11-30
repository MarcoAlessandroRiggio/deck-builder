import DeckCore
import SwiftUI

/// Mostra solo la carta selezionata: ciò che riguarda il mazzo sta altrove.
struct InspectorPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            if let slug = model.previewSlug, let card = model.catalog[slug] {
                VStack(alignment: .leading, spacing: 8) {
                    if model.pinnedSlug != nil {
                        HStack {
                            Label("Carta bloccata", systemImage: "pin.fill").foregroundStyle(.secondary)
                            Spacer()
                            Button("Sblocca") { model.pinnedSlug = nil }
                                .help("L’anteprima torna a seguire il mouse (Esc)")
                        }
                        .font(.callout)
                    }
                    CardImage(card: card)
                    Text(card.name).font(.title3.bold())
                    Text(card.typeline).foregroundStyle(.secondary)
                    if let rules = card.engine.rules { Text(rules).textSelection(.enabled) }
                    Text(card.setNames.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    Link(destination: card.pageURL) {
                        Label("Apri le FAQ", systemImage: "questionmark.circle")
                    }
                    .help("Apre la pagina della carta su Curiosa, nel browser")
                    if model.images.count == 0 {
                        Button("Scegli cartella immagini…") { model.chooseImageFolder() }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            } else {
                Text("Seleziona una carta")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            }
        }
    }
}
