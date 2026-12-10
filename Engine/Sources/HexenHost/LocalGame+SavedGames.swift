// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Host_cmd.c (Host_SavegameComment, Host_Savegame_f, Host_Loadgame_f) and
// cl_main.c (CL_RemoveGIPFiles, CL_CopyFiles): a save is the hub's `.gip` files and `info.dat`.
import Foundation
import HexenClient
import HexenCommands
import HexenFoundation
import HexenServer
import HexenVM

extension LocalGame {
    /// Host_SavegameComment for the level the client is on, at the save clock's time.
    func saveComment() -> [UInt8] {
        SaveComment.make(
            levelTitle: NetworkMessage.bytes(of: client.world?.levelName ?? "") ?? [], date: saveClock())
    }

    /// `Host_Savegame_f`: the current level goes into the hub (SaveGamestate), the hub's
    /// `clients.gip` is deleted, and the hub's `.gip` files and a new `info.dat` replace the save's
    /// folder. A save that fails leaves the folder as it was.
    mutating func save(_ command: ConsoleCommand, variables: ConsoleVariables) -> String {
        guard let server else { return "Not playing a local game.\n" }
        guard !client.isAtIntermission else { return "Can't save in intermission.\n" }
        guard command.arguments.count == 1 else { return "save <savename> : save a game\n" }
        let name = command.arguments[0]
        guard !name.contains("..") else { return "Relative pathnames are not allowed.\n" }
        if let refusal = server.reasonSavingIsRefused { return refusal }
        guard saveLevelToHub(variables: variables), let current = self.server else { return "" }
        hub.clientsFile = nil
        guard let saves, SaveDirectory.isAllowed(name) else { return "ERROR: couldn't open.\n" }
        let output = "Saving game to \(saves.folder(for: name).path)/...\n"
        let info = current.savedGameInfo(comment: saveComment(), settings: Self.savedSettings(variables))
        do {
            try saves.write(SaveDirectory.Contents(info: info.bytes, gameFiles: hub.savedFiles), as: name)
        } catch {
            return output + "ERROR: couldn't save: \(error.localizedDescription)\n"
        }
        return output
    }

    private static func savedSettings(_ variables: ConsoleVariables) -> SavedGameSettings {
        func number(_ name: String) -> Float { HexenNumber.value(of: variables.value(named: name) ?? "0") }
        return SavedGameSettings(
            deathmatch: number("deathmatch"), coop: number("coop"), teamplay: number("teamplay"),
            randomClass: number("randomclass"), playerClass: number("_cl_playerclass"))
    }

    /// `Host_Loadgame_f`: the game ends and the hub is forgotten; `info.dat` sets the skill and the
    /// game's settings; the save's `.gip` files become the hub; the saved level is spawned and
    /// restored (LoadGamestate mode 2); the player's class comes from edict 1; and the client
    /// connects to the level, which stays paused until the player is back in.
    mutating func load(_ command: ConsoleCommand, variables: inout ConsoleVariables) -> String {
        guard command.arguments.count == 1 else { return "load <savename> : load a game\n" }
        let name = command.arguments[0]
        disconnect()  // `CL_Disconnect`.
        hub.removeAll()  // `CL_RemoveGIPFiles (NULL)`.
        isMenuOpen = false
        var output = "Loading game from \(saves?.folder(for: name).path ?? name)...\n"
        guard SaveDirectory.isAllowed(name), let contents = saves?.read(name) else {
            return output + "ERROR: couldn't open.\n"
        }
        let info: SavedGameInfo
        do {
            info = try SavedGameInfo(bytes: contents.info)
        } catch {
            return output + "\(error)\n"
        }
        apply(info, to: &variables)
        hub.replaceFiles(with: contents.gameFiles)
        guard let file = hub.levelFile(info.levelName) else { return output + "ERROR: couldn't open.\n" }
        let saved: SavedLevel
        do {
            saved = try SavedLevel(bytes: file, file: SavedLevel.fileName(of: info.levelName))
        } catch {
            return output + "\(error)\n"
        }
        guard let restored = restoreLevel(saved, startSpot: "", load: .loadGame, variables: &variables) else {
            return output
        }
        output += restored
        guard var current = server else { return output }
        do {
            try current.saveSpawnParameters()
        } catch {
            fail(error.description)
            return output
        }
        current.objectiveMasks = zip(current.objectiveMasks, info.objectiveMasks).map { $1 ?? $0 }
        let playerClass = current.awaitLoadedPlayer()
        variables.set("_cl_playerclass", to: String(format: "%f", Double(playerClass)))
        server = current
        connectLocally(spawnParameters: "", variables: variables)
        return output
    }

    /// The settings of `info.dat`, as Host_Loadgame_f sets them before the level spawns. With
    /// `QUAKE2RJ` the four game settings are cleared first; each is then set when the file holds it.
    private mutating func apply(_ info: SavedGameInfo, to variables: inout ConsoleVariables) {
        func set(_ name: String, _ value: Float?) {
            if let value { variables.set(name, to: String(format: "%f", Double(value))) }
        }
        set("skill", Float(info.skill))
        for name in ["deathmatch", "coop", "teamplay", "randomclass"] { set(name, 0) }
        if let clients = info.maximumClients {
            multiplayer.maximumClients = min(clients, multiplayer.clientLimit)
        }
        set("deathmatch", info.deathmatch)
        set("coop", info.coop)
        set("teamplay", info.teamplay)
        set("randomclass", info.randomClass)
        set("_cl_playerclass", info.playerClass)
    }
}
