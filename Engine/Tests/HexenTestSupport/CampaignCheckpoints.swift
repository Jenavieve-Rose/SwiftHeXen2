// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

/// The campaign checkpoints (design doc 10.1, T10.1): one row per level and class, pinned from the C reference by
/// `Reference/verify_campaign.py --pin` in the versioned file `HexenHostTests/Fixtures/campaign-checkpoints-v1.tsv`.
///
/// Each row is what a player starting the level with `playerclass <class>; map <level>` has after 200 host frames:
/// the program the level runs, its edicts, precaches and sign-on size, the frame the player signed on in, and the
/// player's position, view, health, experience, level, weapon and flags. `ScriptedPlay.campaign` writes the same
/// row from the Swift session.
public struct CampaignCheckpoint: Sendable, Hashable, CustomStringConvertible {
    /// `v111`: data1 alone, the original game's programs. `v112`: data1 under the mission pack's folder.
    public let variant: String
    public let map: String
    public let playerClass: Int
    /// The row as `ScriptedPlay.campaign` writes it: every column after the variant.
    public let row: String

    public var isMissionPack: Bool { variant == "v112" }
    public var description: String { "\(variant) \(map) class \(playerClass)" }

    /// The named column of the row.
    public func value(_ column: String) -> String? {
        guard let index = CampaignCheckpoints.columns.firstIndex(of: column) else { return nil }
        let values = row.split(separator: "\t", omittingEmptySubsequences: false)
        return values.indices.contains(index) ? String(values[index]) : nil
    }
}

public enum CampaignCheckpoints {
    /// The checkpoint file's version; a change of columns or frames makes a new file.
    public static let version = 1
    public static let url = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../HexenHostTests/Fixtures/campaign-checkpoints-v\(version).tsv").standardizedFileURL

    /// The columns of `CampaignCheckpoint.row`, as `Reference/verify_campaign.py` names them.
    public static let columns = [
        "map", "class", "skill", "program", "edicts", "models", "sounds", "signon", "signedon", "frames", "time", "x",
        "y", "z", "pitch", "yaw", "roll", "health", "experience", "level", "weapon", "flags",
    ]
    /// Columns compared within a tolerance, as `Reference/verify_play.py` compares play rows; the rest exactly.
    static let positions: Set = ["x", "y", "z"]
    static let angles: Set = ["pitch", "yaw", "roll"]

    /// Every checkpoint in file order; empty when the file cannot be read.
    public static let all: [CampaignCheckpoint] = (try? load()) ?? []

    /// The checkpoints this machine can run: the mission pack's only when its folder is beside `data1`.
    public static var runnable: [CampaignCheckpoint] {
        all.filter { !$0.isMissionPack || RetailData.hasMissionPack }
    }

    public static func load() throws -> [CampaignCheckpoint] {
        let text = try String(contentsOf: url, encoding: .utf8)
        return text.split(separator: "\n").compactMap { line in
            guard !line.hasPrefix("#"), !line.hasPrefix("variant\t"), let tab = line.firstIndex(of: "\t") else {
                return nil
            }
            let row = String(line[line.index(after: tab)...])
            let values = row.split(separator: "\t").map(String.init)
            guard values.count == columns.count, let playerClass = Int(values[1]) else { return nil }
            return CampaignCheckpoint(variant: String(line[..<tab]), map: values[0], playerClass: playerClass, row: row)
        }
    }

    /// The first column where `actual` (a row from `ScriptedPlay.campaign`) departs from the checkpoint: positions
    /// may differ by 1/32 unit and angles by 0.1 degree. `nil` when they agree.
    public static func difference(of actual: String, from checkpoint: CampaignCheckpoint) -> String? {
        let expected = checkpoint.row.split(separator: "\t", omittingEmptySubsequences: false)
        let found = actual.trimmingCharacters(in: .newlines).split(separator: "\t", omittingEmptySubsequences: false)
        guard found.count == expected.count else { return "\(found.count) columns, expected \(expected.count)" }
        for (column, (want, got)) in zip(columns, zip(expected, found)) where want != got {
            let gap = abs((Double(want) ?? .nan) - (Double(got) ?? .nan))
            if positions.contains(column), gap <= 1.0 / 32 { continue }
            let turn = gap.truncatingRemainder(dividingBy: 360)
            if angles.contains(column), min(turn, 360 - turn) <= 0.1 { continue }
            return "\(column): Swift \(got), C \(want)"
        }
        return nil
    }
}
