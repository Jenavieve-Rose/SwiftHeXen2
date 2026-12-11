// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's quakedef.h (entity_state_t, entity_state2_t, client_state2_t) and SV_MAIN.C
// (SV_PrepareClientEntities): the server half of the RJNET delta compression.
import HexenFoundation
import HexenVM

/// What a client is told about an entity: a baseline, or a state in one of its reference frames.
/// The scalar fields are bytes and a short in C, so each was converted from its float when stored.
struct NetworkEntityState: Sendable, Equatable {
    var origin = SIMD3<Float>.zero
    var angles = SIMD3<Float>.zero
    var modelIndex: Int16 = 0
    var frame: UInt8 = 0
    var colormap: UInt8 = 0
    var skin: UInt8 = 0
    var effects: UInt8 = 0
    /// `(int)(scale*100) & 255`.
    var scale: UInt8 = 0
    var drawFlags: UInt8 = 0
    /// `(int)(abslight*255) & 255`.
    var absoluteLight: UInt8 = 0

    /// C's float-to-byte conversion: truncate to an `int`, keep the low byte.
    static func byte(_ value: Float) -> UInt8 { UInt8(truncatingIfNeeded: value.truncatedToInt32) }
    /// The products are doubles in C (`scale*100.0`), truncated straight to `int`.
    static func scaleByte(_ scale: Float) -> UInt8 { UInt8(truncatingIfNeeded: (Double(scale) * 100).truncatedToInt32) }
    static func lightByte(_ light: Float) -> UInt8 { UInt8(truncatingIfNeeded: (Double(light) * 255).truncatedToInt32) }
}

/// One entity's entry in a reference frame (`entity_state2_t`).
struct SentEntity: Sendable, Equatable {
    var entity: Int
    /// `ENT_CLEARED`: sent with `U_CLEAR_ENT`, so the client started it from nothing.
    var isCleared = false
    var state = NetworkEntityState()
}

/// The frames one client's updates are compressed against (`client_state2_t` and the frame
/// counters of `client_t`).
///
/// Frame 0 is the reference the client acknowledged, 1 to 5 are frames sent in the current
/// sequence, and 6 is "too late": updates still go out, but no acknowledgement can use them.
struct ClientReferenceFrames: Sendable {
    /// `MAX_FRAMES`.
    static let frameLimit: UInt8 = 5
    /// `MAX_CLIENT_STATES`: the most entities one frame records.
    static let stateLimit = 150
    /// `CLEAR_LIMIT`: acknowledgements after which a cleared entity is sent as a delta again.
    static let clearLimit: UInt8 = 2
    /// `CLIENT_FRAME_INIT` and `CLIENT_FRAME_RESET`.
    static let initialFrame: UInt8 = 255
    static let resetFrame: UInt8 = 254

    var frames = Array(repeating: [SentEntity](), count: Int(frameLimit) + 2)
    var currentFrame: UInt8 = 0
    var currentSequence: UInt8 = 0
    /// The frame and sequence the client acknowledged in its latest `clc_frame`.
    var lastFrame: UInt8 = 0
    var lastSequence: UInt8 = 0

    /// The frame-numbering step at the start of SV_PrepareClientEntities. When the client
    /// acknowledged a frame of this sequence, that frame becomes the reference and the entities it
    /// cleared count one acknowledgement more; `clearCounts` reads and updates `ClearCount`.
    mutating func advance(clearCounts: inout ClearCounts, client: Int) {
        if lastSequence != currentSequence {  // An old sequence.
            currentFrame = min(currentFrame &+ 1, Self.frameLimit + 1)
        } else if [Self.initialFrame, 0, Self.frameLimit + 1].contains(lastFrame) {
            currentFrame = 1  // The reference expired in this sequence.
            currentSequence &+= 1
        } else if lastFrame >= 1 && lastFrame <= currentFrame {
            frames[0] = frames[Int(lastFrame)]
            for index in frames[0].indices where frames[0][index].isCleared {
                let entity = frames[0][index].entity
                let count = clearCounts[entity, client]
                if count < Self.clearLimit {
                    clearCounts[entity, client] = count + 1
                } else if count == Self.clearLimit {
                    clearCounts[entity, client] = 3
                    frames[0][index].isCleared = false
                }
            }
            currentFrame = 1
            currentSequence &+= 1
        } else {
            currentFrame = min(currentFrame &+ 1, Self.frameLimit + 1)
        }
        frames[Int(currentFrame)] = []
        lastFrame = Self.resetFrame
    }
}

/// `ent->baseline.ClearCount`: per entity and client, how many acknowledged frames have carried
/// the entity since it was sent cleared. A baseline sets it to 99, so baseline entities are sent
/// as deltas at once; an entity spawned later starts at 0, as the zeroed hunk does in C.
struct ClearCounts: Sendable {
    private var counts: [Int: [UInt8]] = [:]

    subscript(entity: Int, client: Int) -> UInt8 {
        get { counts[entity]?[client] ?? 0 }
        set {
            var row = counts[entity] ?? Array(repeating: 0, count: 32)
            row[client] = newValue
            counts[entity] = row
        }
    }

    /// `ED_ClearEdict`'s `memset` of the baseline: every client's count back to 0.
    mutating func reset(_ entity: Int) {
        counts[entity] = nil
    }

    /// `memset(ClearCount, 99)` in SV_CreateBaseline.
    mutating func markBaseline(_ entity: Int) {
        counts[entity] = Array(repeating: 99, count: 32)
    }
}
