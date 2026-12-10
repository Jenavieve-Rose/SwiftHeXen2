// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenFoundation
import HexenTestSupport
import Testing

@Suite("BSP maps")
struct BSPMapTests {
    /// Header offsets of the lumps these tests patch.
    private enum HeaderField {
        static func offset(ofLump index: Int) -> Int { 4 + 8 * index }
        static func length(ofLump index: Int) -> Int { 8 + 8 * index }
        static let textures = 2, visibility = 4, nodes = 5, clipNodes = 9, leaves = 10, surfaceEdges = 13
        static let models = 14
        /// `dmodel_t`: three vectors, then `headnode[8]` (BSPFILE.H).
        static func headNode(_ hull: Int, inModelAt modelOffset: Int) -> Int { modelOffset + 36 + 4 * hull }
    }

    private static func room() throws -> Data {
        let url = try #require(Bundle.module.url(forResource: "room", withExtension: "bsp", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    /// T2.5 (geometry and visibility).
    @Test("The reference room decodes entities, faces, leaves and contents")
    func roomGeometry() throws {
        var bytes = try Self.room()
        let leavesOffset = bytes.int32(at: HeaderField.offset(ofLump: HeaderField.leaves))
        // The retail pickup models store visibility offset zero for solid leaf zero.
        bytes.overwrite(Int32(0), at: leavesOffset + 4)
        let map = try BSPMap(data: bytes, file: "room.bsp")

        #expect(map.entities.first?.className == "worldspawn")
        #expect(try map.potentiallyVisibleSet(fromLeaf: 0).bits == [255])
        #expect(try map.potentiallyVisibleSet(fromLeaf: 1).bits == [255])
        #expect(try map.contents(at: [0, 0, 48]) == .empty)
        #expect(try map.contents(at: [64, 0, 8]) == .solid)
        #expect(map.leafIndex(containing: [0, 0, 48]) > 0)
        #expect(map.surfaceExtents.count == map.faces.count)
        for face in map.faces {
            let count = face.lightStyleCount
            #expect((count..<4).allSatisfy { face.lightStyles[$0] == BSPMap.Face.unusedLightStyle })
        }
        #expect(map.leaves.allSatisfy { $0.ambientLevels.elements.count == 4 })
        #expect(
            map.textures.compactMap { $0 }.allSatisfy { texture in
                (0..<4).allSatisfy { texture.mipLevels[$0].count == (texture.width >> $0) * (texture.height >> $0) }
            })

        for faceIndex in map.faces.indices {
            let vertexIndices = map.vertexIndices(ofFace: faceIndex)
            let bounds = map.bounds(ofFace: faceIndex)
            #expect(vertexIndices.count >= 3)
            #expect(vertexIndices.allSatisfy { bounds.contains(map.vertices[$0]) })
        }
    }

    /// T2.5 (hulls): the room's world model is given a different root in each of its seven clip hulls, so a
    /// query in each hull shows which root it read.
    @Test("Each of the eight head nodes is decoded and each hull answers from its own root")
    func eightHulls() throws {
        var bytes = try Self.room()
        let world = bytes.int32(at: HeaderField.offset(ofLump: HeaderField.models))
        let playerRoot = bytes.int32(at: HeaderField.headNode(1, inModelAt: world))
        let scorpionRoot = bytes.int32(at: HeaderField.headNode(2, inModelAt: world))
        bytes.overwrite(BSPContents.solid.rawValue, at: HeaderField.headNode(3, inModelAt: world))
        bytes.overwrite(BSPContents.empty.rawValue, at: HeaderField.headNode(4, inModelAt: world))
        bytes.overwrite(Int32(scorpionRoot), at: HeaderField.headNode(5, inModelAt: world))
        // Hulls 6 and 7 are never read by HeXen II, so a root past the clip nodes is kept as stored.
        bytes.overwrite(Int32(9_999), at: HeaderField.headNode(6, inModelAt: world))
        bytes.overwrite(BSPContents.empty.rawValue, at: HeaderField.headNode(7, inModelAt: world))
        let map = try BSPMap(data: bytes, file: "room.bsp")

        let expectedRoots: [ClipChild] = [
            .node(playerRoot), .node(scorpionRoot), .contents(.solid), .contents(.empty), .node(scorpionRoot),
            .node(9_999), .contents(.empty),
        ]
        #expect(map.world.clipHullRoots.elements == expectedRoots)
        #expect(map.world.clipRoot(of: .point) == nil)
        // The room's hull-2 tree was compiled for WinQuake's large box, so the scorpion hull is compared with
        // the golem hull that shares its root rather than with fixed answers.
        let open = SIMD3<Float>(0, 0, 48)
        let wall = SIMD3<Float>(64, 0, 8)
        for point in [open, wall] {
            #expect(try map.contents(at: point, hull: .crouch) == .solid)
            #expect(try map.contents(at: point, hull: .hydra) == .empty)
            #expect(try map.contents(at: point, hull: .golem) == map.contents(at: point, hull: .scorpion))
        }
        #expect(try map.contents(at: open, hull: .player) == .empty)
        #expect(try map.contents(at: wall, hull: .player) == .solid)
        #expect(try map.contents(at: wall, hull: .scorpion) == .solid)

        bytes.overwrite(Int32(9_999), at: HeaderField.headNode(5, inModelAt: world))
        expectMalformed(file: "room.bsp", section: "models", offset: world) {
            try BSPMap(data: bytes, file: "room.bsp")
        }
    }

    @Test(
        "The six hulls have MODEL.C's boxes, the hydra's from the mission-pack engine",
        arguments: [
            (ClipHull.point, SIMD3<Float>(0, 0, 0), SIMD3<Float>(0, 0, 0)),
            (.player, SIMD3(-16, -16, -24), SIMD3(16, 16, 32)),
            (.scorpion, SIMD3(-24, -24, -20), SIMD3(24, 24, 20)),
            (.crouch, SIMD3(-16, -16, -12), SIMD3(16, 16, 16)),
            (.hydra, SIMD3(-8, -8, -8), SIMD3(8, 8, 8)),
            (.golem, SIMD3(-48, -48, -50), SIMD3(48, 48, 50)),
        ])
    func hullSizes(hull: ClipHull, minimum: SIMD3<Float>, maximum: SIMD3<Float>) {
        #expect(hull.minimum == minimum)
        #expect(hull.maximum == maximum)
        #expect(hull.size == maximum - minimum)
    }

    @Test("Visibility rows are run-length decoded and validated at load")
    func visibilityRows() throws {
        var bytes = try Self.room()
        let leavesOffset = bytes.int32(at: HeaderField.offset(ofLump: HeaderField.leaves))
        bytes.overwrite(Int32(0), at: leavesOffset + 4)
        // One compressed row for leaf 1: a zero run of length 1.
        bytes.overwrite(Int32(bytes.count), at: HeaderField.offset(ofLump: HeaderField.visibility))
        bytes.overwrite(Int32(2), at: HeaderField.length(ofLump: HeaderField.visibility))
        bytes.overwrite(Int32(0), at: leavesOffset + 28 + 4)
        bytes.append(contentsOf: [0, 1])
        let map = try BSPMap(data: bytes, file: "room.bsp")
        #expect(try map.potentiallyVisibleSet(fromLeaf: 1).bits == [0])
        #expect(try !map.potentiallyVisibleSet(fromLeaf: 1).contains(leaf: 1))

        for badRunLength: UInt8 in [0, 2] {
            bytes[bytes.count - 1] = badRunLength
            expectMalformed(file: "room.bsp", section: "visibility") { try BSPMap(data: bytes, file: "room.bsp") }
        }
        bytes.overwrite(Int32(1), at: HeaderField.length(ofLump: HeaderField.visibility))
        expectMalformed(file: "room.bsp", section: "visibility") { try BSPMap(data: bytes, file: "room.bsp") }
    }

    /// T2.6.
    @Test(
        "Corrupt lumps and indices are reported with their lump and the offset of the bad value",
        arguments: [
            (field: "planes length", section: "planes"),
            (field: "WinQuake model records", section: "models"),
            (field: "faces offset", section: "faces"),
            (field: "first surface edge", section: "surfedges"),
            (field: "first clip node plane", section: "clipnodes"),
            (field: "first texture offset", section: "textures"),
            (field: "node cycle", section: "nodes"),
        ])
    func corruptLumps(field: String, section: String) throws {
        let good = try Self.room()
        var bytes = good
        let badValueOffset: Int
        switch field {
        case "planes length":
            // A partial record is reported at the start of the lump.
            bytes.overwrite(Int32(19), at: HeaderField.length(ofLump: 1))
            badValueOffset = good.int32(at: HeaderField.offset(ofLump: 1))
        case "WinQuake model records":
            // A 64-byte WinQuake record is a partial HeXen II one.
            bytes.overwrite(Int32(64), at: HeaderField.length(ofLump: HeaderField.models))
            badValueOffset = good.int32(at: HeaderField.offset(ofLump: HeaderField.models))
        case "faces offset":
            // A lump range outside the file is reported at its header entry.
            badValueOffset = HeaderField.offset(ofLump: 7)
            bytes.overwrite(Int32.max, at: badValueOffset)
        case "first surface edge":
            badValueOffset = good.int32(at: HeaderField.offset(ofLump: HeaderField.surfaceEdges))
            bytes.overwrite(Int32.min, at: badValueOffset)
        case "first clip node plane":
            badValueOffset = good.int32(at: HeaderField.offset(ofLump: HeaderField.clipNodes))
            bytes.overwrite(Int32.max, at: badValueOffset)
        case "first texture offset":
            badValueOffset = good.int32(at: HeaderField.offset(ofLump: HeaderField.textures)) + 4
            bytes.overwrite(Int32(1), at: badValueOffset)
        default:
            // Node 0's front child points back at node 0; the cycle is reported at the node.
            badValueOffset = good.int32(at: HeaderField.offset(ofLump: HeaderField.nodes))
            bytes.overwrite(Int16(0), at: badValueOffset + 4)
        }
        expectMalformed(file: "broken.bsp", section: section, offset: badValueOffset) {
            try BSPMap(data: bytes, file: "broken.bsp")
        }
    }

    @Test("An empty file is rejected")
    func emptyFile() {
        expectMalformed(file: "empty.bsp") { try BSPMap(data: Data(), file: "empty.bsp") }
    }

    /// T2.7 (map).
    @Test(
        "Retail levels decode with the expected sizes", .tags(.retailData), .enabled(if: RetailData.isAvailable),
        arguments: [(name: "demo1", faces: 4802, leaves: 1473, models: 100, entities: 670)])
    func retailLevel(name: String, faces: Int, leaves: Int, models: Int, entities: Int) throws {
        let assets = try GameAssets(directory: try #require(RetailData.directory))
        let map = try assets.map(named: name)
        #expect(map.faces.count == faces)
        #expect(map.leaves.count == leaves)
        #expect(map.submodels.count == models)
        #expect(map.entities.count == entities)
        #expect(map.entities.first?.className == "worldspawn")
        let start = try #require(map.entities.first { $0.className == "info_player_start" }?["origin"])
        let origin = SIMD3<Float>(start.split(separator: " ").compactMap { Float($0) }.prefix(3))
        #expect(try map.contents(at: origin) == .empty, "The player starts in open space")
        #expect(try map.contents(at: origin, hull: .player) == .empty, "and fits there standing")
        #expect(map.lightLevel(at: origin, styleValues: Array(repeating: 256, count: 64)) > 0)
    }

    /// T2.7: `demo2` has 42,747 clip nodes, so children past 32,767 wrap in their 16-bit fields.
    @Test("Clip children past 32,767 decode as wrapped nodes", .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func wrappedClipNodes() throws {
        let assets = try GameAssets(directory: try #require(RetailData.directory))
        let map = try assets.map(named: "demo2")
        #expect(map.clipNodes.count == 42_747)
        let wrapped = map.clipNodes.flatMap { [$0.front, $0.back] }.filter {
            if case .wrappedNode = $0 { true } else { false }
        }
        #expect(wrapped.count > 0)
        #expect(wrapped.allSatisfy { ($0.nodeIndex ?? 0) > Int(Int16.max) })
        // The player hull's tree ends before the wrap, so it reads the same either way.
        #expect(map.submodels[0].clipRoot(of: .golem) == .node(35_221))
    }
}
