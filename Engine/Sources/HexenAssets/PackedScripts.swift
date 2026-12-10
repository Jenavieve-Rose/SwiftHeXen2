// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenFoundation

/// Lets console scripts such as `default.cfg` be read from the game's pack files.
public struct PackedScripts: ScriptSource {
    public let files: GameFileSystem

    public init(files: GameFileSystem) {
        self.files = files
    }

    public func script(named name: String) -> String? {
        guard let contents = try? files.file(name).contents else { return nil }
        return String(decoding: contents.prefix { $0 != 0 }, as: UTF8.self)
    }
}
