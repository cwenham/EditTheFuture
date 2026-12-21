import SwiftUI
import FutureUI

/// The open scenario, or why there's none, with the scenario list and lending in sheets.
struct RootView: View {
    @Bindable var model: AppModel

    var body: some View {
        Group {
            if let document = model.document {
                PhoneScenarioView(store: document.store,
                                  actions: PhoneActions(openScenarios: { model.showsScenarios = true },
                                                        openLending: { model.showsLending = true },
                                                        lendingNote: model.lending.lendingNote))
                    .id(ObjectIdentifier(document))
                    .sheet(isPresented: $model.showsScenarios) {
                        PhoneScenarioList(store: document.store, actions: model.scenarioActions(),
                                          close: { model.showsScenarios = false })
                    }
            } else if let failure = model.failure {
                ContentUnavailableView {
                    Label("Nothing to Show", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(failure)
                } actions: {
                    Button("Try Again") { Task { await model.start() } }
                }
            } else {
                ProgressView("Opening…")
            }
        }
        .fullScreenCover(isPresented: $model.showsLending) {
            LendingView(lending: model.lending, close: { model.showsLending = false })
        }
    }
}
