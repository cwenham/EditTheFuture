import SwiftUI
import FutureKit

/// The phone's scenario menu (docs/UI.md, 9): the scenarios in the folder, to switch between, and a
/// new scenario, a copy, or this one's name, start, currency and seed, in the Mac's form.
public struct PhoneScenarioList: View {
    @Bindable var store: ScenarioStore
    let actions: ScenarioMenuActions
    let close: () -> Void

    public init(store: ScenarioStore, actions: ScenarioMenuActions, close: @escaping () -> Void) {
        self.store = store
        self.actions = actions
        self.close = close
    }

    public var body: some View {
        let current = actions.current()
        NavigationStack {
            List {
                Section("Scenarios") {
                    ForEach(actions.scenarios(), id: \.url) { package in
                        Button {
                            if package != current { actions.open(package) }
                            close()
                        } label: {
                            HStack {
                                Text(package.name).futureFont(16)
                                Spacer()
                                if package == current {
                                    Image(systemName: "checkmark").foregroundStyle(Theme.proposal)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(package == current ? .isSelected : [])
                    }
                }
                Section {
                    Button { store.openScenarioForm(.new, actions: actions) } label: {
                        Label("New Scenario…", systemImage: "plus")
                    }
                    Button { store.openScenarioForm(.duplicate, actions: actions) } label: {
                        Label("Duplicate “\(store.name)”…", systemImage: "plus.square.on.square")
                    }
                    Button { store.openScenarioForm(.edit, actions: actions) } label: {
                        Label("Edit “\(store.name)”…", systemImage: "pencil")
                    }
                    if let request = store.trustRequest {
                        Button { store.allowHeldScenario() } label: {
                            Label("Allow Scripts and Feeds", systemImage: "hand.raised")
                        }
                        .accessibilityHint(request.text)
                    }
                } footer: {
                    Text("Scenarios are folders in Files, under On My iPhone › Edit The Future › Scenarios.")
                        .futureFont(12)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.panel)
            .navigationTitle("Scenarios")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
            }
            .sheet(isPresented: Binding(get: { store.scenarioForm != nil }, set: { if !$0 { store.closeScenarioForm() } })) {
                ScrollView {
                    ScenarioFormView(store: store, actions: actions)
                        .padding(20)
                }
                .background(Theme.panel)
                .presentationDetents([.large])
                .futureAppearance()
                // A new scenario or a copy opens in place of this one; the list has done its work.
                .onDisappear { if actions.current() != current { close() } }
            }
        }
        .foregroundStyle(Theme.text)
        .futureAppearance()
    }
}
