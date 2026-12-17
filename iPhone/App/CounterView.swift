import DeckCore
import SwiftUI

/// Il contatore di vita per due giocatori, pensato per essere tenuto da uno solo: «Io» in basso, «Te» in alto,
/// rivolto verso l'avversario, ognuno con il suo colore. Le variazioni di vita entrano nello storico quando la vita sta
/// ferma per un attimo (`PlayerCounter.settleDelay`). Slegato dai mazzi; lo stato si salva solo su questo iPhone.
struct CounterView: View {
    static let storageKey = "lifeCounter"
    /// I nomi e i colori dei giocatori, nell'ordine di `LifeCounter.players`. Niente rosso: è di Death's Door.
    static let names = ["Te", "Io"]
    static let colors = [Color.orange, Color.cyan]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("keepScreenOn") private var keepScreenOn = false
    /// La metà dell'avversario è rivolta verso di lui, per il telefono sul tavolo; dal menu si raddrizza.
    @AppStorage("counterFlipOpponent") private var flipOpponent = true
    @State private var game = LifeCounter.restored(from: UserDefaults.standard.data(forKey: storageKey))
    @State private var confirmingNewGame = false
    @State private var showingHistory = false

    var body: some View {
        VStack(spacing: 0) {
            PlayerHalf(player: $game.players[0], name: Self.names[0], color: Self.colors[0])
                .rotationEffect(.degrees(flipOpponent ? 180 : 0))
                .background { halfBackground(0) }
            controls
            PlayerHalf(player: $game.players[1], name: Self.names[1], color: Self.colors[1])
                .background { halfBackground(1) }
        }
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .onChange(of: game) { UserDefaults.standard.set(game.encoded(), forKey: Self.storageKey) }
        // Una variazione di vita si scrive nello storico quando la vita sta ferma: qui si aspetta e si chiude.
        .task(id: game.pendingDate) {
            while let date = game.pendingDate, !Task.isCancelled {
                let wait = date.addingTimeInterval(PlayerCounter.settleDelay).timeIntervalSinceNow
                try? await Task.sleep(for: .seconds(max(wait, 0) + 0.05))
                guard !Task.isCancelled else { return }
                game.settle()
            }
        }
        .onAppear(perform: applyScreenSetting)
        .onChange(of: keepScreenOn) { applyScreenSetting() }
        .onChange(of: scenePhase) { if scenePhase == .active { applyScreenSetting() } }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        #if DEBUG
        // Solo per provare: PHONE_COUNTER=history apre anche lo storico.
        .task { if ProcessInfo.processInfo.environment["PHONE_COUNTER"] == "history" { showingHistory = true } }
        #endif
        .sheet(isPresented: $showingHistory) {
            CounterHistoryView(lines: game.historyNewestFirst)
                .presentationDetents([.medium, .large])
                .preferredColorScheme(.dark)
        }
    }

    /// Il colore del giocatore, fino ai bordi dello schermo; rosso a Death's Door. Sta fuori dalla metà, che può
    /// essere capovolta, perché il bordo sicuro da coprire è quello vero.
    private func halfBackground(_ index: Int) -> some View {
        let dying = game.players[index].isAtDeathsDoor
        return (dying ? Color.red.opacity(0.35) : Self.colors[index].opacity(0.2))
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.2), value: dying)
    }

    private var controls: some View {
        HStack(spacing: 0) {
            controlButton("Chiudi", symbol: "xmark") { dismiss() }
            Spacer()
            controlButton("Annulla l'ultimo cambiamento", symbol: "arrow.uturn.backward") { game.undoLast() }
                .disabled(!game.canUndo)
            Spacer()
            screenButton
            Spacer()
            controlButton("Storico", symbol: "clock.arrow.circlepath") {
                game.settle(force: true)
                showingHistory = true
            }
            Spacer()
            Menu {
                Toggle("Capovolgi l'avversario", systemImage: "arrow.up.arrow.down", isOn: $flipOpponent)
                Button("Nuova partita", systemImage: "arrow.counterclockwise", role: .destructive) {
                    confirmingNewGame = true
                }
            } label: {
                controlIcon("ellipsis")
            }
            .accessibilityLabel("Altro")
        }
        .tint(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 2)
        .confirmationDialog("Iniziare una nuova partita?", isPresented: $confirmingNewGame, titleVisibility: .visible) {
            Button("Nuova partita", role: .destructive) { game.newGame() }
        } message: {
            Text("La vita torna a 20 per entrambi e lo storico si azzera.")
        }
    }

    /// Tiene acceso lo schermo; è la stessa opzione delle Impostazioni.
    private var screenButton: some View {
        Button { keepScreenOn.toggle() } label: {
            Label(keepScreenOn ? "Schermo acceso" : "Schermo auto", systemImage: keepScreenOn ? "sun.max.fill" : "moon.zzz")
                .font(.subheadline.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(keepScreenOn ? Color.black : .white)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(keepScreenOn ? Color.yellow : .white.opacity(0.15), in: .capsule)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Schermo sempre acceso")
        .accessibilityValue(keepScreenOn ? "Attivo" : "Non attivo")
    }

    private func controlButton(_ label: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { controlIcon(symbol) }.accessibilityLabel(label)
    }

    private func controlIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.headline).frame(width: 44, height: 44).contentShape(.rect)
    }

    /// Lo schermo resta acceso solo qui, e solo se l'opzione è attiva.
    private func applyScreenSetting() {
        UIApplication.shared.isIdleTimerDisabled = keepScreenOn
    }
}

/// La metà di un giocatore: il nome e la vita (tocca a sinistra per −1, a destra per +1).
private struct PlayerHalf: View {
    @Binding var player: PlayerCounter
    let name: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(name).font(.headline).foregroundStyle(color)
            life.frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
}

/// Lo storico unico dei due giocatori, dal più recente, con l'ora di ogni cambiamento.
private struct CounterHistoryView: View {
    let lines: [LifeCounter.HistoryLine]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(lines) { line in
                row(line)
            }
            .overlay {
                if lines.isEmpty {
                    ContentUnavailableView("Nessun cambiamento", systemImage: "clock",
                                           description: Text("Qui compaiono i cambi di vita."))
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
            if let player = line.player {
                Text(CounterView.names[player])
                    .font(.subheadline.bold())
                    .foregroundStyle(CounterView.colors[player])
                    .frame(width: 28, alignment: .leading)
            }
            switch event.kind {
            case .life:
                Text("\(event.before) → \(event.after)").monospacedDigit()
                Text(event.deltaText)
                    .monospacedDigit()
                    .foregroundStyle(event.delta < 0 ? .red : .green)
                if event.after == 0 { Text("Death's Door").foregroundStyle(.red) }
            case .turnStart:
                Text("Turno \(line.line.turn)").font(.subheadline.bold()).foregroundStyle(.secondary)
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
