// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenFoundation
import HexenTestSupport
import HexenVM
import Testing

@testable import HexenServer

/// T6.1: moves traced through every clipping hull of retail `demo1` match the C engine exactly. The C
/// traces are `Reference/Fixtures/traces.demo1.tsv`, pinned by `Reference/verify_traces.py` from its
/// `traces` capture: eight moves for a box of each hull's size, the hull named by the moving entity's
/// `hull` field and then chosen by size (SV_HullForEntity, WORLD.C).
@Suite("Retail hull traces", .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
struct RetailTraceTests {
    static let fixture = ReferenceDemos.reference.appending(path: "Fixtures/traces.demo1.tsv")

    @Test("Every hull, chosen by field and by size, traces demo1 as C does")
    func tracesMatchC() throws {
        var level = try RetailServer()
        let mover = try level.server.machine.spawnEntity()
        let rows = try String(contentsOf: Self.fixture, encoding: .utf8).split(separator: "\n").dropFirst()
        #expect(rows.count == 96)
        for row in rows {
            let cells = row.split(separator: "\t").map(String.init)
            let numbers = cells.map { HexenNumber.value(of: $0) }
            func vector(_ first: Int) -> SIMD3<Float> { SIMD3(numbers[first], numbers[first + 1], numbers[first + 2]) }
            level.server[mover, \.hull] = cells[1] == "field" ? numbers[0] : 0
            level.server[mover, \.minimum] = vector(2)
            level.server[mover, \.maximum] = vector(5)
            let move = Self.moves[Int(numbers[8])]
            let trace = try level.server.runtime.world.move(
                from: move.start, minimum: vector(2), maximum: vector(5), to: move.end, kind: .noMonsters,
                passing: mover, in: level.server.machine.entities)
            let name = "hull \(cells[0]) by \(cells[1]), move \(cells[8])"
            #expect(trace.fraction == numbers[9], "\(name)")
            #expect(trace.endPosition == vector(10), "\(name)")
            #expect(trace.planeNormal == vector(13), "\(name)")
            #expect(trace.startSolid == (cells[16] == "1") && trace.allSolid == (cells[17] == "1"), "\(name)")
            #expect((trace.entity.map { Int($0.index) } ?? -1) == Int(cells[18]), "\(name)")
        }
    }

    /// `moves` in Reference/capture_traces.c.
    static let moves: [(start: SIMD3<Float>, end: SIMD3<Float>)] = [
        (SIMD3(-918, -2034, 64), SIMD3(-918, -2034, -200)),
        (SIMD3(-918, -2034, 40), SIMD3(-400, -2034, 40)),
        (SIMD3(-918, -2034, 40), SIMD3(-918, -1400, 40)),
        (SIMD3(-918, -2034, 40), SIMD3(-600, -1700, 300)),
        (SIMD3(-1944, 2448, -480), SIMD3(-2300, 2448, -480)),
        (SIMD3(-1944, 2448, -400), SIMD3(-1944, 2448, -700)),
        (SIMD3(-918, -2034, -100), SIMD3(-918, -2034, 100)),
        (SIMD3(-1500, -1000, 0), SIMD3(500, 1000, 0)),
    ]
}
