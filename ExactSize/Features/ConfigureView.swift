import SwiftUI

// MARK: - Step 2: Configure

struct ConfigureView: View {
    @Binding var path: [Route]
    @Environment(Workspace.self) private var workspace
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                HStack(alignment: .top, spacing: 20) {
                    VStack(spacing: 16) {
                        StepIndicator(current: .configure)
                        PreviewColumn(path: $path)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    ScrollView {
                        VStack(spacing: 16) {
                            SettingsColumn()
                            if !dynamicTypeSize.pinsBottomBar { ProcessButton() }
                        }
                        .padding(.bottom, 16)
                    }
                    .frame(width: 420)
                }
                .padding()
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        StepIndicator(current: .configure)
                        PreviewColumn(path: $path)
                            .frame(height: dynamicTypeSize.isAccessibilitySize ? 280 : 360)
                        SettingsColumn()
                        if !dynamicTypeSize.pinsBottomBar { ProcessButton() }
                    }
                    .padding()
                }
            }
        }
        .appBackground()
        .navigationTitle("Configure")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if dynamicTypeSize.pinsBottomBar { BottomBar { ProcessButton() } }
        }
        .overlay {
            if let progress = workspace.progress { ProcessingOverlay(progress: progress) }
        }
        .onChange(of: workspace.completedRuns) { _, _ in
            if path.last == .configure { path.append(.results) }
        }
        .onChange(of: workspace.images.isEmpty) { _, isEmpty in
            if isEmpty { path = [] }
        }
    }
}

private struct PreviewColumn: View {
    @Binding var path: [Route]
    @Environment(Workspace.self) private var workspace

    var body: some View {
        VStack(spacing: 12) {
            if let image = workspace.selected {
                HeroPreview(url: image.url, showsCheckerboard: image.info.hasAlpha)
                    .accessibilityElement()
                    .accessibilityLabel("Preview of \(image.readableName)")
                    .accessibilityIdentifier("configure.preview")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        InfoChip(symbol: "aspectratio", text: image.info.pixelSize.description)
                        InfoChip(symbol: "doc", text: image.info.formatName)
                        InfoChip(symbol: "internaldrive", text: ByteCountText.string(image.info.fileSize))
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Original: \(image.info.pixelSize.width) by \(image.info.pixelSize.height) pixels, \(image.info.formatName), \(ByteCountText.string(image.info.fileSize))")
                .accessibilityIdentifier("configure.originalInfo")
            }
            thumbnails
        }
    }

    private var thumbnails: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(workspace.images.enumerated()), id: \.element.id) { index, image in
                    let isSelected = image.id == workspace.selected?.id
                    Button {
                        workspace.selectedID = image.id
                    } label: {
                        FilePreview(url: image.url, maxPixel: 200, contentMode: .fill)
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(isSelected ? Theme.accent : Color.clear, lineWidth: 3))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Photo \(index + 1) of \(workspace.images.count)")
                    .accessibilityValue(image.readableName)
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    .contextMenu {
                        Button(role: .destructive) { workspace.remove(image) } label: { Label("Remove", systemImage: "trash") }
                    }
                    .accessibilityAction(named: "Remove") { workspace.remove(image) }
                }
                Button {
                    path = []
                } label: {
                    Image(systemName: "plus")
                        .font(.title3.weight(.semibold))
                        .frame(width: 56, height: 56)
                        .background(Theme.elevatedSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.separator, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("Add photos")
                .accessibilityIdentifier("configure.add")
            }
            .padding(.vertical, 2)
        }
    }
}

// MARK: - Settings

private enum TargetChoice: Hashable {
    case none
    case preset(Int)
    case custom
}

private struct TargetOption: Identifiable {
    let id: String
    let title: String
    let choice: TargetChoice
}

private enum DimensionChoice: String, CaseIterable, Identifiable {
    case original, percentage, exact
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: return "Original"
        case .percentage: return "Percent"
        case .exact: return "Exact"
        }
    }
}

private struct SettingsColumn: View {
    @Environment(Workspace.self) private var workspace
    @State private var targetChoice: TargetChoice = .none
    @State private var customText = ""
    @State private var customUnit: SizeUnit = .kb
    @State private var dimensionChoice: DimensionChoice = .original
    @State private var percent: Double = 50
    @State private var widthText = ""
    @State private var heightText = ""
    @State private var aspectLocked = true
    @State private var fitMode: FitMode = .fit
    @State private var didLoad = false
    @FocusState private var focusedField: Field?

    private enum Field { case custom, width, height }

    var body: some View {
        VStack(spacing: 16) {
            sizeCard
            dimensionsCard
            formatCard
            metadataCard
        }
        .onAppear(perform: load)
        .sensoryFeedback(.selection, trigger: targetChoice)
        .sensoryFeedback(.selection, trigger: dimensionChoice)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focusedField = nil }
            }
        }
    }

    // MARK: File size

    private var sizeCard: some View {
        SettingsCard(title: "Maximum file size", symbol: "gauge.with.dots.needle.33percent") {
            ChipRows(items: targetOptions) { option in
                ChoiceChip(title: option.title, isSelected: targetChoice == option.choice, identifier: option.id) { setTarget(option.choice) }
            }
            if targetChoice == .custom {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { customField; unitSelector.frame(width: 130) }
                    VStack(alignment: .leading, spacing: 8) { customField; unitSelector }
                }
                if let message = customMessage {
                    Text(message).font(.footnote).foregroundStyle(Theme.danger)
                }
            }
            FooterNote(targetFooter).font(.footnote)
        }
    }

    private var targetOptions: [TargetOption] {
        [TargetOption(id: "target.none", title: "No limit", choice: .none)]
            + SizeTarget.presets.map { TargetOption(id: "target.\($0.bytes)", title: $0.label, choice: .preset($0.bytes)) }
            + [TargetOption(id: "target.custom", title: "Custom", choice: .custom)]
    }

    private var customField: some View {
        TextField(readable: "Size", text: $customText)
            .keyboardType(.decimalPad)
            .inputFieldStyle()
            .focused($focusedField, equals: .custom)
            .accessibilityLabel("Custom size")
            .accessibilityIdentifier("target.customField")
            .onChange(of: customText) { _, _ in applyCustom() }
    }

    private var unitSelector: some View {
        SegmentedSelector(options: SizeUnit.allCases, selection: $customUnit) { $0.rawValue }
            .onChange(of: customUnit) { _, _ in applyCustom() }
    }

    private var targetFooter: String {
        guard let target = workspace.settings.target else {
            return "Files are saved at high quality with no size limit."
        }
        return "Every file will be \(target.label) or smaller, measured on the actual saved file. Quality is reduced first; dimensions only if needed."
    }

    private var customMessage: String? {
        guard targetChoice == .custom, !customText.isEmpty else { return nil }
        guard let bytes = ByteCountText.bytes(from: customText, unit: customUnit) else { return "Enter a size such as 250 KB or 1.5 MB." }
        if bytes < SizeTarget.minimumBytes { return "The smallest limit is \(ByteCountText.string(SizeTarget.minimumBytes))." }
        return nil
    }

    private func setTarget(_ choice: TargetChoice) {
        targetChoice = choice
        switch choice {
        case .none: workspace.settings.target = nil
        case .preset(let bytes): workspace.settings.target = SizeTarget(bytes: bytes)
        case .custom:
            if customText.isEmpty, let current = workspace.settings.target {
                customUnit = current.bytes >= 1_000_000 ? .mb : .kb
                customText = String(format: "%g", Double(current.bytes) / Double(customUnit.multiplier))
            }
            applyCustom()
            focusedField = .custom
        }
    }

    private func applyCustom() {
        guard targetChoice == .custom, let bytes = ByteCountText.bytes(from: customText, unit: customUnit),
              bytes >= SizeTarget.minimumBytes else { return }
        workspace.settings.target = SizeTarget(bytes: bytes)
    }

    // MARK: Dimensions

    private var dimensionsCard: some View {
        SettingsCard(title: "Dimensions", symbol: "arrow.up.left.and.arrow.down.right") {
            SegmentedSelector(options: DimensionChoice.allCases, selection: $dimensionChoice) { $0.title }
                .onChange(of: dimensionChoice) { _, _ in applyResize() }
                .accessibilityIdentifier("dimensions.mode")
            switch dimensionChoice {
            case .original:
                FooterNote("Keeps the original dimensions unless they must shrink to meet the size limit.").font(.footnote)
            case .percentage:
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Scale")
                        Spacer()
                        Text("\(Int(percent))%").monospacedDigit().foregroundStyle(Theme.secondaryText)
                    }
                    Slider(value: $percent, in: 5...200, step: 5) { Text("Scale") }
                        .onChange(of: percent) { _, _ in applyResize() }
                        .accessibilityValue("\(Int(percent)) percent")
                        .accessibilityIdentifier("dimensions.percent")
                }
            case .exact:
                exactFields
            }
            if dimensionChoice != .original {
                Toggle("Never enlarge", isOn: Binding(get: { workspace.settings.preventUpscaling },
                                                    set: { workspace.settings.preventUpscaling = $0 }))
                    .tint(Theme.accent)
                    .accessibilityIdentifier("dimensions.preventUpscaling")
            }
            if let image = workspace.selected {
                let plan = ResizeGeometry.plan(source: image.info.pixelSize, mode: workspace.settings.resize,
                                               preventUpscaling: workspace.settings.preventUpscaling)
                LabeledContent("This photo becomes", value: plan.canvas.description)
                    .font(.subheadline)
                    .accessibilityIdentifier("dimensions.outputSize")
            }
        }
    }

    private var exactFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 8) { widthField; lockButton; heightField }
                VStack(alignment: .leading, spacing: 8) { widthField; heightField; lockButton }
            }
            SegmentedSelector(options: FitMode.allCases, selection: $fitMode) { $0.title }
                .onChange(of: fitMode) { _, _ in applyResize() }
            FooterNote(fitMode == .fit
                       ? "Each photo is scaled to fit inside this size and keeps its shape."
                       : "Each photo fills this size exactly; edges are trimmed evenly.").font(.footnote)
            Menu {
                ForEach(DimensionPreset.all) { preset in
                    Button(preset.name) { applyPreset(preset) }
                }
            } label: {
                Label("Common sizes", systemImage: "list.bullet.rectangle")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(OutlinedButtonStyle())
            .accessibilityIdentifier("dimensions.presets")
        }
    }

    private var widthField: some View { dimensionField("Width", text: $widthText, field: .width) }
    private var heightField: some View { dimensionField("Height", text: $heightText, field: .height) }

    private var lockButton: some View {
        Button {
            aspectLocked.toggle()
            if aspectLocked { syncLocked(changedWidth: true) }
        } label: {
            Image(systemName: aspectLocked ? "lock.fill" : "lock.open")
                .frame(width: 44, height: 44)
        }
        .foregroundStyle(Theme.accent)
        .accessibilityLabel(aspectLocked ? "Aspect ratio locked" : "Aspect ratio unlocked")
        .accessibilityHint("Keeps width and height in proportion to the selected photo")
        .accessibilityIdentifier("dimensions.lock")
    }

    private func dimensionField(_ title: String, text: Binding<String>, field: Field) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Theme.secondaryText)
            TextField(readable: "px", text: text)
                .keyboardType(.numberPad)
                .inputFieldStyle()
                .monospacedDigit()
                .focused($focusedField, equals: field)
                .accessibilityLabel("\(title) in pixels")
                .accessibilityIdentifier("dimensions.\(title.lowercased())")
                .onChange(of: text.wrappedValue) { _, _ in
                    guard focusedField == field else { return }
                    if aspectLocked { syncLocked(changedWidth: field == .width) }
                    applyResize()
                }
        }
    }

    private func syncLocked(changedWidth: Bool) {
        guard let source = workspace.selected?.info.pixelSize else { return }
        if changedWidth, let width = Int(widthText), width > 0 {
            heightText = String(ResizeGeometry.lockedHeight(forWidth: width, source: source))
        } else if !changedWidth, let height = Int(heightText), height > 0 {
            widthText = String(ResizeGeometry.lockedWidth(forHeight: height, source: source))
        }
    }

    private func applyPreset(_ preset: DimensionPreset) {
        aspectLocked = false
        widthText = String(preset.width)
        heightText = String(preset.height)
        fitMode = preset.fit
        applyResize()
    }

    private func applyResize() {
        switch dimensionChoice {
        case .original:
            workspace.settings.resize = .original
        case .percentage:
            workspace.settings.resize = .percentage(percent)
        case .exact:
            let limit = ProcessingSettings.largestDimension
            guard let width = Int(widthText), let height = Int(heightText),
                  (1...limit).contains(width), (1...limit).contains(height) else { return }
            workspace.settings.resize = .exact(width: width, height: height, fit: fitMode)
        }
    }

    // MARK: Format

    private var formatCard: some View {
        SettingsCard(title: "Format", symbol: "doc.badge.gearshape") {
            SegmentedSelector(options: OutputFormat.available, selection: Binding(
                get: { workspace.settings.format },
                set: { workspace.settings.format = $0 }
            )) { $0.displayName }
            .accessibilityIdentifier("format.picker")
            FooterNote(workspace.settings.format.explanation).font(.footnote)
            if workspace.hasTransparentImages && !workspace.settings.format.keepsTransparency {
                Label("Some photos have transparent areas. Choose PNG to keep them transparent.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Theme.warning)
                    .accessibilityIdentifier("format.transparencyWarning")
            }
            if !OutputFormat.heic.isSupportedForEncoding {
                FooterNote("HEIC isn't available on this device.").font(.footnote)
            }
        }
    }

    private var metadataCard: some View {
        SettingsCard(title: "Privacy", symbol: "location.slash") {
            Toggle("Remove metadata", isOn: Binding(get: { workspace.settings.removeMetadata },
                                                  set: { workspace.settings.removeMetadata = $0 }))
                .tint(Theme.accent)
                .accessibilityIdentifier("metadata.remove")
            FooterNote(workspace.settings.removeMetadata
                       ? "Location, camera details and dates are left out of the new files."
                       : "Location, camera details and dates are copied into the new files.").font(.footnote)
        }
    }

    // MARK: Loading

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        let settings = workspace.settings
        if let target = settings.target {
            if SizeTarget.presets.contains(target) {
                targetChoice = .preset(target.bytes)
            } else {
                targetChoice = .custom
                customUnit = target.bytes >= 1_000_000 ? .mb : .kb
                customText = String(format: "%g", Double(target.bytes) / Double(customUnit.multiplier))
            }
        } else {
            targetChoice = .none
        }
        switch settings.resize {
        case .original:
            dimensionChoice = .original
        case .percentage(let value):
            dimensionChoice = .percentage
            percent = value
        case let .exact(width, height, fit):
            dimensionChoice = .exact
            widthText = String(width)
            heightText = String(height)
            fitMode = fit
            aspectLocked = false
        }
        if widthText.isEmpty, let source = workspace.selected?.info.pixelSize {
            widthText = String(source.width)
            heightText = String(source.height)
        }
    }
}

// MARK: - Process

private struct ProcessButton: View {
    @Environment(Workspace.self) private var workspace

    var body: some View {
        PrimaryButton(title: title, symbol: "wand.and.rays", identifier: "configure.process") {
            workspace.process()
        }
        .disabled(workspace.images.isEmpty || workspace.isProcessing)
    }

    private var title: String {
        let count = workspace.images.count
        let noun = count == 1 ? "photo" : "\(count) photos"
        if let target = workspace.settings.target { return "Fit \(noun) to \(target.label)" }
        return count == 1 ? "Resize photo" : "Resize \(count) photos"
    }
}

private struct ProcessingOverlay: View {
    let progress: BatchProgress
    @Environment(Workspace.self) private var workspace

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 16) {
                ProgressView(value: progress.fraction)
                    .tint(Theme.accent)
                    .accessibilityIdentifier("processing.progress")
                Text(progress.total == 1 ? "Processing photo…" : "Processing \(min(progress.completed + 1, progress.total)) of \(progress.total)…")
                    .font(.headline)
                    .monospacedDigit()
                Text("Measuring each saved file to make sure it fits.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                Button(role: .cancel) { workspace.cancel() } label: {
                    Text("Cancel").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(OutlinedButtonStyle())
                .accessibilityIdentifier("processing.cancel")
            }
            .padding(24)
            .frame(maxWidth: 360)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .padding(32)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}
