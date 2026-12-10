// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Host_cmd.c (Host_Savegame_f, Host_Loadgame_f), cl_main.c (CL_RemoveGIPFiles,
// CL_CopyFiles) and Menu.c (M_ScanSaves): a save is a folder holding `info.dat` and a `.gip` for
// each level of the hub.
import Darwin
import Foundation
import HexenServer

/// Where saved games live. New saves go to the game's settings folder in Application Support; saves
/// already in the game folder (the retail `s0` and `quick`, say) are found there and load, but that
/// folder is never written.
///
/// A save replaces its folder whole: the files are written into a new folder beside it, which is
/// then swapped into place in one rename, so a save that fails part way leaves the previous one as
/// it was.
public struct SaveDirectory: Sendable {
    /// A save's files: `info.dat`, and each `.gip` by file name.
    public struct Contents: Sendable, Equatable {
        public var info: [UInt8]
        public var gameFiles: [String: [UInt8]]

        public init(info: [UInt8], gameFiles: [String: [UInt8]]) {
            self.info = info
            self.gameFiles = gameFiles
        }
    }

    public let directory: URL
    /// The game folder, read but never written.
    public let importDirectory: URL?
    /// Writes one file of a save; tests replace it to make a save fail part way.
    public var writeFile: @Sendable (Data, URL) throws -> Void = { data, file in try data.write(to: file) }

    public init(directory: URL, importDirectory: URL? = nil) {
        self.directory = directory
        self.importDirectory = importDirectory
    }

    public init(profile: GameProfile) {
        self.init(directory: profile.settingsDirectory, importDirectory: profile.gameDirectory)
    }

    /// Host_Savegame_f refuses `..` anywhere in the name; absolute and empty names are refused here too.
    public static func isAllowed(_ name: String) -> Bool {
        !name.contains("..") && !name.hasPrefix("/") && !name.isEmpty
    }

    /// `com_savedir/<name>`: the folder a save is written to.
    public func folder(for name: String) -> URL {
        directory.appending(path: name, directoryHint: .isDirectory)
    }

    /// The save's files, from the settings folder or else the game folder; `nil` when neither has
    /// an `info.dat` for it. Every `*.gip` is read, whatever the case of its extension.
    public func read(_ name: String) -> Contents? {
        for root in [directory] + (importDirectory.map { [$0] } ?? []) {
            let folder = root.appending(path: name, directoryHint: .isDirectory)
            guard let info = try? Data(contentsOf: folder.appending(path: SavedGameInfo.fileName)) else { continue }
            var gameFiles: [String: [UInt8]] = [:]
            for file in Self.files(in: folder) where file.pathExtension.lowercased() == "gip" {
                if let data = try? Data(contentsOf: file) { gameFiles[file.lastPathComponent] = Array(data) }
            }
            return Contents(info: Array(info), gameFiles: gameFiles)
        }
        return nil
    }

    private static func files(in folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    /// Writes the save into a new folder beside its own, then swaps the two. Files of the old folder
    /// that are neither `.gip` nor `info.dat` are kept, as CL_RemoveGIPFiles keeps them.
    public func write(_ contents: Contents, as name: String) throws {
        let destination = folder(for: name)
        let parent = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appending(
            path: ".\(destination.lastPathComponent).saving-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        do {
            for file in Self.files(in: destination) where !Self.isReplaced(file) {
                try FileManager.default.copyItem(at: file, to: staging.appending(path: file.lastPathComponent))
            }
            for (fileName, bytes) in contents.gameFiles.sorted(by: { $0.key < $1.key }) {
                try writeFile(Data(bytes), staging.appending(path: fileName))
            }
            try writeFile(Data(contents.info), staging.appending(path: SavedGameInfo.fileName))
            try Self.swap(staging, into: destination)
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
        try? FileManager.default.removeItem(at: staging)
    }

    private static func isReplaced(_ file: URL) -> Bool {
        file.pathExtension.lowercased() == "gip" || file.lastPathComponent.lowercased() == SavedGameInfo.fileName
    }

    /// One atomic rename: `renamex_np` with `RENAME_SWAP` when the save exists (the old folder ends
    /// up at `staging`), a plain rename when it does not.
    private static func swap(_ staging: URL, into destination: URL) throws {
        let exists = FileManager.default.fileExists(atPath: destination.path)
        let result = staging.withUnsafeFileSystemRepresentation { from in
            destination.withUnsafeFileSystemRepresentation { to in
                guard let from, let to else { return Int32(-1) }
                return exists ? renamex_np(from, to, UInt32(RENAME_SWAP)) : rename(from, to)
            }
        }
        guard result == 0 else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: destination.path]) }
    }

    /// The saves the load menu lists, `s0` to `s11`: each slot's comment with `_` shown as a space,
    /// or `nil` for an unused slot (M_ScanSaves).
    public func slotTitles(count: Int = 12) -> [String?] {
        (0..<count).map { slot in read("s\(slot)").flatMap { SaveComment.title(ofInfoFile: $0.info) } }
    }
}
