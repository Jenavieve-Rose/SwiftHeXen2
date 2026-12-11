// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's HeXen II COMMON.C (COM_InitFilesystem), which adds the mission pack's folder after `data1`.
import Foundation

/// HeXen II's mission pack. The v1.12 engine always searches its folder after `data1` when it is there; it
/// brings its own `progs.dat` (CRC 26905, `HexenProgram.Layout.missionPack`), `strings.txt`, `infolist.txt`,
/// `puzzles.txt`, the Demoness and the version 50 models of `pak3.pak`.
///
/// SwiftHeXen2 mounts it over `data1` when the launcher's game is `portals` (`-game portals`), so the original
/// game can still be played with its own program.
public enum MissionPack: String, Sendable, CaseIterable {
    /// *Portal of Praevus* (Raven Software, 1998).
    case portals

    /// The level NEW MISSION starts after the opening text (Menu.c, KEYS.C).
    public var startLevel: String { "keep1" }
}

extension GameFileSystem {
    /// The mission pack mounted over `data1`, or `nil` for the original game and any other folder.
    public var missionPack: MissionPack? {
        MissionPack(rawValue: directory.lastPathComponent.lowercased())
    }
}
