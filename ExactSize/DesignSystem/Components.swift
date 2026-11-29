import SwiftUI
import UIKit

/// Import → Configure → Export, shown at the top of each step.
struct StepIndicator: View {
    enum Step: Int, CaseIterable, Identifiable {
        case importPhotos = 1, configure, export
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .importPhotos: return "Import"
            case .configure: return "Configure"
            case .export: return "Export"
            }
        }
    }

    let current: Step

    var body: some View {
        // At large accessibility text sizes the three labels can't share a
        // row, so the indicator collapses to a single readable line.
        ViewThatFits(in: .horizontal) {
            fullRow
            Text("Step \(current.rawValue) of 3: \(current.title)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(current.rawValue) of 3: \(current.title)")
    }

    private var fullRow: some View {
        HStack(spacing: 8) {
            ForEach(Step.allCases) { step in
                let reached = step.rawValue <= current.rawValue
                HStack(spacing: 6) {
                    ZStack {
                        Circle().fill(reached ? Theme.accent : Theme.elevatedSurface)
                        Circle().strokeBorder(reached ? Color.clear : Theme.separator, lineWidth: 1)
                        if step.rawValue < current.rawValue {
                            Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(Theme.onAccent)
                        } else {
                            Text("\(step.rawValue)").font(.caption.weight(.bold)).foregroundStyle(reached ? Theme.onAccent : Theme.secondaryText)
                        }
                    }
                    .frame(width: 24, height: 24)
                    Text(step.title)
                        .font(.footnote.weight(step == current ? .semibold : .regular))
                        .foregroundStyle(step == current ? Color.primary : Theme.secondaryText)
                        .fixedSize()
                }
                if step != Step.allCases.last {
                    Rectangle().fill(step.rawValue < current.rawValue ? Theme.accent : Theme.separator).frame(width: 24, height: 1)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// An image file decoded at preview size with ImageIO.
struct FilePreview: View {
    let url: URL
    var maxPixel: Int = 1400
    var contentMode: ContentMode = .fit
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            } else {
                ProgressView()
            }
        }
        .task(id: url) {
            image = ThumbnailLoader.shared.cached(url, maxPixel: maxPixel)
            if image == nil { image = await ThumbnailLoader.shared.load(url, maxPixel: maxPixel) }
        }
    }
}

/// A checkerboard so transparency is visible behind previews.
struct CheckerboardBackground: View {
    var body: some View {
        Canvas { context, size in
            let tile: CGFloat = 10
            let light = Color(white: 0.92), dark = Color(white: 0.82)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(light))
            var y: CGFloat = 0
            var row = 0
            while y < size.height {
                var x: CGFloat = row.isMultiple(of: 2) ? 0 : tile
                while x < size.width {
                    context.fill(Path(CGRect(x: x, y: y, width: tile, height: tile)), with: .color(dark))
                    x += tile * 2
                }
                y += tile
                row += 1
            }
        }
        .accessibilityHidden(true)
    }
}

/// The large, central preview.
struct HeroPreview: View {
    let url: URL
    var showsCheckerboard = false

    var body: some View {
        FilePreview(url: url)
            .background {
                if showsCheckerboard { CheckerboardBackground() }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(12)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).strokeBorder(Theme.separator.opacity(0.6), lineWidth: 0.5))
    }
}

/// A small "label: value" capsule used under previews.
struct InfoChip: View {
    let symbol: String
    let text: String

    var body: some View {
        Label {
            Text(text).font(.footnote.weight(.medium)).monospacedDigit()
        } icon: {
            Image(systemName: symbol).foregroundStyle(Theme.accent)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.elevatedSurface, in: Capsule())
    }
}

/// A selectable chip with a 44 pt touch target.
struct ChoiceChip: View {
    let title: String
    let isSelected: Bool
    var identifier: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 6)
                .foregroundStyle(isSelected ? Theme.onAccent : Color.primary)
                .background(isSelected ? Theme.accent : Theme.elevatedSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(isSelected ? Color.clear : Theme.separator, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier(identifier ?? title)
    }
}

/// A card section with a title.
struct SettingsCard<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: title, symbol: symbol)
            content
        }
        .card()
    }
}

/// A full-width primary action button.
struct PrimaryButton: View {
    let title: String
    let symbol: String
    var identifier: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .foregroundStyle(Theme.onAccent)
                .frame(maxWidth: .infinity, minHeight: 50)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.accent)
        .accessibilityIdentifier(identifier ?? title)
    }
}

struct SecondaryButton: View {
    let title: String
    let symbol: String
    var identifier: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(Theme.accent)
        .accessibilityIdentifier(identifier ?? title)
    }
}

extension View {
    /// A text-field look with a 44 pt touch target (the system rounded-border
    /// style is about 34 pt tall).
    func inputFieldStyle() -> some View {
        padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Theme.elevatedSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.separator, lineWidth: 1))
    }
}
