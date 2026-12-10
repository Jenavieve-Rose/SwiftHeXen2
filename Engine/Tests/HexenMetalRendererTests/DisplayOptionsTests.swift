// SPDX-License-Identifier: GPL-2.0-or-later
// The Metal renderer's display options: filling the window with square 2D pixels (vkQuake's console-scaled
// canvases), Hor+ (AdaptFovx), the render resolutions, and the HUD styles (scr_hudstyle, scr_sbaralpha).
import HexenAssets
import HexenClient
import HexenSoftwareRenderer
import HexenTestSupport
import Metal
import Testing

@testable import HexenMetalRenderer

@Suite(
    "Metal display options", .tags(.retailData),
    .enabled(if: MetalTestSupport.hasDemos))
@MainActor
struct DisplayOptionsTests {
    private static func layout(_ width: Int, _ height: Int, fill: Bool) -> PresentationLayout {
        PresentationLayout(
            pointWidth: Double(width), pointHeight: Double(height), backingScale: 1,
            scaling: fill ? .fill : .aspectCorrect)
    }

    @Test("Filling the window scales the HUD as vkQuake does, about 0.0026 of the height; 4:3 keeps WinQuake's")
    func canvasGeometry() throws {
        let renderer = try MetalRenderer(assets: try MetalTestSupport.assets())
        #expect(renderer.canvasGeometry(for: Self.layout(1920, 1080, fill: false)) == .classic)
        renderer.display.fillsWindow = true
        let wide = renderer.canvasGeometry(for: Self.layout(1920, 1080, fill: true))
        #expect(wide.width == 640 && wide.height == 360)
        #expect(abs(wide.pixelAspect - 1) < 0.01)
        let retina = renderer.canvasGeometry(for: Self.layout(2880, 1800, fill: true))
        #expect(retina.width == 576 && retina.height == 360)
        let small = renderer.canvasGeometry(for: Self.layout(640, 400, fill: true))
        #expect(small.width == 640 && small.height == 400)
        renderer.display.hudScale = 2
        let large = renderer.canvasGeometry(for: Self.layout(5120, 2880, fill: true))
        #expect(large.width <= 1280 && large.height <= 1024)
    }

    @Test("Resolutions: the 2D layer's own pixels, native, or a number of rows at the image's shape")
    func renderSizes() throws {
        let renderer = try MetalRenderer(assets: try MetalTestSupport.assets())
        renderer.display.fillsWindow = true
        let layout = Self.layout(1920, 1080, fill: true)
        try renderer.prepareTargets(for: layout)
        renderer.resolution = .lines(720)
        var size = renderer.renderSize(for: layout)
        #expect(size.width == 1280 && size.height == 720)
        renderer.resolution = .lines(4000)
        size = renderer.renderSize(for: layout)
        #expect(size.width == 1920 && size.height == 1080)
        renderer.resolution = .classic
        size = renderer.renderSize(for: layout)
        #expect(size.width == 640 && size.height == 360)
    }

    @Test(
        "The classic and translucent HUD styles draw demo1 filling a 16:9 window",
        arguments: [HUDStyle.classic, .translucent])
    func stylesDraw(style: HUDStyle) throws {
        try drawsFillingTheWindow(style)
    }

    /// Ledger row L-33: vkQuake's modern HUD was Quake's and is gone (design doc D-40). `scr_hudstyle`
    /// 2 no longer names a style, so the app draws the classic bar; the translucent bar shows only HeXen II's
    /// bar backgrounds see-through, all within the bar's 46 rows.
    @Test("Quake's modern HUD is gone; the translucent bar is see-through only in its backgrounds")
    func modernStyleIsGone() throws {
        #expect(HUDStyle.allCases == [.classic, .translucent])
        #expect(HUDStyle(rawValue: 2) == nil)
        let layer = try drawsFillingTheWindow(.translucent)
        let barTop = (432 - Int(StatusBarControls.topHeight)) * 768
        #expect(layer[..<barTop].allSatisfy { $0 < 512 })
        #expect(layer[barTop...].contains { $0 < 256 })
    }

    @discardableResult
    private func drawsFillingTheWindow(_ style: HUDStyle) throws -> [UInt16] {
        let assets = try MetalTestSupport.assets()
        let renderer = try MetalRenderer(assets: assets)
        renderer.display.fillsWindow = true
        renderer.display.hudStyle = style
        renderer.resolution = .native
        let target = try OffscreenPresentationTarget(
            device: renderer.device, width: 768, height: 432, scaling: .fill)
        var layer: [UInt16] = []
        try MetalTestSupport.playDemo("paladin-demo1", assets: assets) { frame in
            guard frame.number == 128 else { return true }
            let outcome = try renderer.render(frame, to: target)
            #expect(outcome == .rendered)
            renderer.waitUntilIdle()
            layer = renderer.drawLayer(frame.hud, lines: 48, viewRect: renderer.viewRect)
            return false
        }
        #expect(renderer.canvas.width == 768 && renderer.canvas.height == 432)
        // Classic stops the view above the bar; the others fill the screen behind the HUD.
        #expect((renderer.viewRect.height == 432) == style.viewFillsScreen)
        // The translucent bar's backgrounds are see-through.
        let seeThrough = layer.count { $0 >= 512 }
        #expect((seeThrough > 0) == (style != .classic), "see-through pixels: \(seeThrough)")
        let pixels = target.pixels()
        // The window is filled: no black bars at the left and right edges.
        #expect(pixels[216 * 768] & 0x00FF_FFFF != 0 || pixels[216 * 768 + 767] & 0x00FF_FFFF != 0)
        return layer
    }
}
