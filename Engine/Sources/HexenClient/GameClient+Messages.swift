// SPDX-License-Identifier: GPL-2.0-or-later
// Message handling follows Raven's Cl_parse.c (CL_ParseServerMessage).
import HexenCommands
import HexenFoundation

extension GameClient {
    mutating func apply(_ message: ServerMessage) throws {
        switch message {
        case .nop, .version, .toggleStatusBar: break
        case .disconnect: isDisconnected = true
        case .updateStat(let index, let value): state.stats.set(index: index, to: value)
        case .setView(let entity): state.viewEntity = try requireEntity(entity)
        case .sound(let sound): state.sounds.append(.start(sound))
        case .soundUpdatePosition(let entity, let channel, let origin):
            state.sounds.append(.move(entity: entity, channel: channel, origin: origin))
        case .stopSound(let entity, let channel): state.sounds.append(.stop(entity: entity, channel: channel))
        case .time(let time): try receiveServerTime(time)
        case .print(let text): if !isIntroPlaying { appendPrinted(text) }  // Cl_parse.c reads and drops it.
        case .centerPrint(let text): centerPrint(text)
        case .stuffText(let text): commands.append(text)
        case .damage(let armor, let blood, let source): applyDamage(armor: armor, blood: blood, from: source)
        case .serverInfo(let info): try startLevel(info)
        case .setAngle(let angles): state.viewAngles = angles
        case .setAngleInterpolate(let angles): state.viewAngles = Self.turnedAnEighth(state.viewAngles, toward: angles)
        case .lightStyle(let index, let pattern): state.lightStyles[index] = pattern
        default: try applyScoreboardOrEntity(message)
        }
    }

    private mutating func applyScoreboardOrEntity(_ message: ServerMessage) throws {
        switch message {
        case .updateName(let player, let name): state.scores[try requirePlayer(player)].name = name
        case .updateClass(let player, let playerClass):
            state.scores[try requirePlayer(player)].playerClass = playerClass
        case .updateFrags(let player, let frags): state.scores[try requirePlayer(player)].frags = frags
        case .updateColors(let player, let colors): state.scores[try requirePlayer(player)].colors = colors
        case .updateKingOfHill(let entity): kingOfHill = entity
        case .clientData(let data): applyClientData(data)
        case .spawnBaseline(let entity, let baseline): try setBaseline(baseline, of: entity)
        case .spawnStatic(let entity): try spawnStatic(entity)
        case .reference(let frame, let sequence): try receiveReference(frame: frame, sequence: sequence)
        case .clearEdicts(let entities): try clearEdicts(entities)
        case .entityUpdate(let update): try applyUpdate(update)
        case .updateInventory(let update):
            state.status.apply(update)
            if update.changes.fields.contains(where: \.changesInventory) { inventoryCountsChanged() }
        default: try applyEffectOrScreen(message)
        }
    }

    private mutating func applyEffectOrScreen(_ message: ServerMessage) throws {
        switch message {
        case .particles(let burst): runParticleBurst(burst)
        case .rain(let rain): runRainEffect(rain)
        case .temporaryEntity(let entity): try runTemporaryEntity(entity)
        case .startEffect(let start): startEffect(start)
        case .endEffect(let slot): endEffect(slot: slot)
        case .setPause(let isPaused): state.isPaused = isPaused
        case .signOnNumber(let stage): try advanceSignOn(to: stage)
        case .killedMonster: state.stats[.monsters] += 1
        case .foundSecret: state.stats[.secrets] += 1
        case .spawnStaticSound(let origin, let sound, let volume, let attenuation):
            state.staticSounds.append(
                StaticSound(origin: origin, sound: sound, volume: volume, attenuation: attenuation))
        case .cdTrack(let track, let loop): (state.cdTrack, state.loopTrack) = (track, loop)
        case .midiName(let name): state.midiName = name
        case .intermission(let screen):
            state.intermission = screen
            // `cl.completed_time` is an int (client.h): the time is latched in whole seconds.
            state.completedTime = Double(Int32(saturating: state.time))
        case .setViewFlags(let flags): state.viewWeapon.drawFlags.insert(flags)
        case .clearViewFlags(let flags): state.viewWeapon.drawFlags.remove(flags)
        case .setViewTint(let shade): state.viewWeapon.colorShade = shade
        case .plaque(let string): state.plaque = string
        // CL_ParseServerMessage: "Illegible server message" ends the connection (cl_parse.c).
        default: throw ProtocolViolation("Illegible server message \(message)")
        }
    }

    private mutating func receiveServerTime(_ time: Float) throws {
        guard time.isFinite, time >= 0 else { throw ProtocolViolation("invalid server time \(time)") }
        state.previousServerTime = state.serverTime
        state.serverTime = Double(time)
    }

    private mutating func advanceSignOn(to stage: Int) throws {
        guard stage > signOn, stage <= Self.signedOn else {
            throw ProtocolViolation("received sign-on \(stage) when at \(signOn)")
        }
        signOn = stage
        replyToSignOn()
    }

    /// `Con_Printf`: text for the console and its notify lines.
    public mutating func appendPrinted(_ text: String) {
        state.printedText.append(text)
        state.printedCount += 1
        if state.printedText.count > 64 { state.printedText.removeFirst() }
    }

    private mutating func centerPrint(_ text: String) {
        state.centerText = text
        state.centerPrintTime = state.time
    }

    /// `svc_setangle_interpolate`: each angle moves an eighth of the way toward the server's, both first
    /// brought into -180...180 by Cl_parse.c's own normalisation.
    static func turnedAnEighth(_ current: SIMD3<Float>, toward target: SIMD3<Float>) -> SIMD3<Float> {
        var result = current
        for axis in 0..<3 {
            var delta = normalized(target[axis]) - normalized(current[axis])
            if delta > 180 {
                delta += -360
            } else if delta < -180 {
                delta += 360
            }
            result[axis] = normalized(current[axis] + delta / 8)
        }
        return result
    }

    /// Cl_parse.c's angle normalisation. Its second test is `<= 360`, so every angle below 360 first gains a
    /// whole number of turns before the ±180 fold.
    private static func normalized(_ angle: Float) -> Float {
        var angle = angle
        if angle >= 360 {
            angle -= 360 * Float(Int(angle / 360))
        } else if angle <= 360 {
            angle += 360 * Float(1 + Int(-angle / 360))
        }
        if angle > 180 {
            angle = -360 + angle
        } else if angle < -180 {
            angle = 360 + angle
        }
        return angle
    }

    // MARK: Checks that need the client's state

    func requireEntity(_ entity: Int) throws -> Int {
        guard (0..<Self.maximumEntities).contains(entity) else {
            throw ProtocolViolation("entity \(entity) is out of range")
        }
        return entity
    }

    private func requirePlayer(_ player: Int) throws -> Int {
        guard (0..<state.maximumClients).contains(player) else {
            throw ProtocolViolation("player \(player) is past maxclients \(state.maximumClients)")
        }
        return player
    }
}
