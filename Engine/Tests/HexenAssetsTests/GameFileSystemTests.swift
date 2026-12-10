// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenFoundation
import HexenTestSupport
import Testing

/// T2.1: the search path of HeXen II's COMMON.C, built from synthetic packs and loose files.
@Suite("Game file system")
struct GameFileSystemTests {
    static func pack(_ entries: [(path: String, text: String)]) -> Data {
        var body = ByteBuilder()
        var directory = ByteBuilder()
        for entry in entries {
            directory.append(entry.path, paddedTo: 56)
            directory.append(Int32(12 + body.count))
            directory.append(Int32(entry.text.utf8.count))
            body.append(bytes: entry.text.utf8)
        }
        var file = ByteBuilder()
        file.append(signature: "PACK")
        file.append(Int32(12 + body.count))
        file.append(Int32(directory.count))
        file.append(bytes: body.bytes)
        file.append(bytes: directory.bytes)
        return file.data
    }

    /// A throwaway install: a `DATA1` folder (in the retail CD's capitals) and any sibling game folders.
    final class InstallFolder {
        let root = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString, directoryHint: .isDirectory)
        var data1: URL { root.appending(path: "DATA1", directoryHint: .isDirectory) }

        init(registered: Bool = true) throws {
            try FileManager.default.createDirectory(at: data1, withIntermediateDirectories: true)
            if registered { try write(RegisteredCheck.genuineFileContents, to: "GFX/POP.LMP") }
        }

        deinit { try? FileManager.default.removeItem(at: root) }

        func write(_ data: Data, to path: String, in folder: String = "DATA1") throws {
            let url = root.appending(path: folder).appending(path: path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
    }

    @Test("Loose files override packs, later packs override earlier ones, and missing pack numbers are skipped")
    func searchOrder() throws {
        let folder = try InstallFolder()
        try folder.write(
            Self.pack([("config.cfg", "base"), ("same", "base"), ("progs.dat", "packed")]), to: "PAK0.PAK")
        try folder.write(Self.pack([("config.cfg", "episode"), ("same", "first"), ("same", "second")]), to: "PAk1.pAk")
        try folder.write(Self.pack([("past-the-gap", "pak3")]), to: "pak3.pak")
        try folder.write(Data("loose".utf8), to: "PROGS.DAT")

        let files = try GameFileSystem(directory: folder.root)
        #expect(files.packNames == ["pak3.pak", "PAk1.pAk", "PAK0.PAK"])
        #expect(try files.file("same").contents == Data("first".utf8), "The first duplicate in a pack wins")
        #expect(try files.file("config.cfg").source == "PAk1.pAk")
        #expect(try files.file("past-the-gap").contents == Data("pak3".utf8), "pak2 is missing, pak3 still loads")
        let program = try files.file("progs.dat")
        #expect(program.contents == Data("loose".utf8), "A loose file is searched before its folder's packs")
        #expect(program.source == "DATA1")
        expectMalformed(file: "missing") { try files.file("missing") }
        #expect(PackedScripts(files: files).script(named: "config.cfg") == "episode")
    }

    @Test(
        "Paths that climb out, use backslashes or hold empty parts are refused",
        arguments: [
            "../outside", "gfx/../../outside", "gfx\\palette.lmp", "/etc/hosts", "gfx//palette.lmp", "./progs.dat",
        ])
    func pathTraversal(path: String) throws {
        let folder = try InstallFolder()
        try folder.write(Self.pack([("x", "x")]), to: "pak0.pak")
        try Data("secret".utf8).write(to: folder.root.appending(path: "outside"))
        let files = try GameFileSystem(directory: folder.data1)
        expectMalformed(file: path, section: "game directory") { try files.file(path) }
        #expect(files.looseFileURL(path) == nil)
    }

    @Test("A link that leads out of the game folder is never read")
    func linkOutOfFolder() throws {
        let folder = try InstallFolder()
        try folder.write(Self.pack([("x", "x")]), to: "pak0.pak")
        let outside = folder.root.appending(path: "outside.txt")
        try Data("secret".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(
            at: folder.data1.appending(path: "inside.txt"), withDestinationURL: outside)
        let files = try GameFileSystem(directory: folder.data1)
        #expect(!files.contains("inside.txt"))
    }

    @Test("A registered game reads loose files in sub-folders, whatever their case")
    func registeredLooseFiles() throws {
        let folder = try InstallFolder()
        try folder.write(Self.pack([("maps/demo1.bsp", "packed")]), to: "pak0.pak")
        try folder.write(Data("loose".utf8), to: "MAPS/Demo1.BSP")
        let files = try GameFileSystem(directory: folder.root)
        #expect(files.isRegistered)
        #expect(try files.file("maps/demo1.bsp").contents == Data("loose".utf8))
    }

    @Test("Without gfx/pop.lmp the game is the demo, which reads loose files only at the top of the folder")
    func demoVersion() throws {
        let folder = try InstallFolder(registered: false)
        try folder.write(Self.pack([("maps/demo1.bsp", "packed")]), to: "pak0.pak")
        try folder.write(Data("loose".utf8), to: "maps/demo1.bsp")
        try folder.write(Data("loose".utf8), to: "autoexec.cfg")
        let files = try GameFileSystem(directory: folder.root)
        #expect(!files.isRegistered)
        #expect(try files.file("maps/demo1.bsp").contents == Data("packed".utf8))
        #expect(try files.file("autoexec.cfg").contents == Data("loose".utf8))
    }

    @Test("A gfx/pop.lmp that differs from the engine's table is refused at its first wrong word")
    func corruptedRegisteredCheck() throws {
        let folder = try InstallFolder(registered: false)
        var pop = RegisteredCheck.genuineFileContents
        pop[21] ^= 0xFF
        try folder.write(pop, to: "gfx/pop.lmp")
        try folder.write(Self.pack([("x", "x")]), to: "pak0.pak")
        expectMalformed(file: RegisteredCheck.path, section: "registered check", offset: 20) {
            try GameFileSystem(directory: folder.root)
        }
        expectMalformed(file: RegisteredCheck.path, section: "registered check", offset: 254) {
            try RegisteredCheck.isRegistered(popData: RegisteredCheck.genuineFileContents.prefix(255))
        }
    }

    @Test("A game folder with only pak3 is offered, and searched before data1")
    func gameFolder() throws {
        let folder = try InstallFolder()
        try folder.write(Self.pack([("shared", "base"), ("base-only", "base")]), to: "pak0.pak")
        try folder.write(Self.pack([("shared", "pack")]), to: "pak3.pak", in: "Portals")
        #expect(GameFileSystem.games(in: folder.root) == ["data1", "portals"])
        let files = try GameFileSystem(directory: folder.root, game: "portals")
        #expect(files.directory.lastPathComponent == "Portals")
        #expect(try files.file("shared").contents == Data("pack".utf8))
        #expect(try files.file("base-only").contents == Data("base".utf8))
        #expect(try GameFileSystem(directory: folder.root, game: "DATA1").packNames == ["pak0.pak"])
        expectMalformed(file: "missing", section: "game directory") {
            try GameFileSystem(directory: folder.root, game: "missing")
        }
    }

    @Test("A pack entry that points past the end names the entry")
    func corruptPack() throws {
        let folder = try InstallFolder()
        var broken = Self.pack([("file", "content")])
        broken.overwrite(Int32.max, at: broken.count - 4)
        try folder.write(broken, to: "PAK0.PAK")
        expectMalformed(file: "PAK0.PAK", section: "file") { try GameFileSystem(directory: folder.data1) }
    }

    @Test(
        "Retail packs are the v1.11 release", .tags(.retailData), .enabled(if: RetailData.isAvailable),
        arguments: ["pak0.pak", "pak1.pak"])
    func retailDigests(pack: String) throws {
        #expect(try RetailData.hasExpectedDigest(pack))
    }

    /// T2.7 (packs): `pak1` lists three names twice; the first copy is the one HeXen II finds.
    @Test("Retail packs list every entry", .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func retailEntryCounts() throws {
        let files = try GameFileSystem(directory: try #require(RetailData.directory))
        #expect(files.isRegistered)
        #expect(files.packNames.map { $0.lowercased() } == ["pak1.pak", "pak0.pak"])
        #expect(files.packs.map(\.entryCount) == [523, 696])
        #expect(files.packs.map(\.paths.count) == [520, 696])
        #expect(files.packedPaths.count == 1207)
        #expect(try files.file("progs.dat").source.lowercased() == "data1", "The loose program overrides the packs")
    }
}
