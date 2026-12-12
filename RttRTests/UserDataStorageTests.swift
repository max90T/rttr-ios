import Foundation
import Testing
@testable import RttR

struct UserDataStorageTests {
    @Test
    func environmentOverrideWins() {
        let overrideURL = URL(filePath: "/tmp/rttr-custom-userdata", directoryHint: .isDirectory)
        let result = UserDataStorage.prepareDirectory(
            environment: ["RTTR_USERDATA_DIR": overrideURL.path(percentEncoded: false)],
            ubiquityContainerURL: { URL(filePath: "/tmp/should-not-be-used", directoryHint: .isDirectory) }
        )
        #expect(result.standardizedFileURL == overrideURL.standardizedFileURL)
    }

    @Test
    func usesUbiquityDocumentsAndCreatesStandardSubdirectories() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appending(path: "UserDataStorageTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let result = UserDataStorage.prepareDirectory(
            environment: [:],
            ubiquityContainerURL: { tempRoot }
        )

        let expectedDocs = tempRoot.appending(path: "Documents", directoryHint: .isDirectory)
        #expect(result.standardizedFileURL == expectedDocs.standardizedFileURL)

        for subdir in UserDataStorage.syncableSubdirectories {
            let subdirURL = expectedDocs.appending(path: subdir, directoryHint: .isDirectory)
            var isDir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: subdirURL.path, isDirectory: &isDir)
            #expect(exists && isDir.boolValue, "Expected directory \(subdir) to exist")
        }
    }

    @Test
    func fallsBackToLocalDirectoryWhenUbiquityUnavailable() {
        let result = UserDataStorage.prepareDirectory(
            environment: [:],
            ubiquityContainerURL: { nil }
        )
        #expect(result.standardizedFileURL == UserDataStorage.localFallbackDirectory.standardizedFileURL)
    }

    @Test
    func migrateLocalDataCopiesMissingFilesWithoutOverwritingAndSkipsLogs() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory
            .appending(path: "UserDataMigrationTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: tempRoot) }

        let localRoot = tempRoot.appending(path: "local", directoryHint: .isDirectory)
        let iCloudRoot = tempRoot.appending(path: "icloud", directoryHint: .isDirectory)

        try fm.createDirectory(at: localRoot.appending(path: "SAVE"), withIntermediateDirectories: true)
        try fm.createDirectory(at: localRoot.appending(path: "LOGS"), withIntermediateDirectories: true)
        try fm.createDirectory(at: iCloudRoot.appending(path: "SAVE"), withIntermediateDirectories: true)

        // Local save that does not exist in iCloud -> should be copied
        try Data("local-save".utf8).write(to: localRoot.appending(path: "SAVE/game1.sav"))
        // Save that already exists in iCloud -> must NOT be overwritten
        try Data("local-old".utf8).write(to: localRoot.appending(path: "SAVE/shared.sav"))
        try Data("icloud-new".utf8).write(to: iCloudRoot.appending(path: "SAVE/shared.sav"))
        // Config file -> should be copied
        try Data("config=1".utf8).write(to: localRoot.appending(path: "CONFIG.INI"))
        // Log file -> should NOT be copied
        try Data("log-entry".utf8).write(to: localRoot.appending(path: "LOGS/2026.log"))

        UserDataStorage.migrateLocalData(from: localRoot, to: iCloudRoot, fileManager: fm)

        #expect(try Data(contentsOf: iCloudRoot.appending(path: "SAVE/game1.sav")) == Data("local-save".utf8))
        #expect(try Data(contentsOf: iCloudRoot.appending(path: "SAVE/shared.sav")) == Data("icloud-new".utf8))
        #expect(try Data(contentsOf: iCloudRoot.appending(path: "CONFIG.INI")) == Data("config=1".utf8))
        #expect(!fm.fileExists(atPath: iCloudRoot.appending(path: "LOGS/2026.log").path))
    }
}
