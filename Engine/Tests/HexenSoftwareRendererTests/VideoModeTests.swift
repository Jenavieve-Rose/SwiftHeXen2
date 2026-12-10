// SPDX-License-Identifier: GPL-2.0-or-later
// Video modes, checked against vid_win.c (`vid.aspect`), d_surf.c (D_SurfaceCacheForRes), console.c
// (Con_CheckResize), sbar.c and menu.c (the `(vid.width - 320) >> 1` centring) and vkQuake's AdaptFovx.
import CryptoKit
import Foundation
import HexenAssets
import HexenClient
import HexenHost
import HexenTestSupport
import Testing

@testable import HexenSoftwareRenderer

@Suite("Video modes")
struct VideoModeTests {
    @Test("Every mode is shown 4:3, so vid.aspect is its height over width times 4/3")
    func pixelAspect() {
        #expect(ScreenGeometry.classic.pixelAspect == Float(Double(Float(200) / Float(320)) * (320.0 / 240.0)))
        #expect(ScreenGeometry(width: 640, height: 480).pixelAspect == 1)
        #expect(ScreenGeometry(width: 320, height: 240).pixelAspect == 1)
        #expect(abs(ScreenGeometry(width: 1280, height: 720).pixelAspect - 0.75) < 1e-6)
    }

    @Test("Hor+: 90 degrees across 4:3 widens to about 106 across 16:9 and stays 90 at 4:3")
    func adaptedFieldOfView() {
        #expect(ScreenGeometry.classic.adaptedFieldOfView(90) == 90)
        let wide = ScreenGeometry(width: 384, height: 216, displayAspect: 16.0 / 9.0)
        #expect(abs(wide.adaptedFieldOfView(90) - 106.26) < 0.01)
    }

    @Test("The surface cache grows by three bytes for every pixel past 320 by 200")
    func surfaceCacheSize() {
        #expect(ScreenGeometry.classic.surfaceCacheBytes == 768 * 1024)
        #expect(ScreenGeometry(width: 640, height: 480).surfaceCacheBytes == 768 * 1024 + (640 * 480 - 64000) * 3)
    }

    @Test("The menu's mode list is WinQuake's three windowed modes and twelve fullscreen modes")
    func modeList() {
        #expect(VideoMode.all.count == 16)
        #expect(VideoMode.all.prefix(3).map(\.name) == ["320x240", "640x480", "800x600"])
        #expect(VideoMode.all[VideoMode.defaultMode].longName == "320x200 fullscreen")
        #expect(VideoMode.all[14].name == "1280x1024")
        #expect(VideoMode.all.last?.longName == "native 4:3 fullscreen")
        #expect(VideoMode.current(modeVariable: -1, defaultVariable: 9) == 9)
        #expect(VideoMode.current(modeVariable: 4, defaultVariable: 9) == 4)
        #expect(VideoMode.current(modeVariable: -1, defaultVariable: 99) == VideoMode.defaultMode)
    }

    @Test("The display-matched mode is 4:3 at the display's height, within the renderer's limits")
    func displayMatchedSize() {
        let largest = ScreenGeometry.maximumHeight
        // A 16:10 MacBook panel at full height, beyond the limit, is held to 2040 by 1530.
        #expect(
            VideoMode.displayMatchedSize(displayWidth: 3456, displayHeight: 2234, largestHeight: largest) == (
                2040, 1530
            ))
        // 1920 by 1080: 1440 by 1080, black bars of 240 at each side.
        #expect(
            VideoMode.displayMatchedSize(displayWidth: 1920, displayHeight: 1080, largestHeight: largest) == (
                1440, 1080
            ))
        // A display narrower than 4:3 is limited by its width instead.
        #expect(
            VideoMode.displayMatchedSize(displayWidth: 1280, displayHeight: 1024, largestHeight: largest) == (1280, 960)
        )
        // Every column of the widest screen fits the edges' 12.20 fixed point.
        #expect(ScreenGeometry.maximumWidth < 2048)
        #expect(TurbulenceTables.maximumDimension >= ScreenGeometry.maximumWidth)
    }

    @Test("Con_CheckResize keeps the newest lines' text that still fits")
    func consoleResize() {
        var console = ConsoleText()
        console.print(Array("first line\n".utf8), time: 1)
        console.print(Array("second line\n".utf8), time: 1)
        console.resize(toScreenWidth: 640)
        #expect(console.lineWidth == 78)
        // The console keeps glyph numbers; plain text keeps its byte values.
        let text = { (number: Int) in String(decoding: console.line(number).map { UInt8($0 & 0xFF) }, as: UTF8.self) }
        let last = text(console.currentLine)
        #expect(last.hasPrefix("second line"))
        console.resize(toScreenWidth: 320)
        #expect(console.lineWidth == 38)
        #expect(text(console.currentLine - 1).hasPrefix("first line"))
    }
}

@Suite(
    "Video modes with retail data", .tags(.retailData), .enabled(if: ReferenceDemos.isAvailable), .serialized)
struct RetailVideoModeTests {
    private static let demo = ReferenceScreens.centerPrintDemo
    private static let frame = ReferenceScreens.centerPrintFrame

    @Test("Every fullscreen mode draws crusader-village1 with HeXen II's centre print centred")
    func everyModeDraws() throws {
        let screens = try ReferenceScreens()
        let classic = try screens.renderer()
        try screens.play(Self.demo, through: Self.frame, renderer: classic)
        let pixels = ReferenceScreens.centerPrintPixels(classic)
        for mode in VideoMode.all where mode.isFullScreen && mode.width > 320 {
            let renderer = try screens.renderer(screen: ScreenGeometry(width: mode.width, height: mode.height))
            try screens.playToCenterPrint(renderer)
            let screen = renderer.framebuffer
            #expect(screen.width == mode.width && screen.height == mode.height)
            let mismatches = ReferenceScreens.centerPrintMismatches(
                on: screen, classic: classic.framebuffer, pixels: pixels)
            #expect(mismatches == 0, "\(mode.name) centre print")
        }
    }

    @Test("The display-matched mode's largest screen, 2040 by 1530, draws the view and the centred message")
    func largestScreenDraws() throws {
        let screens = try ReferenceScreens()
        let classic = try screens.renderer()
        try screens.play(Self.demo, through: Self.frame, renderer: classic)
        let renderer = try screens.renderer(screen: ScreenGeometry(width: 2040, height: 1530))
        try screens.playToCenterPrint(renderer)
        let screen = renderer.framebuffer
        #expect(screen.width == 2040 && screen.height == 1530)
        let mismatches = ReferenceScreens.centerPrintMismatches(
            on: screen, classic: classic.framebuffer, pixels: ReferenceScreens.centerPrintPixels(classic))
        #expect(mismatches == 0)
        // The view is drawn, not left at the clear colour.
        let view = renderer.viewRect
        #expect(view.right <= 2040 && view.bottom <= 1530)
        #expect(Set(screen.rows(view.y..<view.bottom)).count > 32)
    }

    @Test("Back at 320 by 200 after another mode, the screen matches HeXen II's again")
    func switchingBackMatchesReference() throws {
        let screens = try ReferenceScreens()
        let renderer = try screens.renderer(screen: ScreenGeometry(width: 640, height: 480))
        try screens.play("paladin-demo1", through: 32, renderer: renderer) { number in
            if number == 31 { renderer.screen = .classic }
        }
        #expect(
            ReferenceScreens.digest(renderer.framebuffer.pixels)
                == RetailCheckpointTests.referenceDigests["paladin-demo1"]?[32])
    }

    @Test("crosshair 1 draws a '+' with its corner at the view's centre, moved by cl_crossx and cl_crossy")
    func crosshair() throws {
        let screens = try ReferenceScreens()
        var drawn: [[UInt8]] = []
        for placement in [nil, CrosshairPlacement(), CrosshairPlacement(x: 20, y: -10)] {
            let renderer = try screens.renderer()
            renderer.settings.crosshair = placement
            try screens.play("paladin-demo1", through: 128, renderer: renderer)
            drawn.append(renderer.framebuffer.pixels)
            if placement != nil {
                let view = renderer.viewRect
                let changed = drawn[0].indices.filter { drawn[0][$0] != drawn.last?[$0] }
                let left = view.x + view.width / 2 + Int(placement?.x ?? 0)
                let top = view.y + view.height / 2 + Int(placement?.y ?? 0)
                #expect(!changed.isEmpty)
                #expect(
                    changed.allSatisfy { (left..<left + 8).contains($0 % 320) && (top..<top + 8).contains($0 / 320) })
            }
        }
    }
}
