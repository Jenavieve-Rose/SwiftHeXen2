// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's delta compression as Cl_parse.c keeps it: svc_reference, svc_clear_edicts and CL_ParseUpdate's lookup.
import HexenFoundation
import Testing

@testable import HexenClient

@Suite("Reference frames (T4.2)")
struct ReferenceFramesTests {
    private func state(x: Float) -> EntityState {
        var state = EntityState()
        state.origin = SIMD3(x, 0, 0)
        return state
    }

    /// Starts a sequence: the first `svc_reference` begins recording, and the updates of that message are kept.
    private func startedFrames(_ entries: [(Int, Float)]) throws -> ReferenceFrames {
        var frames = ReferenceFrames()
        frames.receiveReference(frame: 1, sequence: 1, entityCount: 10)
        for (entity, x) in entries { try frames.record(state(x: x), of: entity) }
        return frames
    }

    @Test("A new sequence lays the recorded states over the base, in entity order, less the removed entities")
    func mergeOnNewSequence() throws {
        var frames = try startedFrames([(2, 20), (5, 50), (7, 70)])
        frames.receiveReference(frame: 2, sequence: 2, entityCount: 10)
        #expect(frames.base.map(\.entity) == [2, 5, 7])
        try frames.record(state(x: 55), of: 5)
        frames.receiveRemovals([7])
        frames.receiveReference(frame: 3, sequence: 3, entityCount: 10)
        #expect(frames.base.map(\.entity) == [2, 5])
        #expect(frames.referenceState(of: 5)?.origin.x == 55)
        #expect(frames.referenceState(of: 2)?.origin.x == 20)
        #expect(frames.referenceState(of: 7) == nil)
    }

    @Test("Messages that continue a sequence record nothing: a dropped first message leaves the old base")
    func droppedFrameKeepsBase() throws {
        var frames = try startedFrames([(3, 30)])
        frames.receiveReference(frame: 2, sequence: 2, entityCount: 10)
        // Sequence 2's later frames arrive, but its first message (with its updates) was lost.
        frames.receiveReference(frame: 3, sequence: 2, entityCount: 10)
        #expect(frames.collection == .idle)
        try frames.record(state(x: 99), of: 3)
        #expect(frames.recorded.isEmpty)
        #expect(frames.referenceState(of: 3)?.origin.x == 30)
    }

    @Test("A reference frame outside 1...5 has expired: the next sequence keeps the base instead of merging")
    func expiredFrameIsNotMerged() throws {
        var frames = try startedFrames([(4, 40)])
        frames.receiveReference(frame: 2, sequence: 2, entityCount: 10)
        try frames.record(state(x: 44), of: 4)
        frames.receiveReference(frame: 6, sequence: 2, entityCount: 10)  // Not a new sequence: nothing changes.
        frames.receiveReference(frame: 7, sequence: 3, entityCount: 10)  // Reference frame 2: merged.
        #expect(frames.referenceState(of: 4)?.origin.x == 44)
        try frames.record(state(x: 48), of: 4)
        // The server restarted its numbering past MAX_FRAMES: frame 7 is no reference, so nothing merges.
        frames.receiveReference(frame: 1, sequence: 4, entityCount: 10)
        #expect(frames.referenceState(of: 4)?.origin.x == 44)
        #expect(frames.recorded.isEmpty && frames.collection == .recording)
    }

    @Test("Clearing an entity's base entry makes later updates start from nothing")
    func clearedEntry() throws {
        var frames = try startedFrames([(6, 60)])
        frames.receiveReference(frame: 2, sequence: 2, entityCount: 10)
        frames.clearBase(of: 6)
        #expect(frames.referenceState(of: 6) == EntityState())
    }

    @Test("A frame holds at most 300 recorded states, and the 301st is a protocol violation")
    func capacity() throws {
        var frames = ReferenceFrames()
        frames.receiveReference(frame: 1, sequence: 1, entityCount: 400)
        for entity in 0..<ReferenceFrames.capacity { try frames.record(EntityState(), of: entity) }
        #expect(throws: ProtocolViolation.self) { try frames.record(EntityState(), of: 300) }
    }
}
