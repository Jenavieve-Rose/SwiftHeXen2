// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's CL_TENT.C CL_UpdateTEnts and NewStreamEntity: each live stream becomes a chain of 30-unit segment
// entities this frame.
import Foundation
import HexenFoundation

extension GameClient {
    /// What updating one stream did to the walk over the streams.
    private enum StreamWalk {
        /// The stream was skipped or drew without touching C's loop counter.
        case kept
        /// The stream ran one of the inner loops that reuse C's counter `i`, leaving it at 3.
        case counterReset
        /// No room for another entity: C returns from the whole update.
        case full
    }

    /// `CL_UpdateTEnts`. C walks the streams with `i`, which the inner loops over the three axes also use; a
    /// stream that draws a segment, or any ice stream, leaves `i` at 3, so the walk then covers the next 28
    /// streams only. Where that would carry it past the last stream (C reads past the array), it stops.
    mutating func updateTemporaryEntities() {
        var segmentCount = 0
        var counter = 0
        var index = 0
        while counter < StreamSystem.capacity, index < StreamSystem.capacity {
            switch updateStream(at: index, segmentCount: &segmentCount) {
            case .full: return
            case .counterReset: counter = 3
            case .kept: break
            }
            counter += 1
            index += 1
        }
    }

    private mutating func updateStream(at index: Int, segmentCount: inout Int) -> StreamWalk {
        var stream = streams[index]
        defer { streams[index] = stream }
        let time = state.time
        guard stream.models[0] != nil, let kind = stream.kind else { return .kept }
        if Double(stream.endTime) < time {
            // Lightning lingers a quarter second, fading.
            guard kind == .lightning || kind == .lightningSmall, Double(stream.endTime) + 0.25 >= time else {
                return .kept
            }
        }
        if stream.isAttached && Double(stream.endTime) >= time {
            stream.source = entityOrigin(stream.entity) + stream.offset
        }
        let line = stream.destination - stream.source
        let angles = Self.streamAngles(line)
        var origin = stream.source
        var remaining = CMath.length(line)
        let direction = CMath.normalized(line)
        var walk = StreamWalk.kept
        if kind == .iceChunks {
            let offset = Int32(saturating: time * 40) % 30
            origin += direction * Float(offset)
            walk = .counterReset
        }
        while remaining > 0 {
            guard linkSegment(of: stream, kind: kind, at: origin, angles: angles, count: &segmentCount) else {
                return .full
            }
            origin += direction * 30
            remaining -= 30
            walk = .counterReset
        }
        if kind == .sunstaff1 || kind == .sunstaff2 {
            guard finishSunstaff(&stream, count: &segmentCount) else { return .full }
        }
        return walk
    }

    /// Pitch and yaw toward `line`, in whole degrees from 0 to 359, as CL_UpdateTEnts truncates them.
    private static func streamAngles(_ line: SIMD3<Float>) -> SIMD2<Float> {
        guard line.x != 0 || line.y != 0 else { return SIMD2(line.z > 0 ? 90 : 270, 0) }
        var yaw = Float(Int32(saturating: atan2(Double(line.y), Double(line.x)) * 180 / Double.pi))
        if yaw < 0 { yaw += 360 }
        let forward = Float(Double(line.x * line.x + line.y * line.y).squareRoot())
        var pitch = Float(Int32(saturating: atan2(Double(line.z), Double(forward)) * 180 / Double.pi))
        if pitch < 0 { pitch += 360 }
        return SIMD2(pitch, yaw)
    }

    /// `NewStreamEntity`: the next segment entity, or `nil` when the frame or the stream entities are full.
    private func newStreamEntity(count: inout Int) -> EntityPose? {
        guard visibleEntities.count < Self.maximumVisibleEntities, count < StreamSystem.maximumEntities else {
            return nil
        }
        defer { count += 1 }
        return EntityPose(id: Self.streamEntityBase + count)
    }

    /// `MLS_ABSLIGHT`, alone or with `DRF_TRANSLUCENT`.
    private static func glowing(translucent: Bool) -> DrawFlags {
        DrawFlags(rawValue: DrawFlags.LightStyle.absoluteLight.rawValue | (translucent ? 128 : 0))
    }

    /// `(int)(cl.time*rate)%period`, as a float angle or frame.
    private func cycle(_ rate: Double, _ period: Int32) -> Int {
        Int(Int32(saturating: state.time * rate) % period)
    }

    /// One segment of the chain, and for the first sunstaff its translucent twin. False when there was no room.
    private mutating func linkSegment(
        of stream: StreamSystem.Stream, kind: StreamKind, at origin: SIMD3<Float>, angles: SIMD2<Float>,
        count: inout Int
    ) -> Bool {
        guard var pose = newStreamEntity(count: &count) else { return false }
        pose.origin = origin
        pose.model = stream.models[0] ?? 0
        pose.angles = SIMD3(angles.x, angles.y, 0)
        pose.drawFlags = Self.glowing(translucent: false)
        pose.absoluteLight = 128
        styleSegment(&pose, of: stream, kind: kind)
        link(pose)
        guard kind == .sunstaff1 else { return true }
        guard var twin = newStreamEntity(count: &count) else { return false }
        twin.origin = origin
        twin.model = stream.models[1] ?? 0
        twin.angles = SIMD3(angles.x, angles.y, Float(cycle(50, 360)))
        twin.drawFlags = Self.glowing(translucent: true)
        twin.absoluteLight = 128
        link(twin)
        return true
    }

    /// The per-kind roll, frame, skin and light of a segment.
    private mutating func styleSegment(_ pose: inout EntityPose, of stream: StreamSystem.Stream, kind: StreamKind) {
        switch kind {
        case .chain, .colorBeam: pose.skin = kind == .colorBeam ? stream.skin : 0
        case .sunstaff1: pose.angles.z = Float(cycle(10, 360))
        case .sunstaff2:
            pose.angles.z = Float(cycle(10, 360))
            pose.frame = cycle(10, 8)
        case .lightning, .lightningSmall:
            if Double(stream.endTime) < state.time {
                // The fading quarter second: no roll or frame, dimming as it goes.
                pose.drawFlags = Self.glowing(translucent: true)
                pose.absoluteLight = Int(Int32(saturating: 128 + (Double(stream.endTime) - state.time) * 192))
            } else {
                pose.angles.z = Float(randomNumber() % 360)
                pose.frame = randomNumber() % 6
            }
        case .famine: pose.angles.z = Float(randomNumber() % 360)
        case .gaze: pose.frame = cycle(40, 36)
        case .iceChunks:
            pose.angles.z = Float(randomNumber() % 360)
            pose.frame = randomNumber() % 5
        }
    }

    /// The sunstaff's sparks, every fifth of a second, and its two glows at the far end. The sparks advance the
    /// stream's source to its end, as `R_SunStaffTrail` writes through the pointer it is given.
    private mutating func finishSunstaff(_ stream: inout StreamSystem.Stream, count: inout Int) -> Bool {
        if Double(stream.lastTrailTime) + 0.2 < state.time {
            stream.lastTrailTime = Float(state.time)
            sunStaffTrail(from: &stream.source, to: stream.destination)
        }
        for (model, translucent, size) in [(stream.models[2], false, 80), (stream.models[3], true, 150)] {
            guard var pose = newStreamEntity(count: &count) else { return false }
            pose.origin = stream.destination
            pose.model = model ?? 0
            pose.drawFlags = Self.glowing(translucent: translucent)
            pose.absoluteLight = 128
            pose.scale = size + (randomNumber() & 15)
            link(pose)
        }
        return true
    }
}
