import DeckCore
import SwiftUI

/// Versioni messe da parte prima di una sincronizzazione o di un'eliminazione.
struct RecoverView: View {
    @Environment(PhoneModel.self) private var model
    @State private var backups: [DeckBackup] = []
    @State private var recovered: String?

    var body: some View {
        List(backups) { backup in
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(backup.deck.name)
                    Text("\(backup.reason == .deleted ? "Eliminato" : "Sostituito") · \(backup.savedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Recupera") { recovered = model.library.recover(backup).name }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Recupera \(backup.deck.name)")
            }
        }
        .overlay {
            if backups.isEmpty {
                ContentUnavailableView("Nessuna versione da recuperare", systemImage: "clock.arrow.circlepath")
            }
        }
        .navigationTitle("Recupera mazzo")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { backups = model.library.backups() }
        .alert("Mazzo recuperato", isPresented: Binding(get: { recovered != nil }, set: { if !$0 { recovered = nil } })) {
            Button("OK") {}
        } message: {
            Text(recovered ?? "")
        }
    }
}
