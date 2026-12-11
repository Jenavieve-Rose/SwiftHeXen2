// SPDX-License-Identifier: GPL-2.0-or-later
// The server's half of Raven's Host_cmd.c Host_Create_f: the `create` cheat spawns an entity in front of
// the camera by running a QuakeEd spawn function on a fresh edict.
import HexenFoundation
import HexenVM

extension GameServer {
    /// The spawn functions `create` may run for `text`: the one whose name matches it, ignoring case
    /// (ED_FindFunctioni), or else every function whose name starts with it, in program order.
    public func spawnFunctions(matching text: String) -> [String] {
        let wanted = text.lowercased()
        let names = machine.program.functions.map(\.name)
        if let exact = names.first(where: { $0.lowercased() == wanted }) { return [exact] }
        return names.filter { $0.lowercased().hasPrefix(wanted) }
    }

    /// Host_Create_f once the function is chosen: a new edict named after `function`, at `origin` with
    /// a 32-unit box around it, runs the function as `self`. Precaching is allowed meanwhile
    /// (`ignore_precache`), as a spawn function precaches what it uses.
    public mutating func create(running function: String, at origin: SIMD3<Float>) throws(VirtualMachineError) {
        guard let reference = machine.program.function(named: function) else { return }
        try lift { (server: inout Self) throws(VirtualMachineError.Fault) in
            let fields = server.runtime.fields
            server.machine.serverTime = server.runtime.time
            let entity = try server.machine.spawnEntity()
            server.machine.entities[entity, fields.className] = server.machine.strings.allocate(function)
            server.machine.entities[entity, fields.origin] = origin
            server.machine.entities[entity, fields.absoluteMinimum] = origin - 16
            server.machine.entities[entity, fields.absoluteMaximum] = origin + 16
            server.machine.globals[server.runtime.globals.selfEntity] = entity
            server.machine.ignoresPrecacheRestriction = true
            defer { server.machine.ignoresPrecacheRestriction = false }
            try server.runtime.run(reference, machine: &server.machine)
        }
    }
}
