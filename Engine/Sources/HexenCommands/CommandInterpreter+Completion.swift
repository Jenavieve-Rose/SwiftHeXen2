// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven Software's HeXen II CMD.C (Cmd_CompleteCommand) and CVAR.C (Cvar_CompleteVariable).

extension CommandInterpreter {
    /// The console's tab completion: the newest command whose name starts with `partial`, else the newest
    /// variable's, as in C.
    public func completion(of partial: String) -> String? {
        guard !partial.isEmpty else { return nil }
        let prefix = partial.lowercased()
        if let command = commandNames(startingWith: prefix).first { return command }
        return variables.namesNewestFirst.first { $0.lowercased().hasPrefix(prefix) }
    }
}
