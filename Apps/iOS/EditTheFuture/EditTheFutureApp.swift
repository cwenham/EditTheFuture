import SwiftUI
import FutureUI

// The iPhone app (docs/UI.md, 9; docs/DESIGN.md, 7): a full editor of scenarios kept in the app's
// Documents folder, where Files can reach them, and a lender of its language model to a paired Mac.

@main
struct EditTheFutureApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .futureStyle(.standard)
                .preferredColorScheme(.dark)
                .task { await model.start() }
        }
        .onChange(of: phase) { _, phase in
            switch phase {
            case .active: model.becameActive()
            case .background: model.wentToBackground()
            default: break
            }
        }
    }
}
