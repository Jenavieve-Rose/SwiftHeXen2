// SPDX-License-Identifier: GPL-2.0-or-later
// Variable behaviour follows Raven Software's HeXen II CVAR.C, which is WinQuake's cvar.c unchanged.
import HexenFoundation

/// A named setting the console can read and assign, such as `sensitivity`.
///
/// HeXen II's own variables are the static members in the `ConsoleVariable+*.swift` files, and
/// `hexenCatalogue` lists them in the order the engine registers them.
public struct ConsoleVariable: Sendable, Hashable {
    public let name: String
    public let defaultValue: String
    /// Archived variables are written to `config.cfg` (`cvar_t.archive`).
    public let isArchived: Bool
    /// The server tells every player when the value changes (`cvar_t.server`).
    public let announcesChanges: Bool

    public init(_ name: String, defaultValue: String, isArchived: Bool = false, announcesChanges: Bool = false) {
        self.name = name
        self.defaultValue = defaultValue
        self.isArchived = isArchived
        self.announcesChanges = announcesChanges
    }

    /// The variables the engine registers before any script runs.
    public static let engineDefaults: [ConsoleVariable] = hexenCatalogue
}

/// The registered console variables and their current text.
///
/// Names are case-sensitive, as in `Cvar_FindVar`, and a value's number is read with `atof` (`HexenNumber`).
public struct ConsoleVariables: Sendable, Equatable {
    private var definitions: [String: ConsoleVariable] = [:]
    private var values: [String: String] = [:]
    /// Names in registration order. `Cvar_RegisterVariable` links each new variable at the head of its list.
    private var registrationOrder: [String] = []

    public init(registering variables: [ConsoleVariable] = ConsoleVariable.engineDefaults) {
        for variable in variables {
            register(variable)
        }
    }

    /// Registers a variable at its default value. A name already registered is left alone.
    @discardableResult
    public mutating func register(_ variable: ConsoleVariable) -> Bool {
        guard !isRegistered(variable.name) else { return false }
        definitions[variable.name] = variable
        values[variable.name] = variable.defaultValue
        registrationOrder.append(variable.name)
        return true
    }

    /// Every variable's name, newest first, as `cvar_vars` lists them.
    public var namesNewestFirst: [String] { registrationOrder.reversed() }

    public func isRegistered(_ name: String) -> Bool {
        definitions[name] != nil
    }

    public subscript(_ variable: ConsoleVariable) -> String {
        values[variable.name] ?? variable.defaultValue
    }

    public func value(named name: String) -> String? {
        values[name]
    }

    /// Every variable's current value, by name.
    public var assignments: [String: String] { values }

    /// Assigns a registered variable. Unregistered names are ignored and return `false`.
    @discardableResult
    public mutating func set(_ name: String, to value: String) -> Bool {
        guard isRegistered(name) else { return false }
        values[name] = value
        return true
    }

    public mutating func set(_ variable: ConsoleVariable, to value: String) {
        register(variable)
        values[variable.name] = value
    }

    /// The variable's numeric value, read the way `Cvar_Set` stores it.
    public func number(_ variable: ConsoleVariable) -> Float {
        HexenNumber.value(of: self[variable])
    }

    /// `name "value"` lines for every archived variable, newest registration first, as `Cvar_WriteVariables`
    /// walks its list.
    public var archivedAssignments: [String] {
        registrationOrder.reversed().compactMap { name in
            guard definitions[name]?.isArchived == true else { return nil }
            return "\(name) \"\(values[name] ?? "")\""
        }
    }
}
