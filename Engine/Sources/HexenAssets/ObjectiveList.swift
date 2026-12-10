// SPDX-License-Identifier: GPL-2.0-or-later
// From Raven's HeXen II Pr_edict.c (PR_LoadInfoStrings) and Screen.c (the objectives plaque).
import Foundation
import HexenFoundation

/// `infolist.txt`: the mission objectives the information plaque lists, one per line.
///
/// The server sends two 32-bit masks; bit *n* of the first shows objective *n*, bit *n* of the second
/// objective *n* + 32.
public struct ObjectiveList: Sendable, Equatable {
    public static let path = "infolist.txt"
    /// Two 32-bit masks (`info_mask`, `info_mask2`).
    public static let maximumObjectiveCount = 64

    public let lines: [String]

    public init(data: Data, file: String = Self.path) throws {
        lines = try TextLines(data: data, file: file, section: "objectives").lines
    }

    /// Objective `number`, counting from 0, or `nil` past the end of the file. The C reads past its index
    /// there; the port shows nothing.
    public func objective(_ number: Int) -> String? {
        lines.indices.contains(number) ? lines[number] : nil
    }
}
