import AppKit
import DeckCore
import SwiftUI
import UniformTypeIdentifiers

/// La partita aperta nel foglio: un registro appena letto, o una già salvata.
private enum GameEdit: Identifiable {
    case new(GameLog)
    case saved(Game)

    var id: String {
        switch self {
        case .new(let log): "nuova \(log.player) \(log.playedAt?.description ?? "")"
        case .saved(let game): game.id.uuidString
        }
    }
}

/// Le partite importate dai registri di PSO, raggruppate per mazzo.
struct GamesView: View {
    @Environment(AppModel.self) private var model
    @State private var choosingFile = false
    @State private var editing: GameEdit?
    @State private var deleting: Game?
    @State private var failure = ""

    var body: some View {
        @Bindable var model = model
        let shown = model.library.games.filter { model.gamesDeckID == nil || $0.deckID == model.gamesDeckID }
        let groups = GameGroup.group(shown, decks: model.decks.map(\.id))
        Group {
            if groups.isEmpty {
                ContentUnavailableView {
                    Label("Nessuna partita", systemImage: "flag.checkered")
                } description: {
                    Text("Su PSO apri il replay, Log Events ▸ Download .txt (o Copy log), poi importalo qui.")
                } actions: {
                    Button("Apri registro…") { choosingFile = true }.buttonStyle(.borderedProminent)
                    Button("Incolla registro") { paste() }
                }
            } else {
                List {
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.games) { row($0) }
                        } header: {
                            header(group)
                        }
                    }
                }
            }
        }
        .navigationTitle("Partite")
        .navigationSubtitle(shown.isEmpty ? "" : GameRecord(shown).text)
        .toolbar {
            ToolbarItemGroup {
                Picker("Mazzo", selection: $model.gamesDeckID) {
                    Text("Tutti i mazzi").tag(UUID?.none)
                    ForEach(model.decks) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                Button("Apri registro…", systemImage: "doc.badge.plus") { choosingFile = true }
                    .help("Importa una partita dal file .txt di PSO")
                Button("Incolla registro", systemImage: "doc.on.clipboard") { paste() }
                    .help("Importa il registro copiato con Copy log")
            }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.plainText]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                read(try String(contentsOf: url, encoding: .utf8))
            } catch {
                failure = error.localizedDescription
            }
        }
        .sheet(item: $editing) { GameSheet(edit: $0) }
        .confirmationDialog(
            "Eliminare la partita?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { game in
            Button("Elimina", role: .destructive) { model.library.delete(game) }
        } message: { _ in
            Text("Sarà eliminata anche dagli altri dispositivi.")
        }
        .alert("Registro non importato", isPresented: Binding(
            get: { !failure.isEmpty }, set: { if !$0 { failure = "" } })
        ) {
            Button("OK") {}
        } message: {
            Text(failure)
        }
    }

    private func header(_ group: GameGroup) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.deck(group.deckID)?.name ?? "Mazzo eliminato")
            Text("\(group.record.text) — \(group.byOpponentAvatar)")
                .font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ game: Game) -> some View {
        HStack {
            Text(game.outcome?.label ?? "—")
                .bold()
                .foregroundStyle(game.outcome == .win ? .green : game.outcome == .loss ? .red : .secondary)
                .frame(width: 50, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text("contro \(game.opponent)" + (game.opponentAvatar.map { " (\($0))" } ?? ""))
                Text(details(game)).font(.caption).foregroundStyle(.secondary)
                if let note = game.note { Text(note).font(.caption) }
            }
            Spacer()
            if let link = game.link {
                Link("Replay", destination: link)
            }
            Menu("Altro", systemImage: "ellipsis.circle") {
                Button("Modifica…") { editing = .saved(game) }
                Button("Elimina…", role: .destructive) { deleting = game }
            }
            .labelStyle(.iconOnly)
            .fixedSize()
        }
        .contextMenu {
            Button("Modifica…") { editing = .saved(game) }
            Button("Elimina…", role: .destructive) { deleting = game }
        }
    }

    private func details(_ game: Game) -> String {
        var parts = [game.playedAt.formatted(date: .abbreviated, time: .shortened), game.player]
        if let first = game.wentFirst { parts.append(first ? "ha iniziato" : "secondo") }
        if let turns = game.turns { parts.append("\(turns) turni") }
        if let life = game.life, let other = game.opponentLife { parts.append("vita \(life)–\(other)") }
        if let duration = game.duration { parts.append("\(duration / 60) min") }
        return parts.joined(separator: " · ")
    }

    private func paste() {
        read(NSPasteboard.general.string(forType: .string) ?? "")
    }

    private func read(_ text: String) {
        do { editing = .new(try GameLog(text)) } catch { failure = error.localizedDescription }
    }
}

/// Il mazzo lo sceglie la persona; il resto arriva dal registro e si può correggere.
private struct GameSheet: View {
    let edit: GameEdit
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var deckID: UUID?
    @State private var outcome: Game.Outcome?
    @State private var playedAt = Date.now
    @State private var link = ""
    @State private var note = ""
    @State private var duplicate = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.bold())
            Text(summary).foregroundStyle(.secondary)
            Form {
                Picker("Mazzo", selection: $deckID) {
                    Text("Scegli…").tag(UUID?.none)
                    ForEach(model.decks) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                Picker("Esito", selection: $outcome) {
                    Text("Non indicato").tag(Game.Outcome?.none)
                    ForEach(Game.Outcome.allCases, id: \.self) { Text($0.label).tag(Game.Outcome?.some($0)) }
                }
                DatePicker("Data", selection: $playedAt)
                TextField("Link del replay (facoltativo)", text: $link)
                if !link.isEmpty && Game.replayLink(link) == nil {
                    Text("Serve il link https di un replay di PSO.").font(.caption).foregroundStyle(.red)
                }
                TextField("Nota", text: $note)
            }
            if duplicate {
                Text("Questa partita è già stata importata.").font(.caption).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Annulla") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Salva") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(deckID == nil || (!link.isEmpty && Game.replayLink(link) == nil))
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear(perform: load)
    }

    private var title: String {
        switch edit {
        case .new: "Nuova partita"
        case .saved: "Modifica partita"
        }
    }

    private var summary: String {
        let (player, opponent, avatar, opponentAvatar) = switch edit {
        case .new(let log): (log.player, log.opponent, log.avatar, log.opponentAvatar)
        case .saved(let game): (game.player, game.opponent, game.avatar, game.opponentAvatar)
        }
        func name(_ player: String, _ avatar: String?) -> String { player + (avatar.map { " (\($0))" } ?? "") }
        return "\(name(player, avatar)) contro \(name(opponent, opponentAvatar))"
    }

    private func load() {
        switch edit {
        case .new(let log):
            deckID = model.gamesDeckID
            outcome = log.outcome
            playedAt = log.playedAt ?? .now
        case .saved(let game):
            deckID = model.deck(game.deckID) == nil ? nil : game.deckID
            outcome = game.outcome
            playedAt = game.playedAt
            link = game.link?.absoluteString ?? ""
            note = game.note ?? ""
        }
    }

    private func save() {
        guard let deckID else { return }
        var game: Game
        switch edit {
        case .new(let log):
            game = log.game(deck: deckID)
        case .saved(let saved):
            game = saved
            game.deckID = deckID
        }
        game.outcome = outcome
        game.playedAt = playedAt
        game.link = Game.replayLink(link)
        game.note = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
        if model.library.saveGame(game) { dismiss() } else { duplicate = true }
    }
}
