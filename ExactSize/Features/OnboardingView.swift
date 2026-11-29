// Module: onboarding. Removed by the generator when disabled.
import SwiftUI

/// A short first-launch introduction. Keep it to three pages or fewer, never
/// ask for permissions here (ask in context instead), and always allow skipping.
struct OnboardingView: View {
    struct Page: Identifiable {
        var id: String { title }
        var symbol: String
        var title: String
        var message: String
    }

    var pages: [Page] = [
        Page(symbol: "arrow.down.right.and.arrow.up.left.square", title: "Welcome to \(AppConfiguration.displayName)", message: "Photo rejected for being too big? ExactSize makes a copy that fits."),
        Page(symbol: "gauge.with.dots.needle.33percent", title: "Import, configure, export", message: "Pick photos, choose a limit like 200 KB, then save or share. Every file is measured."),
        Page(symbol: "lock.shield", title: "Private and offline", message: "Everything stays on this device. Originals are never changed."),
    ]
    var onFinish: () -> Void

    @State private var index = 0

    var body: some View {
        VStack(spacing: 24) {
            HStack {
                Spacer()
                Button("Skip", action: onFinish)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("onboarding.skip")
            }
            TabView(selection: $index) {
                ForEach(Array(pages.enumerated()), id: \.element.id) { offset, page in
                    VStack(spacing: 16) {
                        Image(systemName: page.symbol)
                            .font(.system(size: 64, weight: .light))
                            .foregroundStyle(Theme.accent)
                            .accessibilityHidden(true)
                        Text(page.title).font(.title.weight(.bold)).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(page.message).font(.body).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding()
                    .accessibilityElement(children: .combine)
                    .tag(offset)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                if index < pages.count - 1 {
                    withAnimation { index += 1 }
                } else {
                    onFinish()
                }
            } label: {
                Text(index < pages.count - 1 ? "Continue" : "Get started")
                    .font(.headline)
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .accessibilityIdentifier("onboarding.continue")
        }
        .padding()
        .appBackground()
    }
}
