// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's CL_TENT.C streams: cl_Streams, stream_t, CL_ClearTEnts and NewStream.

/// The client's beams (`cl_Streams`): up to 32 chains of model segments between two points.
struct StreamSystem: Sendable {
    /// `MAX_STREAMS`.
    static let capacity = 32
    /// `MAX_STREAM_ENTITIES`: the most segment entities all streams draw in one frame.
    static let maximumEntities = 128

    /// One beam (`stream_t`). A cleared stream is all zeros, as `CL_ClearTEnts`' memset leaves it.
    struct Stream: Sendable, Equatable {
        /// `nil` for a stream never started.
        var kind: StreamKind?
        var entity = 0
        var tag = 0
        /// `STREAM_ATTACHED` and `STREAM_TRANSLUCENT` with the tag, as sent.
        var flags = 0
        var skin = 0
        /// The four segment models; the first one missing marks the stream unused.
        var models: [Int?] = [nil, nil, nil, nil]
        var source = SIMD3<Float>.zero
        var destination = SIMD3<Float>.zero
        /// Where the source sits relative to its entity, for an attached stream.
        var offset = SIMD3<Float>.zero
        var endTime: Float = 0
        var lastTrailTime: Float = 0

        var isAttached: Bool { flags & StreamStart.attachedBit != 0 }
    }

    private(set) var streams = [Stream](repeating: Stream(), count: capacity)

    /// `CL_ClearTEnts`.
    mutating func removeAll() {
        streams = Array(repeating: Stream(), count: Self.capacity)
    }

    subscript(index: Int) -> Stream {
        get { streams[index] }
        set { streams[index] = newValue }
    }

    /// `NewStream`: the stream `entity` already has with `tag`, else the first unused or ended one, else `nil`.
    /// A cleared stream has entity 0 and tag 0, so entity 0's tag-0 stream takes the first cleared slot.
    func slot(entity: Int, tag: Int, time: Double) -> Int? {
        streams.firstIndex { $0.entity == entity && $0.tag == tag }
            ?? streams.firstIndex { $0.models[0] == nil || Double($0.endTime) < time }
    }
}
