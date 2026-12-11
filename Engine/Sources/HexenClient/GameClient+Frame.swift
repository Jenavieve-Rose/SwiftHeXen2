// SPDX-License-Identifier: GPL-2.0-or-later
// Frame assembly follows Raven's HOST.C (_Host_Frame's client half), CL_MAIN.C (CL_ReadFromServer,
// CL_LerpPoint, CL_RelinkEntities) and Screen.c (SCR_UpdateScreen, SCR_SetUpToDrawConsole).
import HexenAssets
import HexenFoundation

extension GameClient {
    /// Finishes the host frame after its messages: places entities, runs streams, particles and effects, then
    /// updates the screen and returns the snapshot. Returns `nil` before the server has described a level.
    ///
    /// - Parameter pitchDrift: the settings `V_DriftPitch` reads, for a client that recenters the
    ///   view pitch itself; it drifts before the camera is placed, as `V_CalcRefdef` does.
    public mutating func makeFrame(delta: Double, pitchDrift: MoveSettings? = nil) throws -> RenderFrame? {
        let fraction = relinkEntities()
        updateTemporaryEntities()
        updateParticles()
        updateEffects()
        guard let world = state.world else { return nil }
        let rendersView = updateScreen(delta: delta, pitchDrift: pitchDrift)
        let particles = rendersView ? drawableParticles() : []
        if isSignedOn { lights.decay(time: state.time, oldTime: state.oldTime) }
        slideConsole(delta: delta)
        lastFrameDuration = delta
        expireInventoryRow()
        return try finishFrame(world: world, particles: particles, fraction: fraction)
    }

    /// Where between the last two server messages the client is (`CL_LerpPoint`); may adjust client time.
    private mutating func interpolationFraction() -> Float {
        var span = Float(state.serverTime - state.previousServerTime)
        if span == 0 || !interpolatesMotion {
            state.time = state.serverTime
            return 1
        }
        if span > 0.1 {  // A dropped packet or the start of a demo.
            state.previousServerTime = state.serverTime - 0.1
            span = 0.1
        }
        let fraction = Float((state.time - state.previousServerTime) / Double(span))
        if fraction < 0 {
            if fraction < -0.01 { state.time = state.previousServerTime }
            return 0
        }
        if fraction > 1 {
            if fraction > 1.01 { state.time = state.serverTime }
            return 1
        }
        return fraction
    }

    /// `CL_RelinkEntities`: interpolates the player's velocity and the demo's view angles, then moves every
    /// server entity to its place, lights it and starts its trail. Returns the interpolation fraction.
    private mutating func relinkEntities() -> Float {
        let fraction = interpolationFraction()
        visibleEntities.removeAll(keepingCapacity: true)
        for axis in 0..<3 {
            let change = state.latestVelocity[axis] - state.previousVelocity[axis]
            state.velocity[axis] = state.previousVelocity[axis] + fraction * change
        }
        if usesRecordedAngles, !isIntroPlaying {  // CL_MAIN.C: `cls.demoplayback && !intro_playing`.
            state.viewAngles = AngleMath.interpolate(
                from: state.previousRecordedAngles, to: state.latestRecordedAngles, fraction: fraction)
        }
        for number in 1..<max(1, state.entityCount) { relinkEntity(number, fraction: fraction) }
        return fraction
    }

    private mutating func relinkEntity(_ number: Int, fraction: Float) {
        var entity = state.entities[number]
        guard entity.pose.model != 0 else { return }
        let isCurrent = entity.messageTime == state.serverTime
        guard isCurrent || entity.isInReferenceFrame else {
            state.entities[number].pose.model = 0  // Not in the latest message: it has gone.
            return
        }
        let previousOrigin = entity.pose.origin
        if entity.forcesLink || !isCurrent {
            entity.pose.origin = entity.latestOrigin
            entity.pose.angles = entity.latestAngles
        } else {
            let delta = entity.latestOrigin - entity.previousOrigin
            let teleported = (0..<3).contains { delta[$0] > 100 || delta[$0] < -100 }
            let step = teleported ? 1 : fraction
            for axis in 0..<3 { entity.pose.origin[axis] = entity.previousOrigin[axis] + step * delta[axis] }
            entity.pose.angles = AngleMath.interpolate(
                from: entity.previousAngles, to: entity.latestAngles, fraction: step)
        }
        entity.forcesLink = false
        state.entities[number] = entity
        lightEntity(number, pose: entity.pose)
        leaveModelTrail(number, from: previousOrigin, to: entity.pose.origin)
        guard number != state.viewEntity, !entity.pose.effects.contains(.noDraw) else { return }
        link(state.entities[number].pose)
    }

    /// The dark-field particles and dynamic lights an entity's effects ask for, with `cl_prettylights` on.
    private mutating func lightEntity(_ number: Int, pose: EntityPose) {
        if pose.effects.contains(.darkField) { darkFieldParticles(around: pose.origin) }
        if pose.effects.contains(.muzzleFlash) {
            let forward = AngleMath.axes(of: pose.angles).forward
            var origin = pose.origin
            origin.z += 16
            for axis in 0..<3 { origin[axis] += 18 * forward[axis] }
            addLight(key: number, origin: origin, radius: Float(200 + (random.next() & 31)), life: 0.1, minimum: 32)
        }
        if pose.effects.contains(.brightLight) {
            var origin = pose.origin
            origin.z += 16
            addLight(key: number, origin: origin, radius: Float(400 + (random.next() & 31)), life: 0.001)
        }
        if pose.effects.contains(.dimLight) {
            addLight(key: number, origin: pose.origin, radius: Float(200 + (random.next() & 31)), life: 0.001)
        }
        if pose.effects.contains(.darkLight) {
            let radius = Float(200.0 + Double(random.next() & 31))
            addLight(key: number, origin: pose.origin, radius: radius, life: 0.001, isDark: true)
        }
        if pose.effects.contains(.light) { addLight(key: number, origin: pose.origin, radius: 200, life: 0.001) }
    }

    /// `CL_AllocDlight` and the fields every caller sets: `die = cl.time + life`, computed in double.
    mutating func addLight(
        key: Int, origin: SIMD3<Float>, radius: Float, life: Double, minimum: Float = 0, isDark: Bool = false
    ) {
        let index = lights.allocate(key: key, time: state.time)
        lights[index].origin = origin
        lights[index].radius = radius
        lights[index].minimumLight = minimum
        lights[index].dieTime = Float(state.time + life)
        lights[index].isDark = isDark
    }

    /// The trail an alias model's flags ask for; the first flag in `CL_RelinkEntities`' order wins.
    private mutating func leaveModelTrail(_ number: Int, from start: SIMD3<Float>, to end: SIMD3<Float>) {
        guard let world = state.world, world.models.indices.contains(state.entities[number].pose.model),
            let flags = world.models[state.entities[number].pose.model]?.trailEffects
        else { return }
        guard let trail = Self.trails.first(where: { flags.contains($0.flag) }) else { return }
        if trail.flag == .magicMissileTrail, random.next() & 3 >= 1 { return }
        leaveTrail(from: start, to: end, kind: trail.kind)
        switch trail.flag {
        case .fireballTrail, .acidBallTrail:
            addLight(key: number, origin: end, radius: Float(120 - random.next() % 20), life: 0.01)
        case .spitTrail:
            addLight(key: number, origin: end, radius: Float(-120 - random.next() % 20), life: 0.05)
        default: break
        }
    }

    /// `CL_RelinkEntities`' if-chain from model flag to `rt_*` trail.
    private static let trails: [(flag: ModelFlags, kind: TrailKind)] = {
        let table: [(ModelFlags, Int)] = [
            (.bloodTrail, 2), (.smallBloodTrail, 4), (.bloodShotTrail, 17), (.greenSplitTrail, 3),
            (.orangeSplitTrail, 5), (.rocketTrail, 0), (.fireballTrail, 7), (.acidBallTrail, 16), (.iceTrail, 8),
            (.spitTrail, 9), (.spellSpray, 10), (.grenadeTrail, 1), (.purpleTrail, 6), (.vorpalMissileTrail, 11),
            (.setStaffTrail, 12), (.magicMissileTrail, 13), (.boneShardTrail, 14), (.scarabTrail, 15),
        ]
        return table.map { entry -> (flag: ModelFlags, kind: TrailKind) in
            (entry.0, TrailKind(rawValue: entry.1) ?? .rocket)
        }
    }()

    /// SCR_SetUpToDrawConsole: the console covers the screen until sign-on, then reaches half way down while
    /// it has the keyboard; it slides at `scr_conspeed`, 300 lines a second.
    private mutating func slideConsole(delta: Double) {
        guard isSignedOn else {
            consoleHeight = 200
            return
        }
        let target: Float = isConsoleOpen ? 100 : 0
        if target < consoleHeight {
            consoleHeight = max(target, Float(Double(consoleHeight) - 300 * delta))
        } else if target > consoleHeight {
            consoleHeight = min(target, Float(Double(consoleHeight) + 300 * delta))
        }
    }
}
