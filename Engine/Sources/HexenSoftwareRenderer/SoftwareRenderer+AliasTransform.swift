// SPDX-License-Identifier: GPL-2.0-or-later
// The model transform follows Raven's HeXen II r_alias.c (R_AliasSetUpTransform: EF_FACE_VIEW, EF_ROTATE, the
// entity scale) and mathlib.c (R_ConcatTransforms, anglemod). Float expressions keep C's promotions: a double
// literal or `cl.time` makes the expression double until it is stored.
import Foundation
import HexenAssets
import HexenClient
import HexenFoundation

/// The axes an alias model is drawn along (`alias_forward`, `alias_right`, `alias_up`).
package struct AliasAxes: Sendable {
    package var forward: SIMD3<Float>
    package var right: SIMD3<Float>
    package var up: SIMD3<Float>
}

extension SoftwareRenderer {
    /// R_AliasSetUpTransform's angles, seen from this renderer's view at its time.
    func aliasAxes(_ model: AliasModel, pose entity: EntityPose) -> AliasAxes {
        Self.aliasAxes(model, pose: entity, viewOrigin: view.origin, time: time)
    }

    /// R_AliasSetUpTransform's angles: towards the viewer for `EF_FACE_VIEW`, a spin for `EF_ROTATE`, otherwise
    /// the entity's own with pitch negated. Both renderers draw models along these axes.
    package static func aliasAxes(_ model: AliasModel, pose entity: EntityPose, viewOrigin: SIMD3<Float>, time: Double)
        -> AliasAxes
    {
        var angles: SIMD3<Float>
        if model.flags.contains(.facesView) {
            angles = Self.anglesFacing(CMath.normalized(viewOrigin - entity.origin))
            angles.z = entity.angles.z
        } else {
            angles = SIMD3(-entity.angles.x, entity.angles.y, entity.angles.z)
            if model.flags.contains(.rotates) {
                let spin = Double(entity.origin.x + entity.origin.y) * 0.8 + 108 * time
                angles.y = CMath.angleModulo(Float(spin))
            }
        }
        let axes = AngleMath.axes(of: angles)
        return AliasAxes(forward: axes.forward, right: axes.right, up: axes.up)
    }

    // EF_FACE_VIEW: whole degrees of yaw and pitch towards a direction, each in 0..<360.
    private static func anglesFacing(_ direction: SIMD3<Float>) -> SIMD3<Float> {
        guard direction.x != 0 || direction.y != 0 else {
            return SIMD3(direction.z > 0 ? -90 : -270, 0, 0)
        }
        var yaw = Float(Int32(saturating: atan2(Double(direction.y), Double(direction.x)) * 180 / Double.pi))
        if yaw < 0 { yaw += 360 }
        let forward = CMath.squareRoot(direction.x * direction.x + direction.y * direction.y)
        var pitch = Float(Int32(saturating: atan2(Double(direction.z), Double(forward)) * 180 / Double.pi))
        if pitch < 0 { pitch += 360 }
        return SIMD3(-pitch, yaw, 0)
    }

    /// R_AliasSetUpTransform(0): model bytes to camera space, through the entity's scale and axes and the view's.
    func aliasTransform(_ model: AliasModel, pose entity: EntityPose, axes: AliasAxes) -> AffineRows {
        let scaling = Self.aliasScaling(model, pose: entity, time: time)
        let modelOrigin = view.origin - entity.origin
        var rotation: AffineRows = .init(repeating: .zero)
        for row in 0..<3 {
            rotation[row] = SIMD4(axes.forward[row], -axes.right[row], axes.up[row], -modelOrigin[row])
        }
        let viewRows: AffineRows = [
            SIMD4(view.right, 0), SIMD4(-view.up, 0), SIMD4(view.forward, 0),
        ]
        return Self.concatenate(viewRows, Self.concatenate(rotation, scaling))
    }

    /// Model bytes to world space: the entity's scale, then its axes, then its origin. The GPU draws models
    /// from these world positions; the software path keeps R_AliasSetUpTransform's camera-relative order.
    package static func aliasPlacement(_ model: AliasModel, pose entity: EntityPose, axes: AliasAxes, time: Double)
        -> AffineRows
    {
        var rotation: AffineRows = .init(repeating: .zero)
        for row in 0..<3 {
            rotation[row] = SIMD4(axes.forward[row], -axes.right[row], axes.up[row], entity.origin[row])
        }
        return concatenate(rotation, aliasScaling(model, pose: entity, time: time))
    }

    /// The model's scale and origin with the entity's scale and, for a spinning item, its bob.
    static func aliasScaling(_ model: AliasModel, pose entity: EntityPose, time: Double) -> AffineRows {
        var scaling = scalingRows(model, pose: entity)
        if model.flags.contains(.rotates) {
            // The bob of a spinning item.
            let bob = sin(Double(entity.origin.x + entity.origin.y) + time * 3) * 5.5
            scaling[2].w = Float(Double(scaling[2].w) + bob)
        }
        return scaling
    }

    // The model's own scale and origin, stretched by the entity's scale in hundredths about its anchor. Raven
    // grows the offset by 127.95 model units per unit of scale.
    private static func scalingRows(_ model: AliasModel, pose entity: EntityPose) -> AffineRows {
        var diagonal = model.scale
        var origin = model.origin
        if entity.scale != 0 && entity.scale != 100 {
            let factor = Float(Double(Float(entity.scale)) / 100.0)
            let growth = Float((Double(factor) - 1.0) * 127.95)
            var horizontal: Float = 1
            var vertical: Float = 1
            switch entity.drawFlags.scaleAxes ?? .all {
            case .all:
                diagonal *= factor
                (horizontal, vertical) = (growth, growth)
            case .horizontal:
                diagonal.x *= factor
                diagonal.y *= factor
                horizontal = growth
            case .vertical:
                diagonal.z *= factor
                vertical = growth
            }
            origin.x = model.origin.x - model.scale.x * horizontal
            origin.y = model.origin.y - model.scale.y * horizontal
            switch entity.drawFlags.scaleAnchor ?? .center {
            case .center: origin.z = model.origin.z - model.scale.z * vertical
            case .bottom: break
            case .top: origin.z = Float(Double(model.origin.z) - Double(model.scale.z * vertical) * 2.0)
            }
        }
        return [
            SIMD4(diagonal.x, 0, 0, origin.x), SIMD4(0, diagonal.y, 0, origin.y), SIMD4(0, 0, diagonal.z, origin.z),
        ]
    }

    /// R_ConcatTransforms: `first × second` for affine 3 by 4 matrices, summed left to right.
    package static func concatenate(_ first: AffineRows, _ second: AffineRows) -> AffineRows {
        var result: AffineRows = .init(repeating: .zero)
        for row in 0..<3 {
            let a = first[row]
            for column in 0..<3 {
                result[row][column] = a.x * second[0][column] + a.y * second[1][column] + a.z * second[2][column]
            }
            result[row].w = a.x * second[0].w + a.y * second[1].w + a.z * second[2].w + a.w
        }
        return result
    }

    /// R_AliasTransformVector.
    @inline(__always)
    package static func apply(_ transform: AffineRows, to point: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(
            point.x * transform[0].x + point.y * transform[0].y + point.z * transform[0].z + transform[0].w,
            point.x * transform[1].x + point.y * transform[1].y + point.z * transform[1].z + transform[1].w,
            point.x * transform[2].x + point.y * transform[2].y + point.z * transform[2].z + transform[2].w)
    }
}
