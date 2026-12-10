// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenFoundation
import HexenTestSupport
import Testing

@testable import HexenHost

/// T6.4–T6.6, the hub travel of chunk 6.7, T8.3's hub round trip through save files and the inventory
/// (T8.4): local play of retail Blackmarsh matches the C engine frame by frame. The scripts are
/// `Reference/play/*.txt`; the C captures of them are pinned in `Reference/Fixtures/play/` by
/// `Reference/verify_play.py`, which also runs `hexentool play` on them (`Scripts/parity.sh`).
@Suite("Scripted play", .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
struct ScriptedPlayTests {
    static let play = ReferenceDemos.reference.appending(path: "play")
    static let fixtures = ReferenceDemos.reference.appending(path: "Fixtures/play")

    /// The route run, played once for the tests that read it.
    static let route = Result { try run("demo1-route") }
    /// Played once for the hub travel and T8.3 tests.
    static let hub = Result { try run("demo1-hub") }

    static func run(_ script: String) throws -> ScriptedPlay.Record {
        let assets = try GameAssets(directory: try #require(RetailData.directory))
        let steps = try String(contentsOf: play.appending(path: "\(script).txt"), encoding: .utf8)
        return try ScriptedPlay.play(
            steps: steps, routes: { try String(contentsOf: play.appending(path: $0), encoding: .utf8) },
            assets: assets)
    }

    static func fixture(_ name: String) throws -> String {
        try String(contentsOf: fixtures.appending(path: name), encoding: .utf8)
    }

    /// Compares two play tables as `verify_play.py` does: the same rows; positions and velocities
    /// within 1/32 unit, view angles within 0.1 degree, every other cell the same text.
    static func expectMatching(_ swift: String, _ c: String) {
        let ours = swift.split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false) }
        let theirs = c.split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false) }
        #expect(ours.count == theirs.count)
        guard let header = theirs.first else { return }
        let positions: Set<Substring> = ["x", "y", "z", "vx", "vy", "vz"]
        let angles: Set<Substring> = ["pitch", "yaw", "roll"]
        for (row, (mine, reference)) in zip(ours, theirs).enumerated() {
            for (column, (cell, wanted)) in zip(header, zip(mine, reference)) where cell != wanted {
                let difference = abs((Double(cell) ?? .nan) - (Double(wanted) ?? .nan))
                let isClose =
                    positions.contains(column)
                    ? difference <= 1.0 / 32
                    : angles.contains(column) ? min(difference, 360 - difference) <= 0.1 : false
                guard isClose else {
                    Issue.record("row \(row): \(column) is \(cell), C has \(wanted)")
                    return
                }
            }
        }
    }

    @Test("T6.4: the 120-tick opening of demo1 matches C within 1/32 unit")
    func openingMatchesC() throws {
        let record = try Self.run("demo1-opening")
        Self.expectMatching(record.table, try Self.fixture("demo1-opening.play.tsv"))
        #expect(record.contacts == (try Self.fixture("demo1-opening.contacts.tsv")))
    }

    @Test("T6.5: the scripted demo1 route touches each trigger C recorded, then the exit")
    func routeTouchesTheRecordedTriggers() throws {
        let record = try Self.route.get()
        #expect(record.contacts == (try Self.fixture("demo1-route.contacts.tsv")))
        let last = try #require(record.contacts.split(separator: "\n").last).split(separator: "\t")
        #expect(last[1] == "demo1" && last[3] == "trigger_changelevel")
    }

    @Test("T6.6: the player dies, restarts demo1 and enters demo2 as in C")
    func exitStateMatchesC() throws {
        let record = try Self.route.get()
        Self.expectMatching(record.table, try Self.fixture("demo1-route.play.tsv"))
        let rows = record.table.split(separator: "\n").dropFirst().map { $0.split(separator: "\t") }
        // `restart restore` brings the level back from its start: the server clock goes back.
        let restart = try #require(
            zip(rows, rows.dropFirst()).first { HexenNumber.value(of: $1[2]) < HexenNumber.value(of: $0[2]) })
        #expect(restart.1[1] == "demo1" && HexenNumber.value(of: restart.1[12]) > 0)
        #expect(rows.last?[1] == "demo2")
    }

    @Test("Hub travel: changelevel2 to demo2 and back brings demo1 back as it was left, as in C")
    func hubTravelMatchesC() throws {
        let record = try Self.hub.get()
        Self.expectMatching(record.table, try Self.fixture("demo1-hub.play.tsv"))
        let rows = record.table.split(separator: "\n").dropFirst().map { $0.split(separator: "\t") }
        let maps = rows.map(\.[1]).reduce(into: [Substring]()) { if $0.last != $1 { $0.append($1) } }
        #expect(maps == ["demo1", "demo2", "demo1", "demo2"])
        // The saved level resumes its own clock (LoadGamestate); a fresh spawn would start again near 1.45.
        let back = try #require(zip(rows, rows.dropFirst()).first { $0[1] == "demo2" && $1[1] == "demo1" })
        #expect(HexenNumber.value(of: back.1[2]) > 5)
    }

    @Test("T8.3: the hub saved on demo1, played on and loaded again crosses to demo2 from the save, as in C")
    func hubRoundTripThroughSaveFiles() throws {
        let record = try Self.hub.get()
        let rows = record.table.split(separator: "\n").dropFirst().map { $0.split(separator: "\t") }
        // `load hub` puts demo1's clock back to where `save hub` left it, 50 frames (2.5 s) earlier.
        let loaded = try #require(
            zip(rows, rows.dropFirst()).first {
                $0[1] == "demo1" && $1[1] == "demo1" && HexenNumber.value(of: $1[2]) < HexenNumber.value(of: $0[2])
            })
        #expect(HexenNumber.value(of: loaded.0[2]) - HexenNumber.value(of: loaded.1[2]) > 2)
        // Barbican then comes from the save's demo2.gip, with its own clock, not from a fresh spawn.
        let arrival = try #require(rows.lastIndex { $0[1] == "demo1" }).advanced(by: 1)
        #expect(rows[arrival][1] == "demo2" && HexenNumber.value(of: rows[arrival][2]) > 5)
    }

    @Test("Monsters see the lit player and bite as in C")
    func monstersAttackAsInC() throws {
        let record = try Self.run("demo1-fight")
        Self.expectMatching(record.table, try Self.fixture("demo1-fight.play.tsv"))
        #expect(record.contacts == (try Self.fixture("demo1-fight.contacts.tsv")))
        let rows = record.table.split(separator: "\n").dropFirst().map { $0.split(separator: "\t") }
        // The view model's light reaches the server (get_visibility, MG_AI.HC reads it), and the spiders bite.
        #expect(rows.contains { HexenNumber.value(of: $0[22]) > 0 })
        #expect(HexenNumber.value(of: try #require(rows.last)[12]) < HexenNumber.value(of: rows[0][12]))
    }

    @Test("T8.4: invright, invuse and the server use the selected artifact as in C")
    func inventoryAsInC() throws {
        let record = try Self.run("demo1-inventory")
        Self.expectMatching(record.table, try Self.fixture("demo1-inventory.play.tsv"))
        let rows = record.table.split(separator: "\n").dropFirst().map { $0.split(separator: "\t") }
        let last = try #require(rows.last)
        // A torch, then a Crystal Vial, from the 20 of each impulse 43 gives; the vial heals to the maximum.
        #expect(HexenNumber.value(of: last[21]) == 19)
        #expect(HexenNumber.value(of: last[20]) == 19)
        #expect(HexenNumber.value(of: last[12]) == 72)
    }
}
