// SPDX-License-Identifier: GPL-2.0-or-later
// Follows id Software's WinQuake host.c (Host_Status_f): what `status` lists of each player.

/// One connected player, as `status` lists them.
public struct PlayerDescription: Sendable, Equatable {
    public var number: UInt8
    public var name: String
    public var colors: Int32
    public var frags: Int32
    /// Seconds since the player connected.
    public var connectedTime: Int32
    public var address: String

    public init(number: UInt8, name: String, colors: Int32, frags: Int32, connectedTime: Int32, address: String) {
        self.number = number
        self.name = name
        self.colors = colors
        self.frags = frags
        self.connectedTime = connectedTime
        self.address = address
    }
}
