// SPDX-License-Identifier: GPL-2.0-or-later
// Search order follows Raven's HeXen II COMMON.C (COM_AddGameDirectory, COM_FindFile, COM_CheckRegistered).
import Foundation
import HexenFoundation

/// A file found in the game's search path, and where it came from.
public struct GameFile: Sendable {
    public let path: String
    public let contents: Data
    /// The pack name, or the directory name for a loose file.
    public let source: String
}

/// The game's search path: each game folder's loose files, then its packs `pak9.pak` down to `pak0.pak`.
///
/// `COM_AddGameDirectory` adds a folder's packs and then the folder itself to the head of the path, so a loose
/// file overrides every pack of its folder; the retail `data1` relies on that for its loose `progs.dat`.
/// A `-game` folder is searched before `data1`.
public struct GameFileSystem: Sendable {
    /// The game folder every install has (`GAMENAME` in `Quakedef.h`).
    public static let baseGame = "data1"
    /// `COM_AddGameDirectory` tries `pak0.pak` to `pak9.pak` and skips the numbers that are missing.
    public static let packNumbers = 0..<10

    /// One game folder of the search path: its loose files and its packs.
    struct Layer: Sendable {
        let directory: URL
        /// Highest number first.
        let packs: [PackFile]
        /// Loose files under the folder, by lower-cased relative path: Windows found them in any case.
        let looseFiles: [String: URL]
    }

    /// The game directory: the first on the search path, where HeXen II writes saves and settings.
    public let directory: URL
    /// Whether `gfx/pop.lmp` is present and genuine (`COM_CheckRegistered`). Without it the game is the demo.
    public let isRegistered: Bool
    /// Packs in search order, highest number first, the game's before `data1`'s.
    public var packs: [PackFile] { layers.flatMap(\.packs) }
    private let layers: [Layer]

    public var packNames: [String] { packs.map(\.name) }

    public var packedPaths: [String] {
        Set(packs.flatMap(\.paths)).sorted()
    }

    /// Opens the base game. Either the `data1` folder or the folder that contains it is accepted.
    public init(directory selected: URL) throws {
        try self.init(directory: selected, game: nil)
    }

    /// `-game`: the folder named `game` beside `data1`, searched first, then `data1`. `nil` or `data1` is the
    /// base game.
    public init(directory selected: URL, game: String?) throws {
        let base = try Self.layer(at: try Self.gameDirectory(for: selected))
        var layers = [base]
        if let game, game.lowercased() != Self.baseGame {
            layers.insert(try Self.layer(at: try Self.gameFolder(named: game, besideBase: base.directory)), at: 0)
        }
        self.layers = layers
        directory = layers[0].directory
        isRegistered = try RegisteredCheck.isRegistered(
            popData: Self.find(RegisteredCheck.path, in: layers, isRegistered: true)?.contents)
    }

    /// The game folders beside `data1` that hold at least one pack, such as `portals`; `data1` first.
    public static func games(in selected: URL) -> [String] {
        guard let base = try? gameDirectory(for: selected),
            let siblings = try? contents(of: base.deletingLastPathComponent())
        else { return [] }
        let others = siblings.filter { folder in
            isDirectory(folder) && folder.standardizedFileURL != base.standardizedFileURL
                && (try? contents(of: folder)).map(containsPack) == true
        }
        return [baseGame] + others.map { $0.lastPathComponent.lowercased() }
    }

    public func file(_ path: String) throws -> GameFile {
        guard Self.isValidRelativePath(path) else {
            throw MalformedDataError(file: path, section: "game directory", offset: 0, reason: "invalid relative path")
        }
        guard let file = try Self.find(path, in: layers, isRegistered: isRegistered) else {
            throw MalformedDataError(file: path, section: "game directory", offset: 0, reason: "file not found")
        }
        return file
    }

    /// Where a loose file is on disk, searching the game's folder before `data1`: for files that are streamed
    /// rather than read whole, such as music.
    public func looseFileURL(_ path: String) -> URL? {
        guard Self.isValidRelativePath(path) else { return nil }
        return layers.lazy.compactMap { Self.looseFile(path, in: $0, isRegistered: isRegistered) }.first
    }

    public func contains(_ path: String) -> Bool {
        (try? file(path)) != nil
    }

    /// `COM_FindFile`: for each folder, its loose file, then its packs from the highest number down.
    private static func find(_ path: String, in layers: [Layer], isRegistered: Bool) throws -> GameFile? {
        for layer in layers {
            if let url = looseFile(path, in: layer, isRegistered: isRegistered) {
                return GameFile(
                    path: path, contents: try Data(contentsOf: url), source: layer.directory.lastPathComponent)
            }
            for pack in layer.packs {
                if let contents = pack.contents(of: path) {
                    return GameFile(path: path, contents: contents, source: pack.name)
                }
            }
        }
        return nil
    }

    /// An unregistered game never reads a loose file in a sub-folder (`COM_FindFile`).
    private static func looseFile(_ path: String, in layer: Layer, isRegistered: Bool) -> URL? {
        guard isRegistered || !path.contains("/") else { return nil }
        return layer.looseFiles[path.lowercased()]
    }
}

// MARK: Directory discovery

extension GameFileSystem {
    private static func layer(at directory: URL) throws -> Layer {
        let listing = try contents(of: directory)
        let packs = try packNumbers.compactMap { number in
            try file(named: "pak\(number).pak", in: listing).map { try PackFile(contentsOf: $0) }
        }
        return Layer(directory: directory, packs: packs.reversed(), looseFiles: looseFiles(under: directory))
    }

    /// Every regular file under `directory`, keyed by its lower-cased relative path. A link that leads outside
    /// the folder is left out, so a loose file can never be read from elsewhere on the disk.
    private static func looseFiles(under directory: URL) -> [String: URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey]
        guard let walk = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: keys) else {
            return [:]
        }
        let root = directory.pathComponents
        var files: [String: URL] = [:]
        for case let url as URL in walk {
            let target = url.resolvingSymlinksInPath().standardizedFileURL
            guard target.pathComponents.starts(with: root),
                (try? target.resourceValues(forKeys: Set(keys)).isRegularFile) == true
            else { continue }
            let relative = url.standardizedFileURL.pathComponents.dropFirst(root.count).joined(separator: "/")
            // Exact-case names win over names that differ only in case, as the sorted listing finds them first.
            let key = relative.lowercased()
            if files[key] == nil || relative == key { files[key] = target }
        }
        return files
    }

    private static func gameDirectory(for selected: URL) throws -> URL {
        let selected = selected.resolvingSymlinksInPath().standardizedFileURL
        let listing = try contents(of: selected)
        if !containsPack(listing),
            let data1 = listing.first(where: { $0.lastPathComponent.lowercased() == baseGame && isDirectory($0) })
        {
            return data1.resolvingSymlinksInPath().standardizedFileURL
        }
        return selected
    }

    private static func gameFolder(named game: String, besideBase base: URL) throws -> URL {
        guard isValidRelativePath(game), !game.contains("/"),
            let folder = file(named: game.lowercased(), in: try contents(of: base.deletingLastPathComponent())),
            isDirectory(folder)
        else {
            throw MalformedDataError(file: game, section: "game directory", offset: 0, reason: "no such game folder")
        }
        return folder.resolvingSymlinksInPath().standardizedFileURL
    }

    private static func containsPack(_ listing: [URL]) -> Bool {
        packNumbers.contains { file(named: "pak\($0).pak", in: listing) != nil }
    }

    private static func contents(of directory: URL) throws -> [URL] {
        try FileManager.default
            .contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Exact case first, then case-insensitive, since the retail CD used upper-case names.
    private static func file(named name: String, in listing: [URL]) -> URL? {
        listing.first { $0.lastPathComponent == name }
            ?? listing.first { $0.lastPathComponent.lowercased() == name }
    }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    static func isValidRelativePath(_ path: String) -> Bool {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        return !components.contains { $0.isEmpty || $0 == "." || $0 == ".." }
            && !path.contains("\\")
            && !path.utf8.contains(0)
    }
}
