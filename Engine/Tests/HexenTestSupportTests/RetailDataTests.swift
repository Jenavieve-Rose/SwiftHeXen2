// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenTestSupport
import Testing

/// A temporary folder removed when the test ends.
private final class ScratchFolder {
    let url = FileManager.default.temporaryDirectory.appending(
        path: "RetailDataTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    /// Creates `path` under the folder, with any folders it needs, and returns it.
    @discardableResult
    func write(_ contents: String = "", to path: String) throws -> URL {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: file)
        return file
    }
}

@Suite("Retail data discovery")
struct RetailDataTests {
    @Test(
        "The configured or project data is found, and its packs are the v1.11 release",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func findsRetailData() throws {
        let directory = try #require(RetailData.directory)
        #expect(FileManager.default.fileExists(atPath: directory.appending(path: "pak0.pak").path))
        #expect(try RetailData.hasExpectedDigest("pak0.pak"))
        #expect(try RetailData.hasExpectedDigest("pak1.pak"))
    }

    @Test("A pack with the right name but different bytes is rejected", arguments: ["pak0.pak", "PAK1.PAK"])
    func rejectsWrongDigest(name: String) throws {
        let folder = try ScratchFolder()
        try folder.write("PACK not the retail release", to: name)
        #expect(try RetailData.hasExpectedDigest(name, in: folder.url) == false)
    }

    @Test("Missing and unknown pack files are never reported as retail")
    func rejectsMissingAndUnknownFiles() throws {
        let folder = try ScratchFolder()
        #expect(try RetailData.hasExpectedDigest("pak0.pak", in: folder.url) == false)
        try folder.write(to: "pak9.pak")
        #expect(try RetailData.hasExpectedDigest("pak9.pak", in: folder.url) == false)
    }

    @Test("SWIFTHEXEN2_DATA wins over the project search, and a wrong value finds nothing")
    func environmentOverridesSearch() throws {
        let configured = try ScratchFolder()
        try configured.write(to: "pak0.pak")
        let found = RetailData.locateDirectory(
            environment: [RetailData.environmentKey: configured.url.path],
            searchingUpwardFrom: URL(filePath: "/"))
        #expect(found?.standardizedFileURL == configured.url.standardizedFileURL)

        let empty = try ScratchFolder()
        let missing = RetailData.locateDirectory(
            environment: [RetailData.environmentKey: empty.url.path],
            searchingUpwardFrom: URL(filePath: #filePath))
        #expect(missing == nil)
    }

    @Test(
        "Without SWIFTHEXEN2_DATA, data1 is found in an enclosing folder",
        arguments: RetailData.searchedLocations)
    func searchesUpward(location: String) throws {
        let root = try ScratchFolder()
        let pack = try root.write(to: "\(location)/pak0.pak")
        let nested = try root.write(to: "SwiftHeXen2/Engine/Tests/marker").deletingLastPathComponent()

        let found = RetailData.locateDirectory(environment: [:], searchingUpwardFrom: nested)
        #expect(found?.standardizedFileURL.path == pack.deletingLastPathComponent().standardizedFileURL.path)
    }

    @Test("GameData/data1 is preferred over a plain data1 in the same folder")
    func prefersGameDataFolder() throws {
        let root = try ScratchFolder()
        try root.write(to: "data1/pak0.pak")
        let preferred = try root.write(to: "GameData/data1/pak0.pak").deletingLastPathComponent()

        let found = RetailData.locateDirectory(environment: [:], searchingUpwardFrom: root.url)
        #expect(found?.standardizedFileURL.path == preferred.standardizedFileURL.path)
    }
}

@Suite("Mission pack discovery")
struct MissionPackDiscoveryTests {
    @Test("The portals folder beside data1 is found in any capitalisation", arguments: ["portals", "Portals"])
    func findsMissionPack(folderName: String) throws {
        let root = try ScratchFolder()
        let data = try root.write(to: "data1/pak0.pak").deletingLastPathComponent()
        let pack = try root.write(to: "\(folderName)/pak3.pak")

        let found = try #require(RetailData.locateMissionPack(besideDataDirectory: data))
        #expect(found.standardizedFileURL.path == pack.deletingLastPathComponent().standardizedFileURL.path)
    }

    @Test("A portals folder without pak3.pak is not a mission pack")
    func rejectsEmptyFolder() throws {
        let root = try ScratchFolder()
        let data = try root.write(to: "data1/pak0.pak").deletingLastPathComponent()
        try root.write(to: "portals/readme.txt")
        #expect(RetailData.locateMissionPack(besideDataDirectory: data) == nil)
    }

    @Test(
        "The workspace's mission pack is the retail release",
        .tags(.missionPackData), .enabled(if: RetailData.hasMissionPack))
    func workspaceMissionPack() throws {
        let folder = try #require(RetailData.missionPackDirectory)
        #expect(try RetailData.hasExpectedDigest("pak3.pak", in: folder))
    }
}

@Suite("String table discovery")
struct StringTableDiscoveryTests {
    @Test("The player's own strings.txt is preferred, whatever its capitalisation")
    func prefersPlayersCopy() throws {
        let root = try ScratchFolder()
        let own = try root.write("line one\n", to: "data1/STRINGS.TXT")
        try root.write("fallback\n", to: "hexen2/H2MP/Portals/Strings.txt")

        let source = try #require(
            RetailData.locateStringTable(
                dataDirectory: own.deletingLastPathComponent(), searchingUpwardFrom: root.url))
        #expect(source == .playersCopy(source.url))
        #expect(source.url.lastPathComponent == "STRINGS.TXT")
    }

    @Test("Without the player's copy, the source release's Strings.txt is used")
    func fallsBackToSourceRelease() throws {
        let root = try ScratchFolder()
        let data = try root.write(to: "data1/pak0.pak").deletingLastPathComponent()
        let release = try root.write("fallback\n", to: "hexen2/H2MP/Portals/Strings.txt")
        let nested = try root.write(to: "SwiftHeXen2/Engine/Tests/marker").deletingLastPathComponent()

        let source = try #require(RetailData.locateStringTable(dataDirectory: data, searchingUpwardFrom: nested))
        #expect(source == .sourceRelease(source.url))
        #expect(source.url.standardizedFileURL.path == release.standardizedFileURL.path)
    }

    @Test("With neither copy there is no string table")
    func findsNothing() throws {
        let root = try ScratchFolder()
        let data = try root.write(to: "data1/pak0.pak").deletingLastPathComponent()
        #expect(RetailData.locateStringTable(dataDirectory: data, searchingUpwardFrom: root.url) == nil)
    }

    @Test(
        "The workspace's data has a string table to run against",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func workspaceHasStringTable() throws {
        let source = try #require(RetailData.stringTable)
        let text = try String(contentsOf: source.url, encoding: .isoLatin1)
        // A string's index is its line number, so blank lines count. CRLF is one newline character.
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        #expect(lines.count > 400)
    }
}
