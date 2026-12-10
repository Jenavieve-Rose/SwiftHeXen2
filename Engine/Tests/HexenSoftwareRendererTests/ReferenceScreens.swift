// SPDX-License-Identifier: GPL-2.0-or-later
import CryptoKit
import Foundation
import HexenAssets
import HexenClient
import HexenHost
import HexenTestSupport
import Testing

@testable import HexenSoftwareRenderer

/// Plays a reference demo through the software renderer as `Reference/capture_frame.c` plays it in the C engine:
/// 60 host frames a second at viewsize 110 (design doc D-21), no notify lines, and no status bar (D-24).
struct ReferenceScreens {
    let assets: GameAssets

    init() throws {
        assets = try GameAssets(directory: try #require(RetailData.directory))
    }

    /// A renderer set up as the frame capture sets up the C engine, on `screen`.
    func renderer(screen: ScreenGeometry = .classic) throws -> SoftwareRenderer {
        let renderer = try SoftwareRenderer(assets: assets)
        renderer.settings.notifyTime = 0
        renderer.settings.viewSize = 110
        renderer.settings.drawsStatusBar = false
        renderer.screen = screen
        return renderer
    }

    /// Plays `demo` until host frame `last`, drawing each frame from `first` on and calling `visit` after each.
    func play(
        _ demo: String, through last: Int, drawingFrom first: Int = 0, renderer: SoftwareRenderer,
        visit: (_ frameNumber: Int) throws -> Void = { _ in }
    ) throws {
        let recording = try DemoRecording(data: try ReferenceDemos.data(demo), name: demo + ".dem")
        var player = DemoPlayer(assets: assets, recording: recording, isTimedemo: false)
        player.viewSize = 110
        var clock = HostClock()
        while player.ending == nil {
            _ = clock.advance(by: 1 / 60)
            guard let frame = try player.advance(delta: clock.frameDuration, observer: nil) else { continue }
            if frame.number >= first { renderer.render(frame) }
            try visit(frame.number)
            if frame.number >= last { return }
        }
    }

    static func digest(_ pixels: [UInt8]) -> String {
        SHA256.hash(data: Data(pixels)).map { String(format: "%02x", $0) }.joined()
    }
}

extension ReferenceScreens {
    /// crusader-village1's frame 1700 shows "A magical barrier blocks your way" in the centre of the screen.
    static let centerPrintDemo = "crusader-village1"
    static let centerPrintFrame = 1700
    /// A message lasts `scr_centertime`, 2 seconds or 120 frames, so one still shown at frame 1700 was printed
    /// after this frame: drawing from here gives the same message, and the same time left, as drawing them all.
    static let centerPrintStart = 1560

    /// Plays to the centre print, drawing only from `centerPrintStart`.
    func playToCenterPrint(_ renderer: SoftwareRenderer) throws {
        try play(
            Self.centerPrintDemo, through: Self.centerPrintFrame, drawingFrom: Self.centerPrintStart,
            renderer: renderer)
    }

    /// The pixels the centre print covers at 320 by 200, as offsets into the screen, found by drawing the message
    /// alone onto an empty screen with HeXen II's layout.
    static func centerPrintPixels(_ renderer: SoftwareRenderer) -> [Int] {
        var empty = IndexedFramebuffer(width: 320, height: 200)
        let text = renderer.screenOverlay.state.centerText.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) }
        renderer.screenOverlay.drawCenterMessage(text, into: &empty)
        return empty.pixels.indices.filter { empty.pixels[$0] != 0 }
    }

    /// Where each of the classic screen's centre-print pixels lands on `screen`: M_Print2 centres the 320 by 200
    /// menu area on the canvas, and each canvas pixel covers `overlayScale` by `overlayScale` screen pixels.
    static func centerPrintMismatches(
        on screen: IndexedFramebuffer, classic: IndexedFramebuffer, pixels: [Int]
    ) -> Int {
        let scale = screen.overlayScale
        let left = (screen.canvasWidth - 320) >> 1
        let top = (screen.canvasHeight - 200) >> 1
        var mismatches = 0
        for offset in pixels {
            let x = screen.canvasOrigin.x + (offset % 320 + left) * scale
            let y = screen.canvasOrigin.y + (offset / 320 + top) * scale
            for row in y..<(y + scale) {
                for column in x..<(x + scale) where screen.pixels[row * screen.width + column] != classic.pixels[offset]
                {
                    mismatches += 1
                }
            }
        }
        return mismatches
    }
}
