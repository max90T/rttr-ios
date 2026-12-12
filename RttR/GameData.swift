import Foundation

/// The original The Settlers II® files (folders DATA and GFX) the game reads from `RTTR_GAME_DIR`.
nonisolated enum GameData {
    /// Where imported files live. Not visible in the Files app, so they cannot be broken by accident.
    static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "S2", directoryHint: .isDirectory)
    }

    /// `RTTR_GAME_DIR` from the environment (e.g. set in the Xcode scheme) wins over the import.
    static var overrideDirectory: URL? {
        ProcessInfo.processInfo.environment["RTTR_GAME_DIR"].map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    static var directory: URL { overrideDirectory ?? defaultDirectory }

    static var isInstalled: Bool { overrideDirectory != nil || isComplete(defaultDirectory) }

    /// Files the game loads at start or in a game (see s25client/libs/rttrConfig/src/files.h).
    /// iOS file systems are case-sensitive and RttR expects upper case names.
    static let requiredPaths = [
        "DATA/RESOURCE.DAT",
        "DATA/IO/IO.DAT",
        "DATA/SOUNDDAT/SOUND.LST",
        "DATA/BOBS/CARRIER.BOB",
        "DATA/MBOB/ROM_BOBS.LST",
        "GFX/PALETTE/PAL5.BBM",
        "GFX/TEXTURES",
    ]

    /// Checks an installed folder (exact, upper case names).
    static func isComplete(_ directory: URL) -> Bool {
        requiredPaths.allSatisfy { FileManager.default.fileExists(atPath: directory.appending(path: $0).path(percentEncoded: false)) }
    }
}

/// Copies DATA and GFX from folders the user picked (or unpacks them from the GOG installer or a ZIP archive) into the
/// app container, with upper case names.
nonisolated struct GameDataImporter: Sendable {
    enum ImportError: LocalizedError, Equatable {
        case foldersNotFound
        case noGameFolders
        case missingFile(String)
        case copyFailed(String)
        case notAnInstaller
        case installerHasNoGameData
        case installerFailed(String)
        case archiveFailed(String)

        var errorDescription: String? {
            switch self {
            case .foldersNotFound:
                String(localized: "The DATA and GFX folders were not found. Select the folder where The Settlers II® is installed, or select the DATA and GFX folders individually.")
            case .noGameFolders:
                String(localized: "Neither DATA nor GFX was found in the selected folder. Searches up to three levels deep.")
            case .missingFile(let path):
                String(localized: "The file \(path) is missing. Are these the complete original files of The Settlers II®?")
            case .copyFailed(let path):
                String(localized: "\(path) could not be copied.")
            case .notAnInstaller:
                String(localized: "This is neither a supported installer nor a ZIP archive. Select the installer of The Settlers II® Gold Edition (GOG) or a ZIP archive containing the DATA and GFX folders.")
            case .installerHasNoGameData:
                String(localized: "The DATA and GFX folders were not found in the file. Is this The Settlers II®?")
            case .installerFailed(let reason):
                String(localized: "The installer could not be unpacked: \(reason)")
            case .archiveFailed(let reason):
                String(localized: "The ZIP archive could not be unpacked: \(reason)")
            }
        }
    }

    struct Sources: Equatable {
        var data: URL
        var gfx: URL
    }

    /// The game folders found so far. The user may pick DATA and GFX one after the other.
    struct FoundFolders: Equatable {
        var data: URL?
        var gfx: URL?

        var isEmpty: Bool { data == nil && gfx == nil }

        var sources: Sources? {
            guard let data, let gfx else { return nil }
            return Sources(data: data, gfx: gfx)
        }

        /// A folder found later replaces an earlier one of the same kind.
        mutating func merge(_ other: FoundFolders) {
            data = other.data ?? data
            gfx = other.gfx ?? gfx
        }
    }

    /// Imports into `destination` (default: `GameData.defaultDirectory`). Files are copied into a
    /// temporary folder first, so a failed import never leaves half of the files behind.
    /// `progress` gets the number of copied and of all files.
    func importGameData(from urls: [URL], to destination: URL = GameData.defaultDirectory,
                        progress: @Sendable (Int, Int) -> Void = { _, _ in }) throws {
        // Folders from the file picker are outside of the sandbox
        let accessed = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { accessed.forEach { $0.stopAccessingSecurityScopedResource() } }

        try importGameData(from: try locateSources(in: urls), to: destination, progress: progress)
    }

    /// Imports the given DATA and GFX folders (see `importGameData(from:to:progress:)`). The caller keeps access to
    /// them (security scope) until this returns.
    func importGameData(from sources: Sources, to destination: URL = GameData.defaultDirectory,
                        progress: @Sendable (Int, Int) -> Void = { _, _ in }) throws {
        try validate(sources)

        let files = try collectFiles(of: sources)
        let fileManager = FileManager.default
        let staging = destination.deletingLastPathComponent().appending(path: destination.lastPathComponent + ".import",
                                                                         directoryHint: .isDirectory)
        try? fileManager.removeItem(at: staging)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            try copy(files, to: staging, progress: progress)
            guard GameData.isComplete(staging) else {
                throw ImportError.missingFile(GameData.requiredPaths.first {
                    !fileManager.fileExists(atPath: staging.appending(path: $0).path(percentEncoded: false))
                } ?? "")
            }
            try? fileManager.removeItem(at: destination)
            try fileManager.moveItem(at: staging, to: destination)
        } catch {
            try? fileManager.removeItem(at: staging)
            throw error
        }
    }

    /// Unpacks DATA and GFX from an Inno Setup installer (the GOG `setup_*.exe`) or from a ZIP archive and imports them
    /// like folders. The kind of file is recognised by its content, the name does not matter. An installer must be a
    /// single file that contains all data, which is the case for the GOG Siedler II installer.
    func importGameData(fromFile installer: URL, to destination: URL = GameData.defaultDirectory,
                        progress: @Sendable (Int, Int) -> Void = { _, _ in }) throws {
        let fileManager = FileManager.default
        let unpacked = fileManager.temporaryDirectory.appending(path: "installer-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fileManager.removeItem(at: unpacked) }

        let accessed = installer.startAccessingSecurityScopedResource()
        defer { if accessed { installer.stopAccessingSecurityScopedResource() } }

        // File coordination makes file providers like iCloud Drive download the installer first
        var coordinationError: NSError?
        var failure: Error?
        var gameRoot: URL?
        NSFileCoordinator().coordinate(readingItemAt: installer, options: [], error: &coordinationError) { readURL in
            do {
                if ZipArchive.looksLikeZip(readURL) {
                    try unpack(archive: readURL, to: unpacked)
                    gameRoot = findGameRoot(in: unpacked)
                    return
                }
                // Try the usual places of the game folders first, then any folder with these names, for
                // installers that lay out their files differently.
                for patterns in Self.installerPatterns {
                    try? fileManager.removeItem(at: unpacked)
                    try unpack(installer: readURL, to: unpacked, including: patterns)
                    gameRoot = findGameRoot(in: unpacked)
                    if gameRoot != nil { break }
                }
            } catch {
                failure = error
            }
        }
        if let failure { throw failure }
        if coordinationError != nil { throw ImportError.copyFailed(installer.lastPathComponent) }
        guard let gameRoot else { throw ImportError.installerHasNoGameData }

        try importGameData(from: [gameRoot], to: destination, progress: progress)
    }

    /// Extracts the entries that are in a folder named DATA or GFX (at any depth, any case) from a ZIP archive.
    private func unpack(archive url: URL, to directory: URL) throws {
        do {
            let archive = try ZipArchive(url: url)
            defer { archive.close() }
            for entry in archive.entries where !entry.isDirectory {
                guard let path = Self.gamePath(ofEntry: entry.name) else { continue }
                try archive.extract(entry, to: directory.appending(path: path))
            }
        } catch let error as ZipArchive.ZipError {
            throw ImportError.archiveFailed(error.localizedDescription)
        }
    }

    /// The path an archive entry gets in the unpacked folder, or nil for entries that are not game files: not in a
    /// folder named DATA or GFX, macOS metadata, or paths that try to leave the folder.
    static func gamePath(ofEntry name: String) -> String? {
        let components = name.split(whereSeparator: { $0 == "/" || $0 == "\\" }).map(String.init).filter { $0 != "." }
        guard !components.isEmpty, !components.contains(".."), !components.contains("__MACOSX"),
              !(components.last ?? "").hasPrefix("._"),
              components.dropLast().contains(where: { ["DATA", "GFX"].contains($0.uppercased()) })
        else { return nil }
        return components.joined(separator: "/")
    }

    /// Path patterns for the installer (see RttRInstaller.h). A leading "/" anchors the pattern at the installation
    /// folder: GOG Galaxy style installers have DATA and GFX right there, older ones put them in the app folder.
    static let installerPatterns = [["/DATA", "/GFX", "/APP/DATA", "/APP/GFX"], ["DATA", "GFX"]]

    /// The folder (the given one or up to three levels below) that contains both DATA and GFX.
    func findGameRoot(in directory: URL, depth: Int = 3) -> URL? {
        if child(named: "DATA", of: directory) != nil, child(named: "GFX", of: directory) != nil {
            return directory
        }
        guard depth > 0, let items = try? contents(of: directory) else { return nil }
        for item in items where isDirectory(item) {
            if let root = findGameRoot(in: item, depth: depth - 1) { return root }
        }
        return nil
    }

    /// Extracts the files whose installation path matches one of `patterns` (see ios/innoextract/RttRInstaller.h).
    private func unpack(installer: URL, to directory: URL, including patterns: [String]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let copies: [UnsafeMutablePointer<CChar>?] = patterns.map { strdup($0) }
        defer { copies.forEach { free($0) } }
        let includes: [UnsafePointer<CChar>?] = copies.map { $0.map { UnsafePointer($0) } }
        var message = [CChar](repeating: 0, count: 512)
        let result = RttRExtractInstaller(installer.path(percentEncoded: false), directory.path(percentEncoded: false),
                                          includes, Int32(includes.count), &message, message.count)
        switch result {
        case RttRInstallerOK:
            return
        case RttRInstallerBadFormat:
            throw ImportError.notAnInstaller
        default:
            throw ImportError.installerFailed(String(cString: message))
        }
    }

    /// Accepts either a folder containing DATA and GFX (any case, up to three levels deep) or the two folders themselves.
    func locateSources(in urls: [URL]) throws -> Sources {
        guard let sources = findFolders(in: urls).sources else { throw ImportError.foldersNotFound }
        return sources
    }

    /// Looks for the folders DATA and GFX in the picked folders: the picked folder itself, or up to three levels below
    /// it (e.g. the installation folder or a whole CD). A folder that has the required files wins over one that
    /// only has the right name. DATA and GFX may come from different picks.
    func findFolders(in urls: [URL]) -> FoundFolders {
        var found = FoundFolders()
        for url in urls {
            var candidate = FoundFolders()
            // DATA and GFX next to each other are the most likely pair
            if let root = findGameRoot(in: url), let data = child(named: "DATA", of: root),
               let gfx = child(named: "GFX", of: root) {
                candidate = FoundFolders(data: data, gfx: gfx)
            } else {
                candidate = FoundFolders(data: findFolder(named: "DATA", in: url), gfx: findFolder(named: "GFX", in: url))
            }
            // Within one pick, a folder with the required files is not replaced by one that only has the right name
            if let data = candidate.data, found.data == nil || missingPath(in: data, of: "DATA") == nil {
                found.data = data
            }
            if let gfx = candidate.gfx, found.gfx == nil || missingPath(in: gfx, of: "GFX") == nil {
                found.gfx = gfx
            }
        }
        return found
    }

    /// The nearest folder with this name (upper case) in `directory` or up to three levels below it.
    private func findFolder(named name: String, in directory: URL) -> URL? {
        var fallback: URL?
        if directory.lastPathComponent.uppercased() == name {
            if missingPath(in: directory, of: name) == nil { return directory }
            fallback = directory
        }
        var level = [directory]
        for _ in 0...3 {
            var next: [URL] = []
            for parent in level {
                for item in (try? contents(of: parent)) ?? [] where isDirectory(item) {
                    guard item.lastPathComponent.uppercased() == name else {
                        next.append(item)
                        continue
                    }
                    if missingPath(in: item, of: name) == nil { return item }
                    fallback = fallback ?? item
                }
            }
            level = next
        }
        return fallback
    }

    /// Checks the required files in the source, ignoring the case of their names.
    func validate(_ sources: Sources) throws {
        if let path = missingPath(in: sources.data, of: "DATA") ?? missingPath(in: sources.gfx, of: "GFX") {
            throw ImportError.missingFile(path)
        }
    }

    /// The first required file of the DATA or GFX folder (`kind`) that is not in `folder`, or nil if all are there.
    private func missingPath(in folder: URL, of kind: String) -> String? {
        GameData.requiredPaths.first { path in
            var components = path.split(separator: "/").map(String.init)
            guard components.removeFirst() == kind else { return false }
            return components.reduce(Optional(folder)) { url, name in url.flatMap { child(named: name, of: $0) } } == nil
        }
    }

    private struct File {
        var source: URL
        /// Relative upper case path in the destination, e.g. GFX/PALETTE/PAL5.BBM
        var path: String
    }

    private func collectFiles(of sources: Sources) throws -> [File] {
        var files: [File] = []
        func walk(_ directory: URL, path: String) throws {
            for item in try contents(of: directory) {
                let itemPath = path + "/" + item.lastPathComponent.uppercased()
                if isDirectory(item) {
                    try walk(item, path: itemPath)
                } else {
                    files.append(File(source: item, path: itemPath))
                }
            }
        }
        try walk(sources.data, path: "DATA")
        try walk(sources.gfx, path: "GFX")
        return files
    }

    /// Shared state of the parallel copy: progress counter and the first error.
    private final class CopyState: @unchecked Sendable {
        private let lock = NSLock()
        private var done = 0
        private var error: Error?

        var firstError: Error? { lock.withLock { error } }

        func fail(_ error: Error) {
            lock.withLock { self.error = self.error ?? error }
        }

        /// Counts a copied file and reports it. Reporting inside the lock keeps the counts in order.
        func finishedOne(of total: Int, report: (Int, Int) -> Void) {
            lock.withLock {
                done += 1
                report(done, total)
            }
        }
    }

    /// Copies all files into `staging`. Files from a file provider (iCloud Drive) are often not on the device yet and
    /// each coordinated copy waits for its download, which takes minutes one after the other. So all downloads are
    /// requested first and the files are copied in parallel.
    private func copy(_ files: [File], to staging: URL, progress: @Sendable (Int, Int) -> Void) throws {
        requestDownloads(of: files)

        // Files whose names differ only in case end up as the same file, so those are copied one after the other
        var units: [[File]] = []
        var unitIndex: [String: Int] = [:]
        for file in files {
            if let index = unitIndex[file.path] {
                units[index].append(file)
            } else {
                unitIndex[file.path] = units.count
                units.append([file])
            }
        }

        let state = CopyState()
        DispatchQueue.concurrentPerform(iterations: units.count) { index in
            for file in units[index] {
                guard state.firstError == nil else { return }
                do {
                    try copy(file.source, to: staging.appending(path: file.path))
                } catch {
                    state.fail(error)
                    return
                }
                state.finishedOne(of: files.count, report: progress)
            }
        }
        if let error = state.firstError { throw error }
    }

    /// Asks the file provider to download files that are not on the device yet, all at once and without waiting.
    private func requestDownloads(of files: [File]) {
        let keys: Set<URLResourceKey> = [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        for file in files {
            guard let values = try? file.source.resourceValues(forKeys: keys), values.isUbiquitousItem == true,
                  values.ubiquitousItemDownloadingStatus != .current else { continue }
            try? FileManager.default.startDownloadingUbiquitousItem(at: file.source)
        }
    }

    /// Copies one file. File coordination makes file providers like iCloud Drive download it first.
    private func copy(_ source: URL, to target: URL) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { readURL in
            do {
                // Names differing only in case end up as the same file
                try? fileManager.removeItem(at: target)
                try fileManager.copyItem(at: readURL, to: target)
            } catch {
                copyError = error
            }
        }
        if coordinationError != nil || copyError != nil {
            throw ImportError.copyFailed(source.lastPathComponent)
        }
    }

    private func contents(of directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey],
                                                    options: .skipsHiddenFiles)
    }

    private func child(named name: String, of directory: URL) -> URL? {
        (try? contents(of: directory))?.first { $0.lastPathComponent.uppercased() == name }
    }

    private func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }
}
