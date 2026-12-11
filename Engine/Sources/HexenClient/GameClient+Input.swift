// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's CL_INPUT.C (CL_AdjustAngles, CL_BaseMove, CL_SendMove),
// cl_main.c (CL_SignonReply, CL_SendCmd), cmd.c (Cmd_ForwardToServer) and view.c (V_DriftPitch,
// V_StartPitchDrift, V_StopPitchDrift) and in_win.c (IN_MouseMove). `host_frametime` is a double.
import HexenCommands
import HexenFoundation

extension GameClient {
    // MARK: Messages to the server

    /// The reliable message waiting to go to the server (`cls.message`).
    public var pendingMessage: [UInt8] { outgoing.bytes }

    /// Forgets the reliable message once it has been sent.
    public mutating func clearPendingMessage() {
        outgoing.clear()
    }

    /// `Cmd_ForwardToServer`: queues console text for the server to run.
    public mutating func forwardToServer(_ text: String) {
        outgoing.write(ClientCommand.stringCommand.rawValue)
        outgoing.writeString(bytes: NetworkMessage.bytes(of: text) ?? Array(text.utf8))
    }

    /// `CL_SignonReply`: what the client says at each sign-on stage.
    mutating func replyToSignOn() {
        if signOn == Self.signedOn { isLoadingScreenUp = false }  // SCR_EndLoadingPlaque.
        guard source == .localServer else { return }
        switch signOn {
        case 1: forwardToServer("prespawn")
        case 2:
            forwardToServer("name \"\(identity.name)\"\n")
            forwardToServer("playerclass \(identity.playerClass)\n")
            forwardToServer("color \(identity.color >> 4) \(identity.color & 15)\n")
            forwardToServer("spawn " + identity.spawnParameters)
        case 3: forwardToServer("begin")
        default: break  // Stage 4 only takes the loading plaque down.
        }
    }

    // MARK: Moves

    /// `CL_BaseMove` and `CL_SendMove`: turns the view by the held buttons and builds this
    /// frame's `clc_move`. Returns `nil` before sign-on and for the first two moves of a level,
    /// which HeXen II does not send.
    public mutating func makeMove(
        controls: inout some MoveControls, settings: MoveSettings, impulse: UInt8, frameTime: Double,
        mouse: SIMD2<Float> = .zero
    ) -> [UInt8]? {
        guard isSignedOn else { return nil }
        let move = baseMove(controls: &controls, settings: settings, frameTime: frameTime, mouse: mouse)
        var message = NetworkMessageWriter()
        // HeXen II acknowledges the reference frame it holds before every move (`clc_frame`).
        message.write(ClientCommand.frame.rawValue)
        message.write(UInt8(truncatingIfNeeded: state.references.referenceFrame))
        message.write(UInt8(truncatingIfNeeded: state.references.currentSequence))
        message.write(ClientCommand.move.rawValue)
        message.writeFloat(Float(state.serverTime))  // For the server's ping times.
        for axis in 0..<3 { message.writeAngle(converting: state.viewAngles[axis]) }
        for axis in 0..<3 { message.write(Int16(truncatingIfNeeded: Int32(saturating: move[axis]))) }
        var buttons: UInt8 = 0
        if controls.takePress(.attack) { buttons |= 1 }
        if controls.takePress(.jump) { buttons |= 2 }
        if controls.isHeld(.crouch) { buttons |= 4 }
        message.write(buttons)
        message.write(impulse)
        message.write(lightLevel)
        state.moveMessageCount += 1
        return state.moveMessageCount > 2 ? message.bytes : nil
    }

    /// `CL_BaseMove` and `IN_Move`: the forward, side and up speeds of this frame. HeXen II fixes the
    /// forward and back speeds at 200 and the side speed at 225, runs with the speed key or
    /// `cl_forwardspeed` above 200 unless hasted, and scales everything by the haste factor. A
    /// player held in another camera (`cl.v.cameramode`) neither turns nor moves.
    private mutating func baseMove(
        controls: inout some MoveControls, settings: MoveSettings, frameTime: Double, mouse: SIMD2<Float>
    ) -> SIMD3<Float> {
        var move = SIMD3<Float>.zero  // Forward, side and up.
        if state.status[.cameraMode] == 0 {
            adjustAngles(controls: &controls, settings: settings, frameTime: frameTime)
            if controls.isHeld(.strafe) {
                move.y += 225 * controls.keyState(.turnRight)
                move.y -= 225 * controls.keyState(.turnLeft)
            }
            move.y += 225 * controls.keyState(.moveRight)
            move.y -= 225 * controls.keyState(.moveLeft)
            move.z += settings.upSpeed * controls.keyState(.moveUp)
            move.z -= settings.upSpeed * controls.keyState(.moveDown)
            if !controls.isHeld(.keyboardLook) {
                move.x += 200 * controls.keyState(.forward)
                move.x -= 200 * controls.keyState(.back)
            }
            let hasted = state.status[.hasted]
            if (settings.forwardSpeed > 200 || controls.isHeld(.speed)) && hasted <= 1 { move *= settings.moveSpeedKey }
            if hasted != 0 { move *= hasted }
        }
        state.lastForwardMove = move.x
        applyMouse(mouse, to: &move, controls: controls, settings: settings)
        return move
    }

    /// `CL_AdjustAngles`: turning and looking with the keyboard. Yaw is wrapped every frame.
    private mutating func adjustAngles(controls: inout some MoveControls, settings: MoveSettings, frameTime: Double) {
        let speed = Float(controls.isHeld(.speed) ? frameTime * Double(settings.angleSpeedKey) : frameTime)
        var angles = state.viewAngles
        if !controls.isHeld(.strafe) {
            angles.y -= speed * settings.yawSpeed * controls.keyState(.turnRight)
            angles.y += speed * settings.yawSpeed * controls.keyState(.turnLeft)
            angles.y = CMath.angleModulo(angles.y)
        }
        if controls.isHeld(.keyboardLook) {
            stopPitchDrift()
            angles.x -= speed * settings.pitchSpeed * controls.keyState(.forward)
            angles.x += speed * settings.pitchSpeed * controls.keyState(.back)
        }
        let up = controls.keyState(.lookUp)
        let down = controls.keyState(.lookDown)
        angles.x -= speed * settings.pitchSpeed * up
        angles.x += speed * settings.pitchSpeed * down
        if up != 0 || down != 0 { stopPitchDrift() }
        angles.x = min(max(angles.x, -70), 80)
        angles.z = min(max(angles.z, -50), 50)
        state.viewAngles = angles
    }

    /// IN_MouseMove: across turns, or strafes; down looks while mouse look is held, or moves. It runs every
    /// frame, moved or not, so held mouse look keeps the pitch from drifting back while the mouse is still.
    private mutating func applyMouse(
        _ motion: SIMD2<Float>, to move: inout SIMD3<Float>, controls: some MoveControls, settings: MoveSettings
    ) {
        let motion = motion * settings.sensitivity
        let isStrafing = controls.isHeld(.strafe)
        let isLooking = controls.isHeld(.mouseLook)
        if isStrafing || (settings.looksStrafe && isLooking) {
            move.y += settings.mouseSide * motion.x
        } else {
            state.viewAngles.y -= settings.mouseYaw * motion.x
        }
        if isLooking { stopPitchDrift() }
        if isLooking && !isStrafing {
            state.viewAngles.x = min(max(state.viewAngles.x + settings.mousePitch * motion.y, -70), 80)
        } else {
            move.x -= settings.mouseForward * motion.y
        }
    }

    // MARK: View angles

    /// `cl.viewangles`: where the player looks. Hosts and test drivers may turn it.
    public var viewAngles: SIMD3<Float> {
        get { state.viewAngles }
        set { state.viewAngles = newValue }
    }

    /// `V_StartPitchDrift`, as the `centerview` command and releasing mouse look start it.
    public mutating func startPitchDrift(settings: MoveSettings) {
        guard state.lastDriftStop != state.time else { return }  // Something else is keeping it from drifting.
        if state.isDriftStopped || state.pitchVelocity == 0 {
            state.pitchVelocity = settings.centerSpeed
            state.isDriftStopped = false
            state.driftMove = 0
        }
    }

    /// `V_StopPitchDrift`.
    mutating func stopPitchDrift() {
        state.lastDriftStop = state.time
        state.isDriftStopped = true
        state.pitchVelocity = 0
    }

    /// `V_DriftRoll`: the view roll eases toward the server's ideal roll at `v_centerrollspeed`, 125.
    mutating func driftRoll(frameTime: Double) {
        guard !usesRecordedAngles else { return }
        let delta = state.idealRoll - state.viewAngles.z
        guard delta != 0 else {
            state.rollVelocity = 0
            return
        }
        var move = Float(frameTime * Double(state.rollVelocity))
        state.rollVelocity = Float(Double(state.rollVelocity) + frameTime * 125)
        if delta > 0 {
            if move > delta {
                state.rollVelocity = 0
                move = delta
            }
            state.viewAngles.z += move
        } else {
            if move > -delta {
                state.rollVelocity = 0
                move = -delta
            }
            state.viewAngles.z -= move
        }
    }

    /// `V_DriftPitch`: on the ground, the view pitch eases toward the server's ideal pitch;
    /// after a mouse look it waits until the player has run forward for `v_centermove` seconds.
    public mutating func driftPitch(settings: MoveSettings, frameTime: Double) {
        guard state.isOnGround, !usesRecordedAngles else {
            state.driftMove = 0
            state.pitchVelocity = 0
            return
        }
        if state.isDriftStopped {  // Don't count small mouse motion.
            // HeXen II scales the threshold by the haste factor the server sends (`cl.v.hasted`).
            if abs(state.lastForwardMove) < state.status[.hasted] * settings.forwardSpeed - 10 {
                state.driftMove = 0
            } else {
                state.driftMove = Float(Double(state.driftMove) + frameTime)
            }
            if state.driftMove > settings.centerMove { startPitchDrift(settings: settings) }
            return
        }
        let delta = state.idealPitch - state.viewAngles.x
        guard delta != 0 else {
            state.pitchVelocity = 0
            return
        }
        var move = Float(frameTime * Double(state.pitchVelocity))
        state.pitchVelocity = Float(Double(state.pitchVelocity) + frameTime * Double(settings.centerSpeed))
        if delta > 0 {
            if move > delta {
                state.pitchVelocity = 0
                move = delta
            }
            state.viewAngles.x += move
        } else {
            if move > -delta {
                state.pitchVelocity = 0
                move = -delta
            }
            state.viewAngles.x -= move
        }
    }

    // MARK: Local play

    /// The client half of `CL_ReadFromServer`'s clock: `cl.time` advances by the frame.
    public mutating func advanceTime(by delta: Double) {
        state.oldTime = state.time
        state.time += delta
        state.sounds.removeAll(keepingCapacity: true)
    }

    /// Console text the server stuffed into the client, for the host's command buffer.
    public mutating func takeStuffedText() -> String {
        var text = ""
        while let line = commands.removeNextLine() { text += line + "\n" }
        return text
    }

    /// `Host_ClearMemory` and `Host_Reconnect_f`: a new level is starting, so the client
    /// forgets the old one and signs on again.
    public mutating func reset() {
        state = ClientState()
        signOn = 0
    }

    /// `Host_Reconnect_f`: particles go, the loading plaque goes up if the game was on, and sign-on restarts.
    public mutating func reconnect() {
        particles.removeAll()
        if isSignedOn {
            isLoadingScreenUp = true
            loadingPlaqueProgress = loading.snapshot
        }
        signOn = 0
    }

    /// `CL_Disconnect` and `CL_EstablishConnection`: a new connection, to the server in this process, with
    /// nothing left over from the last one.
    public mutating func connect(to server: MessageSource = .localServer) {
        reset()
        loading.disconnect()
        outgoing.clear()
        isDisconnected = false
        // `CL_EstablishConnection`'s reliable `clc_nop` keeps a network connection from timing out; the loopback
        // cannot time out, and there is no network play (design doc D-51), so it is not sent.
        source = server
    }
}

extension GameClient {
    /// Whether the screen shows the player's view this frame, so the view pitch drifts
    /// (`V_RenderView` runs `V_CalcRefdef` only when signed on, not paused and not at intermission).
    public var showsPlayerView: Bool { isSignedOn && state.intermission == 0 && !state.isPaused }

    /// While `reconnect`'s loading plaque is up (`scr_disabled_for_loading`), the screen SCR_BeginLoadingPlaque
    /// drew stays: the faded game with the plaque. `nil` when the screen updates normally.
    public var loadingPlaque: LoadingProgress? { isLoadingScreenUp ? loadingPlaqueProgress : nil }
}
