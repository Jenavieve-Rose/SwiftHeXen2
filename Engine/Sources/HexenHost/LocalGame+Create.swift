// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's Host_cmd.c Host_Create_f: the `create` cheat runs a QuakeEd spawn function 80 units in front
// of the camera, in a single-player game below skill 3.
import HexenClient
import HexenCommands
import HexenFoundation
import HexenServer
import HexenVM

extension LocalGame {
    /// `create <spawn function>`. A name that is not a function completes to the functions it starts:
    /// one is run; several are listed, as Raven's console lists them before completing the edit line.
    mutating func create(_ command: ConsoleCommand, variables: ConsoleVariables) -> String {
        guard var current = server else { return "server is not active!\n" }
        let skill = HexenNumber.value(of: variables.value(named: "skill") ?? "0")
        guard current.maximumClients == 1, skill <= 2 else { return "can't cheat anymore!\n" }
        guard let wanted = command.arguments.first else { return "create <quake-ed spawn function>\n" }
        let matches = current.spawnFunctions(matching: wanted)
        guard let function = matches.first else { return "Could not find spawn function\n" }
        guard matches.count == 1 else { return matches.map { "   \($0)\n" }.joined() }
        let camera = client.lastCamera
        let origin = camera.origin + CMath.angleVectors(camera.angles).forward * 80
        current.random = client.random
        do {
            try current.create(running: function, at: origin)
        } catch {
            server = current
            fail(error.description)  // PR_RunError ends the game.
            return "Executing \(function)...\n"
        }
        client.random = current.random
        let output = "Executing \(function)...\n" + current.takeConsoleOutput()
        server = current
        return output
    }
}
