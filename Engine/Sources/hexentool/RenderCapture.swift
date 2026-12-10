// SPDX-License-Identifier: GPL-2.0-or-later
// Writes the same images as the C reference's `frame` capture mode (Reference/capture_frame.c), so
// Reference/verify_frames.py can compare the two renderers.
import Foundation
import HexenAssets
import HexenClient
import HexenHost
import HexenSoftwareRenderer

/// Plays a demo at 60 host frames a second through the software renderer, saving every stage of the 3D view
/// and the finished screen at the checkpoint frames.
struct RenderCapture {
    let options: ReplayCapture.Options

    func run(assets: GameAssets) throws -> String {
        try FileManager.default.createDirectory(at: options.output, withIntermediateDirectories: true)
        var player = try DemoPlayer(assets: assets, demoNamed: options.demo, isTimedemo: options.isTimedemo)
        let renderer = try SoftwareRenderer(assets: assets)
        renderer.settings.notifyTime = 0
        // The C reference's frame capture plays at viewsize 110, so the view fills the screen (D-21), and leaves
        // out the status bar, which is Phase 8's (D-24).
        renderer.settings.viewSize = 110
        player.viewSize = 110
        renderer.settings.drawsStatusBar = false
        var clock = HostClock()
        var saved: Set<Int> = []
        while player.ending == nil {
            _ = clock.advance(by: 1 / 60, isTimedemo: options.isTimedemo)
            guard let frame = try player.advance(delta: clock.frameDuration, observer: nil) else { continue }
            let isCheckpoint = options.checkpoints.contains(frame.number)
            renderer.stageObserver = isCheckpoint ? stageWriter(frame: frame.number, renderer: renderer) : nil
            renderer.render(frame)
            guard isCheckpoint else { continue }
            let stem = String(format: "demo-%03d", frame.number)
            try Data(renderer.framebuffer.pixels).write(to: options.output.appending(path: stem + ".idx"))
            try Data(frame.palette).write(to: options.output.appending(path: stem + ".pal"))
            saved.insert(frame.number)
        }
        guard saved == options.checkpoints else {
            throw ReplayCapture.MissingCheckpoints(frames: options.checkpoints.subtracting(saved).sorted())
        }
        return "\(options.demo): rendered \(player.client.frameNumber) host frames\n"
    }

    // Each stage writes the view's rows; the particle stage also writes the depth buffer, as C does.
    private func stageWriter(frame: Int, renderer: SoftwareRenderer) -> (RenderStage, IndexedFramebuffer) -> Void {
        let output = options.output
        return { [unowned renderer] stage, framebuffer in
            let name = String(format: "frame-%06d.", frame) + stage.rawValue + ".idx"
            let rows = framebuffer.rows(0..<renderer.viewRect.height)
            try? Data(rows).write(to: output.appending(path: name))
            guard stage == .particles else { return }
            let depth = framebuffer.depth.flatMap { value in
                [UInt8(truncatingIfNeeded: value), UInt8(truncatingIfNeeded: value >> 8)]
            }
            try? Data(depth).write(to: output.appending(path: String(format: "frame-%06d.z16", frame)))
        }
    }
}
