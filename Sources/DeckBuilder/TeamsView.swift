import DeckCore
import SwiftUI

extension AppModel {
    /// Vero per un Grandmaster: agli altri la gestione dei team non si mostra (e il server la rifiuterebbe).
    var canManageTeams: Bool { teamsClient != nil }

    var teamsClient: TeamsClient? {
        #if DEBUG
        if TeamsClient.demoMode != nil { return .demo }
        #endif
        guard let server = cloud.teamsAdmin else { return nil }
        return TeamsClient(server: server) { [cloud] in try await cloud.accessToken(renew: $0) }
    }
}

/// *Condividi con*: nessuno, o uno dei propri team. Non compare se non c'è niente da scegliere.
struct ShareMenu: View {
    let deck: Deck
    let teams: [TeamMembership]
    let share: (DeckAudience) -> Void

    var body: some View {
        let choices = deck.audience.choices(among: teams)
        if !choices.isEmpty {
            Menu("Condividi con") {
                Picker("Condividi con", selection: Binding(get: { deck.audience }, set: { share($0) })) {
                    ForEach(choices, id: \.self) { Text(deck.audience.label(choosing: $0, among: teams)).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        }
    }
}

/// La gestione dei team, per il Grandmaster: a sinistra i team, a destra nome e membri di quello scelto.
struct TeamsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var editor: TeamsEditor
    @State private var selection: String?
    @State private var isCreating = false
    @State private var deleting: TeamsOverview.Team?

    /// Chiamato chiudendo, se qualcosa è cambiato.
    private let changed: () -> Void

    init(client: TeamsClient, changed: @escaping () -> Void) {
        _editor = State(initialValue: TeamsEditor(client: client))
        self.changed = changed
    }

    private var teams: [TeamsOverview.Team] { editor.overview?.teams ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Team").font(.title2.bold())
            Text("I mazzi condivisi con un team li vedono solo i suoi membri. Chi entra o esce se ne accorge entro un’ora.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                list.frame(width: 210)
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(height: 400)
            if let error = editor.error { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if editor.isWorking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Chiudi") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 680)
        .onDisappear { if editor.hasChanged { changed() } }
        .task {
            await editor.load()
            selection = teams.first?.id
            #if DEBUG
            if TeamsClient.demoMode == "new" { (selection, isCreating) = (nil, true) }
            #endif
        }
        .confirmationDialog(
            "Eliminare il team «\(deleting?.name ?? "")»?", isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
        ) { team in
            Button("Elimina", role: .destructive) {
                Task { if await editor.apply(.delete(team: team.id)) { selection = teams.first?.id } }
            }
        } message: { _ in
            Text("Si può eliminare solo un team senza mazzi.")
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            List(teams, selection: $selection) { team in
                VStack(alignment: .leading, spacing: 2) {
                    Text(team.name)
                    Text(team.members.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .tag(team.id)
            }
            .onChange(of: selection) { if selection != nil { isCreating = false } }
            Button("Nuovo team", systemImage: "plus") {
                selection = nil
                isCreating = true
            }
            .disabled(editor.overview == nil)
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let overview = editor.overview {
            if isCreating {
                NewTeamForm(people: overview.people, editor: editor) { name in
                    isCreating = false
                    selection = teams.first { $0.name == name }?.id
                }
            } else if let team = teams.first(where: { $0.id == selection }) {
                TeamForm(team: team, people: overview.people, editor: editor) { deleting = team }.id(team.id)
            } else {
                ContentUnavailableView(
                    teams.isEmpty ? "Nessun team" : "Nessun team scelto", systemImage: "person.3",
                    description: Text(teams.isEmpty ? "Creane uno con «Nuovo team»." : "Scegline uno dall’elenco."))
            }
        } else if editor.error != nil {
            ContentUnavailableView {
                Label("Team non disponibili", systemImage: "wifi.exclamationmark")
            } actions: {
                Button("Riprova") { Task { await editor.load() } }
            }
        } else {
            ProgressView("Leggo i team…")
        }
    }
}

private struct TeamForm: View {
    let team: TeamsOverview.Team
    let people: [TeamsOverview.Person]
    let editor: TeamsEditor
    let delete: () -> Void
    @State private var name = ""

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Form {
            Section("Nome") {
                HStack {
                    TextField("Nome del team", text: $name).labelsHidden().onSubmit(rename)
                    Button("Rinomina", action: rename).disabled(trimmed.isEmpty || trimmed == team.name)
                }
            }
            Section("Membri") {
                ForEach(people) { person in
                    Toggle(isOn: Binding(
                        get: { team.members.contains(person.name) },
                        set: { joins in
                            Task {
                                await editor.apply(joins
                                    ? .add(team: team.id, person: person.name) : .remove(team: team.id, person: person.name))
                            }
                        })
                    ) { PersonLabel(person: person) }
                    .disabled(!team.canToggle(person.name))
                    .help(team.canToggle(person.name) ? "" : "Un team ha almeno un membro.")
                }
            }
            Section {
                Button("Elimina team…", role: .destructive, action: delete)
            }
        }
        .formStyle(.grouped)
        .disabled(editor.isWorking)
        .onChange(of: team.name, initial: true) { name = team.name }
    }

    private func rename() {
        guard !trimmed.isEmpty, trimmed != team.name else { return }
        Task { await editor.apply(.rename(team: team.id, name: trimmed)) }
    }
}

private struct NewTeamForm: View {
    let people: [TeamsOverview.Person]
    let editor: TeamsEditor
    /// Riceve il nome del team creato.
    let created: (String) -> Void
    @State private var name = ""
    @State private var members: Set<String> = []

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Form {
            Section("Nuovo team") { TextField("Nome", text: $name, prompt: Text("Team Rossi")) }
            Section("Membri") {
                ForEach(people) { person in
                    Toggle(isOn: Binding(
                        get: { members.contains(person.name) },
                        set: { if $0 { members.insert(person.name) } else { members.remove(person.name) } })
                    ) { PersonLabel(person: person) }
                }
            }
            Section {
                Button("Crea team") {
                    let name = trimmed
                    Task { if await editor.apply(.create(name: name, people: members.sorted())) { created(name) } }
                }
                .disabled(trimmed.isEmpty || members.isEmpty)
            }
        }
        .formStyle(.grouped)
        .disabled(editor.isWorking)
    }
}

private struct PersonLabel: View {
    let person: TeamsOverview.Person

    var body: some View {
        Text(person.name)
        Text(person.role.label)
    }
}

#if DEBUG
extension TeamsClient {
    /// `DECKBUILDER_TEAMS` apre la schermata all'avvio (`=new` su un team nuovo).
    static var demoMode: String? { ProcessInfo.processInfo.environment["DECKBUILDER_TEAMS"] }

    /// Solo per guardare la schermata: dati inventati, nessuna richiesta vera, nessuna modifica.
    static let demo = TeamsClient(server: URL(string: "https://demo.invalid/")!, token: { _ in "" }) { request in
        guard request.httpMethod == "GET" else { return (Data(#"{"message":"È solo una prova: qui non si cambia nulla."}"#.utf8), 400) }
        return (Data("""
            {"people":[{"name":"Anna","role":"grandmaster"},{"name":"Bruno","role":"apprendice"},{"name":"Carla","role":"apprendice"}],
            "teams":[{"id":"a","name":"Team Rossi","members":["Anna","Bruno"]},{"id":"b","name":"Torneo di marzo","members":["Carla"]}]}
            """.utf8), 200)
    }
}
#endif
