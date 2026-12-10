// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenClient
import HexenFoundation
import Testing

@testable import HexenSoftwareRenderer

/// Design doc T5.2: each translucent writer draws the C reference's inputs over the fixture's screen through its
/// synthetic tint tables, and every colour and depth index must equal what Reference/translated/ drew
/// (TranslucentWriterFixture). Synthetic data only: no game files.
@Suite("Translucent writers against the C reference")
struct TranslucentWriterTests {
    typealias Fixture = TranslucentWriterFixture

    @Test("T5.2: the translucent writers match the translated assembly in every index")
    func writersMatchReference() throws {
        let fixture = try Fixture()
        let kinds = Set(fixture.records.map(\.kind))
        #expect(kinds.count == 6, "the fixture lacks a writer")
        for (index, record) in fixture.records.enumerated() {
            var input = record.input
            let drawn = try draw(record.kind, input: &input)
            #expect(input.isAtEnd, "record \(index) (\(record.kind)) has unread inputs")
            let expected = Fixture.expected(record)
            let colors = zip(drawn.pixels, expected.pixels).count { $0 != $1 }
            let depths = zip(drawn.depth, expected.depth).count { $0 != $1 }
            let first = drawn.pixels.indices.first {
                drawn.pixels[$0] != expected.pixels[$0] || drawn.depth[$0] != expected.depth[$0]
            }
            #expect(
                colors == 0 && depths == 0,
                "record \(index) (\(record.kind)): \(colors) colours and \(depths) depths differ, first at \(first ?? -1)"
            )
        }
    }

    private func draw(_ kind: Fixture.Kind, input: inout BinaryReader) throws -> IndexedFramebuffer {
        switch kind {
        case .textured, .turbulent: try drawWorldSpans(turbulent: kind == .turbulent, input: &input)
        case .sprite: try drawSprite(input: &input)
        case .particles: try drawParticles(input: &input)
        case .aliasTranslucent: try drawAlias(mode: .translucent, input: &input)
        case .aliasSpecial: try drawAlias(mode: .specialTranslucent, input: &input)
        }
    }

    // TranslucentSpans.drawTextured (D_DrawSpans16T) or TurbulentSpans.drawTranslucent (Turbulent8 with
    // r_transwater on a SURF_TRANSLUCENT surface), blending through `mainTransTable`.
    private func drawWorldSpans(turbulent: Bool, input: inout BinaryReader) throws -> IndexedFramebuffer {
        let (texture, gradients) = try input.readSurface()
        let triples = try input.readSpanTriples()
        let spans = triples.indices.map { index in
            Span(
                u: triples[index].x, v: triples[index].y, count: triples[index].z,
                next: index + 1 < triples.count ? index + 1 : nil)
        }
        let background = Fixture.background
        var target = TranslucentSpans.Target(
            pixels: background.pixels, depth: background.depth, rowWidth: Fixture.width, table: Fixture.surfaceTable)
        var visibility = TranslucentSpans.Visibility(width: Fixture.width)
        if turbulent {
            let time = Double(bitPattern: try input.read(UInt64.self))
            TurbulentSpans.drawTranslucent(
                spans: spans, first: 0, gradients: gradients, texture: texture.pixels, tables: TurbulenceTables(),
                time: time, target: &target, visibility: &visibility)
        } else {
            TranslucentSpans.drawTextured(
                spans: spans, first: 0, gradients: gradients, texture: texture.pixels, textureWidth: texture.width,
                target: &target, visibility: &visibility)
        }
        var screen = background
        screen.pixels = target.pixels
        screen.depth = target.depth
        return screen
    }

    // SpriteRasterizer.drawTranslucentSpans (D_SpriteDrawSpansT) over the list as the C left it, end marker
    // included.
    private func drawSprite(input: inout BinaryReader) throws -> IndexedFramebuffer {
        let (image, gradients) = try input.readSurface()
        var rasterizer = SpriteRasterizer()
        for (index, triple) in try input.readSpanTriples().enumerated() {
            rasterizer.spans[index] = SpriteSpan(u: triple.x, v: triple.y, count: triple.z)
        }
        var screen = Fixture.background
        rasterizer.drawTranslucentSpans(
            image: image, gradients: SpriteGradients(gradients), table: Fixture.surfaceTable, into: &screen)
        return screen
    }

    // SoftwareRenderer.drawParticles (D_DrawParticle) from the camera at the origin looking along +x, with the
    // projection the C was given: the record carries it and it must be the Swift view's.
    private func drawParticles(input: inout BinaryReader) throws -> IndexedFramebuffer {
        let rendererFixture = try RendererFixture()
        let renderer = try SoftwareRenderer(assets: rendererFixture.assets)
        renderer.projection = ViewProjection(viewSize: 120, fieldOfView: 90, intermission: false)
        renderer.view = ViewOrientation(camera: Camera(), screenEdges: renderer.projection.screenEdges)
        let projection = renderer.projection
        let floats = try (0..<4).map { _ in try input.readFloat() }
        #expect(floats == [projection.xCenter, projection.yCenter, projection.xScaleShrink, projection.yScaleShrink])
        let sizes = try (0..<5).map { _ in try input.readInt(as: Int32.self) }
        #expect(
            sizes == [
                Int(projection.particleMinimumSize), Int(projection.particleMaximumSize),
                Int(projection.particleSizeShift), projection.particleRight, projection.particleBottom,
            ])
        #expect(renderer.view.origin == .zero && renderer.view.forward == SIMD3(1, 0, 0))
        let particles = try (0..<input.readInt(as: Int32.self)).map { _ in
            Particle(origin: try input.readVector3(), color: try input.readInt(as: Int32.self))
        }
        renderer.framebuffer = Fixture.background
        renderer.aliasState.tints.models = Fixture.modelTable
        renderer.drawParticles(particles)
        return renderer.framebuffer
    }

    // AliasRasterizer.drawSubdivided or drawSpans (D_PolysetDrawT's two paths), one triangle at a time, in
    // the translucent (DRF_TRANSLUCENT) or special (EF_SPECIAL_TRANS) mode.
    private func drawAlias(mode: AliasDrawMode, input: inout BinaryReader) throws -> IndexedFramebuffer {
        var setup = AliasDrawSetup()
        setup.skin = try input.readByteArray(64 * 64)
        setup.skinWidth = 64
        setup.seamAdjust = 32 << 16
        setup.colormap = Fixture.colormap
        setup.mode = mode
        setup.tints = AliasTintTables(surfaces: Fixture.surfaceTable, models: Fixture.modelTable)
        var rasterizer = AliasRasterizer()
        var screen = Fixture.background
        for _ in 0..<(try input.readInt(as: Int32.self)) {
            let subdivides = try input.read(Int32.self) != 0
            let facesFront = try input.read(Int32.self) != 0
            let corners = try (0..<3).map { _ in try input.readFinalVertex() }
            if subdivides {
                rasterizer.drawSubdivided(
                    corners[0], corners[1], corners[2], facesFront: facesFront, setup: setup, into: &screen)
            } else {
                rasterizer.drawSpans(
                    corners[0], corners[1], corners[2], facesFront: facesFront, setup: setup, into: &screen)
            }
        }
        return screen
    }
}
