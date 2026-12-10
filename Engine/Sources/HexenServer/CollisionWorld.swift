// SPDX-License-Identifier: GPL-2.0-or-later
// Collision follows Raven's WORLD.C (SV_HullForEntity, SV_ClipMoveToEntity, SV_ClipToLinks,
// SV_MoveBounds, SV_Move, SV_PointContents, SV_TestEntityPosition, SV_LinkEdict, SV_FindTouchedLeafs)
// and MATHLIB.C (BoxOnPlaneSide, AngleVectors).
import HexenAssets
import HexenFoundation
import HexenVM

/// The level's solid geometry and where every entity sits in it.
///
/// Every query reads only the map and the entity fields it is given; nothing here runs HexenC.
struct CollisionWorld: Sendable {
    /// `MAX_ENT_LEAFS`: the most world leaves an entity is recorded in.
    static let maximumLeavesPerEntity = 16

    let map: BSPMap
    let hulls: MapHulls
    let fields: CollisionFields
    private(set) var areas: AreaTree
    /// The visible world leaves, numbered from 0, that each entity's bounds touch.
    private(set) var touchedLeaves: [EntityID: [Int]] = [:]

    init(map: BSPMap, fields: CollisionFields) {
        self.map = map
        self.fields = fields
        hulls = MapHulls(map)
        let bounds = map.world.cullingBounds
        areas = AreaTree(minimum: bounds.minimum, maximum: bounds.maximum)
    }

    // MARK: Points

    /// `SV_PointContents`: what fills a point of the world, with currents reported as water.
    func pointContents(at point: SIMD3<Float>) -> BSPContents {
        let contents = truePointContents(at: point)
        return (BSPContents.currentDown.rawValue...BSPContents.current0.rawValue).contains(contents.rawValue)
            ? .water : contents
    }

    func truePointContents(at point: SIMD3<Float>) -> BSPContents {
        hulls.worldPointHull.contents(at: point)
    }

    // MARK: Traces

    /// `SV_HullForEntity`: the hull to sweep a box through, and the offset that puts the box's
    /// coordinates into the hull's. For a brush model the moving entity's `hull` picks the hull;
    /// otherwise the box size does. A monster's box is never offset sideways.
    func hull(
        of entity: EntityID, boxMinimum: SIMD3<Float>, boxMaximum: SIMD3<Float>, moving: EntityID,
        in store: EntityStore
    ) throws(VirtualMachineError.Fault) -> (hull: HullTree, offset: SIMD3<Float>) {
        guard store.solid(entity, fields) == .bsp else {
            let hull = HullTree.box(
                minimum: store[entity, fields.minimum] - boxMaximum, maximum: store[entity, fields.maximum] - boxMinimum
            )
            return (hull, store[entity, fields.origin])
        }
        guard store.moveType(entity, fields) == .push else { throw .programError("SOLID_BSP without MOVETYPE_PUSH") }
        let modelIndex = Int(store[entity, fields.modelIndex].truncatedToInt32)
        guard (1...hulls.submodelCount).contains(modelIndex) else {
            throw .programError("MOVETYPE_PUSH with a non bsp model")
        }
        let requested = fields.hull.map { Int(store[moving, $0].truncatedToInt32) } ?? 0
        let choice: ClipHull
        if requested != 0 {
            guard let named = ClipHull(rawValue: requested - 1) else {
                throw .programError("hull \(requested) is null")
            }
            choice = named
        } else {
            let allowsPentacles = Int(store[.world, fields.spawnFlags].truncatedToInt32) & 1 != 0
            choice = MapHulls.hull(forBoxSize: boxMaximum - boxMinimum, allowsPentacleHull: allowsPentacles)
        }
        let hull = hulls.hull(choice, ofSubmodel: modelIndex - 1)
        var offset = hull.clipMinimum - boxMinimum
        if store.flags(moving, fields).contains(.monster) {
            offset.x = 0
            offset.y = 0
        }
        return (hull, offset + store[entity, fields.origin])
    }

    /// `SV_ClipMoveToEntity`: sweeps a box against one entity alone. A brush model turned more than
    /// a degree is traced in its own frame (`sys_quake2`, on by default).
    func clipMove(
        to entity: EntityID, from start: SIMD3<Float>, minimum: SIMD3<Float>, maximum: SIMD3<Float>,
        to end: SIMD3<Float>, kind: MoveKind, moving: EntityID, in store: EntityStore
    ) throws(VirtualMachineError.Fault) -> TraceResult {
        let (hull, offset) = try hull(of: entity, boxMinimum: minimum, boxMaximum: maximum, moving: moving, in: store)
        var localStart = start - offset
        var localEnd = end - offset
        let angles = store[entity, fields.angles]
        let isTurned = abs(angles.x) > 1 || abs(angles.y) > 1 || abs(angles.z) > 1
        let isRotated = store.solid(entity, fields) == .bsp && isTurned
        if isRotated {
            localStart = Self.rotate(localStart, by: angles)
            localEnd = Self.rotate(localEnd, by: angles)
        }
        // Until something is hit, the end position is the world-space end, as C fills it in first.
        var result = hull.trace(from: localStart, to: localEnd, unobstructedEnd: end)
        if kind == .water && pointContents(at: result.endPosition) != .water {
            result.endPosition = localStart
            result.fraction = 0
        }
        if isRotated && result.fraction != 1 {
            result.endPosition = Self.rotate(result.endPosition, by: SIMD3<Float>.zero - angles)
            result.planeNormal = Self.rotate(result.planeNormal, by: SIMD3<Float>.zero - angles)
        }
        if result.fraction != 1 { result.endPosition += offset }
        if result.fraction < 1 || result.startSolid { result.entity = entity }
        return result
    }

    /// `SV_Move`: sweeps a box through the world and every solid entity near its path.
    ///
    /// `passing` is never hit, nor are entities it owns or that own it. HexenC that traces from no
    /// entity passes the world, so those traces also skip everything the world owns. `passing` also
    /// chooses the world's hull (`SV_HullForEntity`'s `move_ent`).
    func move(
        from start: SIMD3<Float>, minimum: SIMD3<Float>, maximum: SIMD3<Float>, to end: SIMD3<Float>,
        kind: MoveKind, passing: EntityID, in store: EntityStore
    ) throws(VirtualMachineError.Fault) -> TraceResult {
        var clip = MoveClip(
            start: start, end: end, minimum: minimum, maximum: maximum, kind: kind, passing: passing,
            trace: try clipMove(
                to: .world, from: start, minimum: minimum, maximum: maximum, to: end, kind: kind, moving: passing,
                in: store))
        if kind == .missile || kind == .phase {
            clip.monsterMinimum = SIMD3(repeating: -15)
            clip.monsterMaximum = SIMD3(repeating: 15)
        }
        for axis in 0..<3 {
            let (low, high) = end[axis] > start[axis] ? (start[axis], end[axis]) : (end[axis], start[axis])
            clip.boxMinimum[axis] = low + clip.monsterMinimum[axis] - 1
            clip.boxMaximum[axis] = high + clip.monsterMaximum[axis] + 1
        }
        try clipToLinks(node: 0, &clip, in: store)
        return clip.trace
    }

    /// `SV_TestEntityPosition`: whether an entity's box at its origin is stuck in something.
    func isStuck(_ entity: EntityID, in store: EntityStore) throws(VirtualMachineError.Fault) -> Bool {
        let origin = store[entity, fields.origin]
        let trace = try move(
            from: origin, minimum: store[entity, fields.minimum], maximum: store[entity, fields.maximum], to: origin,
            kind: .normal, passing: entity, in: store)
        return trace.startSolid
    }

    /// `SV_ClipToLinks`: clips the move against the solid entities of one area node and below.
    private func clipToLinks(node index: Int, _ clip: inout MoveClip, in store: EntityStore)
        throws(VirtualMachineError.Fault)
    {
        let node = areas.nodes[index]
        for touch in node.solids {
            guard let solid = store.solid(touch, fields), solid != .notSolid, touch != clip.passing else { continue }
            guard solid != .trigger else { throw .programError("Trigger in clipping list") }
            if (clip.kind == .noMonsters || clip.kind == .phase) && solid != .bsp { continue }
            guard clip.overlaps(store[touch, fields.absoluteMinimum], store[touch, fields.absoluteMaximum]) else {
                continue
            }
            if store[clip.passing, fields.size].x != 0 && store[touch, fields.size].x == 0 { continue }
            if clip.trace.allSolid { return }
            if store[touch, fields.owner] == clip.passing || store[clip.passing, fields.owner] == touch { continue }
            let isMonster = store.flags(touch, fields).contains(.monster)
            var trace = try clipMove(
                to: touch, from: clip.start, minimum: isMonster ? clip.monsterMinimum : clip.minimum,
                maximum: isMonster ? clip.monsterMaximum : clip.maximum, to: clip.end, kind: clip.kind, moving: touch,
                in: store)
            if trace.allSolid || trace.startSolid || trace.fraction < clip.trace.fraction {
                trace.entity = touch
                trace.startSolid = trace.startSolid || clip.trace.startSolid
                clip.trace = trace
            } else if trace.startSolid {
                clip.trace.startSolid = true
            }
        }
        guard let axis = node.axis, let children = node.children else { return }
        if clip.boxMaximum[axis] > node.distance { try clipToLinks(node: children.above, &clip, in: store) }
        if clip.boxMinimum[axis] < node.distance { try clipToLinks(node: children.below, &clip, in: store) }
    }

    // MARK: Linking

    /// The part of `SV_LinkEdict` that files an entity: its absolute bounds, the world leaves it
    /// touches and its area node. The world and free entities are never linked. Returns whether
    /// the entity went into an area node, which a non-solid entity does not.
    @discardableResult
    mutating func link(_ entity: EntityID, in store: inout EntityStore) -> Bool {
        unlink(entity)
        guard !entity.isWorld, !store.isFree(entity) else { return false }
        var (minimum, maximum) = Self.absoluteBounds(of: entity, in: store, fields)
        // Items are easier to pick up, even off shelves, with bounds grown sideways.
        let growth: SIMD3<Float> = store.flags(entity, fields).contains(.item) ? SIMD3(15, 15, 0) : SIMD3(repeating: 1)
        minimum -= growth
        maximum += growth
        store[entity, fields.absoluteMinimum] = minimum
        store[entity, fields.absoluteMaximum] = maximum
        if store[entity, fields.modelIndex] != 0 {
            var leaves: [Int] = []
            findTouchedLeaves(map.world.pointHullRoot, minimum, maximum, into: &leaves)
            touchedLeaves[entity] = leaves
        } else {
            touchedLeaves[entity] = []
        }
        // C files any value but SOLID_NOT, and only SOLID_TRIGGER among the triggers.
        guard store[entity, fields.solid] != Float(SolidKind.notSolid.rawValue) else { return false }
        let isTrigger = store[entity, fields.solid] == Float(SolidKind.trigger.rawValue)
        areas.insert(entity, minimum: minimum, maximum: maximum, isTrigger: isTrigger)
        return true
    }

    /// The box an entity fills: its bounds at its origin, or, for a turned brush model (QUAKE2RJ), a
    /// cube reaching as far as its farthest bound in every direction.
    static func absoluteBounds(
        of entity: EntityID, in store: EntityStore, _ fields: CollisionFields
    ) -> (SIMD3<Float>, SIMD3<Float>) {
        let origin = store[entity, fields.origin]
        let minimum = store[entity, fields.minimum]
        let maximum = store[entity, fields.maximum]
        guard store[entity, fields.solid] == Float(SolidKind.bsp.rawValue), store[entity, fields.angles] != .zero else {
            return (origin + minimum, origin + maximum)
        }
        var reach: Float = 0
        for axis in 0..<3 {
            reach = max(reach, abs(minimum[axis]), abs(maximum[axis]))
        }
        return (origin - SIMD3(repeating: reach), origin + SIMD3(repeating: reach))
    }

    mutating func unlink(_ entity: EntityID) {
        areas.remove(entity)
    }

    /// `SV_FindTouchedLeafs`: the non-solid world leaves the bounds reach, at most 16.
    private func findTouchedLeaves(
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

/// `moveclip_t`: one `SV_Move` in progress.
private struct MoveClip {
    let start: SIMD3<Float>, end: SIMD3<Float>, minimum: SIMD3<Float>, maximum: SIMD3<Float>
    let kind: MoveKind
    let passing: EntityID
    var trace: TraceResult
    /// The box used against monsters: larger for missiles.
    var monsterMinimum: SIMD3<Float>
    var monsterMaximum: SIMD3<Float>
    var boxMinimum = SIMD3<Float>.zero
    var boxMaximum = SIMD3<Float>.zero

    init(
        start: SIMD3<Float>, end: SIMD3<Float>, minimum: SIMD3<Float>, maximum: SIMD3<Float>, kind: MoveKind,
        passing: EntityID, trace: TraceResult
    ) {
        self.start = start
        self.end = end
        self.minimum = minimum
        self.maximum = maximum
        self.kind = kind
        self.passing = passing
        self.trace = trace
        monsterMinimum = minimum
        monsterMaximum = maximum
    }

    func overlaps(_ minimum: SIMD3<Float>, _ maximum: SIMD3<Float>) -> Bool {
        !any(boxMinimum .> maximum) && !any(boxMaximum .< minimum)
    }
}
