import Foundation
import Testing
@testable import RttR

struct GameDataTests {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "GameDataTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// Creates a fake Settlers II folder with lower case names like the original installation.
    private func makeSource(named name: String = "Siedler II", skipping skipped: String? = nil) throws -> URL {
        let source = root.appending(path: name)
        let paths = GameData.requiredPaths.filter { $0 != skipped }.map { $0.lowercased() } + ["data/txt/game.lst", "s2.exe"]
        for path in paths {
            let url = source.appending(path: path)
            if path == "gfx/textures" {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                try Data("tex".utf8).write(to: url.appending(path: "tex5.lbm"))
            } else {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(path.utf8).write(to: url)
            }
        }
        try Data().write(to: source.appending(path: "data/.DS_Store"))
        return source
    }

    private func exists(_ path: String, in directory: URL) -> Bool {
        FileManager.default.fileExists(atPath: directory.appending(path: path).path(percentEncoded: false))
    }

    @Test func importsParentFolderWithUpperCaseNames() throws {
        let source = try makeSource()
        let destination = root.appending(path: "S2")
        try GameDataImporter().importGameData(from: [source], to: destination)

        #expect(GameData.isComplete(destination))
        #expect(exists("DATA/TXT/GAME.LST", in: destination))
        #expect(exists("GFX/TEXTURES/TEX5.LBM", in: destination))
        #expect(!exists("DATA/.DS_Store", in: destination))
        #expect(!exists("S2.EXE", in: destination))
        #expect(!exists("S2.import", in: root))
        let content = try Data(contentsOf: destination.appending(path: "GFX/PALETTE/PAL5.BBM"))
        #expect(content == Data("gfx/palette/pal5.bbm".utf8))
    }

    @Test func importsDataAndGfxFoldersDirectly() throws {
        let source = try makeSource()
        let destination = root.appending(path: "S2")
        try GameDataImporter().importGameData(from: [source.appending(path: "gfx"), source.appending(path: "data")],
                                              to: destination)
        #expect(GameData.isComplete(destination))
    }

    @Test func findsFoldersPickedOneAfterTheOther() throws {
        let source = try makeSource()
        let importer = GameDataImporter()
        var found = importer.findFolders(in: [source.appending(path: "gfx")])
        #expect(found.gfx != nil)
        #expect(found.data == nil)
        #expect(found.sources == nil)

        found.merge(importer.findFolders(in: [source.appending(path: "data")]))
        let sources = try #require(found.sources)

        let destination = root.appending(path: "S2")
        try importer.importGameData(from: sources, to: destination)
        #expect(GameData.isComplete(destination))
    }

    @Test func findsSingleFolderBelowInstallationFolder() throws {
        // Only GFX is in the picked folder, DATA is somewhere else
        let source = try makeSource()
        let installation = root.appending(path: "Installation/Settlers")
        try FileManager.default.createDirectory(at: installation, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: source.appending(path: "gfx"), to: installation.appending(path: "GFX"))

        let importer = GameDataImporter()
        var found = importer.findFolders(in: [root.appending(path: "Installation")])
        #expect(found.gfx?.lastPathComponent == "GFX")
        #expect(found.data == nil)

        found.merge(importer.findFolders(in: [source]))
        #expect(found.sources != nil)
    }

    @Test func prefersFolderWithRequiredFiles() throws {
        let source = try makeSource()
        // An empty GFX folder closer to the picked folder must not hide the real one
        try FileManager.default.createDirectory(at: source.appending(path: "Backup/GFX"), withIntermediateDirectories: true)
        let found = GameDataImporter().findFolders(in: [source.appending(path: "gfx"), source.appending(path: "Backup")])
        #expect(found.gfx?.path(percentEncoded: false).contains("Backup") == false)
    }

    @Test func findsNothingInUnrelatedFolder() throws {
        let other = root.appending(path: "Other/Stuff")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        #expect(GameDataImporter().findFolders(in: [root.appending(path: "Other")]).isEmpty)
    }

    @Test func copiesManyFilesInParallelWithOrderedProgress() throws {
        let source = try makeSource()
        for index in 0..<300 {
            try Data("file \(index)".utf8).write(to: source.appending(path: "data/extra\(index).dat"))
        }
        final class Counts: @unchecked Sendable {
            private let lock = NSLock()
            private(set) var values: [Int] = []
            private(set) var totals = Set<Int>()
            func add(_ done: Int, _ total: Int) { lock.withLock { values.append(done); totals.insert(total) } }
        }
        let counts = Counts()
        let destination = root.appending(path: "S2")
        try GameDataImporter().importGameData(from: [source], to: destination) { counts.add($0, $1) }

        #expect(GameData.isComplete(destination))
        #expect(counts.values == Array(1...counts.values.count))
        #expect(counts.totals == [counts.values.count])
        #expect(exists("DATA/EXTRA299.DAT", in: destination))
    }

    @Test func replacesPreviousImport() throws {
        let destination = root.appending(path: "S2")
        try FileManager.default.createDirectory(at: destination.appending(path: "OLD"), withIntermediateDirectories: true)
        try GameDataImporter().importGameData(from: [try makeSource()], to: destination)
        #expect(GameData.isComplete(destination))
        #expect(!exists("OLD", in: destination))
    }

    @Test func importsFolderWithGameFoldersDeeperInside() throws {
        let source = try makeSource()
        let wrapper = root.appending(path: "CD")
        try FileManager.default.createDirectory(at: wrapper.appending(path: "Games"), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: source, to: wrapper.appending(path: "Games/Siedler II"))
        let destination = root.appending(path: "S2")
        try GameDataImporter().importGameData(from: [wrapper], to: destination)
        #expect(GameData.isComplete(destination))
    }

    @Test func rejectsFolderWithoutDataAndGfx() throws {
        let source = try makeSource()
        let destination = root.appending(path: "S2")
        #expect(throws: GameDataImporter.ImportError.foldersNotFound) {
            try GameDataImporter().importGameData(from: [source.appending(path: "gfx")], to: destination)
        }
        #expect(!exists("S2", in: root))
    }

    @Test func rejectsMissingRequiredFile() throws {
        let source = try makeSource(skipping: "GFX/PALETTE/PAL5.BBM")
        let destination = root.appending(path: "S2")
        #expect(throws: GameDataImporter.ImportError.missingFile("GFX/PALETTE/PAL5.BBM")) {
            try GameDataImporter().importGameData(from: [source], to: destination)
        }
        #expect(!exists("S2", in: root))
        #expect(!exists("S2.import", in: root))
    }

    @Test func rejectsFileThatIsNoInstaller() throws {
        let file = root.appending(path: "setup.exe")
        try Data(repeating: 0x41, count: 4096).write(to: file)
        let destination = root.appending(path: "S2")
        #expect(throws: GameDataImporter.ImportError.notAnInstaller) {
            try GameDataImporter().importGameData(fromFile: file, to: destination)
        }
        #expect(!exists("S2", in: root))
    }

    @Test func rejectsEmptyInstallerFile() throws {
        let file = root.appending(path: "setup.exe")
        try Data().write(to: file)
        let destination = root.appending(path: "S2")
        #expect(throws: GameDataImporter.ImportError.self) {
            try GameDataImporter().importGameData(fromFile: file, to: destination)
        }
        #expect(!exists("S2", in: root))
    }

    /// Unpacks the real GOG installer. Only runs if its path is given:
    /// `TEST_RUNNER_RTTR_TEST_INSTALLER=/path/to/setup_the_settlers_2_gold_1.5.1_(30319).exe xcodebuild test ...`
    @Test(.enabled(if: ProcessInfo.processInfo.environment["RTTR_TEST_INSTALLER"] != nil))
    func importsGogInstaller() throws {
        let installer = URL(filePath: try #require(ProcessInfo.processInfo.environment["RTTR_TEST_INSTALLER"]))
        let destination = root.appending(path: "S2")
        try GameDataImporter().importGameData(fromFile: installer, to: destination)

        #expect(GameData.isComplete(destination))
        #expect(exists("DATA/TXT/GAME.LST", in: destination) || exists("DATA/IO/IO.DAT", in: destination))
        // Only DATA and GFX, with upper case names
        let top = try FileManager.default.contentsOfDirectory(atPath: destination.path(percentEncoded: false)).sorted()
        #expect(top == ["DATA", "GFX"])
        let files = FileManager.default.enumerator(at: destination, includingPropertiesForKeys: nil)?.allObjects.count ?? 0
        #expect(files > 250)
    }

    @Test func findsGameFoldersBelowAppFolder() throws {
        let app = root.appending(path: "unpacked/app")
        for name in ["DATA", "GFX"] {
            try FileManager.default.createDirectory(at: app.appending(path: name), withIntermediateDirectories: true)
        }
        try FileManager.default.createDirectory(at: root.appending(path: "unpacked/tmp"), withIntermediateDirectories: true)
        let found = GameDataImporter().findGameRoot(in: root.appending(path: "unpacked"))
        #expect(found?.lastPathComponent == "app")
        #expect(GameDataImporter().findGameRoot(in: root.appending(path: "unpacked/tmp")) == nil)
    }

    /// The installer is recognised by its content, not by its name or extension.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["RTTR_TEST_INSTALLER"] != nil))
    func importsRenamedGogInstaller() throws {
        let installer = URL(filePath: try #require(ProcessInfo.processInfo.environment["RTTR_TEST_INSTALLER"]))
        let renamed = root.appending(path: "Siedler2")
        try FileManager.default.copyItem(at: installer, to: renamed)
        let destination = root.appending(path: "S2")
        try GameDataImporter().importGameData(fromFile: renamed, to: destination)
        #expect(GameData.isComplete(destination))
    }

    // MARK: ZIP archives

    @Test func mapsArchiveEntriesToGamePaths() {
        #expect(GameDataImporter.gamePath(ofEntry: "DATA/IO/IO.DAT") == "DATA/IO/IO.DAT")
        #expect(GameDataImporter.gamePath(ofEntry: "Siedler II/data/maps/x.swd") == "Siedler II/data/maps/x.swd")
        #expect(GameDataImporter.gamePath(ofEntry: "gfx\\pics\\a.lbm") == "gfx/pics/a.lbm")
        #expect(GameDataImporter.gamePath(ofEntry: "SAVE/RES.DAT") == nil)
        #expect(GameDataImporter.gamePath(ofEntry: "DATA") == nil)
        #expect(GameDataImporter.gamePath(ofEntry: "__MACOSX/DATA/._x") == nil)
        #expect(GameDataImporter.gamePath(ofEntry: "DATA/._x") == nil)
        #expect(GameDataImporter.gamePath(ofEntry: "DATA/../../evil") == nil)
    }

    /// Tiny archive made with Python's zipfile: DATA/A.TXT (deflated), GFX/B.TXT (stored), SAVE/C.TXT, DATA/../x
    private static let sampleZip = "UEsDBBQAAAAIAAAAIQAZsrM+JAAAAJQRAAAKAAAAREFUQS9BLlRYVO3GoREAMAgEsFW6HK6KZ/9jC1Sikpr51XkREREREREREZGrLFBLAwQUAAAAAAAAACEAC/lDVgYAAAAGAAAACQAAAEdGWC9CLlRYVHN0b3JlZFBLAwQUAAAAAAAAACEA3jpmVQQAAAAEAAAACgAAAFNBVkUvQy5UWFRzYXZlUEsDBBQAAAAAAAAAIQBSMfuNBAAAAAQAAAAJAAAAREFUQS8uLi94ZXZpbFBLAQIUAxQAAAAIAAAAIQAZsrM+JAAAAJQRAAAKAAAAAAAAAAAAAACAAQAAAABEQVRBL0EuVFhUUEsBAhQDFAAAAAAAAAAhAAv5Q1YGAAAABgAAAAkAAAAAAAAAAAAAAIABTAAAAEdGWC9CLlRYVFBLAQIUAxQAAAAAAAAAIQDeOmZVBAAAAAQAAAAKAAAAAAAAAAAAAACAAXkAAABTQVZFL0MuVFhUUEsBAhQDFAAAAAAAAAAhAFIx+40EAAAABAAAAAkAAAAAAAAAAAAAAIABpQAAAERBVEEvLi4veFBLBQYAAAAABAAEAN4AAADQAAAAAAA="

    @Test func importsZipArchive() throws {
        let zip = root.appending(path: "game")
        try Data(base64Encoded: Self.sampleZip)!.write(to: zip)
        let unpacked = root.appending(path: "out")
        let importer = GameDataImporter()
        #expect(ZipArchive.looksLikeZip(zip))
        let archive = try ZipArchive(url: zip)
        defer { archive.close() }
        for entry in archive.entries where !entry.isDirectory {
            if let path = GameDataImporter.gamePath(ofEntry: entry.name) {
                try archive.extract(entry, to: unpacked.appending(path: path))
            }
        }
        #expect(importer.findGameRoot(in: unpacked)?.lastPathComponent == "out")
        #expect(try String(contentsOf: unpacked.appending(path: "DATA/A.TXT"), encoding: .utf8) == String(repeating: "settlers ", count: 500))
        #expect(try String(contentsOf: unpacked.appending(path: "GFX/B.TXT"), encoding: .utf8) == "stored")
        #expect(!exists("SAVE/C.TXT", in: unpacked))
        #expect(!exists("x", in: root))
    }

    @Test func detectsCorruptZipEntry() throws {
        var bytes = Data(base64Encoded: Self.sampleZip)!
        // Flip a byte in the data of the first (deflated) entry: the CRC check must notice
        bytes[45] ^= 0xFF
        let zip = root.appending(path: "broken")
        try bytes.write(to: zip)
        let archive = try ZipArchive(url: zip)
        defer { archive.close() }
        let entry = try #require(archive.entries.first { $0.name == "DATA/A.TXT" })
        #expect(throws: ZipArchive.ZipError.self) {
            try archive.extract(entry, to: root.appending(path: "o/A.TXT"))
        }
    }

    @Test func rejectsTruncatedZip() throws {
        let bytes = Data(base64Encoded: Self.sampleZip)!.prefix(60)
        let zip = root.appending(path: "cut")
        try Data(bytes).write(to: zip)
        #expect(throws: ZipArchive.ZipError.self) { try ZipArchive(url: zip) }
    }

    /// Imports a real archive of the game files. Only runs if its path is given:
    /// `TEST_RUNNER_RTTR_TEST_ZIP=/path/to/siedler2.zip xcodebuild test ...`
    @Test(.enabled(if: ProcessInfo.processInfo.environment["RTTR_TEST_ZIP"] != nil))
    func importsGameDataZip() throws {
        let zip = URL(filePath: try #require(ProcessInfo.processInfo.environment["RTTR_TEST_ZIP"]))
        let destination = root.appending(path: "S2")
        try GameDataImporter().importGameData(fromFile: zip, to: destination)
        #expect(GameData.isComplete(destination))
    }
}
