import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("How ExactSize works") {
                    howItWorks("gauge.with.dots.needle.33percent", "Size limits are exact",
                               "Every saved file is measured. If a limit can't be met without ruining the photo, ExactSize tells you instead of guessing.")
                    howItWorks("wand.and.rays", "Quality first",
                               "JPEG and HEIC quality is lowered first, in small steps. Dimensions are reduced only when quality alone isn't enough.")
                    howItWorks("lock.shield", "Originals are safe",
                               "ExactSize works on private copies and never edits or deletes the photos in your library or files.")
                    howItWorks("wifi.slash", "Completely offline",
                               "No account, no uploads, no tracking. Working copies are deleted when you start over or reopen the app.")
                }
                Section("About") {
                    LabeledContent("Version", value: AppEnvironment.appVersion)
                    NavigationLink("Privacy policy") { PrivacyPolicyView() }
                        .accessibilityIdentifier("settings.privacyPolicy")
                    Link("Support", destination: AppConfiguration.supportURL)
                    if let mail = URL(string: "mailto:\(AppConfiguration.supportEmail)") {
                        Link("Email \(AppConfiguration.supportEmail)", destination: mail)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("settings.done")
                }
            }
        }
    }

    private func howItWorks(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Theme.accent).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// In-app privacy policy (App Store Review Guideline 5.1.1(i)). Keep it
/// identical to the hosted policy at `AppConfiguration.privacyPolicyURL`
/// (source: docs/PRIVACY_POLICY.md).
struct PrivacyPolicyView: View {
    private let sections: [(String, String)] = [
        ("Summary", "\(AppConfiguration.displayName) doesn't collect, receive, sell or share any personal data. There is no account, advertising, analytics or tracking, and the app makes no network connections."),
        ("Your photos", "Photos you choose are copied into the app's private temporary storage on your device so they can be resized. Your originals in Photos and Files are never modified or deleted. Working copies and results are deleted when you start over and whenever the app is opened again."),
        ("Photo library access", "Importing uses the system photo picker, which shares only the photos you select. If you tap Save to Photos, the app asks for permission to add photos; it never reads your library."),
        ("Metadata", "By default the app leaves location, camera and date information out of the files it creates. You can choose to keep it."),
        ("Settings", "Your last-used size, dimension and format choices are stored on your device so they're ready next time."),
        ("Contact", AppConfiguration.supportEmail)
    ]

    var body: some View {
        List {
            ForEach(sections, id: \.0) { section in
                Section(section.0) { Text(section.1).font(.subheadline) }
            }
            Section {
                Link("Read the full policy online", destination: AppConfiguration.privacyPolicyURL)
            }
        }
        .navigationTitle("Privacy policy")
    }
}
