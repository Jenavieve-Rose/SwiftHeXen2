// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Host_cmd.c (SaveGamestate, LoadGamestate): a level's `<level>.gip`, the file
// `changelevel2` leaves in the temporary folder and `save` copies into a save's folder.
import Foundation
import HexenFoundation
import HexenVM

/// A level as SaveGamestate(false) writes it: version, comment, skill, name, time, the 64 light
/// styles, the effects, then the globals and every edict after the world as text blocks.
public struct SavedLevel: Sendable, Equatable {
    /// `SAVEGAME_VERSION`.
    public static let version = 5
    /// `MAX_LIGHTSTYLES`.
    public static let lightStyleCount = 64

    /// Host_SavegameComment's 39 characters.
    public var comment: [UInt8]
    /// `skill.value`, written with `%f` (`info.dat` writes the integer `current_skill`).
    public var skill: Float
    /// `sv.name`; LoadGamestate spawns the map this names, whatever the file is called.
    public var levelName: String
    /// `sv.time`; written from a double, read back into a float.
    public var time: Double
    /// Each style's pattern; one without a pattern is written `m`.
    public var lightStyles: [[UInt8]]
    public var effects: [EffectSlot?]
    /// The globals, then the edicts, in file order.
    public var blocks: [SavedBlock]

    public init(
        comment: [UInt8], skill: Float, levelName: String, time: Double, lightStyles: [[UInt8]],
        effects: [EffectSlot?], blocks: [SavedBlock]
    ) {
        self.comment = comment
        self.skill = skill
        self.levelName = levelName
        self.time = time
        self.lightStyles = lightStyles
        self.effects = effects
        self.blocks = blocks
    }

    /// `<level>.gip`, the name SaveGamestate gives the file: `sv.name` and the extension.
    public static func fileName(of levelName: String) -> String { levelName + ".gip" }

    /// SaveGamestate(false): numbers as C's `%f` prints them, whatever the locale, and LF line ends.
    public var bytes: [UInt8] {
        var text = Array("\(Self.version)\n".utf8) + comment + [UInt8(ascii: "\n")]
        text += Array(String(format: "%f\n", Double(skill)).utf8)
        text += Array("\(levelName)\n".utf8)
        text += Array(String(format: "%f\n", time).utf8)
        for style in lightStyles { text += style + [UInt8(ascii: "\n")] }
        text += SavedEffects.text(of: effects)
        for block in blocks { text += block.fileText }
        return text
    }

    /// LoadGamestate's reading, with `fscanf`'s rules: the header lines as words, the light styles as
    /// words too (so a style may not be empty), the effects, then the blocks until the end.
    public init(bytes: [UInt8], file: String) throws(SaveFileError) {
        var scanner = FormattedTextScanner(bytes)
        try SaveFileError.readVersion(from: &scanner)
        func word(_ section: String) throws(SaveFileError) -> [UInt8] {
            guard let word = scanner.word() else { throw .malformed(file, scanner.position, "no \(section)") }
            scanner.skipWhitespace()
            return word
        }
        func number(_ section: String) throws(SaveFileError) -> Float {
            guard let value = scanner.float() else { throw .malformed(file, scanner.position, "no \(section)") }
            scanner.skipWhitespace()
            return value
        }
        comment = try word("comment")
        skill = try number("skill")
        levelName = String(decoding: try word("map name"), as: UTF8.self)
        time = Double(try number("time"))
        lightStyles = []
        for _ in 0..<Self.lightStyleCount { lightStyles.append(try word("light styles")) }
        do {
            effects = try SavedEffects.read(from: &scanner, file: file)
        } catch {
            throw .malformedText(error)
        }
        blocks = try SavedBlock.readAll(from: &scanner, file: file)
    }
}
