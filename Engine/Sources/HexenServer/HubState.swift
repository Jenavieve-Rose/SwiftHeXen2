// SPDX-License-Identifier: GPL-2.0-or-later
// What Raven's Host_cmd.c (SaveGamestate, LoadGamestate) and cl_main.c (CL_RemoveGIPFiles,
// CL_CopyFiles) keep in the temporary folder: `<level>.gip` for each level of the hub and
// `clients.gip`. The engine holds that folder in memory; `save` and `load` copy it to and from a
// save's folder on disk.

/// The `.gip` files of the current hub, by name, byte for byte as Raven's engine would hold them in
/// its temporary folder, and the time the last level was left.
public struct HubState: Sendable, Equatable {
    /// File name, lower-cased as the Windows file system compares it, to the file's bytes.
    public private(set) var files: [String: [UInt8]] = [:]
    /// `old_time`: `sv.time` when the last `changelevel2` left its level.
    public var previousTime: Double = 0

    public init() {}

    private static func key(_ name: String) -> String { name.lowercased() }

    public subscript(file name: String) -> [UInt8]? {
        get { files[Self.key(name)] }
        set { files[Self.key(name)] = newValue }
    }

    /// `<level>.gip`, when the level was left in this hub.
    public func levelFile(_ levelName: String) -> [UInt8]? { self[file: SavedLevel.fileName(of: levelName)] }

    /// `clients.gip`.
    public var clientsFile: [UInt8]? {
        get { self[file: SavedClients.fileName] }
        set { self[file: SavedClients.fileName] = newValue }
    }

    /// Every `.gip` but `clients.gip`: Host_Savegame_f deletes that one before it copies the folder,
    /// so a save never holds it.
    public var savedFiles: [String: [UInt8]] {
        files.filter { $0.key != Self.key(SavedClients.fileName) }
    }

    /// CL_RemoveGIPFiles: a new game, a load or a disconnect forgets the hub.
    public mutating func removeAll() {
        files = [:]
    }

    /// Host_Loadgame_f's CL_CopyFiles: a save's `.gip` files become the hub.
    public mutating func replaceFiles(with saved: [String: [UInt8]]) {
        files = Dictionary(saved.map { (Self.key($0.key), $0.value) }, uniquingKeysWith: { _, last in last })
    }
}
