// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Host_cmd.c (Host_Changelevel_f, Host_Changelevel2_f, Host_Restart_f,
// RestoreClients): travel between levels, with the hub's levels kept as LoadGamestate reads them.
import Foundation
import HexenClient
import HexenCommands
import HexenFoundation
import HexenServer
import HexenVM

extension LocalGame {
    /// `Host_Changelevel_f`: a new unit or episode. Only the server flags carry over; the next
    /// level's player starts afresh unless SV_SpawnServer saved one for a later `changelevel2`.
    mutating func changeLevel(_ command: ConsoleCommand, variables: inout ConsoleVariables) -> String {
        guard let level = command.arguments.first else {
            return "changelevel <levelname> : continue game on a new level\n"
        }
        guard server != nil else { return "Only the server may changelevel\n" }
        guard saveSpawnParameters() else { return "" }
        return spawn(level, startSpot: command.arguments.dropFirst().first ?? "", variables: &variables)
    }

    /// `Host_Changelevel2_f`: a level of the same hub. The level being left is saved; the next one
    /// comes back as it was left, or spawns on a first visit, and the players are carried into it.
    mutating func changeLevelInHub(_ command: ConsoleCommand, variables: inout ConsoleVariables) -> String {
        guard let level = command.arguments.first else {
            return "changelevel2 <levelname> : continue game on a new level in the unit\n"
        }
        guard let current = server else { return "Only the server may changelevel\n" }
        guard saveSpawnParameters() else { return "" }
        let startSpot = command.arguments.dropFirst().first ?? ""
        hub.previousTime = current.time
        guard saveLevelToHub(variables: variables) else { return "" }
        if let file = hub.levelFile(level) {
            return returnTo(file, named: level, startSpot: startSpot, load: .changeLevel, variables: &variables)
        }
        let output = spawn(level, startSpot: startSpot, variables: &variables)
        return output + restoreClients()
    }

    /// `Host_Restart_f`: the level again for a dead player. With `restore`, a level saved in the hub
    /// comes back as it was left, and the players as they entered it.
    mutating func restart(_ command: ConsoleCommand, variables: inout ConsoleVariables) -> String {
        guard let current = server else { return "" }
        let level = current.levelName
        let startSpot = current.startSpot
        guard command.arguments.count == 1, command.arguments[0].lowercased() == "restore" else {
            return spawn(level, startSpot: startSpot, variables: &variables)
        }
        if let file = hub.levelFile(level) {
            return returnTo(file, named: level, startSpot: startSpot, load: .restart, variables: &variables)
        }
        let output = spawn(level, startSpot: startSpot, variables: &variables)
        return output + restoreClients()
    }

    /// SaveGamestate(false): the current level's `.gip` in the hub. `false` when the game stopped.
    mutating func saveLevelToHub(variables: ConsoleVariables) -> Bool {
        guard let server else { return false }
        let skill = HexenNumber.value(of: variables.value(named: "skill") ?? "0")
        do {
            let level = try server.savedLevel(comment: saveComment(), skill: skill)
            hub[file: SavedLevel.fileName(of: server.levelName)] = level.bytes
            return true
        } catch {
            fail(error.description)
            return false
        }
    }

    /// LoadGamestate for a level in the hub: the file's skill, the level it names spawned, its saved
    /// state, then RestoreClients. A file of another version is reported and the level spawns
    /// afresh, as Host_Changelevel2_f's fallback does.
    private mutating func returnTo(
        _ file: [UInt8], named level: String, startSpot: String, load: GameServer.HubLoad,
        variables: inout ConsoleVariables
    ) -> String {
        let saved: SavedLevel
        do {
            saved = try SavedLevel(bytes: file, file: SavedLevel.fileName(of: level))
        } catch .wrongVersion(let version) {
            let output = SaveFileError.wrongVersion(version).description + "\n"
            return output + spawn(level, startSpot: startSpot, variables: &variables) + restoreClients()
        } catch {
            fail("LoadGamestate \(level): \(error)")
            return ""
        }
        guard let output = restoreLevel(saved, startSpot: startSpot, load: load, variables: &variables) else {
            return ""
        }
        return output + restoreClients()
    }

    /// The part of LoadGamestate every mode but the players' shares: `skill` from the file,
    /// SV_SpawnServer, then the saved state. `nil` when the game stopped.
    mutating func restoreLevel(
        _ saved: SavedLevel, startSpot: String, load: GameServer.HubLoad, variables: inout ConsoleVariables
    ) -> String? {
        variables.set("skill", to: String(format: "%f", Double(saved.skill)))
        let output = spawn(saved.levelName, startSpot: startSpot, variables: &variables)
        guard server != nil else { return output + "Couldn't load map\n" }
        do {
            try server?.restore(saved, as: load)
        } catch {
            fail("LoadGamestate \(saved.levelName): \(error)")
            return nil
        }
        return output
    }

    /// RestoreClients: with `clients.gip`, each player's carried edict and `ClientReEnter`, then the
    /// players are saved again as they enter.
    @discardableResult
    private mutating func restoreClients() -> String {
        guard let file = hub.clientsFile, var current = server else { return "" }
        server = nil
        current.random = client.random  // ClientReEnter draws from the shared generator.
        do {
            let saved = try SavedClients(bytes: file)
            try current.reEnterClients(saved, timeDifference: current.time - hub.previousTime)
            hub.clientsFile = try current.savedClients().bytes
        } catch {
            fail("RestoreClients: \(error)")
            return ""
        }
        client.random = current.random
        consoleOutput += current.takeConsoleOutput()
        server = current
        return ""
    }

    /// SV_SaveSpawnparms; `false` when the server stopped.
    private mutating func saveSpawnParameters() -> Bool {
        do {
            server?.random = client.random
            try server?.saveSpawnParameters()
            if let server { client.random = server.random }
            return true
        } catch {
            fail(error.description)
            return false
        }
    }
}
