import Foundation
import SwiftUI

/// Keys for lightweight preferences stored in `UserDefaults`.
enum SettingsKey {
    static let hasCompletedOnboarding = "state.hasCompletedOnboarding"
}

/// Launch arguments used by UI tests and screenshot automation.
///
/// These are honoured in DEBUG builds only. Release builds ignore them so a
/// shipped app can never have its
/// preferences wiped or sample photos injected by launch arguments.
enum LaunchArguments {
    static let uiTesting = "-J2UITesting"
    static let seedDemoData = "-J2SeedDemoData"
    static let skipOnboarding = "-J2SkipOnboarding"
    static let appearance = "-J2Appearance"
    /// `-J2SeedMarketing hero|batch`: App Store capture photos (DEBUG only).
    static let seedMarketing = "-J2SeedMarketing"

    static func contains(_ argument: String) -> Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains(argument)
        #else
        return false
        #endif
    }

    /// The value following `argument`, e.g. `-J2Appearance dark`.
    static func value(for argument: String) -> String? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: argument), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
        #else
        return nil
        #endif
    }

    static var isUITesting: Bool { contains(uiTesting) }

    /// Forced colour scheme for appearance testing (DEBUG only).
    static var forcedColorScheme: ColorScheme? {
        switch value(for: appearance) {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }
}
