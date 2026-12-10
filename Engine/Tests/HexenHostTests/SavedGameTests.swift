// SPDX-License-Identifier: GPL-2.0-or-later
import Darwin
import Foundation
import HexenAssets
import HexenClient
import HexenFoundation
import HexenServer
import HexenTestSupport
import HexenVM
import Testing

@testable import HexenHost

/// HeXen II's save files (8.7): `info.dat`, the `.gip` of each level and `clients.gip`, written and read
/// as Host_cmd.c and cl_effect.c write and read them. The C comparisons (T8.2) run in
/// `Reference/verify_save.py`.
@Suite("Saved games")
struct SavedGameTests {
    static let utc = TimeZone(identifier: "UTC")!
    static let comment = SaveComment.make(
        levelTitle: Array("Blackmarsh".utf8), date: ScriptedSave.referenceClock, timeZone: utc)

    static let info = SavedGameInfo(
        comment: comment, spawnParameters: [4097, 100] + Array(repeating: 0, count: 14), skill: 1,
        levelName: "demo1", time: Double(Float(3.35)), maximumClients: 1, deathmatch: 0, coop: 0, teamplay: 0,
        randomClass: 0,
        playerClass: 2, objectiveMasks: [5, 0x8000_0000])

    static let level = SavedLevel(
        comment: comment, skill: 1, levelName: "demo1", time: Double(Float(221.797009)),
        lightStyles: [Array("m".utf8), Array("mmnmmommommnonmmonqnmmo".utf8)]
            + Array(repeating: Array("m".utf8), count: 62),
        effects: Self.effects,
        blocks: [
            .globals(text: Array("{\n\"time\" \"221.787048\"\n}\n".utf8)),
            .entity(number: 1, text: Array("{\n\"classname\" \"player\"\n}\n".utf8)),
            .entity(number: 2, text: Array("{\n}\n".utf8)),
        ])

    /// One effect of each saved layout, gravity well and the newline-less kinds included.
    static var effects: [EffectSlot?] {
        let origin = SIMD3<Float>(1, -2, 3.5)
        let payloads: [(EffectKind, EffectStart.Payload)] = [
            (
                .rain,
                .rain(minimum: origin, maximum: origin, size: origin, direction: origin, color: 4, count: 9, wait: 0.5)
            ),
            (.snow, .snow(minimum: origin, maximum: origin, flags: 3, direction: origin, count: 7)),
            (.fountain, .fountain(position: origin, angles: origin, moveDirection: origin, color: 2, count: 5)),
            (.quake, .quake(origin: origin, radius: 300)),
            (.whiteSmoke, .smoke(origin: origin, velocity: origin, frameLength: 0.05, frame: 1)),
            (.boneShard, .missile(origin: origin, velocity: origin, angles: origin, angularVelocity: origin)),
            (.chunk, .chunk(origin: origin, material: 3, sourceVelocity: origin, count: 12)),
            (.largeExplosion, .burst(origin: origin)),
        ]
        var slots = [EffectSlot?](repeating: nil, count: LevelBuiltins.maximumEffects)
        for (index, (kind, payload)) in payloads.enumerated() {
            slots[index * 3] = EffectSlot(
                start: EffectStart(slot: index * 3, kind: kind, payload: payload),
                expiryTime: index.isMultiple(of: 2) ? nil : 12.5)
        }
        return slots
    }

    @Test("The comment is the level title, then the date and time at column 21, spaces as underscores")
    func comment() {
        #expect(String(decoding: Self.comment, as: UTF8.self) == "Blackmarsh___________09/13/2020_12:26__")
        let info = Array("5\nBarbican_____________08/12/2020_09:00__\n".utf8)
        #expect(SaveComment.title(ofInfoFile: info) == "Barbican             08/12/2020 09:00  ")
        let long = SaveComment.make(levelTitle: Array(repeating: UInt8(ascii: "a"), count: 50), date: .now)
        #expect(long.count == 39 && long[20] == UInt8(ascii: "a") && long[21] != UInt8(ascii: "a"))
    }

    @Test("info.dat is written line for line as Host_Savegame_f writes it, and reads back")
    func infoRoundTrip() throws {
        let text = String(decoding: Self.info.bytes, as: UTF8.self)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.count == 30 && lines[0] == "5" && lines[2] == "4097.000000")
        #expect(
            lines[18...29] == [
                "1", "demo1", "3.350000", "1", "0.000000", "0.000000", "0.000000", "0.000000", "2.000000", "5",
                "-2147483648", "",
            ])
        #expect(try SavedGameInfo(bytes: Self.info.bytes) == Self.info)
    }

    @Test(
        "Host_Loadgame_f's reading: a float skill, settings left alone when missing or negative, other versions refused"
    )
    func infoReading() throws {
        var lines = String(decoding: Self.info.bytes, as: UTF8.self).split(separator: "\n").map(String.init)
        lines[18] = "2.000000"
        lines[22] = "-1.000000"
        let read = try SavedGameInfo(bytes: Array(lines.prefix(24).joined(separator: "\r\n").utf8))
        #expect(read.skill == 2 && read.deathmatch == nil && read.coop == 0 && read.playerClass == nil)
        #expect(read.objectiveMasks == [nil, nil])
        #expect(throws: SaveFileError.wrongVersion(4)) { try SavedGameInfo(bytes: Array("4\nx\n".utf8)) }
    }

    @Test("A level's .gip reads back to the same values and the same bytes")
    func levelRoundTrip() throws {
        let bytes = Self.level.bytes
        let text = String(decoding: bytes, as: UTF8.self)
        #expect(text.hasPrefix("5\nBlackmarsh___________09/13/2020_12:26__\n1.000000\ndemo1\n221.797012\nm\nmmnm"))
        #expect(text.contains("\nEffects: 8\nEffect: 0 1 0.000000: 1.000000 -2.000000 3.500000 "))
        // Snow, bone shards and chunks end without a newline.
        #expect(text.contains("3.500000 7 Effect: 6 "))
        #expect(text.contains("\n-1\n{\n\"time\" \"221.787048\"\n}\n1\n{\n"))
        let read = try SavedLevel(bytes: bytes, file: "demo1.gip")
        #expect(read.effects == Self.level.effects)
        #expect(read.lightStyles == Self.level.lightStyles && read.time == Self.level.time)
        #expect(read.blocks.map(\.text) == Self.level.blocks.map { Array($0.text.dropLast()) })
        // Retail saves end their lines with CRLF.
        let crlf = try SavedLevel(bytes: Array(text.replacingOccurrences(of: "\n", with: "\r\n").utf8), file: "x")
        #expect(crlf.effects == read.effects && crlf.lightStyles == read.lightStyles && crlf.blocks.count == 3)
    }

    @Test("A gravity well is written without separators and read back as fscanf reads it")
    func gravityWellQuirk() throws {
        var slots = [EffectSlot?](repeating: nil, count: LevelBuiltins.maximumEffects)
        slots[4] = EffectSlot(
            start: EffectStart(
                slot: 4, kind: .gravityWell, payload: .gravityWell(origin: [1, 2, 3], color: 5, lifetime: 2)),
            expiryTime: nil)
        let text = SavedEffects.text(of: slots)
        #expect(
            String(decoding: text, as: UTF8.self)
                == "Effects: 1\nEffect: 4 44 0.000000: 1.000000 2.000000 3.00000052.000000\n")
        var scanner = FormattedTextScanner(text + Array("-1\n".utf8))
        let read = try SavedEffects.read(from: &scanner, file: "x.gip")
        // `%f` takes "3.0000005", `%d` fails on the second point, and `%f` reads ".000000".
        #expect(read[4]?.start.payload == .gravityWell(origin: [1, 2, Float("3.0000005")!], color: 0, lifetime: 0))
        #expect(scanner.integerOfAnyBase() == -1)
    }

    @Test("clients.gip holds the version and the players' blocks")
    func clientsRoundTrip() throws {
        let clients = SavedClients(blocks: [.entity(number: 1, text: Array("{\n\"health\" \"75.000000\"\n}\n".utf8))])
        #expect(String(decoding: clients.bytes, as: UTF8.self) == "5\n1\n{\n\"health\" \"75.000000\"\n}\n")
        #expect(try SavedClients(bytes: clients.bytes).blocks.count == 1)
    }

    @Test("A8.2: saves are the same bytes and read the same under a German locale")
    func localeIndependence() throws {
        let english = (Self.info.bytes, Self.level.bytes)
        let previous = String(cString: setlocale(LC_ALL, nil))
        defer { setlocale(LC_ALL, previous) }
        try #require(setlocale(LC_ALL, "de_DE.UTF-8") != nil)
        #expect(String(cString: localeconv().pointee.decimal_point) == ",")  // The C library now uses commas.
        #expect(Self.info.bytes == english.0 && Self.level.bytes == english.1)
        #expect(try SavedGameInfo(bytes: english.0) == Self.info)
        #expect(try SavedLevel(bytes: english.1, file: "demo1.gip").effects == Self.level.effects)
        #expect(CLocaleNumbers.double("1.5") == 1.5)
    }

    @Test(
        "Numbers parse as C's atof does",
        arguments: [
            ("1.5", 1.5), ("  -.5", -0.5), ("3e2x", 300), ("7.", 7), ("2e", 2), ("+.25e1", 2.5), ("abc", 0), ("", 0),
            ("-", 0), ("12 34", 12),
        ])
    func cNumbers(text: String, value: Double) {
        #expect(CLocaleNumbers.double(text) == value)
    }

    @Test("Save names may not leave the folder; a save is a folder")
    func names() {
        #expect(!SaveDirectory.isAllowed("../s0"))
        #expect(!SaveDirectory.isAllowed("/tmp/s0"))
        #expect(SaveDirectory.isAllowed("s0"))
        #expect(SaveDirectory(directory: URL(filePath: "/x")).folder(for: "s1").path == "/x/s1")
    }
}
