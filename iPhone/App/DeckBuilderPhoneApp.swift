import DeckCore
import SwiftUI

@main
struct DeckBuilderPhoneApp: App {
    @State private var model = PhoneModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            DeckListView()
                .environment(model)
        }
        // Tornando all'app si riallinea con la tabella.
        .onChange(of: scenePhase) {
            switch scenePhase {
            case .active:
                model.cloud.startListening()
                Task { await model.cloud.sync() }
            case .background: model.cloud.stopListening()
            default: break
            }
        }
    }
}
