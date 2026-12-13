import DeckCore
import SwiftUI

/// Il contatore di vita e mana per due giocatori: «Te» nella metà in alto, capovolta, «Io» in basso, così il
/// telefono sta sul tavolo fra i due. Slegato dai mazzi; lo stato si salva solo su questo iPhone.
struct CounterView: View {
    static let storageKey = "lifeCounter"
    /// I nomi dei giocatori, nell'ordine di `LifeCounter.players`.
    static let names = ["Te", "Io"]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("keepScreenOn") private var keepScreenOn = false
    @State private var game = LifeCounter.restored(from: UserDefaults.standard.data(forKey: storageKey))
    @State private var confirmingNewGame = false
    @State private var showingHistory = false

    var body: some View {
        VStack(spacing: 0) {
            PlayerHalf(player: $game.players[0], name: Self.names[0])
                .rotationEffect(.degrees(180))
            controls
            PlayerHalf(player: $game.players[1], name: Self.names[1])
        }
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .onChange(of: game) { UserDefaults.standard.set(game.encoded(), forKey: Self.storageKey) }
        .onAppear(perform: applyScreenSetting)
        .onChange(of: scenePhase) { if scenePhase == .active { applyScreenSetting() } }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        #if DEBUG
        // Solo per provare: PHONE_COUNTER=history apre anche lo storico.
        .task { if ProcessInfo.processInfo.environment["PHONE_COUNTER"] == "history" { showingHistory = true } }
        #endif
        .sheet(isPresented: $showingHistory) {
            CounterHistoryView(lines: game.historyNewestFirst, names: Self.names)
                .presentationDetents([.medium, .large])
                .preferredColorScheme(.dark)
        }
    }

    private var controls: some View {
        HStack {
            Button("Chiudi", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
            Spacer()
            Button("Storico", systemImage: "clock.arrow.circlepath") { showingHistory = true }
                .frame(minHeight: 44)
            Spacer()
            Button("Nuova partita", systemImage: "arrow.counterclockwise") { confirmingNewGame = true }
                .frame(minHeight: 44)
        }
        .font(.headline)
        .padding(.horizontal, 12)
        .overlay(alignment: .top) { Divider() }
        .overlay(alignment: .bottom) { Divider() }
        .confirmationDialog("Iniziare una nuova partita?", isPresented: $confirmingNewGame, titleVisibility: .visible) {
            Button("Nuova partita", role: .destructive) { game.newGame() }
        } message: {
            Text("La vita torna a 20 per entrambi; storico e mana si azzerano.")
        }
    }

    /// Lo schermo resta acceso solo qui, e solo se l'opzione è attiva nelle Impostazioni.
    private func applyScreenSetting() {
        UIApplication.shared.isIdleTimerDisabled = keepScreenOn
    }
}

/// La metà di un giocatore: nome e mana in alto, vita al centro (tocca a sinistra per −1, a destra per +1),
/// *Inizia turno* e *Annulla* in basso.
private struct PlayerHalf: View {
    @Binding var player: PlayerCounter
    let name: String

    var body: some View {
        VStack(spacing: 8) {
            mana
            life.frame(maxHeight: .infinity)
            turnButtons
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background {
            if player.isAtDeathsDoor { Color.red.opacity(0.28).ignoresSafeArea() }
        }
        .animation(.easeInOut(duration: 0.2), value: player.isAtDeathsDoor)
    }

    private var life: some View {
        ZStack {
            HStack(spacing: 0) {
                lifeButton("Togli 1 vita", symbol: "minus", delta: -1, alignment: .leading)
                    .disabled(player.isAtDeathsDoor)
                lifeButton("Aggiungi 1 vita", symbol: "plus", delta: 1, alignment: .trailing)
                    .disabled(!player.canGainLife)
            }
            VStack(spacing: 0) {
                if player.isAtDeathsDoor {
                    Image(systemName: "heart.slash.fill").font(.system(size: 44)).foregroundStyle(.red)
                    Text("Death's Door").font(.title2.bold()).foregroundStyle(.red)
                } else {
                    Text("\(player.life)")
                        .font(.system(size: 120, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.4)
                        .contentTransition(.numericText(value: Double(player.life)))
                        .animation(.snappy, value: player.life)
                }
            }
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Vita di \(name)")
            .accessibilityValue(player.isAtDeathsDoor ? "Death's Door" : "\(player.life)")
        }
        .sensoryFeedback(.selection, trigger: player.life)
    }

    private func lifeButton(_ label: String, symbol: String, delta: Int, alignment: Alignment) -> some View {
        Button {
            player.adjustLife(by: delta)
        } label: {
            Image(systemName: symbol)
                .font(.title.bold())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var mana: some View {
        HStack(spacing: 0) {
            Text(name).font(.headline).foregroundStyle(.secondary).padding(.trailing, 8)
            stepButton("Togli 1 mana", symbol: "minus") { player.adjustMana(by: -1) }
                .disabled(player.manaAvailable == 0)
            Text("\(player.manaAvailable)/\(player.manaTotal)")
                .font(.title2.bold())
                .monospacedDigit()
                .frame(minWidth: 56)
                .accessibilityLabel("Mana disponibile \(player.manaAvailable) su \(player.manaTotal)")
            stepButton("Aggiungi 1 mana", symbol: "plus") { player.adjustMana(by: 1) }
                .disabled(player.manaAvailable == player.manaTotal)
            Spacer(minLength: 8)
            Text("Totale").font(.subheadline).foregroundStyle(.secondary)
            stepButton("Togli 1 al mana totale", symbol: "minus") { player.adjustManaTotal(by: -1) }
                .disabled(player.manaTotal == 0)
            stepButton("Aggiungi 1 al mana totale", symbol: "plus") { player.adjustManaTotal(by: 1) }
                .disabled(player.manaTotal == PlayerCounter.maxMana)
        }
    }

    private func stepButton(_ label: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.headline).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }

    private var turnButtons: some View {
        HStack {
            Button("Inizia turno") { player.startTurn() }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
            Spacer()
            Button("Annulla", systemImage: "arrow.uturn.backward") { player.undoLast() }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .disabled(!player.canUndo)
                .accessibilityLabel("Annulla l'ultima voce di \(name)")
        }
    }
}

/// Lo storico unico dei due giocatori, dal più recente, con l'ora di ogni cambiamento.
private struct CounterHistoryView: View {
    let lines: [LifeCounter.HistoryLine]
    let names: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(lines) { line in
                row(line)
            }
            .overlay {
                if lines.isEmpty {
                    ContentUnavailableView("Nessun cambiamento", systemImage: "clock",
                                           description: Text("Qui compaiono i cambi di vita e gli inizi di turno."))
                }
            }
            .navigationTitle("Storico")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { dismiss() } } }
        }
    }

    private func row(_ line: LifeCounter.HistoryLine) -> some View {
        let event = line.line.event
        return HStack(spacing: 12) {
            Text(names[line.player])
                .font(.subheadline.bold())
                .frame(width: 28, alignment: .leading)
            switch event.kind {
            case .life:
                Text("\(event.before) → \(event.after)").monospacedDigit()
                Text(event.deltaText)
                    .monospacedDigit()
                    .foregroundStyle(event.delta < 0 ? .red : .green)
                if event.after == 0 { Text("Death's Door").foregroundStyle(.red) }
            case .turnStart:
                Text("Inizio turno \(line.line.turn)").foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(event.date, format: .dateTime.hour().minute().second())
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    CounterView()
}
