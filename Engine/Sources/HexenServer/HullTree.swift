// SPDX-License-Identifier: GPL-2.0-or-later
// Hulls follow Raven's MODEL.C (Mod_MakeHull0, Mod_LoadClipnodes) and WORLD.C (SV_InitBoxHull,
// SV_HullForBox, SV_HullForEntity, SV_HullPointContents).
import HexenAssets

/// One splitting plane of a collision hull.
struct HullPlane: Sendable {
    let normal: SIMD3<Float>
    let distance: Float
    /// The axis of an axial plane, which lets a point test read one coordinate.
    let axis: Int?

    init(_ plane: BSPMap.Plane) {
        normal = plane.normal
        distance = plane.distance
        axis = plane.kind.axis
    }

    init(axis: Int, distance: Float) {
        var normal = SIMD3<Float>.zero
        normal[axis] = 1
        self.normal = normal
        self.distance = distance
        self.axis = axis
    }

    /// The signed distance of a point, computed as WinQuake's hull code does: one coordinate for an
    /// axial plane, otherwise a dot product in C's left-to-right order.
    func signedDistance(to point: SIMD3<Float>) -> Float {
        if let axis { return point[axis] - distance }
        return point.x * normal.x + point.y * normal.y + point.z * normal.z - distance
    }
}

/// A node of a collision hull: the front child is on the positive side of the plane.
struct HullNode: Sendable {
    let plane: HullPlane
    let front: ClipChild
    let back: ClipChild

    func child(onBackSide isBack: Bool) -> ClipChild { isBack ? back : front }
}

/// A tree of planes that says, for every point, whether a box of one size centred there fits.
///
/// Hull 0 is the map's rendering tree, where a box is a point; hulls 1 to 5 are the clip trees
/// the map compiler built for HeXen II's box sizes (`ClipHull`). A box hull stands in for any
/// entity that is not a brush model.
struct HullTree: Sendable {
    let nodes: [HullNode]
    let root: ClipChild
    /// The box this hull was built for: a trace offsets its start and end by this minimum.
    let clipMinimum: SIMD3<Float>

    /// `box_hull`: six axial planes around a box, empty outside and solid inside.
    static func box(minimum: SIMD3<Float>, maximum: SIMD3<Float>) -> HullTree {
        let distances = [maximum.x, minimum.x, maximum.y, minimum.y, maximum.z, minimum.z]
        let nodes = (0..<6).map { index in
            let inner: ClipChild = index == 5 ? .contents(.solid) : .node(index + 1)
            let isMaximumPlane = index & 1 == 0
            return HullNode(
                plane: HullPlane(axis: index >> 1, distance: distances[index]),
                front: isMaximumPlane ? .contents(.empty) : inner,
                back: isMaximumPlane ? inner : .contents(.empty))
        }
        return HullTree(nodes: nodes, root: .node(0), clipMinimum: .zero)
    }

    /// `SV_HullPointContents`: what fills `point`, starting the walk at `start`. `nil` is a wrapped clip child,
    /// which WORLD.C's `while (num >= 0)` returns as a negative number no contents rule names: not solid and
    /// not empty, so a trace passes through it as through water (design doc D-26).
    func contents(at point: SIMD3<Float>, from start: ClipChild) -> BSPContents? {
        var child = start
        while true {
            switch child {
            case .contents(let contents):
                return contents
            case .wrappedNode:
                return nil
            case .node(let index):
                let node = nodes[index]
                child = node.child(onBackSide: node.plane.signedDistance(to: point) < 0)
            }
        }
    }

    func contents(at point: SIMD3<Float>) -> BSPContents? { contents(at: point, from: root) }
}

/// The six hulls of every brush submodel of a map, sharing one copy of each tree.
struct MapHulls: Sendable {
    private let pointNodes: [HullNode]
    private let clipNodes: [HullNode]
    /// Per submodel: the point hull's root, then the roots of clip hulls 1 to 5.
    private let roots: [[ClipChild]]

    init(_ map: BSPMap) {
        func clipChild(_ child: BSPChild) -> ClipChild {
            switch child {
            case .node(let index): .node(index)
            case .leaf(let index): .contents(map.leaves[index].contents)
            }
        }
        pointNodes = map.nodes.map { node in
            HullNode(
                plane: HullPlane(map.planes[node.planeIndex]), front: clipChild(node.front),
                back: clipChild(node.back))
        }
        clipNodes = map.clipNodes.map { node in
            HullNode(plane: HullPlane(map.planes[node.planeIndex]), front: node.front, back: node.back)
        }
        roots = map.submodels.map { submodel in
            [clipChild(submodel.pointHullRoot)]
                + ClipHull.allCases.dropFirst().compactMap { submodel.clipRoot(of: $0) }
        }
    }

    var submodelCount: Int { roots.count }

    /// One hull of one submodel. Hull 0 walks the rendering tree.
    func hull(_ hull: ClipHull, ofSubmodel index: Int) -> HullTree {
        HullTree(
            nodes: hull == .point ? pointNodes : clipNodes, root: roots[index][hull.rawValue],
            clipMinimum: hull.minimum)
    }

    /// `SV_HullForEntity`'s choice by box size when the moving entity names no hull: a point under 3
    /// units wide, the pentacle hull up to 8 when the world allows it, the crouching player up to 32
    /// wide and 28 high, the player up to 32, otherwise the golem.
    static func hull(forBoxSize size: SIMD3<Float>, allowsPentacleHull: Bool) -> ClipHull {
        if size.x < 3 { return .point }
        if size.x <= 8 && allowsPentacleHull { return .hydra }
        if size.x <= 32 && size.z <= 28 { return .crouch }
        if size.x <= 32 { return .player }
        return .golem
    }

    /// The world's point hull, for `SV_PointContents`.
    var worldPointHull: HullTree { hull(.point, ofSubmodel: 0) }
}
