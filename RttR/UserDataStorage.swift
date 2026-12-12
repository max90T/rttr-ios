import Foundation

/// Resolves and prepares the `<RTTR_USERDATA>` directory (`RTTR_USERDATA_DIR`).
///
/// When iCloud Drive is available (requires an active Apple Developer entitlement), user data lives
/// inside `iCloud Drive/RttR/`. Otherwise it uses the app's `Documents` directory (exposed in the
/// Files app under "On My iPad / RttR" via `UIFileSharingEnabled`) and migrates any legacy data
/// from `Library/Application Support/Return To The Roots`.
enum UserDataStorage {
    nonisolated static let ubiquityContainerID = "iCloud.de.maxot.RTTR"

    /// Subdirectories created in `<RTTR_USERDATA>` that are useful to share across devices.
    /// `LOGS` is intentionally excluded from pre-creation and migration so device logs stay local.
    nonisolated static let syncableSubdirectories = [
        "SAVE",
        "WORLDS",
        "MAPS",
        "campaigns",
        "REPLAYS",
        "playlists",
        "screenshots",
        "LSTS",
        "PRESETS",
    ]

    nonisolated static let syncableFiles = [
        "CONFIG.INI",
        "IngameOptions.ini",
    ]

    nonisolated static var localFallbackDirectory: URL {
        URL.documentsDirectory
    }

    /// Previous `<RTTR_USERDATA>` location for migrating existing local data.
    nonisolated static var legacyLocalDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Return To The Roots", directoryHint: .isDirectory)
    }

    /// Resolves the active user-data directory, migrates existing local data if needed,
    /// and triggers downloads for any pending `.icloud` placeholder items.
    ///
    /// Safe to call from a background thread (recommended by Apple for `url(forUbiquityContainerIdentifier:)`).
    nonisolated static func prepareDirectory(
        fileManager: FileManager = .default,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        ubiquityContainerURL: (() -> URL?)? = nil
    ) -> URL {
        if let overridePath = environment["RTTR_USERDATA_DIR"], !overridePath.isEmpty {
            return URL(filePath: overridePath, directoryHint: .isDirectory)
        }

        let containerURL = ubiquityContainerURL?()
            ?? fileManager.url(forUbiquityContainerIdentifier: ubiquityContainerID)

        if let containerURL {
            let iCloudDocs = containerURL.appending(path: "Documents", directoryHint: .isDirectory)
            ensureStandardStructure(at: iCloudDocs, fileManager: fileManager)
            migrateLocalData(from: localFallbackDirectory, to: iCloudDocs, fileManager: fileManager)
            migrateLocalData(from: legacyLocalDirectory, to: iCloudDocs, fileManager: fileManager)
            triggerDownloads(in: iCloudDocs, fileManager: fileManager)
            return iCloudDocs
        }

        let localDir = localFallbackDirectory
        ensureStandardStructure(at: localDir, fileManager: fileManager)
        migrateLocalData(from: legacyLocalDirectory, to: localDir, fileManager: fileManager)
        return localDir
    }

    /// Requests iCloud to download any ubiquitous items in `directory` that are not yet local.
    nonisolated static func triggerDownloads(in directory: URL, fileManager: FileManager = .default) {
        let keys: [URLResourceKey] = [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants]
        ) else {
            return
        }

        for case let itemURL as URL in enumerator {
            guard
                let values = try? itemURL.resourceValues(forKeys: Set(keys)),
                values.isUbiquitousItem == true,
                values.ubiquitousItemDownloadingStatus != .current
            else {
                continue
            }
            try? fileManager.startDownloadingUbiquitousItem(at: itemURL)
        }
    }

    /// Ensures the visible iCloud Drive folder contains the standard RttR subdirectories so users
    /// immediately see where to place savegames, maps, playlists, and overrides in the Files app.
    nonisolated private static func ensureStandardStructure(at root: URL, fileManager: FileManager) {
        try? fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        for subdir in syncableSubdirectories {
            let url = root.appending(path: subdir, directoryHint: .isDirectory)
            try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    /// Non-destructively copies existing local user data into iCloud Drive without overwriting
    /// files that already exist in iCloud.
    nonisolated static func migrateLocalData(
        from localRoot: URL,
        to iCloudRoot: URL,
        fileManager: FileManager = .default
    ) {
        guard fileManager.fileExists(atPath: localRoot.path) else { return }

        for filename in syncableFiles {
            let source = localRoot.appending(path: filename)
            let destination = iCloudRoot.appending(path: filename)
            copyIfMissing(from: source, to: destination, fileManager: fileManager)
        }

        for subdir in syncableSubdirectories {
            let sourceDir = localRoot.appending(path: subdir, directoryHint: .isDirectory)
            let destDir = iCloudRoot.appending(path: subdir, directoryHint: .isDirectory)
            copyDirectoryContentsIfMissing(from: sourceDir, to: destDir, fileManager: fileManager)
        }
    }

    nonisolated private static func copyDirectoryContentsIfMissing(
        from sourceDir: URL,
        to destDir: URL,
        fileManager: FileManager
    ) {
        guard let enumerator = fileManager.enumerator(
            at: sourceDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let sourcePath = sourceDir.standardizedFileURL.path
        for case let itemURL as URL in enumerator {
            let itemPath = itemURL.standardizedFileURL.path
            guard itemPath.hasPrefix(sourcePath) else { continue }
            let relativePath = String(itemPath.dropFirst(sourcePath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !relativePath.isEmpty else { continue }

            let destURL = destDir.appending(path: relativePath)
            let isDir = (try? itemURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                try? fileManager.createDirectory(at: destURL, withIntermediateDirectories: true)
            } else {
                copyIfMissing(from: itemURL, to: destURL, fileManager: fileManager)
            }
        }
    }

    nonisolated private static func copyIfMissing(from source: URL, to destination: URL, fileManager: FileManager) {
        guard fileManager.fileExists(atPath: source.path),
              !fileManager.fileExists(atPath: destination.path)
        else {
            return
        }
        try? fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fileManager.copyItem(at: source, to: destination)
    }
}
