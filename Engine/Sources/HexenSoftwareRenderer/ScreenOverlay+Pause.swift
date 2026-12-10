// SPDX-License-Identifier: GPL-2.0-or-later
// The pause picture and the loading screen follow Raven's Screen.c (SCR_DrawPause, SCR_DrawLoading).
import HexenAssets
import HexenClient
import HexenFoundation

extension ScreenOverlay {
    /// SCR_DrawPause: `gfx/menu/paused.lmp` slides down from above the screen, two-thirds of the way left a
    /// second, at least 0.004 a frame, until it hangs from the top, centred across. It starts again at each
    /// pause.
    mutating func drawPause(_ hud: HUDState, into framebuffer: inout IndexedFramebuffer) {
        // `showpause` 0 returns before the slide is touched, so it carries on where it was.
        guard layout.showsPause else { return }
        guard hud.isPaused else {
            state.pauseProgress = nil
            return
        }
        var progress = state.pauseProgress ?? 0
        if progress < 1 {
            let delta = max(Float(Double(1 - progress) / 0.5 * hud.frameDuration), 0.004)
            progress = min(progress + delta, 1)
        }
        state.pauseProgress = progress
        guard let picture = pictures.loadedPicture(at: "gfx/menu/paused.lmp") else { return }
        let y = Int(Int32(saturating: Float(picture.height) * progress - Float(picture.height)))
        framebuffer.drawCroppedPicture(
            picture, x: (framebuffer.canvasWidth - picture.width) / 2, y: y, masked: true)
    }

    /// SCR_DrawLoading: `gfx/menu/loading.lmp` at the top centre and two bars 106 pixels long under it. The
    /// first fills during stage 1 and shows full in stage 2, while the second fills.
    func drawLoading(_ loading: LoadingProgress, into framebuffer: inout IndexedFramebuffer) {
        guard let picture = pictures.loadedPicture(at: "gfx/menu/loading.lmp") else { return }
        let offset = (framebuffer.canvasWidth - picture.width) / 2
        framebuffer.drawMaskedPicture(picture, x: offset, y: 0)
        guard loading.stage != 0 else { return }
        let size = loading.total != 0 ? loading.current * 106 / loading.total : 0
        drawLoadingBar(
            x: offset + 42, y: 87, length: loading.stage == 1 ? size : 106, edge: 136, middle: 138,
            into: &framebuffer)
        drawLoadingBar(
            x: offset + 42, y: 97, length: loading.stage == 2 ? size : 0, edge: 168, middle: 170,
            into: &framebuffer)
    }

    // One bar: a row of the edge colour, four of the middle colour, then the edge again.
    private func drawLoadingBar(
        x: Int, y: Int, length: Int, edge: UInt8, middle: UInt8, into framebuffer: inout IndexedFramebuffer
    ) {
        framebuffer.fill(x: x, y: y, width: length, height: 1, color: edge)
        framebuffer.fill(x: x, y: y + 1, width: length, height: 4, color: middle)
        framebuffer.fill(x: x, y: y + 5, width: length, height: 1, color: edge)
    }
}
