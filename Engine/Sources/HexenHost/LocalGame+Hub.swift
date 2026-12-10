// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Host_cmd.c (Host_Changelevel_f, Host_Changelevel2_f, Host_Restart_f,
// RestoreClients): travel between levels, with the hub's levels kept as LoadGamestate reads them.
import Foundation
import HexenCommands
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
        do {
            hub.levels[current.levelName] = try current.savedLevel()
        } catch {
            fail(error.description)
            return ""
        }
        if let saved = hub.levels[level] {
            return returnTo(saved, startSpot: startSpot, load: .changeLevel, variables: &variables)
        }
        let output = spawn(level, startSpot: startSpot, variables: &variables)
        restoreClients()
        return output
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
        if let saved = hub.levels[level] {
            return returnTo(saved, startSpot: startSpot, load: .restart, variables: &variables)
        }
        let output = spawn(level, startSpot: startSpot, variables: &variables)
        restoreClients()
        return output
    }

    /// LoadGamestate for a level in the hub: the saved skill, the level spawned, its saved state,
    /// then RestoreClients.
    private mutating func returnTo(
        _ saved: HubState.Level, startSpot: String, load: GameServer.HubLoad, variables: inout ConsoleVariables
    ) -> String {
        variables.set("skill", to: String(format: "%f", Double(saved.skill)))
        let output = spawn(saved.levelName, startSpot: startSpot, variables: &variables)
        guard server != nil else { return output + "Couldn't load map\n" }
        do {
            try server?.restore(saved, as: load)
        } catch {
            fail("LoadGamestate \(saved.levelName): \(error)")
            return output
        }
        restoreClients()
        return output
    }

    /// RestoreClients: with `clients.gip`, each player's carried edict and `ClientReEnter`, then the
    /// players are saved again as they enter.
    private mutating func restoreClients() {
        guard let saved = hub.clients, var current = server else { return }
        server = nil
        do {
            try current.reEnterClients(saved, timeDifference: current.time - hub.previousTime)
            hub.clients = try current.savedClients()
        } catch {
            fail("RestoreClients: \(error)")
        }
        server = current
    }

    /// SV_SaveSpawnparms; `false` when the server stopped.
    private mutating func saveSpawnParameters() -> Bool {
        do {
            try server?.saveSpawnParameters()
            return true
        } catch {
            fail(error.description)
            return false
        }
    }
}
