// SPDX-License-Identifier: GPL-2.0-or-later
// Timing rules follow Raven Software's HeXen II HOST.C: Host_FilterTime, and the sub-steps of _Host_Frame's
// `#if !FPS_20` path, the one the released engine is built with.

/// Decides when a host frame may run, how much game time it covers, and how that time is cut into
/// server ticks.
///
/// HeXen II runs at most 72 frames per second. With `sys_adaptive` set, a frame is simulated in
/// ticks of at most 0.05 s; a remainder shorter than a tick is not simulated but carried into the
/// next frame. Without it, a frame is one tick clamped to 0.05 s. Timedemo playback bypasses the rate
/// limit, and `host_framerate` overrides the frame duration.
public struct HostClock: Sendable, Equatable {
    public static let minimumFrameInterval = 1.0 / 72.0
    /// `HX_FRAME_TIME` (Quakedef.h): one 20 Hz server tick.
    public static let serverTickDuration = 0.05
    /// `Host_FilterTime`'s shortest frame.
    public static let shortestFrameDuration = 0.001
    /// A frame longer than this is simulated as a single tick, so a stall never replays seconds of play.
    public static let longestSimulatedFrame = 1.0

    /// Wall time accumulated from every reported delta (`realtime`).
    public private(set) var realTime = 0.0
    /// Wall time the accepted frames have covered (`oldrealtime`). A carried remainder keeps it behind.
    public private(set) var accountedRealTime = 0.0
    /// `host_frametime` as `Host_FilterTime` leaves it: what input and commands see.
    public private(set) var filteredDuration = 0.0
    /// `host_frametime` inside the tick loop: the game time each tick covers.
    public private(set) var tickDuration = 0.0
    /// How many ticks the most recent frame runs.
    public private(set) var tickCount = 0
    /// `host_frametime` after the tick loop: the frame's duration less any carried remainder.
    public private(set) var frameDuration = 0.0

    public init() {}

    /// Adds elapsed wall time and returns whether a host frame should run now.
    ///
    /// The delta is a `Float` because HeXen II receives it from the platform layer as one.
    public mutating func advance(
        by delta: Float, isTimedemo: Bool = false, frameDurationOverride: Float = 0, isAdaptive: Bool = true
    ) -> Bool {
        guard delta.isFinite, delta >= 0 else { return false }
        realTime += Double(delta)
        guard isTimedemo || realTime - accountedRealTime >= Self.minimumFrameInterval else { return false }

        let elapsed = realTime - accountedRealTime
        accountedRealTime = realTime
        filteredDuration = Self.filtered(elapsed, override: frameDurationOverride, isAdaptive: isAdaptive)
        frameDuration = filteredDuration
        tickDuration = filteredDuration
        tickCount = 0
        return true
    }

    /// A stage set `host_frametime` itself after `Host_FilterTime` (`SV_SpawnServer` sets 0.1): the
    /// rest of the frame, and the ticks `_Host_Frame` cuts it into, start from that.
    public mutating func replaceFilteredDuration(with duration: Double) {
        filteredDuration = duration
        frameDuration = duration
        tickDuration = duration
    }

    /// Drops a partly accumulated interval, so time spent asleep or unfocused is never simulated.
    public mutating func discardPartialFrame() {
        accountedRealTime = realTime
    }

    /// `Host_FilterTime`'s clamps. Only a frame without `sys_adaptive` is limited to one tick.
    private static func filtered(_ elapsed: Double, override: Float, isAdaptive: Bool) -> Double {
        if override.isFinite, override > 0 { return Double(override) }
        var duration = elapsed
        if duration > serverTickDuration && !isAdaptive { duration = serverTickDuration }
        return max(duration, shortestFrameDuration)
    }

    /// `_Host_Frame`'s loop, without the work: how many ticks run and what the frame leaves over. It runs
    /// after the frame's commands, which may have changed `sys_adaptive` since `advance` read it.
    public mutating func planTicks(isAdaptive: Bool) {
        frameDuration = filteredDuration
        tickDuration = isAdaptive ? min(filteredDuration, Self.serverTickDuration) : filteredDuration
        var remaining = filteredDuration > Self.longestSimulatedFrame ? Self.serverTickDuration : filteredDuration
        tickCount = 0
        repeat {
            tickCount += 1
            guard isAdaptive else { break }
            remaining -= Self.serverTickDuration
            if remaining > 0 && remaining < Self.serverTickDuration {
                frameDuration -= remaining
                accountedRealTime -= remaining
                break
            }
        } while remaining > 0
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
