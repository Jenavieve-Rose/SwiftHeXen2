// SPDX-License-Identifier: GPL-2.0-or-later
// The loading skull follows Raven's HeXen II DRAW.C (Draw_BeginDisc, Draw_EndDisc), which COMMON.C's
// COM_LoadFile calls around every file it reads.

extension SoftwareRenderer {
    /// Draw_BeginDisc: the next frame of the spinning skull, straight onto the screen's top right corner. The
    /// frame advances before it is drawn, so the first shown is skull 1. Nothing is drawn while a level loads
    /// (`loading_stage`) or when the skulls are missing; Draw_EndDisc erases nothing, so neither does anything
    /// here.
    public func drawLoadingDisc(whileLoadingLevel isLoadingLevel: Bool) {
        let frames = pictures.loadingDisc
        guard !isLoadingLevel, frames.indices.contains(screenOverlay.state.discFrame) else { return }
        screenOverlay.state.discFrame = (screenOverlay.state.discFrame + 1) % frames.count
        framebuffer.drawLoadingDisc(frames[screenOverlay.state.discFrame])
    }
}
