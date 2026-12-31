import DeckCore
import SwiftUI

/// Le opzioni dell'orologio da scacchi del contatore: le stesse nelle Impostazioni e nel menu del contatore.
struct ClockOptions: View {
    static let enabledKey = "counterClock"
    static let minutesKey = "counterClockMinutes"
    static let incrementKey = "counterClockIncrement"

    @AppStorage(enabledKey) private var enabled = false
    @AppStorage(minutesKey) private var minutes = ChessClock.Settings.defaultMinutes
    @AppStorage(incrementKey) private var increment = ChessClock.Settings.defaultIncrement

    var body: some View {
        Toggle("Orologio", systemImage: "timer", isOn: $enabled)
        if enabled {
            Picker("Tempo per giocatore", systemImage: "hourglass", selection: $minutes) {
                ForEach(ChessClock.Settings.minuteChoices, id: \.self) { Text("\($0) minuti").tag($0) }
            }
            .pickerStyle(.menu)
            Picker("Incremento", systemImage: "goforward.plus", selection: $increment) {
                ForEach(ChessClock.Settings.incrementChoices, id: \.self) {
                    Text($0 == 0 ? "Nessuno" : "\($0) secondi").tag($0)
                }
            }
            .pickerStyle(.menu)
        }
    }
}

/// La fascia dell'orologio di un giocatore, al posto del nome: a sinistra chi è e che cosa fa il tocco, a destra il
/// tempo. Si accende con il colore del giocatore quando tocca a lui, in rosso quando manca meno di un minuto;
/// in pausa resta il contorno.
struct ClockBand: View {
    let clock: ChessClock
    /// Il posto del giocatore in `LifeCounter.players`.
    let index: Int
    let name: String
    let color: Color
    /// Il conto dei tocchi di fila sulla vita, che per un attimo prende il posto del nome.
    let pendingText: String?
    let action: () -> Void

    var body: some View {
        // Da fermo l'orologio non cambia: si ridisegna solo mentre scorre.
        if clock.expiryDate != nil {
            TimelineView(.periodic(from: .now, by: 0.2)) { band(at: $0.date) }
        } else {
            band(at: .now)
        }
    }

    private func band(at now: Date) -> some View {
        let status = clock.status(index, at: now)
        let low = clock.isLow(index, at: now)
        let lit = status == .running || status == .expired
        let ink = !lit ? color : low ? .white : .black
        return Button(action: action) {
            HStack(spacing: 8) {
                if let pendingText {
                    Text(pendingText).font(.system(size: 30, weight: .heavy, design: .rounded)).monospacedDigit()
                } else {
                    Text(name).font(.headline)
                    if let hint = Self.hint(status) { Text(hint).font(.subheadline) }
                }
                Spacer(minLength: 4)
                Text(ChessClock.text(clock.remaining(index, at: now)))
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(ink)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(lit ? (low ? Color(red: 0.8, green: 0.13, blue: 0.1) : color) : .white.opacity(0.08),
                        in: .rect(cornerRadius: 16))
            .overlay {
                if status == .paused { RoundedRectangle(cornerRadius: 16).strokeBorder(color, lineWidth: 2) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Orologio di \(name)")
        .accessibilityValue([ChessClock.text(clock.remaining(index, at: now)), Self.hint(status)]
            .compactMap(\.self).joined(separator: ", "))
    }

    private static func hint(_ status: ChessClock.Status) -> String? {
        switch status {
        case .ready: "comincia"
        case .running: "passa il turno"
        case .paused: "in pausa"
        case .expired: "tempo scaduto"
        case .waiting: nil
        }
    }
}
