import DeckCore
import SwiftUI

/// Il contatore di vita e mana per due giocatori: l'avversario nella metà in alto, capovolta, così il telefono sta
/// sul tavolo fra i due. Slegato dai mazzi; lo stato si salva solo su questo iPhone.
struct CounterView: View {
    static let storageKey = "lifeCounter"

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("keepScreenOn") private var keepScreenOn = false
    @State private var game = LifeCounter.restored(from: UserDefaults.standard.data(forKey: storageKey))
    @State private var confirmingNewGame = false

    var body: some View {
        VStack(spacing: 0) {
            PlayerHalf(player: $game.players[0], name: "Avversario")
                .rotationEffect(.degrees(180))
            controls
            PlayerHalf(player: $game.players[1], name: "Tu")
        }
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .onChange(of: game) { UserDefaults.standard.set(game.encoded(), forKey: Self.storageKey) }
        .onAppear(perform: applyScreenSetting)
        .onChange(of: scenePhase) { if scenePhase == .active { applyScreenSetting() } }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var controls: some View {
        HStack {
            Button("Chiudi", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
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

/// La metà di un giocatore: mana in alto, vita al centro (tocca a sinistra per −1, a destra per +1), storico in basso.
private struct PlayerHalf: View {
    @Binding var player: PlayerCounter
    let name: String

    var body: some View {
        VStack(spacing: 8) {
            mana
            life.frame(maxHeight: .infinity)
            history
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
                lifeButton("Aggiungi 1 vita", symbol: "plus", delta: 1, alignment: .trailing)
            }
            .disabled(player.isAtDeathsDoor)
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
            Image(systemName: "drop.fill").foregroundStyle(.cyan).accessibilityHidden(true)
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

    private var history: some View {
        HStack(alignment: .top, spacing: 12) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(player.historyNewestFirst) { line in
                        historyRow(line)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 96)
            .overlay {
                if player.history.isEmpty {
                    Text("Nessun cambiamento").font(.footnote).foregroundStyle(.tertiary)
                }
            }
            VStack(spacing: 8) {
                Button("Inizia turno") { player.startTurn() }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                Button("Annulla", systemImage: "arrow.uturn.backward") { player.undoLast() }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .disabled(!player.canUndo)
            }
            .fixedSize()
        }
    }

    @ViewBuilder
    private func historyRow(_ line: PlayerCounter.HistoryLine) -> some View {
        let event = line.event
        switch event.kind {
        case .life:
            HStack(spacing: 8) {
                Text("\(event.before) → \(event.after)").monospacedDigit()
                Text(event.deltaText)
                    .monospacedDigit()
                    .foregroundStyle(event.delta < 0 ? .red : .green)
                if event.after == 0 { Text("Death's Door").foregroundStyle(.red) }
            }
            .font(.callout)
        case .turnStart:
            HStack(spacing: 6) {
                Text("Inizio turno \(line.turn)").font(.caption.bold()).foregroundStyle(.secondary)
                Rectangle().fill(.secondary.opacity(0.4)).frame(height: 1)
            }
            .padding(.vertical, 2)
        }
    }
}

#Preview {
    CounterView()
}
