// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenFoundation
import HexenTestSupport
import Testing

@testable import HexenClient

/// The client effects of Raven's cl_effect.c: starting, ending, expiring and their random draws.
@Suite("Client effects")
struct ClientEffectsTests {
    private static func makeClient() throws -> GameClient {
        GameClient(assets: try ClientFixture().assets, source: .localServer)
    }

    /// One host frame of `delta` seconds as far as the effects see it.
    private static func step(_ client: inout GameClient, by delta: Double) {
        client.state.oldTime = client.state.time
        client.state.time += delta
        client.visibleEntities.removeAll()
        client.updateEffects()
    }

    private static func chunks(slot: Int = 0, material: ChunkMaterial = .wood, count: Int) -> EffectStart {
        EffectStart(
            slot: slot, kind: .chunk,
            payload: .chunk(
                origin: SIMD3(0, 0, 64), material: material.rawValue, sourceVelocity: SIMD3(0, 0, 100), count: count))
    }

    @Test("A chunk effect takes one entity per piece, at most 16, and draws nine random numbers a piece plus nine")
    func chunkEntitiesAndDraws() throws {
        var client = try Self.makeClient()
        let before = client.random.drawCount
        client.startEffect(Self.chunks(count: 20))
        #expect(client.clientEffects.usedEntityCount == 16)
        #expect(client.random.drawCount - before == 16 * 9 + 9)
    }

    @Test("Ice chunks draw one more random number a piece, for their frame")
    func iceChunkDraws() throws {
        var client = try Self.makeClient()
        let before = client.random.drawCount
        client.startEffect(Self.chunks(material: .ice, count: 2))
        #expect(client.random.drawCount - before == 2 * 10 + 9)
    }

    @Test("A fire picks its sprite with one random number; other smoke draws none")
    func smokeDraws() throws {
        var client = try Self.makeClient()
        var before = client.random.drawCount
        let payload = EffectStart.Payload.smoke(origin: .zero, velocity: .zero, frameLength: 0.1, frame: 0)
        client.startEffect(EffectStart(slot: 1, kind: .onFire, payload: payload))
        #expect(client.random.drawCount - before == 1)
        before = client.random.drawCount
        client.startEffect(EffectStart(slot: 2, kind: .whiteSmoke, payload: payload))
        #expect(client.random.drawCount == before)
        #expect(client.clientEffects.usedEntityCount == 2)
    }

    @Test("endeffect frees the slot and returns its entities")
    func endFreesEntities() throws {
        var client = try Self.makeClient()
        client.startEffect(Self.chunks(slot: 7, count: 5))
        #expect(client.clientEffects[7] != nil)
        client.endEffect(slot: 7)
        #expect(client.clientEffects[7] == nil)
        #expect(client.clientEffects.usedEntityCount == 0)
    }

    @Test("Starting an effect in a busy slot frees the effect that was there")
    func slotReuseFreesPrevious() throws {
        var client = try Self.makeClient()
        client.startEffect(Self.chunks(slot: 3, count: 5))
        client.startEffect(EffectStart(slot: 3, kind: .riderDeath, payload: .burst(origin: .zero)))
        #expect(client.clientEffects.usedEntityCount == 0)
        guard case .riderDeath = client.clientEffects[3] else {
            Issue.record("slot 3 should hold the rider's death")
            return
        }
        // The freed entities are handed out again from the lowest.
        client.startEffect(Self.chunks(slot: 4, count: 1))
        guard case .chunks(let chunks) = client.clientEffects[4] else {
            Issue.record("slot 4 should hold chunks")
            return
        }
        #expect(chunks.pieces.first?.entity == 0)
    }

    @Test("Chunks fall for four seconds, then free their entities")
    func chunksExpire() throws {
        var client = try Self.makeClient()
        client.startEffect(Self.chunks(count: 4))
        Self.step(&client, by: 0.1)
        #expect(client.visibleEntities.count == 4)
        for _ in 0..<45 { Self.step(&client, by: 0.1) }
        #expect(client.clientEffects[0] == nil)
        #expect(client.clientEffects.usedEntityCount == 0)
    }

    @Test("The rider's death flashes the screen white at stage 7 and ends after stage 13")
    func riderDeathRunsItsStages() throws {
        var client = try Self.makeClient()
        client.startEffect(EffectStart(slot: 0, kind: .riderDeath, payload: .burst(origin: .zero)))
        for _ in 0..<15 { Self.step(&client, by: 0.5) }
        #expect(client.state[shift: .bonus] == ColorShift(color: SIMD3(255, 255, 255), percent: 256))
        #expect(client.clientEffects[0] != nil)
        for _ in 0..<15 { Self.step(&client, by: 0.5) }
        #expect(client.clientEffects[0] == nil)
    }

    @Test("A gravity well draws a random particle count every frame until its lifetime passes")
    func gravityWellExpires() throws {
        var client = try Self.makeClient()
        let payload = EffectStart.Payload.gravityWell(origin: .zero, color: 0, lifetime: 1)
        client.startEffect(EffectStart(slot: 5, kind: .gravityWell, payload: payload))
        let before = client.random.drawCount
        for _ in 0..<5 { Self.step(&client, by: 0.1) }
        // One draw a frame for the count, plus whatever the particles themselves draw.
        #expect(client.random.drawCount - before >= 5)
        #expect(client.clientEffects[5] != nil)
        for _ in 0..<6 { Self.step(&client, by: 0.1) }
        #expect(client.clientEffects[5] == nil)
    }

    @Test("A frame with no elapsed time changes nothing")
    func zeroFrameTimeIsIgnored() throws {
        var client = try Self.makeClient()
        client.startEffect(Self.chunks(count: 2))
        Self.step(&client, by: 0)
        #expect(client.visibleEntities.isEmpty)
    }

    @Test(
        "A smoke sprite drifts, animates at its frame length and ends after its last frame",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func smokeAnimatesWithRetailSprites() throws {
        let assets = try GameAssets(directory: try #require(RetailData.directory))
        var client = GameClient(assets: assets, source: .localServer)
        var info = ServerInfo()
        info.levelName = "demo1"
        info.modelNames = ["", "maps/demo1.bsp"]
        client.state.world = try ClientWorld(info: info, assets: assets, generation: 1)
        let payload = EffectStart.Payload.smoke(
            origin: SIMD3(0, 0, 0), velocity: SIMD3(0, 0, 8), frameLength: 0.1, frame: 0)
        client.startEffect(EffectStart(slot: 9, kind: .whiteSmoke, payload: payload))
        guard case .smoke(let smoke) = client.clientEffects[9] else {
            Issue.record("slot 9 should hold smoke")
            return
        }
        let frames = client.frameCount(ofModel: client.clientEffects.entities[smoke.entity].model)
        #expect(frames > 1)
        Self.step(&client, by: 0.05)
        let pose = try #require(client.visibleEntities.first)
        #expect(pose.origin.z == 4)
        #expect(pose.frame == 0)
        #expect(pose.drawFlags.isTranslucent)
        for _ in 0..<(frames * 2) { Self.step(&client, by: 0.05) }
        #expect(client.clientEffects[9] == nil)
        #expect(client.clientEffects.usedEntityCount == 0)
    }
}
