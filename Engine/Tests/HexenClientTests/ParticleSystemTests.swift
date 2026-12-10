// SPDX-License-Identifier: GPL-2.0-or-later
// The particle pool and effects of Raven's R_PART.C: list order, capacity, expiry and rand() draw counts.
import HexenFoundation
import Testing

@testable import HexenClient

@Suite("Particle system")
struct ParticleSystemTests {
    @Test("New particles go to the head of the list, so the list runs newest first")
    func newestFirst() {
        var system = ParticleSystem()
        let indices = (0..<3).compactMap { _ in system.allocate() }
        #expect(indices == [0, 1, 2])
        #expect(system.activeIndices == [2, 1, 0])
    }

    @Test("The pool holds MAX_PARTICLES and then refuses")
    func capacity() {
        var system = ParticleSystem()
        for _ in 0..<ParticleSystem.capacity { #expect(system.allocate() != nil) }
        #expect(system.allocate() == nil)
        #expect(system.activeIndices.count == 7000)
    }

    @Test("A particle is freed only once its die time is before the clock, and its slot is reused first")
    func expiry() {
        var system = ParticleSystem()
        for die: Float in [3, 2, 3] {
            guard let index = system.allocate() else { return }
            system[index].die = die
        }
        system.removeExpired(before: 2)
        #expect(system.activeIndices == [2, 1, 0])
        system.removeExpired(before: 2.5)
        #expect(system.activeIndices == [2, 0])
        // The freed slot heads the free list.
        #expect(system.allocate() == 1)
        system.removeExpired(before: 3.5)
        #expect(system.activeIndices.isEmpty)
    }

    @Test("Clearing relinks the pool in order and keeps the old fields, which AllocParticle never clears")
    func clearingKeepsFields() {
        var system = ParticleSystem()
        _ = system.allocate()
        guard let index = system.allocate() else { return }
        system[index].ramp = 7
        system.removeAll()
        #expect(system.activeIndices.isEmpty)
        #expect(system.allocate() == 0)
        #expect(system.allocate() == 1)
        #expect(system[1].ramp == 7)
    }

    @Test("Each effect draws rand() as often as the C does")
    func randomDraws() throws {
        var client = GameClient(assets: try ClientFixture().assets, source: .localServer)
        var before = client.random.drawCount
        client.runParticleEffect(at: .zero, direction: .zero, color: 0, count: 10)
        #expect(client.random.drawCount - before == 10 * 5)
        before = client.random.drawCount
        client.particleExplosion(at: .zero)
        #expect(client.random.drawCount - before == 1024 * 7)
        before = client.random.drawCount
        client.teleportSplash(at: .zero)
        #expect(client.random.drawCount - before == 8 * 8 * 14 * 6)
        before = client.random.drawCount
        // Nine units with three-unit spacing: three rocket particles of four draws each.
        client.leaveTrail(from: .zero, to: SIMD3(9, 0, 0), kind: .rocket)
        #expect(client.random.drawCount - before == 3 * 4)
        #expect(client.particles.activeIndices.count == 10 + 1024 + 896 + 3)
    }

    @Test("An effect stops drawing as soon as the pool runs out")
    func poolExhaustion() throws {
        var client = GameClient(assets: try ClientFixture().assets, source: .localServer)
        for _ in 0..<(ParticleSystem.capacity - 10) { _ = client.particles.allocate() }
        let before = client.random.drawCount
        client.particleExplosion(at: .zero)
        #expect(client.random.drawCount - before == 10 * 7)
        #expect(client.particles.allocate() == nil)
    }

    @Test("Drawing frees particles whose die time has passed and keeps those dying now")
    func drawingExpires() throws {
        var client = GameClient(assets: try ClientFixture().assets, source: .localServer)
        client.state.time = 1
        client.runParticleEffect(at: .zero, radius: 4, color: 100, kind: 0, count: 5)
        client.state.time = 3
        let drawn = client.drawableParticles()
        #expect(drawn.count == 5)
        #expect(drawn.allSatisfy { $0.color == 100 && $0.shape == .dot })
        client.state.time = 3.0001
        #expect(client.drawableParticles().isEmpty)
    }

    @Test("Rain carries its streak step and colours ramp as the C ramps them")
    func rainAndRamps() throws {
        var client = GameClient(assets: try ClientFixture().assets, source: .localServer)
        client.rainEffect(at: .zero, size: SIMD3(8, 8, 100), drift: SIMD2(10, 0), color: 50, count: 1)
        let drop = try #require(client.drawableParticles().first)
        guard case .streak(let step) = drop.shape else {
            Issue.record("Rain should draw as a streak")
            return
        }
        #expect(step.x == Float(10 * 0.001))
        // A fire particle at ramp 0 takes ramp3's colours as time passes: 0.25 s at five steps a second.
        client.particles.removeAll()
        guard let index = client.particles.allocate() else { return }
        client.particles[index] = ParticleSystem.Record(die: 100, kind: .fire)
        client.state.oldTime = 0
        client.state.time = 0.25
        client.updateParticles()
        #expect(client.particles[index].color == 0x6b)
    }
}
