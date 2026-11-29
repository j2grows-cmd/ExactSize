import SwiftUI
import UIKit

/// Design tokens. Replace the palette for each product; keep the contrast notes:
/// every text colour is checked against WCAG AA (≥ 4.5:1) on its surfaces, and
/// the accessibility audit gate in CI verifies rendered contrast.
enum Theme {
    static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    static func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> UIColor {
        UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a)
    }

    // Brand: generated from your configuration into BrandPalette.swift.
    static let brandDeep = dynamic(light: BrandPalette.deep.light, dark: BrandPalette.deep.dark)
    static let brandPrimary = dynamic(light: BrandPalette.primary.light, dark: BrandPalette.primary.dark)
    static let accent = dynamic(light: BrandPalette.accent.light, dark: BrandPalette.accent.dark) // ≥4.5:1 on background and cards (checked by the generator)
    static let accentSoft = dynamic(light: BrandPalette.accentSoft.light, dark: BrandPalette.accentSoft.dark)
    static let highlight = dynamic(light: BrandPalette.highlight.light, dark: BrandPalette.highlight.dark)
    static let highlightSoft = dynamic(light: BrandPalette.highlightSoft.light, dark: BrandPalette.highlightSoft.dark)
    /// Text and icons on an accent-filled button (white or near-black, whichever reaches 4.5:1).
    static let onAccent = dynamic(light: BrandPalette.onAccent.light, dark: BrandPalette.onAccent.dark)

    // Surfaces
    // Neutral with a faint indigo cast, so photos are judged on a calm background.
    static let background = dynamic(light: rgb(244, 244, 249), dark: rgb(9, 9, 16))
    static let surface = dynamic(light: .white, dark: rgb(24, 24, 36))
    static let elevatedSurface = dynamic(light: rgb(239, 239, 247), dark: rgb(36, 36, 52))
    static let separator = dynamic(light: rgb(216, 216, 230), dark: rgb(54, 54, 74))
    static let secondaryText = dynamic(light: rgb(76, 76, 98), dark: rgb(176, 176, 200)) // ≥7:1 on surfaces, ≥6.5:1 on elevated surfaces

    // Status (always paired with icons/text, never colour alone). Light values ≥4.5:1 on white.
    static let success = dynamic(light: rgb(12, 118, 80), dark: rgb(64, 208, 150))
    static let warning = dynamic(light: rgb(160, 90, 0), dark: rgb(255, 184, 76))
    static let danger = dynamic(light: rgb(190, 50, 44), dark: rgb(255, 118, 108))

    static let brandGradient = LinearGradient(colors: [brandDeep, brandPrimary, accent.opacity(0.85)], startPoint: .topLeading, endPoint: .bottomTrailing)

    static let cornerRadius: CGFloat = 18
    static let spacing: CGFloat = 16
}

// MARK: - Cards

struct CardModifier: ViewModifier {
    var padding: CGFloat = Theme.spacing

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).strokeBorder(Theme.separator.opacity(0.6), lineWidth: 0.5))
            .shadow(color: Color.black.opacity(0.06), radius: 10, x: 0, y: 4)
    }
}

extension View {
    func card(padding: CGFloat = Theme.spacing) -> some View { modifier(CardModifier(padding: padding)) }

    /// Standard screen background.
    func appBackground() -> some View {
        background(Theme.background.ignoresSafeArea())
    }
}

struct SectionHeader: View {
    var title: String
    var symbol: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            if let symbol {
                Image(systemName: symbol).foregroundStyle(Theme.accent).accessibilityHidden(true)
            }
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.subheadline.weight(.medium))
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .tint(Theme.accent)
            }
        }
    }
}

struct ProBadge: View {
    var body: some View {
        Text("PRO")
            .font(.caption2.weight(.heavy))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(.white)
            .background(Theme.brandGradient, in: Capsule())
            .accessibilityLabel("Pro feature")
    }
}

struct EmptyStateView: View {
    var symbol: String
    var title: String
    var message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            Text(title).font(.headline).multilineTextAlignment(.center)
            Text(message).font(.subheadline).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle).foregroundStyle(Theme.onAccent)
                }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .padding(.top, 4)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity)
    }
}

/// Subtle animated backdrop used behind hero cards. Disabled with Reduce Motion.
struct AnimatedBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Theme.brandGradient
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(Color.white.opacity(0.05 + Double(index) * 0.02))
                        .frame(width: proxy.size.width * (0.6 + CGFloat(index) * 0.25))
                        .offset(x: cos(phase + CGFloat(index) * 2) * 30 + proxy.size.width * (CGFloat(index) - 1) * 0.35,
                                y: sin(phase + CGFloat(index)) * 20 - proxy.size.height * 0.35)
                        .blur(radius: 20)
                }
                WaveShape(phase: phase)
                    .fill(Color.white.opacity(0.08))
                    .frame(height: proxy.size.height * 0.35)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .clipped()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 14).repeatForever(autoreverses: false)) {
                phase = .pi * 2
            }
        }
        .accessibilityHidden(true)
    }
}

struct WaveShape: Shape {
    var phase: CGFloat
    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.midY))
        for x in stride(from: 0, through: rect.width, by: 4) {
            let relative = x / max(rect.width, 1)
            let y = rect.midY + sin(relative * .pi * 2 + phase) * rect.height * 0.18
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        path.addLine(to: CGPoint(x: 0, y: rect.height))
        path.closeSubpath()
        return path
    }
}

struct StatTile: View {
    var title: String
    var value: String
    var symbol: String
    var tint: Color = Theme.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(tint).font(.subheadline).accessibilityHidden(true)
            Text(value).font(.title2.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
            Text(title).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(2)
        }
        .card(padding: 12)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Readable system components

/// Section footer text in a colour that meets WCAG AA on grouped backgrounds.
/// The system footer grey measures about 3.3:1, below the 4.5:1 minimum.
struct FooterNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).foregroundStyle(Theme.secondaryText)
    }
}

/// `LabeledContent` with the value in an AA-contrast secondary colour
/// (the system default secondary grey fails WCAG AA on grouped backgrounds).
struct ReadableLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline) {
            configuration.label
            Spacer(minLength: 12)
            configuration.content
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.trailing)
        }
    }
}

extension TextField where Label == Text {
    /// A text field whose placeholder uses an AA-contrast colour instead of the
    /// system placeholder grey (about 2.6:1).
    init(readable title: String, text: Binding<String>, axis: Axis = .horizontal) {
        self.init(title, text: text, prompt: Text(title).foregroundStyle(Theme.secondaryText), axis: axis)
    }
}

extension View {
    /// App-wide accessibility defaults for lists and forms: prominent section
    /// headers (primary colour) and readable labelled values.
    func readableSystemStyles() -> some View {
        self
            .headerProminence(.increased)
            .labeledContentStyle(ReadableLabeledContentStyle())
    }
}

// MARK: - Segmented selector

/// A segmented selector with 44 pt touch targets and text that wraps at
/// large Dynamic Type sizes. The system segmented control is 32 pt tall and
/// truncates labels, which fails Apple's 44 pt hit-target guidance.
struct SegmentedSelector<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { option in
                let isSelected = option == selection
                Button {
                    withAnimation(.snappy) { selection = option }
                } label: {
                    Text(title(option))
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.horizontal, 4)
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .background(isSelected ? Theme.brandPrimary : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .padding(4)
        .background(Theme.elevatedSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
