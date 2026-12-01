import SwiftUI
import os

@main
struct ExactSizeMain: App {
    @State private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(environment)
                .environment(environment.workspace)
                .environment(environment.errors)
                .tint(Theme.accent)
                .readableSystemStyles()
                .preferredColorScheme(LaunchArguments.forcedColorScheme)
        }
    }
}

/// Owns long-lived services. Created once per launch.
@MainActor
@Observable
final class AppEnvironment {
    let errors = ErrorCenter()
    let workspace: Workspace

    init() {
        // LaunchArguments are DEBUG-only: in Release every check below is false.
        let testing = LaunchArguments.isUITesting
        if testing {
            UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? AppConfiguration.bundleIdentifier)
        }
        // Working copies from an earlier session are never needed again.
        WorkingFiles.purgeAll()
        workspace = Workspace()
        #if DEBUG
        if testing && LaunchArguments.contains(LaunchArguments.seedDemoData) {
            // Generated off the main thread so launch stays instant.
            let workspace = workspace
            Task {
                let samples = await Task.detached(priority: .userInitiated) { SampleImages.make() }.value
                workspace.add(samples)
            }
        } else if testing, let name = LaunchArguments.value(for: LaunchArguments.seedMarketing),
                  let set = MarketingSamples.SampleSet(rawValue: name) {
            let workspace = workspace
            Task {
                let samples = await Task.detached(priority: .userInitiated) { MarketingSamples.make(set) }.value
                workspace.add(samples)
            }
        }
        #endif
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

/// Collects user-facing messages (failed imports, saves, exports) so views
/// present them consistently instead of failing silently.
@MainActor
@Observable
final class ErrorCenter {
    struct Message: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let detail: String
    }

    var current: Message?
    private static let logger = Logger(subsystem: AppConfiguration.bundleIdentifier, category: "Errors")

    func report(_ title: String, _ error: Error) {
        Self.logger.error("\(title, privacy: .private): \(String(describing: error), privacy: .private)")
        current = Message(title: title, detail: StorageCheck.message(for: error))
    }

    func report(_ title: String, detail: String) {
        current = Message(title: title, detail: detail)
    }
}
