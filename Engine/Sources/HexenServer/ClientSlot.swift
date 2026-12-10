// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Server.h (client_t) and quakedef.h (usercmd_t, client_state2_t).
import HexenFoundation
import HexenNetworking
import HexenVM

/// The movement a client asked for in its latest `clc_move` (`usercmd_t`).
public struct MoveCommand: Sendable, Equatable {
    public var forward: Float = 0
    public var side: Float = 0
    public var up: Float = 0

    public init(forward: Float = 0, side: Float = 0, up: Float = 0) {
        self.forward = forward
        self.side = side
        self.up = up
    }
}

/// One player connection as the server sees it (`client_t`).
struct ClientSlot: Sendable {
    /// Connected; the slot is in use.
    var isActive = false
    /// Sent `begin`: the player is in the level and gets updates every frame.
    var isSpawned = false
    /// A sign-on message is waiting to go out, so it is sent even before the player spawns.
    var sendsSignon = false
    var name = ""
    var colors = 0
    var oldFrags: Int32 = 0
    var command = MoveCommand()
    /// The reliable message being built for this client (`client->message`).
    var message = NetworkMessageWriter()
    var spawnParameters = [Float](repeating: 0, count: ServerGlobals.spawnParameterCount)
    /// The connection the player uses (`netconnection`).
    var connection: ConnectionID?
    /// When a reliable message or keepalive last went to the player, in real time (`last_message`).
    var lastMessageTime: Double = 0
    /// Seconds into the level the player connected, for `status` and the player query.
    var connectTime: Double = 0
    /// `client->playerclass`: 0 until the player picks one with `playerclass`.
    var playerClass: Float = 0
    /// `send_all_v`: the next client data carries every field and every status field.
    var sendsAllStatus = true
    /// `old_v`: the player's entity as the last client data saw it; `nil` reads as all zero.
    var previousFields: EntityRecord?
    /// `client->info_mask` and `info_mask2`: the objectives this client was last sent.
    var objectiveMasks: [UInt32] = [0, 0]
    /// `client->datagram`: unreliable messages for this client alone, such as nearby effects.
    var datagram = NetworkMessageWriter()
    /// The reference frames entity updates are compressed against (`sv.states[client]`).
    var frames = ClientReferenceFrames()

    /// SV_SpawnServer for a client that stays connected: the new level's states start empty
    /// (`sv.states` is new hunk memory) and everything is sent again, but the frame counters go on.
    mutating func enterNewLevel() {
        sendsAllStatus = true
        let counters = frames
        frames = ClientReferenceFrames()
        frames.currentFrame = counters.currentFrame
        frames.currentSequence = counters.currentSequence
        frames.lastFrame = counters.lastFrame
        frames.lastSequence = counters.lastSequence
    }
}
