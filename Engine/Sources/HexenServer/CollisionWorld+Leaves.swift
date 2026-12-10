// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's WORLD.C (SV_FindTouchedLeafs) and MATHLIB.C (BoxOnPlaneSide): which world leaves
// an entity's bounds reach, for SV_LinkEdict.
import HexenAssets

extension CollisionWorld {
    /// `SV_FindTouchedLeafs`: the non-solid world leaves the bounds reach, at most 16.
    func findTouchedLeaves(
        _ child: BSPChild, _ minimum: SIMD3<Float>, _ maximum: SIMD3<Float>, into leaves: inout [Int]
    ) {
        switch child {
        case .leaf(let index):
            guard map.leaves[index].contents != .solid, leaves.count < Self.maximumLeavesPerEntity else { return }
            leaves.append(index - 1)
        case .node(let index):
            let node = map.nodes[index]
            let sides = Self.boxSides(minimum, maximum, of: map.planes[node.planeIndex])
            if sides & 1 != 0 { findTouchedLeaves(node.front, minimum, maximum, into: &leaves) }
            if sides & 2 != 0 { findTouchedLeaves(node.back, minimum, maximum, into: &leaves) }
        }
    }

    /// `BOX_ON_PLANE_SIDE`: 1 when the box is in front of the plane, 2 behind, 3 across it.
    static func boxSides(_ minimum: SIMD3<Float>, _ maximum: SIMD3<Float>, of plane: BSPMap.Plane) -> Int {
        if let axis = plane.kind.axis {
            if plane.distance <= minimum[axis] { return 1 }
            return plane.distance >= maximum[axis] ? 2 : 3
        }
        let normal = plane.normal
        let near = SIMD3<Float>.zero.replacing(with: minimum, where: normal .< 0)
            .replacing(with: maximum, where: normal .>= 0)
        let far = SIMD3<Float>.zero.replacing(with: maximum, where: normal .< 0)
            .replacing(with: minimum, where: normal .>= 0)
        let nearDistance = normal.x * near.x + normal.y * near.y + normal.z * near.z
        let farDistance = normal.x * far.x + normal.y * far.y + normal.z * far.z
        return (nearDistance >= plane.distance ? 1 : 0) | (farDistance < plane.distance ? 2 : 0)
    }
}
