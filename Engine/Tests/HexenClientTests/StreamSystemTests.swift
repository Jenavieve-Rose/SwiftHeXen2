// SPDX-License-Identifier: GPL-2.0-or-later
// The streams of Raven's CL_TENT.C: slot choice, expiry, segment entities and the reused loop counter.
import HexenFoundation
import Testing

@testable import HexenClient

@Suite("Stream system")
struct StreamSystemTests {
    /// A chain stream along x from the origin, `length` long, owned by `entity`.
    static func chain(entity: Int, length: Float, endTime: Float) -> StreamSystem.Stream {
        var stream = StreamSystem.Stream()
        stream.kind = .chain
        stream.entity = entity
        stream.models = [5, nil, nil, nil]
        stream.destination = SIMD3(length, 0, 0)
        stream.endTime = endTime
        return stream
    }

    @Test("A stream takes its entity's slot for the tag, else the first unused or ended one")
    func slots() {
        var system = StreamSystem()
        #expect(system.slot(entity: 7, tag: 1, time: 1) == 0)
        system[0] = Self.chain(entity: 7, length: 10, endTime: 5)
        system[0].tag = 1
        system[1] = Self.chain(entity: 8, length: 10, endTime: 5)
        #expect(system.slot(entity: 7, tag: 1, time: 1) == 0)
        #expect(system.slot(entity: 9, tag: 0, time: 1) == 2)
        // Once ended, a stream's slot is free again.
        #expect(system.slot(entity: 9, tag: 0, time: 6) == 0)
        for index in 0..<StreamSystem.capacity {
            system[index] = Self.chain(entity: 100 + index, length: 10, endTime: 5)
        }
        #expect(system.slot(entity: 9, tag: 0, time: 1) == nil)
    }

    @Test("A live stream draws one segment every 30 units until it ends")
    func segments() throws {
        var client = GameClient(assets: try ClientFixture().assets, source: .localServer)
        client.streams[0] = Self.chain(entity: 1, length: 100, endTime: 2)
        client.state.time = 1
        client.updateTemporaryEntities()
        #expect(client.visibleEntities.map(\.origin.x) == [0, 30, 60, 90])
        #expect(client.visibleEntities.allSatisfy { $0.model == 5 && $0.absoluteLight == 128 })
        client.visibleEntities.removeAll()
        client.state.time = 2.01
        client.updateTemporaryEntities()
        #expect(client.visibleEntities.isEmpty)
    }

    @Test("Lightning lingers a quarter second after it ends, translucent")
    func lightningLingers() throws {
        var client = GameClient(assets: try ClientFixture().assets, source: .localServer)
        var bolt = Self.chain(entity: 1, length: 20, endTime: 2)
        bolt.kind = .lightning
        client.streams[0] = bolt
        client.state.time = 2.125
        client.updateTemporaryEntities()
        #expect(client.visibleEntities.count == 1)
        #expect(client.visibleEntities.first?.drawFlags.isTranslucent == true)
        #expect(client.visibleEntities.first?.absoluteLight == 104)
        client.visibleEntities.removeAll()
        client.state.time = 2.26
        client.updateTemporaryEntities()
        #expect(client.visibleEntities.isEmpty)
    }

    @Test("A drawing stream resets C's shared loop counter, so the walk skips the last streams")
    func sharedCounter() throws {
        var client = GameClient(assets: try ClientFixture().assets, source: .localServer)
        client.streams[29] = Self.chain(entity: 3, length: 10, endTime: 5)
        client.state.time = 1
        client.updateTemporaryEntities()
        #expect(client.visibleEntities.count == 1)
        client.visibleEntities.removeAll()
        // Stream 0 leaves the counter at 4 for stream 1, so stream 28 is the last one visited.
        client.streams[0] = Self.chain(entity: 1, length: 10, endTime: 5)
        client.updateTemporaryEntities()
        #expect(client.visibleEntities.map(\.id) == [GameClient.streamEntityBase])
    }
}
