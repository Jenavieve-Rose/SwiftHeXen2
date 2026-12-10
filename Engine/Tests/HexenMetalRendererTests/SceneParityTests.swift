// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenClient
import HexenSoftwareRenderer
import HexenTestSupport
import Metal
import Testing

@testable import HexenMetalRenderer

/// Both renderers fed the same reference demo frames, compared screen against screen. crusader-village1's
/// frames 230 and 1000 look through translucent water and carry translucent particles.
@Suite(
    "Metal against software", .tags(.retailData, .parity),
    .enabled(if: MetalTestSupport.hasDemos))
@MainActor
struct SceneParityTests {
    /// The two renderers' screens at one demo frame.
    struct Pair {
        let frame: RenderFrame
        let software: [RenderStage: IndexedFramebuffer]
        let softwareScreen: IndexedFramebuffer
        let metal: TargetSnapshot
        let viewRect: PixelRect
        /// The Metal renderer's 2D layer: below 256, an index the layer drew.
        let layer: [UInt16]
    }

    /// Plays `demo`, drawing every frame with both renderers, and keeps the pairs at its checkpoints.
    static func pairs(demo: String) throws -> [Int: Pair] {
        let checkpoints = checkpoints[demo] ?? []
        let assets = try MetalTestSupport.assets()
        let software = try SoftwareRenderer(assets: assets)
        let metal = try MetalRenderer(assets: assets)
        software.settings.notifyTime = 0
        metal.settings.notifyTime = 0
        let recorder = StageRecorder()
        recorder.attach(to: software)
        let target = try OffscreenPresentationTarget(device: metal.device, width: 320, height: 240)
        var pairs: [Int: Pair] = [:]
        let last = checkpoints.max() ?? 0
        try MetalTestSupport.playDemo(demo, assets: assets) { frame in
            software.render(frame)
            try metal.render(frame, to: target)
            metal.waitUntilIdle()
            if checkpoints.contains(frame.number) {
                pairs[frame.number] = Pair(
                    frame: frame, software: recorder.screens, softwareScreen: software.framebuffer,
                    metal: try metal.readTargets(), viewRect: metal.viewRect, layer: layer(of: frame, metal))
            }
            return frame.number < last
        }
        return pairs
    }

    /// The 2D layer the frame was composed with, drawn again on a copy of the overlay so the run is not changed.
    static func layer(of frame: RenderFrame, _ metal: MetalRenderer) -> [UInt16] {
        let overlay = metal.overlay
        defer { metal.overlay = overlay }
        let lines = ViewProjection.statusBarLines(
            viewSize: metal.settings.viewSize, intermission: frame.hud.intermission != 0)
        return metal.drawLayer(frame.hud, lines: lines, viewRect: metal.viewRect)
    }

    /// The checkpoint frames each demo is compared at: the software renderer's retail checkpoints (T5.5).
    static let checkpoints: [String: Set<Int>] = [
        "paladin-demo1": [32, 128, 256], "crusader-village1": [32, 128, 230, 256, 1000],
        "paladin-rider1a": [32, 128, 256],
    ]
    nonisolated static let demos = ["paladin-demo1", "crusader-village1", "paladin-rider1a"]
    private static var cache: [String: [Int: Pair]] = [:]

    static func cachedPairs(_ demo: String) throws -> [Int: Pair] {
        if let pairs = cache[demo] { return pairs }
        let pairs = try pairs(demo: demo)
        cache[demo] = pairs
        return pairs
    }

    @Test("T7.4: every status bar pixel the 2D layer draws below the view is identical to software", arguments: demos)
    func statusBar(demo: String) throws {
        let pairs = try Self.cachedPairs(demo)
        #expect(pairs.count == Self.checkpoints[demo]?.count)
        for (number, pair) in pairs {
            // At viewsize 100 the bar takes the rows below the view (SCR_CalcRefdef). Neither renderer clears the
            // rest of that strip the same way (the software screen keeps old pixels), so the pixels the 2D layer
            // draws are compared; HeXen II's own bar, which covers the whole strip, is Phase 8's.
            let rows = pair.viewRect.bottom..<200
            #expect(rows.count >= 46, "\(demo) frame \(number): the bar takes \(rows.count) rows")
            let drawn = (rows.lowerBound * 320..<rows.upperBound * 320).filter { pair.layer[$0] < 256 }
            #expect(drawn.count > 500, "\(demo) frame \(number): the bar draws \(drawn.count) pixels")
            let differing = drawn.count(where: { pair.softwareScreen.pixels[$0] != pair.metal.screen[$0] })
            #expect(differing == 0, "\(demo) frame \(number): \(differing) status bar pixels differ")
        }
    }

    @Test("T7.5: named scene probes match, translucent water included", arguments: demos)
    func sceneProbes(demo: String) throws {
        var flatRegions = 0
        for (number, pair) in try Self.cachedPairs(demo).sorted(by: { $0.key < $1.key }) {
            let probes = SceneProbes(pair: pair)
            let name = "\(demo) frame \(number)"
            #expect(probes.holes == 0, "\(name): \(probes.holes) undrawn view pixels are not single-pixel cracks")
            #expect(probes.cracks <= 2, "\(name): \(probes.cracks) T-junction cracks")
            flatRegions += probes.flatRegions.count
            #expect(probes.flatMismatches.isEmpty, "\(name): flat regions differ at \(probes.flatMismatches)")
            #expect(probes.worldFaceMatch >= 0.9, "\(name): world faces match \(probes.worldFaceMatch)")
            #expect(probes.viewMatch >= 0.9, "\(name): view matches \(probes.viewMatch)")
        }
        #expect(flatRegions >= 50, "\(demo): \(flatRegions) flat-region probes")
    }
}

/// The probes T7.5 names, worked out for one pair of screens.
///
/// - **Undrawn**: view pixels no object drew. The world is sealed, so a hole is a failure. A single pixel whose
///   four neighbours are drawn is a crack where one face's vertex lies on another's edge (a T-junction): the
///   GPU rasterizes the two edges separately, WinQuake's edge list does not, and GLQuake shows the same cracks.
/// - **Flat regions**: the centres of 5 by 5 blocks the software renderer filled with one index. A texel edge
///   landing a pixel or two apart cannot change these, so every one must be identical. (3 by 3 blocks are not
///   enough: on a dithered dark texture a one-texel shift flips them.)
/// - **World faces** and **view**: the share of identical indices over world faces and over the whole view.
///   WinQuake interpolates textures affinely across 16-pixel spans and snaps model vertices to whole pixels;
///   the GPU samples every pixel centre, so texel boundaries may land one pixel apart.
@MainActor
struct SceneProbes {
    let cracks: Int
    let holes: Int
    let flatRegions: [SIMD2<Int>]
    let flatMismatches: [SIMD2<Int>]
    let worldFaceMatch: Double
    let viewMatch: Double

    init(pair: SceneParityTests.Pair) {
        let software = pair.software[.particles]?.pixels ?? []
        let metal = pair.metal
        let rect = pair.viewRect
        var undrawn: [SIMD2<Int>] = []
        var worldTotal = 0
        var worldSame = 0
        var viewSame = 0
        for y in rect.y..<rect.bottom {
            for x in rect.x..<rect.right {
                let object = metal.object(x: x, y: y)
                let same = software.indices.contains(y * 320 + x) && software[y * 320 + x] == metal.index(x: x, y: y)
                if object == .none { undrawn.append(SIMD2(x, y)) }
                if same { viewSame += 1 }
                if object.kind == .worldFace {
                    worldTotal += 1
                    if same { worldSame += 1 }
                }
            }
        }
        var flat: [SIMD2<Int>] = []
        for y in stride(from: rect.y + 2, to: rect.bottom - 2, by: 3) {
            for x in stride(from: rect.x + 2, to: rect.right - 2, by: 3) {
                let centre = software[y * 320 + x]
                let uniform = (-2...2).allSatisfy { dy in
                    (-2...2).allSatisfy { software[(y + dy) * 320 + x + $0] == centre }
                }
                if uniform { flat.append(SIMD2(x, y)) }
            }
        }
        let isCrack = { (pixel: SIMD2<Int>) in
            [SIMD2(-1, 0), SIMD2(1, 0), SIMD2(0, -1), SIMD2(0, 1)].allSatisfy {
                let neighbour = pixel &+ $0
                return (rect.x..<rect.right).contains(neighbour.x) && (rect.y..<rect.bottom).contains(neighbour.y)
                    && metal.object(x: neighbour.x, y: neighbour.y) != .none
            }
        }
        cracks = undrawn.count(where: isCrack)
        holes = undrawn.count - cracks
        flatRegions = flat
        flatMismatches = flat.filter { software[$0.y * 320 + $0.x] != metal.index(x: $0.x, y: $0.y) }
        worldFaceMatch = Double(worldSame) / Double(max(worldTotal, 1))
        viewMatch = Double(viewSame) / Double(max(rect.width * rect.height, 1))
    }
}
