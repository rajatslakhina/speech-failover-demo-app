import SwiftUI
import SpeechFailover
import SpeechFailoverUI

@main
struct DemoApp: App {
    /// `-scenario <id>` on launch selects a scenario and runs it immediately (used for screenshots).
    private let launchScenario = UserDefaults.standard.string(forKey: "scenario")

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                FailoverPlaygroundView(
                    scenarios: DemoScenarios.all,
                    initialScenarioID: launchScenario,
                    autoRun: launchScenario != nil)
                    .navigationTitle("Speech failover")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}
