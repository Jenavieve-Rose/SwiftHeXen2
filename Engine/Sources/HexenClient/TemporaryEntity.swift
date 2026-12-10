// SPDX-License-Identifier: GPL-2.0-or-later
// Kinds and payloads from Raven's CL_TENT.C (TE_*, CL_ParseTEnt, ParseStream).

/// The wire code of an `svc_temp_entity` message. HeXen II's client accepts only these; Quake's
/// tarbaby and coloured explosions and its grapple beam are gone.
public enum TemporaryEntityKind: UInt8, Sendable, CaseIterable {
    case spike = 0
    case superSpike = 1
    case gunshot = 2
    case explosion = 3
    case lightning1 = 5
    case lightning2 = 6
    case wizardSpike = 7
    case knightSpike = 8
    case lightning3 = 9
    case lavaSplash = 10
    case teleport = 11
    case streamLightningSmall = 24
    case streamChain = 25
    case streamSunstaff1 = 26
    case streamSunstaff2 = 27
    case streamLightning = 28
    case streamColorBeam = 29
    case streamIceChunks = 30
    case streamGaze = 31
    case streamFamine = 32

    /// The stream this code starts, if it is one.
    public var stream: StreamKind? { StreamKind(rawValue: rawValue) }
}

/// A beam drawn as a chain of model segments between two points, for up to 12.75 seconds.
public enum StreamKind: UInt8, Sendable, CaseIterable {
    case lightningSmall = 24
    case chain = 25
    case sunstaff1 = 26
    case sunstaff2 = 27
    case lightning = 28
    case colorBeam = 29
    case iceChunks = 30
    case gaze = 31
    case famine = 32

    /// The four segment models `ParseStream` loads; a missing slot draws nothing.
    public var modelPaths: [String?] {
        switch self {
        case .chain: ["models/stchain.mdl", nil, nil, nil]
        case .sunstaff1:
            ["models/stsunsf1.mdl", "models/stsunsf2.mdl", "models/stsunsf3.mdl", "models/stsunsf4.mdl"]
        case .sunstaff2: ["models/stsunsf5.mdl", nil, "models/stsunsf3.mdl", "models/stsunsf4.mdl"]
        case .lightning: ["models/stlghtng.mdl", nil, nil, nil]
        case .lightningSmall: ["models/stltng2.mdl", nil, nil, nil]
        case .famine: ["models/fambeam.mdl", nil, nil, nil]
        case .colorBeam: ["models/stclrbm.mdl", nil, nil, nil]
        case .iceChunks: ["models/stice.mdl", nil, nil, nil]
        case .gaze: ["models/stmedgaz.mdl", nil, nil, nil]
        }
    }
}

/// A stream's start: who owns it, how long it lasts and where it runs.
public struct StreamStart: Sendable, Equatable {
    /// `STREAM_ATTACHED` and `STREAM_TRANSLUCENT`; the low four bits are the tag.
    public static let attachedBit = 16
    public static let translucentBit = 32

    public var kind: StreamKind
    public var entity: Int
    /// The flag byte as sent: a tag in the low four bits, then the attached and translucent bits.
    public var flags: Int
    /// Seconds, sent in twentieths.
    public var duration: Float
    /// The colour beam's skin; 0 for the others.
    public var skin: Int
    public var source: SIMD3<Float>
    public var destination: SIMD3<Float>

    /// Streams of one entity with the same tag replace each other.
    public var tag: Int { flags & 15 }
    /// The stream follows its entity.
    public var isAttached: Bool { flags & Self.attachedBit != 0 }
}

/// A short-lived effect the server asks the client to create.
public enum TemporaryEntity: Sendable, Equatable {
    /// A spike, nail or bullet hitting a wall: a small puff of particles and, for spikes, a ricochet sound.
    case impact(TemporaryEntityKind, origin: SIMD3<Float>)
    case explosion(origin: SIMD3<Float>)
    /// Quake's lightning bolts: read and ignored by HeXen II's client.
    case lightning(TemporaryEntityKind, entity: Int, start: SIMD3<Float>, end: SIMD3<Float>)
    case stream(StreamStart)
    case lavaSplash(origin: SIMD3<Float>)
    case teleportSplash(origin: SIMD3<Float>)
}
