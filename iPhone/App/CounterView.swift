import DeckCore
import SwiftUI

/// Il contatore di vita e mana per due giocatori, pensato per essere tenuto da uno solo: «Io» in basso, «Te» in alto,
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
            PlayerHalf(player: $game.players[0], name: Self.names[0], color: Self.colors[0], showsMana: false)
                .rotationEffect(.degrees(flipOpponent ? 180 : 0))
                .background { halfBackground(0) }
            controls
            PlayerHalf(player: $game.players[1], name: Self.names[1], color: Self.colors[1], showsMana: true)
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
            Text("La vita torna a 20 per entrambi; storico e mana si azzerano.")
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

/// La metà di un giocatore: il nome, la vita (tocca a sinistra per −1, a destra per +1) e il mana in basso.
private struct PlayerHalf: View {
    @Binding var player: PlayerCounter
    let name: String
    let color: Color
    /// Il mana si conta solo per sé: la metà dell'avversario ha la sola vita.
    let showsMana: Bool

    var body: some View {
        VStack(spacing: 4) {
            // Il nome lascia il posto al conto dei tocchi di fila, che altrimenti gli si sovrapporrebbe.
            Text(name).font(.headline).foregroundStyle(color).opacity(player.pendingDelta == nil ? 1 : 0)
            life.frame(maxHeight: .infinity)
            if showsMana { mana }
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
        // Più in alto del numero, al posto del nome: così non lo copre.
        .overlay(alignment: .top) { pendingBadge.offset(y: -26) }
        .animation(.snappy, value: player.pendingDelta)
        .sensoryFeedback(.selection, trigger: player.life)
    }

    /// Il conto dei tocchi di fila (es. −7), sopra la vita finché la variazione non entra nello storico: chi toglie
    /// tanto non deve contare i tocchi. Non riceve tocchi: sotto ci sono i pulsanti della vita.
    @ViewBuilder
    private var pendingBadge: some View {
        if let delta = player.pendingDelta {
            Text(delta > 0 ? "+\(delta)" : delta < 0 ? "\u{2212}\(-delta)" : "0")
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(delta)))
                .foregroundStyle(.white)
                .allowsHitTesting(false)
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel("Variazione in corso di \(name)")
                .accessibilityValue("\(delta)")
        }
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

    /// Il mana si conta a mano e si legge come sulle carte: `corrente / totale`, il corrente in un cerchio pieno (può
    /// superare il totale) e il totale in un cerchio vuoto. Sotto, il pulsante che riporta il corrente al totale.
    private var mana: some View {
        VStack(spacing: 2) {
            HStack(spacing: 2) {
                stepButton("Togli 1 mana", symbol: "minus") { player.adjustMana(by: -1) }
                    .disabled(player.manaAvailable == 0)
                manaCircle(player.manaAvailable, filled: true, label: "Mana corrente di \(name)")
                stepButton("Aggiungi 1 mana", symbol: "plus") { player.adjustMana(by: 1) }
                    .disabled(player.manaAvailable == PlayerCounter.maxMana)
                Capsule()
                    .fill(Self.manaInk.opacity(0.7))
                    .frame(width: 4, height: 48)
                    .rotationEffect(.degrees(20))
                    .padding(.horizontal, 4)
                    .accessibilityHidden(true)
                stepButton("Togli 1 al mana totale", symbol: "minus") { player.adjustManaTotal(by: -1) }
                    .disabled(player.manaTotal == 0)
                manaCircle(player.manaTotal, filled: false, label: "Mana totale di \(name)")
                stepButton("Aggiungi 1 al mana totale", symbol: "plus") { player.adjustManaTotal(by: 1) }
                    .disabled(player.manaTotal == PlayerCounter.maxMana)
            }
            resetManaButton
        }
        .padding(.horizontal, 6)
        .padding(.top, 8)
        .background(.black.opacity(0.55), in: .rect(cornerRadius: 18))
    }

    /// Il grigio chiaro dei simboli del mana.
    private static let manaInk = Color(white: 0.8)

    private func manaCircle(_ value: Int, filled: Bool, label: String) -> some View {
        ZStack {
            if filled {
                Circle().fill(Self.manaInk)
            } else {
                Circle().strokeBorder(Self.manaInk, lineWidth: 5)
            }
            Text("\(value)")
                .font(.system(size: 34, weight: .bold, design: .serif))
                // Come nel gioco, 6 e 9 sono sottolineati per non confonderli capovolti.
                .underline(value == 6 || value == 9)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(filled ? Color.black : Self.manaInk)
        }
        .frame(width: 62, height: 62)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(value)")
    }

    /// Un − o un +. Tenendolo premuto il cambiamento si ripete.
    private func stepButton(_ label: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3.bold()).frame(width: 40, height: 62).contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .buttonRepeatBehavior(.enabled)
        .tint(.white)
        .accessibilityLabel(label)
    }

    /// Riporta il mana corrente al totale.
    private var resetManaButton: some View {
        Button { player.resetMana() } label: {
            Label("Reset", systemImage: "arrow.counterclockwise")
                .font(.subheadline.bold())
                .frame(minWidth: 120, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .tint(.white)
        .disabled(player.manaAvailable == player.manaTotal)
        .accessibilityLabel("Reset del mana di \(name)")
        .accessibilityHint("Riporta il mana corrente al totale")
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
