// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Host_cmd.c (Host_Savegame_f, Host_Loadgame_f): a save folder's `info.dat`.
import Foundation
import HexenFoundation
import HexenVM

/// A save's `info.dat`: the version, the comment the menus list, the first player's spawn parameters,
/// the skill, the level to load, the time and the game's settings.
///
/// Raven's loader reads the spawn parameters and the time and throws them away; the level's own
/// `.gip` holds the time. A setting the file does not hold reads as `nil` and is left alone, as
/// Host_Loadgame_f's `-1` defaults leave it.
public struct SavedGameInfo: Sendable, Equatable {
    /// The file's name in a save's folder.
    public static let fileName = "info.dat"
    /// `NUM_SPAWN_PARMS`.
    public static let spawnParameterCount = 16

    public var comment: [UInt8]
    public var spawnParameters: [Float]
    /// `current_skill`, written as an integer; read as a float and rounded as `(int)(f + 0.1)`.
    public var skill: Int
    public var levelName: String
    public var time: Double
    public var maximumClients: Int?
    public var deathmatch: Float?
    public var coop: Float?
    public var teamplay: Float?
    public var randomClass: Float?
    /// `cl_playerclass`.
    public var playerClass: Float?
    /// `info_mask` and `info_mask2`, written as signed integers.
    public var objectiveMasks: [UInt32?]

    public init(
        comment: [UInt8], spawnParameters: [Float], skill: Int, levelName: String, time: Double,
        maximumClients: Int?, deathmatch: Float?, coop: Float?, teamplay: Float?, randomClass: Float?,
        playerClass: Float?, objectiveMasks: [UInt32?]
    ) {
        self.comment = comment
        self.spawnParameters = spawnParameters
        self.skill = skill
        self.levelName = levelName
        self.time = time
        self.maximumClients = maximumClients
        self.deathmatch = deathmatch
        self.coop = coop
        self.teamplay = teamplay
        self.randomClass = randomClass
        self.playerClass = playerClass
        self.objectiveMasks = objectiveMasks
    }

    /// Host_Savegame_f's lines: `%i`, the comment, 16 × `%f`, `%d`, the map, `%f`, `%d`, 5 × `%f`, 2 × `%d`.
    public var bytes: [UInt8] {
        func number(_ value: Float?) -> String { String(format: "%f\n", Double(value ?? 0)) }
        var text = "\(SavedLevel.version)\n" + String(decoding: comment, as: UTF8.self) + "\n"
        for parameter in spawnParameters { text += number(parameter) }
        text += "\(skill)\n\(levelName)\n" + String(format: "%f\n", time) + "\(maximumClients ?? 1)\n"
        for setting in [deathmatch, coop, teamplay, randomClass, playerClass] { text += number(setting) }
        for mask in objectiveMasks { text += "\(Int32(bitPattern: mask ?? 0))\n" }
        return Array(text.utf8)
    }

    /// Host_Loadgame_f's reading, one `fscanf` per line.
    public init(bytes: [UInt8], file: String = Self.fileName) throws(SaveFileError) {
        var scanner = FormattedTextScanner(bytes)
        try SaveFileError.readVersion(from: &scanner)
        func line<Value>(_ read: (inout FormattedTextScanner) -> Value?) -> Value? {
            guard let value = read(&scanner) else { return nil }
            scanner.skipWhitespace()
            return value
        }
        comment = line { $0.word() } ?? []
        spawnParameters = (0..<Self.spawnParameterCount).map { _ in line { $0.float() } ?? 0 }
        // A float, so the float skill values of 1.06 saves load.
        skill = Int((Double(line { $0.float() } ?? 0) + 0.1).truncatedToInt32)
        guard let name = line({ $0.word() }) else { throw .malformed(file, scanner.position, "no map name") }
        levelName = String(decoding: name, as: UTF8.self)
        time = Double(line { $0.float() } ?? 0)
        maximumClients = line { $0.integer() }.map(Int.init).flatMap { $0 >= 1 ? $0 : nil }
        func setting() -> Float? { line { $0.float() }.flatMap { $0 >= 0 ? $0 : nil } }
        deathmatch = setting()
        coop = setting()
        teamplay = setting()
        randomClass = setting()
        playerClass = setting()
        objectiveMasks = (0..<2).map { _ in line { $0.integer() }.map { UInt32(bitPattern: $0) } }
    }
}
