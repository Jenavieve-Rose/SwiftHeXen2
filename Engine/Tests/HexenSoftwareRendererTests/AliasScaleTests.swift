// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenClient
import HexenFoundation
import HexenTestSupport
import Testing

@testable import HexenSoftwareRenderer

/// Design doc T5.3: a synthetic alias model drawn with HeXen II's entity scale (every axis choice and anchor)
/// and absolute light, against the C reference's `alias` capture mode (Reference/capture_alias.c, pinned by
/// `verify_alias_scale.py --pin`). Every case starts from the same hashed screen and a cleared depth buffer;
/// each colour and depth index must equal the C's. Synthetic data only: no game files.
@Suite("Scaled and absolutely lit alias models against the C reference")
struct AliasScaleTests {
    static let modelPath = "alias-scale.mdl"
    static let capturePath = "alias-scale.bin"

    /// One case of capture_alias.c (`alias_case_t`), with what the C drew.
    struct Case {
        var pose = EntityPose(id: 1)
        var lighting = AliasLighting(ambient: 0, shade: 0)
        /// R_AliasCheckBBox's `trivial_accept`, or nil when it rejected the model.
        var acceptance: AliasAcceptance?
        var expected = TranslucentWriterFixture.background
    }

    @Test("T5.3: scaled, absolutely lit alias models match the C reference in every index")
    func scaledModelsMatchReference() throws {
        let renderer = try Self.renderer()
        let model = try AliasModel(
            data: Data(contentsOf: RendererFixture.fixtures.appending(path: Self.modelPath)), file: Self.modelPath)
        let cases = try Self.cases()
        #expect(cases.count == 9)
        #expect(cases.contains { $0.acceptance == [] } && cases.contains { $0.acceptance == [.unclipped, .distant] })
        for (index, item) in cases.enumerated() {
            let acceptance = renderer.aliasAcceptance(model, pose: item.pose)
            #expect(acceptance == item.acceptance, "case \(index): R_AliasCheckBBox's verdict differs")
            renderer.framebuffer = Self.background
            if let acceptance {
                renderer.drawAliasModel(
                    model, pose: item.pose, lighting: item.lighting, acceptance: acceptance, isViewModel: false)
            }
            let drawn = renderer.framebuffer
            let colors = zip(drawn.pixels, item.expected.pixels).count { $0 != $1 }
            let depths = zip(drawn.depth, item.expected.depth).count { $0 != $1 }
            let changed = zip(item.expected.pixels, Self.background.pixels).count { $0 != $1 }
            #expect(changed > 0 || item.acceptance == nil, "case \(index) drew nothing in C")
            #expect(colors == 0 && depths == 0, "case \(index): \(colors) colours and \(depths) depths differ")
        }
    }

    /// The fixture's hashed screen with the depth buffer cleared.
    static var background: IndexedFramebuffer {
        var screen = TranslucentWriterFixture.background
        screen.depth = Array(repeating: 0, count: screen.depth.count)
        return screen
    }

    /// A renderer over the synthetic game directory with capture_alias.c's hashed colormap, looking along +x
    /// from the origin with the full 320 by 200 view (R_ViewChanged with no status bar).
    private static func renderer() throws -> SoftwareRenderer {
        let fixture = try RendererFixture()
        try Data(TranslucentWriterFixture.colormap).write(to: fixture.directory.appending(path: "gfx/colormap.lmp"))
        let renderer = try SoftwareRenderer(assets: try GameAssets(directory: fixture.directory))
        renderer.projection = ViewProjection(viewSize: 120, fieldOfView: 90, intermission: false)
        renderer.view = ViewOrientation(camera: Camera(), screenEdges: renderer.projection.screenEdges)
        renderer.time = 0
        return renderer
    }

    private static func cases() throws -> [Case] {
        let url = RendererFixture.fixtures.appending(path: capturePath)
        var reader = BinaryReader(try Data(contentsOf: url), file: capturePath)
        try #require(try reader.readFixedLengthString(byteCount: 4) == "T53F")
        return try (0..<reader.readInt(as: Int32.self)).map { _ in try readCase(from: &reader) }
    }

    private static func readCase(from reader: inout BinaryReader) throws -> Case {
        var item = Case()
        item.pose.model = 1
        item.pose.origin = try reader.readVector3()
        item.pose.angles = try reader.readVector3()
        item.pose.frame = try reader.readInt(as: Int32.self)
        item.pose.scale = try reader.readInt(as: Int32.self)
        item.pose.drawFlags = DrawFlags(rawValue: UInt8(try reader.readInt(as: Int32.self)))
        item.pose.absoluteLight = try reader.readInt(as: Int32.self)
        item.lighting = AliasLighting(ambient: try reader.read(Int32.self), shade: try reader.read(Int32.self))
        let accept = try reader.read(Int32.self)
        item.acceptance = accept < 0 ? nil : AliasAcceptance(rawValue: Int(accept))
        item.expected = background
        for _ in 0..<(try reader.readInt(as: Int32.self)) {
            let start = try reader.readInt(as: Int32.self)
            let length = try reader.readInt(as: Int32.self)
            item.expected.pixels.replaceSubrange(start..<(start + length), with: try reader.readByteArray(length))
            let depths = try (0..<length).map { _ in try reader.read(Int16.self) }
            item.expected.depth.replaceSubrange(start..<(start + length), with: depths)
        }
        return item
    }
}
