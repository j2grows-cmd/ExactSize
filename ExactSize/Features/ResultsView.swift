import SwiftUI

// MARK: - Step 3: Export

struct ResultsView: View {
    @Binding var path: [Route]
    @Environment(Workspace.self) private var workspace
    @Environment(ErrorCenter.self) private var errors
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedID: UUID?
    @State private var showingAfter = true
    @State private var shareItems: ShareItems?
    @State private var exportURLs: ExportURLs?
    @State private var isSaving = false
    @State private var savedToPhotos = 0
    @State private var confirmStartOver = false

    private var rows: [ResultRow] {
        workspace.images.compactMap { image in workspace.results[image.id].map { ResultRow(image: image, result: $0) } }
    }

    private var selectedRow: ResultRow? {
        rows.first { $0.image.id == selectedID } ?? rows.first
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                HStack(alignment: .top, spacing: 20) {
                    VStack(spacing: 16) {
                        StepIndicator(current: .export)
                        comparison
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    ScrollView {
                        VStack(spacing: 16) {
                            detailColumn
                            if !dynamicTypeSize.pinsBottomBar { exportButtons }
                        }
                        .padding(.bottom, 16)
                    }
                    .frame(width: 420)
                }
                .padding()
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        StepIndicator(current: .export)
                        comparison.frame(height: dynamicTypeSize.isAccessibilitySize ? 280 : 360)
                        detailColumn
                        if !dynamicTypeSize.pinsBottomBar { exportButtons }
                    }
                    .padding()
                }
            }
        }
        .appBackground()
        .navigationTitle("Export")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Start over") { confirmStartOver = true }
                    .accessibilityIdentifier("results.startOver")
            }
        }
        .safeAreaInset(edge: .bottom) {
            if dynamicTypeSize.pinsBottomBar { BottomBar { exportButtons } }
        }
        .sensoryFeedback(.success, trigger: workspace.completedRuns)
        .sensoryFeedback(.success, trigger: savedToPhotos)
        .sheet(item: $shareItems) { ShareSheet(items: $0.urls) }
        .sheet(item: $exportURLs) { item in
            DocumentExporter(urls: item.urls) { _ in exportURLs = nil }
        }
        .confirmationDialog("Start over?", isPresented: $confirmStartOver, titleVisibility: .visible) {
            Button("Start over", role: .destructive) {
                workspace.startOver()
                path = []
            }
        } message: {
            Text("This clears the photos and results in ExactSize. Anything you've saved or shared stays, and your originals are never touched.")
        }
    }

    // MARK: Comparison

    @ViewBuilder
    private var comparison: some View {
        if let row = selectedRow {
            VStack(spacing: 12) {
                SegmentedSelector(options: CompareSide.allCases, selection: Binding(
                    get: { showingAfter ? .after : .before },
                    set: { showingAfter = $0 == .after }
                )) { $0.title }
                .accessibilityIdentifier("results.compare")
                ZStack(alignment: .topLeading) {
                    if showingAfter, let output = row.result.processed {
                        HeroPreview(url: output.outputURL, showsCheckerboard: output.format.keepsTransparency && row.image.info.hasAlpha)
                    } else {
                        HeroPreview(url: row.image.url, showsCheckerboard: row.image.info.hasAlpha)
                    }
                    Text(showingAfter && row.result.processed != nil ? "After" : "Before")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.accent, in: Capsule())
                        .padding(20)
                        .accessibilityHidden(true)
                }
                .accessibilityElement()
                .accessibilityLabel(showingAfter ? "Result preview" : "Original preview")
                .accessibilityIdentifier("results.preview")
            }
        }
    }

    private enum CompareSide: String, CaseIterable, Identifiable {
        case before, after
        var id: String { rawValue }
        var title: String { self == .before ? "Before" : "After" }
    }

    // MARK: Details

    private var detailColumn: some View {
        VStack(spacing: 16) {
            summaryCard
            if let row = selectedRow { detailCard(row.image, row.result) }
            if rows.count > 1 { listCard }
        }
    }

    private var summaryCard: some View {
        let outputs = workspace.successfulOutputs
        let originals = workspace.images.filter { workspace.results[$0.id]?.processed != nil }.map(\.info.fileSize).reduce(0, +)
        let results = outputs.map(\.byteCount).reduce(0, +)
        let failed = rows.filter { if case .failure = $0.result { return true } else { return false } }.count
        let cancelled = rows.filter { $0.result == .cancelled }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: failed == 0 && cancelled == 0 ? "checkmark.seal.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(failed == 0 && cancelled == 0 ? Theme.success : Theme.warning)
                    .accessibilityHidden(true)
                Text(outputs.count == rows.count ? (rows.count == 1 ? "Your photo is ready" : "All \(rows.count) photos are ready")
                                                 : "\(outputs.count) of \(rows.count) photos ready")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            if !outputs.isEmpty {
                Text("\(ByteCountText.string(originals)) → \(ByteCountText.string(results)), \(savedText(original: originals, result: results))")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondaryText)
            }
            if workspace.wasCancelled {
                Text("Processing was cancelled. Finished photos are kept and can be exported.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            if failed > 0 {
                Text(failed == 1 ? "1 photo couldn't be processed. See the details below." : "\(failed) photos couldn't be processed. See the details below.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            }
        }
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("results.summary")
    }

    private func savedText(original: Int, result: Int) -> String {
        let percent = ByteCountText.percentSaved(original: original, result: result)
        return percent >= 0 ? "\(percent)% smaller" : "\(-percent)% larger"
    }

    private func detailCard(_ image: ImportedImage, _ result: BatchItemResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(image.originalName).font(.headline).lineLimit(2)
                .accessibilityLabel(image.readableName)
            switch result {
            case .success(let output):
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    statRow("File size", before: ByteCountText.string(image.info.fileSize), after: ByteCountText.string(output.byteCount))
                    statRow("Dimensions", before: image.info.pixelSize.description, after: output.pixelSize.description)
                    statRow("Format", before: image.info.formatName, after: output.format.displayName)
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("results.stats")
                HStack {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.success).accessibilityHidden(true)
                    Text("\(savedText(original: image.info.fileSize, result: output.byteCount))\(output.quality.map { ", quality \(Int(($0 * 100).rounded()))%" } ?? "")")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("results.saved")
                ForEach(output.notes, id: \.self) { note in
                    Label(note, systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
            case .failure(let message):
                Label(message, systemImage: "xmark.octagon.fill")
                    .font(.subheadline)
                    .foregroundStyle(Theme.danger)
                    .accessibilityIdentifier("results.failure")
            case .cancelled:
                Label("Not processed because you cancelled.", systemImage: "stop.circle")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .card()
    }

    private func statRow(_ title: String, before: String, after: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(Theme.secondaryText)
            Text(before).monospacedDigit()
            Image(systemName: "arrow.right").foregroundStyle(Theme.secondaryText).accessibilityHidden(true)
            Text(after).monospacedDigit().fontWeight(.semibold)
        }
    }

    private var listCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "All photos", symbol: "square.stack")
            ForEach(rows) { row in
                Button {
                    selectedID = row.image.id
                } label: {
                    HStack(spacing: 12) {
                        FilePreview(url: row.result.processed?.outputURL ?? row.image.url, maxPixel: 200, contentMode: .fill)
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.image.originalName).font(.subheadline.weight(.medium)).lineLimit(2)
                                .accessibilityLabel(row.image.readableName)
                            Text(rowDetail(row.image, row.result)).font(.caption).foregroundStyle(Theme.secondaryText).monospacedDigit()
                        }
                        Spacer(minLength: 0)
                        rowStatus(row.result)
                    }
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(row.image.id == selectedRow?.image.id ? [.isSelected] : [])
            }
        }
        .card()
        .accessibilityIdentifier("results.list")
    }

    private func rowDetail(_ image: ImportedImage, _ result: BatchItemResult) -> String {
        switch result {
        case .success(let output):
            return "\(ByteCountText.string(image.info.fileSize)) → \(ByteCountText.string(output.byteCount)) · \(output.pixelSize)"
        case .failure: return "Couldn't be processed"
        case .cancelled: return "Cancelled"
        }
    }

    @ViewBuilder
    private func rowStatus(_ result: BatchItemResult) -> some View {
        switch result {
        case .success:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success).accessibilityLabel("Ready")
        case .failure:
            Image(systemName: "xmark.octagon.fill").foregroundStyle(Theme.danger).accessibilityLabel("Failed")
        case .cancelled:
            Image(systemName: "stop.circle").foregroundStyle(Theme.secondaryText).accessibilityLabel("Cancelled")
        }
    }

    // MARK: Export

    private var exportButtons: some View {
        let urls = workspace.successfulOutputs.map(\.outputURL)
        return VStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { photosButton(urls); filesButton(urls); shareButton(urls) }
                VStack(spacing: 8) { photosButton(urls); filesButton(urls); shareButton(urls) }
            }
            if urls.count > 1 {
                SecondaryButton(title: "Share as ZIP", symbol: "doc.zipper", identifier: "export.zip") { shareZip(urls) }
            }
        }
        .disabled(urls.isEmpty || isSaving)
    }

    private func photosButton(_ urls: [URL]) -> some View {
        SecondaryButton(title: "Photos", symbol: "photo.badge.plus", identifier: "export.photos") { saveToPhotos(urls) }
    }

    private func filesButton(_ urls: [URL]) -> some View {
        SecondaryButton(title: "Files", symbol: "folder", identifier: "export.files") { exportURLs = ExportURLs(urls: urls) }
    }

    private func shareButton(_ urls: [URL]) -> some View {
        SecondaryButton(title: "Share", symbol: "square.and.arrow.up", identifier: "export.share") { shareItems = ShareItems(urls: urls) }
    }

    private func saveToPhotos(_ urls: [URL]) {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await PhotoLibrarySaver.save(urls)
                savedToPhotos += 1
                errors.report(urls.count == 1 ? "Saved to Photos" : "\(urls.count) photos saved to Photos",
                              detail: "Your originals are unchanged.")
            } catch {
                errors.report("Couldn't save to Photos", error)
            }
        }
    }

    private func shareZip(_ urls: [URL]) {
        do {
            let directory = try TemporaryFiles.makeExportsDirectory()
            let stamp = Date().formatted(.iso8601.year().month().day())
            let zip = directory.appendingPathComponent("ExactSize-\(stamp).zip")
            try ZipArchive.create(at: zip, files: urls)
            shareItems = ShareItems(urls: [zip])
        } catch {
            errors.report("Couldn't create the ZIP", error)
        }
    }
}

private struct ResultRow: Identifiable {
    let image: ImportedImage
    let result: BatchItemResult
    var id: UUID { image.id }
}

private struct ShareItems: Identifiable {
    let id = UUID()
    let urls: [URL]
}

private struct ExportURLs: Identifiable {
    let id = UUID()
    let urls: [URL]
}
