// SPDX-License-Identifier: GPL-2.0-or-later
import CryptoKit
import Foundation
import HexenCommands
import HexenFoundation

/// Where a game's scripts come from and where its settings are saved.
///
/// The game directory is treated as read-only. `config.cfg`, and any file `saveconfig` writes, is saved
/// to a per-game folder in Application Support, and every script is looked for there first, so the
/// retail files are never modified.
public struct GameProfile: ScriptSource {
    /// The retail `hexen.rc`, for a host without game data.
    public static let startupScript =
        "developer 0\nexec default.cfg\nexec config.cfg\nexec autoexec.cfg\nmenu_main\nstuffcmds\n"
    /// Keeps the host usable before any game data has been chosen.
    /// Starts with `unbindall`, as the retail `default.cfg` does.
    public static let fallbackBindings =
        "unbindall\nbind w +forward\nbind s +back\nbind a +moveleft\nbind d +moveright\n"
    public static let configurationFileName = "config.cfg"

    public let gameDirectory: URL
    public let settingsDirectory: URL
    /// The game's own search path (packs, then loose files). Without one, loose files are read directly.
    private let gameFiles: (any ScriptSource)?

    public init(gameDirectory: URL, supportDirectory: URL, gameFiles: (any ScriptSource)? = nil) {
        let gameDirectory = gameDirectory.resolvingSymlinksInPath().standardizedFileURL
        self.gameDirectory = gameDirectory
        self.settingsDirectory = supportDirectory.appending(
            path: Self.folderName(for: gameDirectory),
            directoryHint: .isDirectory
        )
        self.gameFiles = gameFiles
    }

    public func script(named name: String) -> String? {
        guard Self.isSafeRelativePath(name) else { return nil }
        for directory in searchDirectories(for: name) {
            if let text = Self.readScript(named: name, in: directory) { return text }
        }
        if let text = gameFiles?.script(named: name) { return text }
        return Self.builtInScript(named: name)
    }

    /// Writes the host's configuration to `config.cfg`, or the file `saveconfig` named, atomically.
    public func saveConfiguration(of host: GameHost, named name: String = configurationFileName) throws {
        guard Self.isSafeRelativePath(name), !name.contains("..") else { throw UnsafeFileName(name: name) }
        let file = settingsDirectory.appending(path: name)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(host.configuration.utf8).write(to: file, options: .atomic)
    }

    /// `commands`: writes the host's `commandList` to `commands.txt`, which Host_Commands_f wrote in the folder
    /// the game ran from; here it goes to the settings folder, as `config.cfg` does.
    public func writeCommandList(of host: GameHost) throws {
        try FileManager.default.createDirectory(at: settingsDirectory, withIntermediateDirectories: true)
        try Data(host.commandList.utf8).write(to: settingsDirectory.appending(path: Self.commandListFileName))
    }

    /// The file `commands` writes.
    public static let commandListFileName = "commands.txt"

    /// A configuration name that could leave the settings folder.
    public struct UnsafeFileName: Error, Equatable {
        public let name: String
        public init(name: String) { self.name = name }
    }

    // MARK: Lookup

    private func searchDirectories(for name: String) -> [URL] {
        gameFiles == nil ? [settingsDirectory, gameDirectory] : [settingsDirectory]
    }

    private static func readScript(named name: String, in directory: URL) -> String? {
        let file = directory.appending(path: name).resolvingSymlinksInPath().standardizedFileURL
        // A symbolic link must not lead outside the directory it was found in.
        guard file.path.hasPrefix(directory.path + "/"), let data = try? Data(contentsOf: file) else { return nil }
        return scriptText(from: data)
    }

    private static func builtInScript(named name: String) -> String? {
        switch name {
        case "hexen.rc": startupScript
        case "default.cfg": fallbackBindings
        case configurationFileName, "autoexec.cfg": ""
        default: nil
        }
    }

    /// HeXen II reads scripts as C strings, so text ends at the first NUL byte.
    static func scriptText(from data: Data) -> String {
        String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
    }

    static func isSafeRelativePath(_ path: String) -> Bool {
        !path.isEmpty
            && !path.hasPrefix("/")
            && !path.contains("\\")
            && !path.split(separator: "/").contains("..")
    }

    /// Each game directory gets its own settings folder, named from a hash of its path.
    static func folderName(for gameDirectory: URL) -> String {
        SHA256.hash(data: Data(gameDirectory.path.utf8))
            .prefix(12)
            .map { byte in String(byte, radix: 16).leftPadded(to: 2) }
            .joined()
    }
}

extension String {
    fileprivate func leftPadded(to width: Int, with padding: Character = "0") -> String {
        String(repeating: padding, count: max(0, width - count)) + self
    }
}
