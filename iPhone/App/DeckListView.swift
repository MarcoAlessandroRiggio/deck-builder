import DeckCore
import SwiftUI

/// La lista dei mazzi, divisi per Avatar come nell'app Mac.
struct DeckListView: View {
    @Environment(PhoneModel.self) private var model
    @State private var path: [UUID] = []
    @State private var showingSettings = false
    @State private var showingCounter = false
    @State private var deleting: Deck?

    var body: some View {
        NavigationStack(path: $path) {
            let groups = AvatarGroup.group(model.library.decks, catalog: model.catalog)
            List {
                ForEach(groups) { group in
                    Section(group.title) {
                        ForEach(group.decks) { deck in
                            NavigationLink(value: deck.id) { row(deck) }
                                .swipeActions(edge: .trailing) {
                                    Button("Elimina", systemImage: "trash", role: .destructive) { deleting = deck }
                                    Button("Duplica", systemImage: "plus.square.on.square") {
                                        _ = model.library.duplicate(deck)
                                    }
                                    .tint(.blue)
                                }
                        }
                    }
                }
            }
            .overlay {
                if groups.isEmpty {
                    ContentUnavailableView {
                        Label("Nessun mazzo", systemImage: "rectangle.stack")
                    } description: {
                        Text("Crea un mazzo, oppure collega l'account nelle impostazioni per averli da sincronizzare.")
                    } actions: {
                        Button("Nuovo mazzo") { path.append(model.newDeck().id) }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Mazzi")
            .navigationDestination(for: UUID.self) { DeckView(deckID: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Impostazioni", systemImage: "gearshape") { showingSettings = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Contatore di vita", systemImage: "heart.text.square") { showingCounter = true }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Nuovo mazzo", systemImage: "plus") { path.append(model.newDeck().id) }
                }
            }
            .safeAreaInset(edge: .bottom) { SyncStatus() }
            .refreshable { await model.sync() }
            #if DEBUG
            // Solo per provare: PHONE_OPEN=<nome mazzo> apre quel mazzo; PHONE_SETTINGS=1 le impostazioni;
            // PHONE_COUNTER=1 il contatore di vita.
            .task {
                let env = ProcessInfo.processInfo.environment
                if let name = env["PHONE_OPEN"], let deck = model.library.decks.first(where: { $0.name == name }) {
                    path = [deck.id]
                }
                if env["PHONE_SETTINGS"] != nil { showingSettings = true }
                if env["PHONE_COUNTER"] != nil { showingCounter = true }
            }
            #endif
            .fullScreenCover(isPresented: $showingCounter) { CounterView() }
            .sheet(isPresented: $showingSettings) {
                NavigationStack { SettingsView() }
            }
            .confirmationDialog(
                "Eliminare il mazzo?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible, presenting: deleting
            ) { deck in
                Button("Elimina «\(deck.name)»", role: .destructive) { model.library.trash(deck) }
            } message: { deck in
                Text(deck.shared == true
                    ? "È un mazzo condiviso: sparirà anche per gli altri alla prossima sincronizzazione."
                    : "Sparirà anche dagli altri dispositivi alla prossima sincronizzazione.")
            }
            .alert("Errore", isPresented: Binding(
                get: { model.library.errorMessage != nil }, set: { if !$0 { model.library.errorMessage = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(model.library.errorMessage ?? "")
            }
        }
    }

    private func row(_ deck: Deck) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(deck.name)
                Text("Spellbook \(deck.total(in: .spellbook)) · Atlas \(deck.total(in: .atlas))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if deck.shared == true {
                Image(systemName: "person.2").foregroundStyle(.secondary).accessibilityLabel("Mazzo condiviso")
            }
        }
    }
}

/// Stato della sincronizzazione in fondo all'elenco.
struct SyncStatus: View {
    @Environment(PhoneModel.self) private var model

    var body: some View {
        if model.cloudUser != nil {
            HStack(spacing: 6) {
                if model.isSyncing {
                    ProgressView().controlSize(.small)
                    Text("Sincronizzo…")
                } else if let error = model.cloudError {
                    Label("Non sincronizzato: \(error)", systemImage: "exclamationmark.icloud").lineLimit(2)
                } else if let date = model.lastSync {
                    Label("Sincronizzato \(date.formatted(date: .omitted, time: .shortened))", systemImage: "checkmark.icloud")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
    }
}
