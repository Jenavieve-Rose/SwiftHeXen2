// SPDX-License-Identifier: GPL-2.0-or-later
// The driver of Reference/capture_save.c (Ref_SaveCapture): the play capture with saves written to
// and read from a given folder, stamped with a pinned clock, so the two engines' save folders can be
// compared byte for byte.
import Foundation
import HexenAssets

/// Plays a script whose steps save and load, as the C reference's `save` capture does.
public enum ScriptedSave {
    /// The wall clock both engines stamp save comments with in the parity checks:
    /// 2020-09-13 12:26:40 UTC (`HEXEN2_REFERENCE_CLOCK`).
    public static let referenceClock = Date(timeIntervalSince1970: 1_600_000_000)

    /// Plays `steps` with saves in `folder` (written there and loaded from there), stamped with
    /// `clock`. Returns the play record, as `ScriptedPlay.play` does.
    public static func capture(
        steps: String, routes: (String) throws -> String, assets: GameAssets, folder: URL,
        clock: Date = referenceClock
    ) throws -> ScriptedPlay.Record {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try ScriptedPlay.play(
            steps: steps, routes: routes, assets: assets, saves: SaveDirectory(directory: folder),
            saveClock: { clock })
    }
}
