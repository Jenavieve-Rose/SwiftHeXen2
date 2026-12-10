// SPDX-License-Identifier: GPL-2.0-or-later
// The server's half of Raven's Host_cmd.c (Host_Savegame_f, Host_Loadgame_f): what `info.dat`
// records of the running game, and what a load sets once the level is back.
import HexenFoundation
import HexenVM

/// The console settings `info.dat` records, as the host's variables hold them.
public struct SavedGameSettings: Sendable, Equatable {
    public var deathmatch: Float
    public var coop: Float
    public var teamplay: Float
    public var randomClass: Float
    /// `cl_playerclass`, the `_cl_playerclass` variable.
    public var playerClass: Float

    public init(deathmatch: Float, coop: Float, teamplay: Float, randomClass: Float, playerClass: Float) {
        self.deathmatch = deathmatch
        self.coop = coop
        self.teamplay = teamplay
        self.randomClass = randomClass
        self.playerClass = playerClass
    }
}

extension GameServer {
    /// Why a game cannot be saved now, as Host_Savegame_f prints it, or `nil` when it can. Raven
    /// builds with `TESTSAVE`, so a game with more than one player may be saved.
    public var reasonSavingIsRefused: String? {
        for (index, client) in runtime.clients.enumerated() where client.isActive {
            if machine.entities[EntityID(index + 1), runtime.fields.health] <= 0 {
                return "Can't savegame with a dead player\n"
            }
        }
        return nil
    }

    /// Host_Savegame_f's `info.dat`: the first client's spawn parameters, `current_skill`, the level,
    /// `sv.time`, `svs.maxclients`, the settings and the objectives.
    public func savedGameInfo(comment: [UInt8], settings: SavedGameSettings) -> SavedGameInfo {
        SavedGameInfo(
            comment: comment, spawnParameters: runtime.clients[0].spawnParameters, skill: runtime.skill,
            levelName: levelName, time: runtime.time, maximumClients: runtime.maxClients,
            deathmatch: settings.deathmatch, coop: settings.coop, teamplay: settings.teamplay,
            randomClass: settings.randomClass, playerClass: settings.playerClass,
            objectiveMasks: runtime.objectiveMasks.map(Optional.some))
    }

    /// `info_mask` and `info_mask2`; a load sets them from `info.dat`.
    public var objectiveMasks: [UInt32] {
        get { runtime.objectiveMasks }
        set { runtime.objectiveMasks = newValue }
    }

    /// The end of Host_Loadgame_f: the first player's class comes from edict 1 (into the client
    /// slot and the mission pack's `cl_playerclass` global), and the level waits, paused, for its
    /// player to connect. Returns the class for `_cl_playerclass`.
    public mutating func awaitLoadedPlayer() -> Float {
        let playerClass = machine.entities[EntityID(1), runtime.fields.playerClass]
        machine.setPlayerClassGlobal(playerClass)
        runtime.clients[0].playerClass = playerClass
        runtime.isPaused = true
        runtime.isLoadedGame = true
        return playerClass
    }
}
