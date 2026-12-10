// SPDX-License-Identifier: GPL-2.0-or-later
// The text tables the 2D layer reads, as Raven's Pr_edict.c (PR_LoadStrings, PR_LoadInfoStrings) and
// Cl_parse.c (`puzzles.txt`) load them, and the player-colour table Sbar.c's FindColor reads.
import HexenAssets
import HexenFoundation

/// `strings.txt`, `infolist.txt`, `puzzles.txt` and `gfx/player.lmp`, each absent when the game has none.
public struct ScreenTexts: Sendable {
    /// `pr_global_strings`: plaques, intermission messages and the class abilities.
    public let strings: StringTable?
    /// `pr_global_info_strings`: the objectives (the original game ships none).
    public let objectives: ObjectiveList?
    /// `puzzle_strings`: the puzzle pieces' names for `+showdm`.
    public let puzzleNames: PuzzleNames?
    /// `playerTranslation`, for the scoreboard's colours.
    public let playerColors: ClassColorTranslation?

    public init(assets: GameAssets) {
        strings = try? assets.stringTable()
        objectives = try? assets.objectiveList()
        puzzleNames = try? assets.puzzleNames()
        playerColors = try? assets.classColorTranslation()
    }

    /// The program string `pr_string_index[index]`, counting from 0 as the C does; `nil` past the end.
    public func string(zeroBased index: Int) -> String? {
        strings?[StringTableIndex(rawValue: index + 1)]
    }

    /// `pr_string_count`.
    public var stringCount: Int { strings?.lines.count ?? 0 }
}
