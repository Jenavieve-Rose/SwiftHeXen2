// SPDX-License-Identifier: GPL-2.0-or-later
import Testing

extension Tag {
    /// Needs the retail `data1` pack files. Skipped when they cannot be found.
    @Tag public static var retailData: Tag
    /// Compares SwiftHeXen2 against traces captured from the original C engine.
    @Tag public static var parity: Tag
    /// Needs the mission pack's `portals/pak3.pak`, which the workspace does not hold (design doc D-2).
    @Tag public static var missionPackData: Tag
}
