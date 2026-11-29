import PhotosUI
import SwiftUI

enum Route: Hashable {
    case configure
    case results
}

struct RootView: View {
    @Environment(Workspace.self) private var workspace
    @Environment(ErrorCenter.self) private var errors
    @AppStorage(SettingsKey.hasCompletedOnboarding) private var hasCompletedOnboarding = false
    @State private var path: [Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            ImportView(path: $path)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .configure: ConfigureView(path: $path)
                    case .results: ResultsView(path: $path)
                    }
                }
        }
        .onAppear {
            if !workspace.images.isEmpty && path.isEmpty { path = [.configure] }
        }
        .onChange(of: workspace.images.isEmpty) { _, isEmpty in
            // Imported photos (from any source) move the flow on to Configure.
            if !isEmpty && path.isEmpty { path = [.configure] }
        }
        .fullScreenCover(isPresented: Binding(
            get: { !hasCompletedOnboarding && !LaunchArguments.contains(LaunchArguments.skipOnboarding) },
            set: { if !$0 { hasCompletedOnboarding = true } }
        )) {
            OnboardingView { hasCompletedOnboarding = true }
        }
        .alert(errors.current?.title ?? "", isPresented: Binding(get: { errors.current != nil }, set: { if !$0 { errors.current = nil } })) {
            Button("OK", role: .cancel) { errors.current = nil }
        } message: {
            Text(errors.current?.detail ?? "")
        }
    }
}

// MARK: - Step 1: Import

private struct ImportChrome: ViewModifier {
    @Binding var showSettings: Bool

    func body(content: Content) -> some View {
        content
            .navigationTitle("ExactSize")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                        .accessibilityIdentifier("import.settings")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
    }
}

struct ImportView: View {
    @Binding var path: [Route]
    @Environment(Workspace.self) private var workspace
    @Environment(ErrorCenter.self) private var errors
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showFileImporter = false
    @State private var showSettings = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                StepIndicator(current: .importPhotos)
                hero
                importButtons
                if workspace.isImporting {
                    ProgressView("Importing…")
                        .accessibilityIdentifier("import.progress")
                }
                if !workspace.images.isEmpty { importedSummary }
                if dynamicTypeSize.isAccessibilitySize { heroDetail }
                privacyNote
            }
            .frame(maxWidth: 560)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .appBackground()
        .modifier(ImportChrome(showSettings: $showSettings))
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                Task {
                    let failures = await workspace.importFiles(urls)
                    report(failures)
                    if !workspace.images.isEmpty && path.isEmpty { path = [.configure] }
                }
            case .failure(let error):
                errors.report("Couldn't open Files", error)
            }
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            pickerItems = []
            Task { await importPhotos(items) }
        }
    }

    private var importButtons: some View {
                VStack(spacing: 12) {
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 50, selectionBehavior: .ordered,
                                 matching: .images, preferredItemEncoding: .current) {
                        Label("Choose from Photos", systemImage: "photo.on.rectangle.angled")
                            .font(.headline)
                            .foregroundStyle(Theme.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .accessibilityIdentifier("import.photos")

                    SecondaryButton(title: "Import from Files", symbol: "folder", identifier: "import.files") {
                        showFileImporter = true
                    }
                }
    }

    /// At accessibility text sizes the icon is dropped and the explanation
    /// moves below the buttons, so the import actions stay on screen.
    private var hero: some View {
        VStack(spacing: 14) {
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: "arrow.down.right.and.arrow.up.left.square.fill")
                    .font(.system(size: 56, weight: .regular))
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            }
            Text("Make any photo fit")
                .font(.largeTitle.weight(.bold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            if !dynamicTypeSize.isAccessibilitySize { heroDetail }
        }
        .padding(.vertical, 8)
    }

    private var heroDetail: some View {
        Text("Upload rejected? Choose a size limit like 200 KB or exact dimensions, and ExactSize makes a copy that fits.")
            .font(.body)
            .foregroundStyle(Theme.secondaryText)
            .multilineTextAlignment(.center)
    }

    private var importedSummary: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: workspace.images.count == 1 ? "1 photo ready" : "\(workspace.images.count) photos ready", symbol: "checkmark.circle")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(workspace.images) { image in
                        FilePreview(url: image.url, maxPixel: 200, contentMode: .fill)
                            .frame(width: 64, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityLabel(image.readableName)
                    }
                }
            }
            PrimaryButton(title: "Continue", symbol: "arrow.right", identifier: "import.continue") {
                path = [.configure]
            }
        }
        .card()
    }

    private var privacyNote: some View {
        Label {
            Text("Everything happens on this device. ExactSize works on copies, so your originals are never changed.")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
        } icon: {
            Image(systemName: "lock.shield").foregroundStyle(Theme.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        workspace.beginImport()
        var imported: [ImportedImage] = []
        var failures: [String] = []
        // One at a time keeps memory flat for large selections.
        for (index, item) in items.enumerated() {
            do {
                if let picked = try await item.loadTransferable(type: PickedPhoto.self) {
                    imported.append(picked.image)
                } else {
                    failures.append("Photo \(index + 1): it isn't available as an image file.")
                }
            } catch {
                failures.append("Photo \(index + 1): \(StorageCheck.message(for: error))")
            }
        }
        workspace.endImport()
        workspace.add(imported)
        report(failures)
        if !imported.isEmpty && path.isEmpty { path = [.configure] }
    }

    private func report(_ failures: [String]) {
        guard !failures.isEmpty else { return }
        errors.report(failures.count == 1 ? "1 item couldn't be imported" : "\(failures.count) items couldn't be imported",
                      detail: failures.prefix(5).joined(separator: "\n"))
    }
}
