// SPDX-License-Identifier: GPL-2.0-or-later
// Traces follow Raven's WORLD.C (SV_RecursiveHullCheck, WackyBugFixer). DIST_EPSILON and the 0.1
// backup step are double constants in C, so those sums are computed in double.
import HexenAssets
import HexenVM

/// The result of sweeping a box from one point toward another (`trace_t`).
public struct TraceResult: Sendable, Equatable {
    /// The whole move was inside solid.
    public var allSolid = true
    /// The move started inside solid.
    public var startSolid = false
    public var inOpen = false
    public var inWater = false
    /// How much of the move completed: 1 when nothing was hit.
    public var fraction: Float = 1
    /// Where the box stopped.
    public var endPosition: SIMD3<Float>
    /// The plane the box hit, facing the side the move came from.
    public var planeNormal = SIMD3<Float>.zero
    public var planeDistance: Float = 0
    /// The entity hit, or `nil` when nothing was.
    public var entity: EntityID?

    public init(endPosition: SIMD3<Float>) {
        self.endPosition = endPosition
    }
}

extension HullTree {
    /// `DIST_EPSILON`: a hit stops this far in front of the plane.
    static let surfaceEpsilon = 0.03125

    /// Sweeps a point from `start` to `end` through this hull, both in the hull's own coordinates.
    /// The result's end position stays `unobstructedEnd` unless something is hit.
    func trace(from start: SIMD3<Float>, to end: SIMD3<Float>, unobstructedEnd: SIMD3<Float>) -> TraceResult {
        var result = TraceResult(endPosition: unobstructedEnd)
        _ = check(root, startFraction: 0, endFraction: 1, start, end, &result)
        return result
    }

    /// `SV_RecursiveHullCheck`. Returns `false` once the trace has hit something.
    private func check(
        _ child: ClipChild, startFraction: Float, endFraction: Float, _ start: SIMD3<Float>,
        _ end: SIMD3<Float>, _ result: inout TraceResult
    ) -> Bool {
        guard let index = Self.nodeIndex(of: child, recordingLeafIn: &result) else { return true }
        let node = nodes[index]
        let startDistance = node.plane.signedDistance(to: start)
        let endDistance = node.plane.signedDistance(to: end)
        if startDistance >= 0 && endDistance >= 0 {
            return check(node.front, startFraction: startFraction, endFraction: endFraction, start, end, &result)
        }
        if startDistance < 0 && endDistance < 0 {
            return check(node.back, startFraction: startFraction, endFraction: endFraction, start, end, &result)
        }
        return checkCrossing(
            node, startDistance: startDistance, endDistance: endDistance, startFraction: startFraction,
            endFraction: endFraction, start, end, &result)
    }

    /// The node a child names, or `nil` for a leaf, whose contents are recorded instead.
    private static func nodeIndex(of child: ClipChild, recordingLeafIn result: inout TraceResult) -> Int? {
        switch child {
        case .node(let node): return node
        case .contents(let contents):
            recordLeaf(contents, in: &result)
            return nil
        case .wrappedNode:
            // A wrapped child is a leaf of unnamed contents in WORLD.C (design doc D-26).
            recordLeaf(nil, in: &result)
            return nil
        }
    }

    /// The rest of `SV_RecursiveHullCheck` for a move that crosses `node`'s plane: the near side up
    /// to the crossing, then the far side, or the hit when the far side is solid.
    private func checkCrossing(
        _ node: HullNode, startDistance: Float, endDistance: Float, startFraction: Float, endFraction: Float,
        _ start: SIMD3<Float>, _ end: SIMD3<Float>, _ result: inout TraceResult
    ) -> Bool {
        let isBack = startDistance < 0
        let epsilon = isBack ? Self.surfaceEpsilon : -Self.surfaceEpsilon
        var fraction = Float((Double(startDistance) + epsilon) / Double(startDistance - endDistance))
        fraction = min(max(fraction, 0), 1)
        let middleFraction = startFraction + (endFraction - startFraction) * fraction
        let middle = start + fraction * (end - start)
        let near = node.child(onBackSide: isBack)
        let far = node.child(onBackSide: !isBack)
        guard check(near, startFraction: startFraction, endFraction: middleFraction, start, middle, &result) else {
            return false
        }
        if contents(at: middle, from: far) != .solid {
            return check(far, startFraction: middleFraction, endFraction: endFraction, middle, end, &result)
        }
        if result.allSolid { return false }  // Never got out of the solid area.
        // C negates by subtracting from the origin, so a zero component stays +0.
        result.planeNormal = isBack ? SIMD3<Float>.zero - node.plane.normal : node.plane.normal
        result.planeDistance = isBack ? -node.plane.distance : node.plane.distance
        recordHit(
            fraction: fraction, middleFraction: middleFraction, middle: middle, startFraction: startFraction,
            endFraction: endFraction, start, end, &result)
        return false
    }

    /// Records where the trace stopped. Floating point error can leave the midpoint in solid, so
    /// it first backs up until it is not.
    private func recordHit(
        fraction: Float, middleFraction: Float, middle: SIMD3<Float>, startFraction: Float, endFraction: Float,
        _ start: SIMD3<Float>, _ end: SIMD3<Float>, _ result: inout TraceResult
    ) {
        var fraction = fraction
        var middleFraction = middleFraction
        var middle = middle
        while contents(at: middle) == .solid {
            fraction = Float(Double(fraction) - 0.1)
            if fraction < 0 { break }  // "backup past 0"
            middleFraction = startFraction + (endFraction - startFraction) * fraction
            middle = start + fraction * (end - start)
        }
        result.fraction = middleFraction
        result.endPosition = middle
    }

    /// Records the contents a trace passed through; `nil` is a wrapped child's unnamed contents.
    private static func recordLeaf(_ contents: BSPContents?, in result: inout TraceResult) {
        guard contents != .solid else {
            result.startSolid = true
            return
        }
        result.allSolid = false
        if contents == .empty {
            result.inOpen = true
        } else {
            result.inWater = true
        }
    }
}
