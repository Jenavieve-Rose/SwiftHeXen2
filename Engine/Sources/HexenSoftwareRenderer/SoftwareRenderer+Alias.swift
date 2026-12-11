// SPDX-License-Identifier: GPL-2.0-or-later
// Alias model setup follows Raven's HeXen II r_alias.c (R_AliasCheckBBox, R_AliasSetupLighting,
// R_AliasSetupFrame, R_AliasDrawModel). Float expressions keep C's promotions: a `1.0` literal makes the
// expression double.
import Foundation
import HexenAssets
import HexenClient
import HexenFoundation

/// How R_AliasCheckBBox let a model through: clipped, unclipped, or unclipped and far enough to subdivide.
struct AliasAcceptance: OptionSet {
    let rawValue: Int
    static let unclipped = AliasAcceptance(rawValue: 1)
    static let distant = AliasAcceptance(rawValue: 2)
}

extension SoftwareRenderer {
    /// `ALIAS_Z_CLIP_PLANE`: vertices nearer than this are clipped.
    package static let aliasNearPlane: Float = 5
    /// `(float)0x8000 * 0x10000`: inverse depth fills 31 bits.
    static let inverseDepthScale: Float = 2_147_483_648
    /// `MLS_MASKIN`: the draw-flag bits naming a model light style; 7 is the absolute light.
    static let modelLightStyleBits: UInt8 = 7
    /// Model light style `n` reads light style `24 + n` (r_alias.c).
    static let modelLightStyleBase = 24
    /// `r_aliasmip`: a model whose box comes nearer than this, or is near-clipped, uses its near skin.
    package static let farMipDistance: Int32 = 80

    // The 8 corners of a frame's box: 0 takes the minimum on that axis, 1 the maximum.
    private static let boxCorners: [8 of SIMD3<Int>] = [
        SIMD3(0, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 1, 1), SIMD3(0, 0, 1),
        SIMD3(1, 1, 0), SIMD3(1, 0, 0), SIMD3(1, 0, 1), SIMD3(1, 1, 1),
    ]

    /// R_AliasCheckBBox: nil when the frame's box is off screen, otherwise whether the model may skip clipping.
    /// It also chooses between a model's near and far skins.
    func aliasAcceptance(_ model: AliasModel, pose entity: EntityPose) -> AliasAcceptance? {
        let transform = aliasTransform(model, pose: entity, axes: aliasAxes(model, pose: entity))
        let frame = model.frames.indices.contains(entity.frame) ? model.frames[entity.frame] : model.frames[0]
        var box = Self.viewBox(
            minimum: SIMD3<Float>(frame.boundsMinimum.position), maximum: SIMD3<Float>(frame.boundsMaximum.position),
            transform: transform)
        // EF_MIP_MAP_FAR lives in the shared model, so the weapon later reads whatever its last check left.
        aliasState.usesFarSkin[entity.model] = !(box.nearest < Self.farMipDistance || box.anyNear)
        if box.allNear { return nil }
        if box.anyNear { box.addNearPlaneCrossings() }
        var anyClip: AliasClipFlags = []
        var allClip = AliasClipFlags.screenSides
        for index in 0..<box.count where !box.isNear[index] {
            let flags = boxClipFlags(box.points[index])
            anyClip.formUnion(flags)
            allClip.formIntersection(flags)
        }
        if !allClip.isEmpty { return nil }
        guard anyClip.isEmpty, !box.anyNear else { return [] }
        let size = Float(Double(model.averageTriangleSize) * (1.0 / 11.0))
        if Float(box.nearest) > projection.aliasTransition + size * projection.aliasResolutionFudge {
            return [.unclipped, .distant]
        }
        return .unclipped
    }

    // The eight corners in view space, noting which lie in front of the near plane and the nearest depth.
    private static func viewBox(minimum: SIMD3<Float>, maximum: SIMD3<Float>, transform: AffineRows) -> AliasViewBox {
        var box = AliasViewBox()
        for corner in 0..<8 {
            let choice = boxCorners[corner]
            let base = SIMD3<Float>(
                choice.x != 0 ? maximum.x : minimum.x, choice.y != 0 ? maximum.y : minimum.y,
                choice.z != 0 ? maximum.z : minimum.z)
            box.points[corner] = apply(transform, to: base)
            if box.points[corner].z < aliasNearPlane {
                box.isNear[corner] = true
                box.anyNear = true
            } else {
                if box.points[corner].z < Float(box.nearest) { box.nearest = Int32(saturating: box.points[corner].z) }
                box.allNear = false
            }
        }
        return box
    }

    // The bounding-box projection compares against the float view rectangle (`fvrectx`…).
    private func boxClipFlags(_ point: SIMD3<Float>) -> AliasClipFlags {
        let inverse = Float(1.0 / Double(point.z))
        let x = point.x * projection.xScale * inverse + projection.xCenter
        let y = point.y * projection.yScale * inverse + projection.yCenter
        var flags: AliasClipFlags = []
        if x < Float(projection.rect.x) { flags.insert(.left) }
        if y < Float(projection.rect.y) { flags.insert(.top) }
        if x > Float(projection.rect.right) { flags.insert(.right) }
        if y > Float(projection.rect.bottom) { flags.insert(.bottom) }
        return flags
    }

    /// R_AliasDrawModel: skin, transform, lighting and frame, then the clipped or unclipped vertex path.
    func drawAliasModel(
        _ model: AliasModel, pose entity: EntityPose, lighting: AliasLighting, acceptance: AliasAcceptance,
        isViewModel: Bool
    ) {
        var setup = AliasDrawSetup()
        setAliasSkin(model, pose: entity, into: &setup)
        setup.colormap = aliasColormap(forEntity: entity, isViewModel: isViewModel)
        let axes = aliasAxes(model, pose: entity)
        setup.transform = aliasTransform(model, pose: entity, axes: axes)
        if acceptance.contains(.unclipped) {
            let factor = 1.0 / Double(Self.inverseDepthScale)
            for column in 0..<4 {
                setup.transform[0][column] = Float(
                    Double(setup.transform[0][column]) * (Double(projection.xScale) * factor))
                setup.transform[1][column] = Float(
                    Double(setup.transform[1][column]) * (Double(projection.yScale) * factor))
                setup.transform[2][column] = Float(Double(setup.transform[2][column]) * factor)
            }
        }
        setAliasLighting(model, pose: entity, lighting: lighting, axes: axes, into: &setup)
        setup.subdivides = acceptance == [.unclipped, .distant]
        setup.mode = AliasDrawMode(modelFlags: model.flags, drawFlags: entity.drawFlags)
        setup.tints = aliasState.tints
        setup.viewLimit = SIMD2(Int32(projection.rect.right), Int32(projection.rect.bottom))
        setup.inverseDepthScale = isViewModel ? Float(Double(Self.inverseDepthScale) * 3.0) : Self.inverseDepthScale
        let frame = model.frames.indices.contains(entity.frame) ? model.frames[entity.frame] : model.frames[0]
        let pose = frame.poses.element(clientTime: time, syncBase: entity.syncBase)
        aliasState.setup = setup
        bandDraws.prepare(width: framebuffer.width, height: framebuffer.height)
        bandDraws.begin(setup)
        if acceptance.contains(.unclipped) {
            drawUnclippedAlias(model, pose: pose)
        } else {
            drawClippedAlias(model, pose: pose)
        }
    }

    // R_AliasDrawModel's lighting, applied to this draw.
    private func setAliasLighting(
        _ model: AliasModel, pose entity: EntityPose, lighting: AliasLighting, axes: AliasAxes,
        into setup: inout AliasDrawSetup
    ) {
        let shading = Self.aliasShading(
            model, pose: entity, lighting: lighting, axes: axes, time: time, lightStyleValues: lightStyleValues)
        setup.ambient = shading.ambient
        setup.shade = shading.shade
        setup.lightVector = shading.lightVector
    }

    /// R_AliasDrawModel's lighting: a spinning item pulses and an entity with an absolute light ignores the
    /// world, both unshaded (no light direction); a model light style reads light styles 25 to 30 at half
    /// strength. Both renderers shade model vertices with the result.
    package static func aliasShading(
        _ model: AliasModel, pose entity: EntityPose, lighting: AliasLighting, axes: AliasAxes, time: Double,
        lightStyleValues: [Int]
    ) -> AliasVertexShading {
        var lighting = lighting
        var isShaded = true
        let style = Int(entity.drawFlags.rawValue & modelLightStyleBits)
        if model.flags.contains(.rotates) {
            let origin = Double(entity.origin.x + entity.origin.y)
            let level = Int32(saturating: 60 + 34 + sin(origin + time * 3.8) * 34)
            lighting = AliasLighting(ambient: level, shade: level)
            isShaded = false
        } else if entity.drawFlags.lightStyle == .absoluteLight {
            lighting = AliasLighting(ambient: Int32(entity.absoluteLight), shade: Int32(entity.absoluteLight))
            isShaded = false
        } else if style != 0 {
            let index = modelLightStyleBase + style
            let value = lightStyleValues.indices.contains(index) ? lightStyleValues[index] : 0
            lighting = AliasLighting(ambient: Int32(value / 2), shade: Int32(value / 2))
        }
        let shading = AliasVertexShading(lighting: lighting, forward: axes.forward, right: axes.right, up: axes.up)
        return isShaded ? shading : shading.withoutDirection()
    }
}

/// A model's bounding box in view space for R_AliasCheckBBox: 8 corners plus up to 8 near-plane crossings.
struct AliasViewBox {
    // The 12 box edges (`aedges`).
    private static let edges: [12 of SIMD2<Int>] = [
        SIMD2(0, 1), SIMD2(1, 2), SIMD2(2, 3), SIMD2(3, 0), SIMD2(4, 5), SIMD2(5, 6), SIMD2(6, 7), SIMD2(7, 4),
        SIMD2(0, 5), SIMD2(1, 4), SIMD2(2, 7), SIMD2(3, 6),
    ]

    var points: [16 of SIMD3<Float>] = .init(repeating: .zero)
    var isNear: [16 of Bool] = .init(repeating: false)
    var count = 8
    var anyNear = false
    var allNear = true
    /// The nearest corner's depth, truncated (`minz`).
    var nearest: Int32 = 9999

    /// Adds the point where each edge with one corner in front of the near plane crosses it.
    mutating func addNearPlaneCrossings() {
        let plane = SoftwareRenderer.aliasNearPlane
        for edge in 0..<12 {
            let first = Self.edges[edge].x
            let second = Self.edges[edge].y
            guard isNear[first] != isNear[second] else { continue }
            let from = points[first]
            let to = points[second]
            let fraction = (plane - from.z) / (to.z - from.z)
            points[count] = SIMD3(from.x + (to.x - from.x) * fraction, from.y + (to.y - from.y) * fraction, plane)
            isNear[count] = false
            count += 1
        }
    }
}
