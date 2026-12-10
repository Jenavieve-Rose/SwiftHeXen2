// SPDX-License-Identifier: GPL-2.0-or-later
// The drawn half of Raven's entity_t (RENDER.H).
import HexenFoundation

/// Where an entity is and how it looks in one frame: what a renderer needs to draw it.
public struct EntityPose: Sendable, Equatable, Codable {
    /// The entity number: 0 is the world, then server edicts. Static, effect and stream entities use numbers
    /// from `GameClient.staticEntityBase` up.
    public var id: Int
    /// Index into the frame's model list; 0 is no model.
    public var model = 0
    public var frame = 0
    public var skin = 0
    /// The colormap byte the server sent (`colorshade`): 0 for the model's own colours, else a tint.
    public var colorShade = 0
    /// The player slot whose class colours (`cl.scores[slot].translations`) the model is drawn with, for
    /// player entities; `nil` for the game's palette.
    public var playerSlot: Int?
    public var effects: EntityEffects = []
    /// The model's scale in hundredths; 0 and 100 both mean its own size.
    public var scale = 0
    public var drawFlags = DrawFlags(rawValue: 0)
    /// The light level for `DrawFlags.LightStyle.absoluteLight`.
    public var absoluteLight = 0
    public var origin = SIMD3<Float>.zero
    public var angles = SIMD3<Float>.zero
    /// The animation phase offset for models with random sync, in 0...1.
    public var syncBase: Float = 0

    public init(id: Int) {
        self.id = id
    }

    init(id: Int, state: EntityState) {
        self.id = id
        apply(state)
    }

    /// Takes every drawn field of `state`.
    mutating func apply(_ state: EntityState) {
        model = state.model
        frame = state.frame
        skin = state.skin
        colorShade = state.colormap
        effects = state.effects
        scale = state.scale
        drawFlags = state.drawFlags
        absoluteLight = state.absoluteLight
        origin = state.origin
        angles = state.angles
    }
}

/// A server entity as the client tracks it between messages (`entity_t`).
struct ClientEntity: Sendable {
    /// The defaults updates fill in from (`entity_state3_t baseline`).
    var baseline = EntityState()
    /// `baseline.flags & BE_ON`: the entity is in the current reference frame, so it stays linked even in a
    /// message that does not update it.
    var isInReferenceFrame = false
    var pose: EntityPose
    /// The two most recent origins and angles received, newest first, for interpolation.
    var latestOrigin = SIMD3<Float>.zero
    var previousOrigin = SIMD3<Float>.zero
    var latestAngles = SIMD3<Float>.zero
    var previousAngles = SIMD3<Float>.zero
    /// The server time of the message that last updated this entity.
    var messageTime: Double = 0
    /// Snap to the latest position at the next relink instead of interpolating.
    var forcesLink = false

    init(id: Int) {
        pose = EntityPose(id: id)
    }
}
