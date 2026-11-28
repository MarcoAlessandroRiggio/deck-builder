import DeckCore
import SwiftUI

struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Mazzo importato"
    @State private var text = ""

    var body: some View {
        let result = Decklist.parse(text, name: name, catalog: model.catalog)
        VStack(alignment: .leading, spacing: 10) {
            Text("Importa lista").font(.title2.bold())
            Text("Una carta per riga, es. “4 Lightning Bolt”. “Sideboard” apre le carte della Collection.")
                .foregroundStyle(.secondary)
            TextField("Nome del mazzo", text: $name)
            TextEditor(text: $text)
                .font(.body.monospaced())
                .frame(height: 260)
                .border(.separator)
            if !result.unknown.isEmpty {
                Text("Righe non riconosciute: \(result.unknown.joined(separator: " · "))")
                    .foregroundStyle(.red)
                    .lineLimit(3)
            }
            HStack {
                Text("\(result.deck.entries.reduce(0) { $0 + $1.count }) carte riconosciute")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Annulla", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Importa") {
                    model.insert(result.deck)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(result.deck.entries.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}

/// Play Sorcery Online non ha un'API per salvare mazzi e vieta l'accesso automatico:
/// il caricamento è manuale (incolla in "Import a deck"), l'app tiene il conto per account.
struct PublishSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let deck = model.selectedDeck {
                let fingerprint = Decklist.fingerprint(deck, catalog: model.catalog)
                Text("Carica su Play Sorcery Online").font(.title2.bold())
                Text("1. Copia la lista.  2. Su PSO apri Decks ▸ Import a deck e incolla.  3. Ripeti per ogni account e spunta quelli fatti.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(copied ? "Lista copiata" : "Copia lista", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        model.copyList(of: deck)
                        copied = true
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Apri PSO nel browser", systemImage: "safari") {
                        openURL(URL(string: "https://playsorceryonline.com/decks")!)
                    }
                }
                Divider()
                if model.accounts.isEmpty {
                    Text("Aggiungi i nomi dei tuoi account nelle Impostazioni (⌘,) per tenere traccia dei caricamenti.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    SettingsLink { Text("Apri Impostazioni…") }
                } else {
                    ForEach(model.accounts, id: \.self) { account in
                        HStack {
                            Toggle(account, isOn: Binding(
                                get: { deck.published[account] == fingerprint },
                                set: { done in
                                    model.update(deck.id, undo: nil) { $0.published[account] = done ? fingerprint : nil }
                                }))
                            Spacer()
                            Text(status(deck.published[account], fingerprint))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            HStack {
                Spacer()
                Button("Chiudi") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
    }

    private func status(_ saved: String?, _ current: String) -> String {
        guard let saved else { return "Mai caricato" }
        return saved == current ? "Aggiornato" : "Modificato dopo il caricamento"
    }
}

struct SampleHandSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var hand: SampleHand?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Mano di prova").font(.title2.bold())
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(Array((hand?.hand ?? []).enumerated()), id: \.offset) { _, slug in
                        if let card = model.catalog[slug] { CardImage(card: card, maxPixels: 420) }
                    }
                }
            }
            HStack {
                Button("Nuova mano") { deal() }
                Button("Pesca dall'Atlas (\(hand?.remaining(.atlas) ?? 0))") { hand?.draw(.atlas) }
                    .disabled(hand?.remaining(.atlas) == 0)
                Button("Pesca dallo Spellbook (\(hand?.remaining(.spellbook) ?? 0))") { hand?.draw(.spellbook) }
                    .disabled(hand?.remaining(.spellbook) == 0)
                Spacer()
                Button("Chiudi") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 720, height: 560)
        .onAppear(perform: deal)
    }

    private func deal() { hand = model.selectedDeck.map(SampleHand.init) }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var newAccount = ""

    var body: some View {
        Form {
            Section("Carte") {
                LabeledContent("Catalogo locale", value: "\(model.catalog.cards.count) carte")
                Button("Aggiorna ora") { Task { await model.syncCards() } }.disabled(model.isSyncing)
                if !model.syncMessage.isEmpty { Text(model.syncMessage).font(.caption).foregroundStyle(.secondary) }
            }
            Section("Immagini") {
                LabeledContent("Cartella", value: model.imageFolder?.lastPathComponent ?? "Non scelta")
                LabeledContent("Immagini trovate", value: "\(model.images.count)")
                Button("Scegli cartella…") { model.chooseImageFolder() }
                Link("Apri il Drive ufficiale", destination: URL(
                    string: "https://drive.google.com/drive/folders/17IrJkRGmIU9fDSTU2JQEU9JlFzb5liLJ")!)
            }
            Section("Account Play Sorcery Online") {
                ForEach(model.accounts, id: \.self) { account in
                    LabeledContent(account) {
                        Button("Rimuovi") { model.accounts.removeAll { $0 == account } }
                    }
                }
                HStack {
                    TextField("Nome account", text: $newAccount).onSubmit(addAccount)
                    Button("Aggiungi", action: addAccount)
                }
                Text("Solo un'etichetta: non servono password né chiavi.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 520)
    }

    private func addAccount() {
        let name = newAccount.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty, !model.accounts.contains(name) { model.accounts.append(name) }
        newAccount = ""
    }
}
