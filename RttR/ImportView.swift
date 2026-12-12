import SwiftUI
import UniformTypeIdentifiers

/// Shown on first start: the user picks the original The Settlers II® files (the GOG installer, a ZIP archive, the
/// installation folder or the folders DATA and GFX, also one after the other), which are copied into the app.
struct ImportView: View {
    var onFinished: () -> Void

    private nonisolated enum Source: Sendable, Equatable {
        case installer, folder

        var contentTypes: [UTType] { self == .installer ? [.data] : [.folder] }
    }

    private typealias Importer = GameDataImporter

    @State private var source = Source.installer
    @State private var showsPicker = false
    @State private var showsWebSearch = false
    /// File the web search downloaded, imported as soon as the browser is closed
    @State private var downloadedFile: URL?
    @State private var isWorking = false
    @State private var status = ""
    @State private var progress: Double?
    @State private var errorMessage: String?
    /// DATA and GFX found so far, while the user picks them one after the other
    @State private var found = Importer.FoundFolders()
    /// Picked folders that stay readable (security scope) until the import is over
    @State private var accessed: [URL] = []

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 24) {
                Text(verbatim: "Return to the Roots")
                    .font(.largeTitle.bold())
                Text(description)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 560)

                if isWorking {
                    ProgressView(value: progress) {
                        Text(status)
                    }
                    .frame(maxWidth: 400)
                } else if found.isEmpty {
                    VStack(spacing: 12) {
                        optionRow(title: "GOG Installer or ZIP Archive",
                                  detail: "GOG setup file (approx. 300 MB) or ZIP archive with the game data",
                                  action: { pick(.installer) }) {
                            Image(systemName: "doc.zipper")
                        }
                        optionRow(title: "Folder",
                                  detail: "Game installation folder or original CD (DATA & GFX folders)",
                                  action: { pick(.folder) }) {
                            Image(systemName: "folder")
                        }
                        optionRow(title: "Search the Web",
                                  detail: "Downloaded files will be imported automatically",
                                  action: { showsWebSearch = true }) {
                            Image(systemName: "magnifyingglass")
                        }
                    }
                    .frame(maxWidth: 560)
                } else {
                    VStack(spacing: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            folderRow("GFX", folder: found.gfx)
                            folderRow("DATA", folder: found.data)
                        }
                        VStack(spacing: 16) {
                            Button("Select \(missingName)", systemImage: "folder") {
                                pick(.folder)
                            }
                            .buttonStyle(.glassProminent)
                            Button("Cancel", role: .cancel) {
                                reset()
                            }
                            .buttonStyle(.glass)
                        }
                        .controlSize(.large)
                    }
                }

                if !isWorking {
                    Text("The app reads the game data once and copies it into the app.")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 560)
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 560)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 32)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .fileImporter(isPresented: $showsPicker, allowedContentTypes: source.contentTypes,
                      allowsMultipleSelection: source == .folder) { result in
            switch result {
            case .success(let urls):
                if source == .folder {
                    searchFolders(in: urls)
                } else {
                    startImport(fromFile: urls)
                }
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        // Full screen: a sheet leaves a strip of the screen behind it, and a tap on it closes the browser
        // The import starts only after the browser is completely gone (onDismiss)
        .fullScreenCover(isPresented: $showsWebSearch, onDismiss: {
            if let file = downloadedFile {
                downloadedFile = nil
                importDownloaded(file)
            }
        }) {
            WebSearchView { file in
                downloadedFile = file
                showsWebSearch = false
            }
        }
    }

    private var description: String {
        if found.isEmpty {
            return String(localized: "Return to the Roots is an unofficial expansion for Blue Byte's The Settlers II®. The original game is not included in the app. You need your own copy.")
        }
        if found.sources != nil {
            return String(localized: "The DATA and GFX folders were found. The game data is now being copied into the app.")
        }
        return String(localized: "The \(missingName) folder is still missing. Select it or the folder containing it.")
    }

    /// The folder that is still missing, GFX first like the user usually picks them.
    private var missingName: String { found.gfx == nil ? "GFX" : "DATA" }

    /// One way to get the game data: a glass button with a small symbol, a title and a short explanation.
    private func optionRow<Icon: View>(title: LocalizedStringResource, detail: LocalizedStringResource, action: @escaping () -> Void,
                                       @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon()
                    .font(.title2)
                    .foregroundStyle(Color.orange)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(detail)
                        .font(.footnote)
                        .lineLimit(3)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
    }

    private func folderRow(_ name: String, folder: URL?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: folder == nil ? "circle.dashed" : "checkmark.circle.fill")
                .foregroundStyle(folder == nil ? Color.secondary : Color.orange)
            VStack(alignment: .leading) {
                Text(name).bold()
                Text(folder.map(location) ?? String(localized: "not yet selected"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: 400, alignment: .leading)
    }

    /// The last two parts of the path, e.g. "Siedler II/GFX".
    private func location(of folder: URL) -> String {
        folder.pathComponents.suffix(2).joined(separator: "/")
    }

    private func pick(_ source: Source) {
        self.source = source
        showsPicker = true
    }

    private func reset() {
        found = Importer.FoundFolders()
        errorMessage = nil
        releaseAccess()
    }

    private func releaseAccess() {
        accessed.forEach { $0.stopAccessingSecurityScopedResource() }
        accessed = []
    }

    /// Looks for DATA and GFX in the picked folders and imports as soon as both are known.
    private func searchFolders(in urls: [URL]) {
        errorMessage = nil
        isWorking = true
        progress = nil
        status = String(localized: "Searching folder…")
        // Folders from the file picker are outside of the sandbox
        let granted = urls.filter { $0.startAccessingSecurityScopedResource() }
        Task {
            // Searching a big folder (a whole CD, iCloud Drive) takes a moment, keep the UI responsive
            let result = await Task.detached { Importer().findFolders(in: urls) }.value
            if result.isEmpty {
                granted.forEach { $0.stopAccessingSecurityScopedResource() }
                isWorking = false
                errorMessage = Importer.ImportError.noGameFolders.localizedDescription
                return
            }
            accessed += granted
            found.merge(result)
            if let sources = found.sources {
                startImport(from: sources)
            } else {
                isWorking = false
            }
        }
    }

    private func startImport(from sources: Importer.Sources) {
        runImport(status: String(localized: "Copying game data…")) { importer, report in
            try importer.importGameData(from: sources, progress: report)
        }
    }

    private func startImport(fromFile urls: [URL]) {
        guard let file = urls.first else { return }
        runImport(status: String(localized: "Unpacking installer or archive…")) { importer, report in
            try importer.importGameData(fromFile: file, progress: report)
        }
    }

    /// Imports a file the web search downloaded into a temporary folder, which is removed afterwards.
    private func importDownloaded(_ file: URL) {
        runImport(status: String(localized: "Unpacking file…")) { importer, report in
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            try importer.importGameData(fromFile: file, progress: report)
        }
    }

    private func runImport(status: String,
                           _ work: @escaping @Sendable (Importer, @escaping @Sendable (Int, Int) -> Void) throws -> Void) {
        errorMessage = nil
        isWorking = true
        progress = nil
        self.status = status
        Task {
            do {
                // Unpacking and copying ~300 files takes a moment, keep the UI responsive
                try await Task.detached {
                    let report: @Sendable (Int, Int) -> Void = { copied, total in
                        Task { @MainActor in
                            self.status = String(localized: "Copying game data…")
                            progress = Double(copied) / Double(total)
                        }
                    }
                    try work(Importer(), report)
                }.value
                releaseAccess()
                // The game takes over the main thread with its own loop. A transition that is still running
                // (the file picker or the browser closing) would never finish then and the app looks frozen,
                // so let UIKit settle first.
                try? await Task.sleep(for: .milliseconds(800))
                onFinished()
            } catch {
                isWorking = false
                progress = nil
                reset()
                errorMessage = error.localizedDescription
            }
        }
    }
}

#Preview {
    ImportView {}
}
