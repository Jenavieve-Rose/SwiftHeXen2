// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenServer
import Synchronization
import Testing

@testable import HexenHost

/// Save folders on disk: the import of saves in the game folder, the menus' slot titles, and the
/// atomic replacement that keeps the previous save when a new one fails (A8.3).
@Suite("Save folders")
struct SaveDirectoryTests {
    struct InjectedFailure: Error {}

    static func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "SaveDirectoryTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    static func contents(_ comment: String, levels: [String]) -> SaveDirectory.Contents {
        SaveDirectory.Contents(
            info: Array("5\n\(comment)\n".utf8),
            gameFiles: Dictionary(uniqueKeysWithValues: levels.map { ("\($0).gip", Array("5\n\($0)\n".utf8)) }))
    }

    static func files(in folder: URL) throws -> [String: Data] {
        var files: [String: Data] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
            files[name] = try Data(contentsOf: folder.appending(path: name))
        }
        return files
    }

    @Test("Saves are found in the settings folder first, then in the game folder, which is never written")
    func importsFromGameFolder() throws {
        let root = try Self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let game = root.appending(path: "game")
        let saves = SaveDirectory(directory: root.appending(path: "support"), importDirectory: game)
        try FileManager.default.createDirectory(at: game.appending(path: "s0"), withIntermediateDirectories: true)
        try Data("5\nOld_save\n".utf8).write(to: game.appending(path: "s0/info.dat"))
        try Data("5\n".utf8).write(to: game.appending(path: "s0/DEMO1.GIP"))
        try Data("not a save".utf8).write(to: game.appending(path: "s0/notes.txt"))
        #expect(
            saves.read("s0")
                == SaveDirectory.Contents(info: Array("5\nOld_save\n".utf8), gameFiles: ["DEMO1.GIP": [53, 10]]))
        #expect(saves.slotTitles(count: 2) == ["Old save", nil])
        let before = try Self.files(in: game.appending(path: "s0"))
        try saves.write(Self.contents("New_save", levels: ["demo1"]), as: "s0")
        #expect(saves.slotTitles(count: 1) == ["New save"])
        #expect(try Self.files(in: game.appending(path: "s0")) == before)
    }

    @Test("A save replaces the folder's .gip files and info.dat and keeps its other files")
    func replacesFolder() throws {
        let root = try Self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let saves = SaveDirectory(directory: root)
        try saves.write(Self.contents("First", levels: ["demo1", "demo2"]), as: "s1")
        try Data("kept".utf8).write(to: root.appending(path: "s1/notes.txt"))
        try saves.write(Self.contents("Second", levels: ["demo1"]), as: "s1")
        #expect(try Set(Self.files(in: root.appending(path: "s1")).keys) == ["demo1.gip", "info.dat", "notes.txt"])
        #expect(saves.read("s1")?.info == Array("5\nSecond\n".utf8))
        // Nothing is left behind beside the folder.
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["s1"])
    }

    @Test("A8.3: a save that fails part way leaves the previous save as it was")
    func failedWriteKeepsPreviousSave() throws {
        let root = try Self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        var saves = SaveDirectory(directory: root)
        try saves.write(Self.contents("Before", levels: ["demo1", "demo2"]), as: "s2")
        let before = try Self.files(in: root.appending(path: "s2"))
        // The disk fills after the first file.
        let written = Mutex(0)
        saves.writeFile = { data, file in
            try written.withLock { count in
                count += 1
                if count > 1 { throw InjectedFailure() }
            }
            try data.write(to: file)
        }
        #expect(throws: InjectedFailure.self) {
            try saves.write(Self.contents("After", levels: ["demo1", "demo3"]), as: "s2")
        }
        #expect(try Self.files(in: root.appending(path: "s2")) == before)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["s2"])
    }

    @Test("A8.3: a save into a folder that cannot be written fails and changes nothing")
    func unwritableFolderKeepsPreviousSave() throws {
        let root = try Self.makeRoot()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
            try? FileManager.default.removeItem(at: root)
        }
        let saves = SaveDirectory(directory: root)
        try saves.write(Self.contents("Before", levels: ["demo1"]), as: "s3")
        let before = try Self.files(in: root.appending(path: "s3"))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root.path)
        #expect(throws: (any Error).self) { try saves.write(Self.contents("After", levels: ["demo2"]), as: "s3") }
        #expect(try Self.files(in: root.appending(path: "s3")) == before)
    }
}
