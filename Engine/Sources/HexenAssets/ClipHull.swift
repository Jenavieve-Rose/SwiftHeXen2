// SPDX-License-Identifier: GPL-2.0-or-later
// Sizes from Raven's HeXen II MODEL.C (Mod_LoadClipnodes); the hydra hull is the mission-pack engine's.

/// The collision hulls HeXen II gives every brush model. Hulls 1 to 5 share the map's one clip-node lump,
/// each with its own root; a box of the hull's size fits wherever the hull's tree says empty.
public enum ClipHull: Int, Sendable, CaseIterable {
    /// A point. Traces use the rendering tree.
    case point = 0
    /// The player standing: 32 × 32 × 56 units.
    case player = 1
    /// The scorpion: 48 × 48 × 40 units.
    case scorpion = 2
    /// The player crouching: 32 × 32 × 28 units.
    case crouch = 3
    /// The hydra: 16 × 16 × 16 units. v1.11 had 80 × 80 × 84; the mission-pack engine shrank it for the
    /// pentacles, and SwiftHeXen2 runs that engine.
    case hydra = 4
    /// The golem: 96 × 96 × 100 units.
    case golem = 5

    /// The box's lower corner relative to the entity's origin (`clip_mins`).
    public var minimum: SIMD3<Float> {
        switch self {
        case .point: .zero
        case .player: SIMD3(-16, -16, -24)
        case .scorpion: SIMD3(-24, -24, -20)
        case .crouch: SIMD3(-16, -16, -12)
        case .hydra: SIMD3(-8, -8, -8)
        case .golem: SIMD3(-48, -48, -50)
        }
    }

    /// The box's upper corner relative to the entity's origin (`clip_maxs`).
    public var maximum: SIMD3<Float> {
        switch self {
        case .point: .zero
        case .player: SIMD3(16, 16, 32)
        case .scorpion: SIMD3(24, 24, 20)
        case .crouch: SIMD3(16, 16, 16)
        case .hydra: SIMD3(8, 8, 8)
        case .golem: SIMD3(48, 48, 50)
        }
    }

    public var size: SIMD3<Float> { maximum - minimum }
}
