// SPDX-License-Identifier: GPL-2.0-or-later
// The protocol 15 bit layouts the seeded SwiftQuake server still writes. Phase 6 replaces the server's
// update and client-data writers with protocol 19's (design doc chunk 6.6) and removes this file.

/// Which fields a compact entity update carries. The low seven bits come from the command byte itself.
struct SeededUpdateFlags: OptionSet, Sendable, Hashable {
    let rawValue: UInt16

    /// A second flag byte follows the command byte.
    static let moreBits = SeededUpdateFlags(rawValue: 1 << 0)
    static let originX = SeededUpdateFlags(rawValue: 1 << 1)
    static let originY = SeededUpdateFlags(rawValue: 1 << 2)
    static let originZ = SeededUpdateFlags(rawValue: 1 << 3)
    static let yaw = SeededUpdateFlags(rawValue: 1 << 4)
    /// Snap to the new position instead of interpolating.
    static let noInterpolation = SeededUpdateFlags(rawValue: 1 << 5)
    static let frame = SeededUpdateFlags(rawValue: 1 << 6)
    /// Set on every compact update: it is the command byte's marker bit.
    static let signal = SeededUpdateFlags(rawValue: 1 << 7)
    static let pitch = SeededUpdateFlags(rawValue: 1 << 8)
    static let roll = SeededUpdateFlags(rawValue: 1 << 9)
    static let model = SeededUpdateFlags(rawValue: 1 << 10)
    static let colormap = SeededUpdateFlags(rawValue: 1 << 11)
    static let skin = SeededUpdateFlags(rawValue: 1 << 12)
    static let effects = SeededUpdateFlags(rawValue: 1 << 13)
    /// The entity number is a short instead of a byte.
    static let longEntity = SeededUpdateFlags(rawValue: 1 << 14)

    /// The origin flag of each axis, x, y, z.
    static let originAxes: [SeededUpdateFlags] = [.originX, .originY, .originZ]
    /// The angle flag of each axis: pitch, yaw, roll.
    static let angleAxes: [SeededUpdateFlags] = [.pitch, .yaw, .roll]
}

/// Which fields an `svc_clientdata` message carries.
struct SeededClientDataFlags: OptionSet, Sendable, Hashable {
    let rawValue: UInt16

    static let viewHeight = SeededClientDataFlags(rawValue: 1 << 0)
    static let idealPitch = SeededClientDataFlags(rawValue: 1 << 1)
    static let punchPitch = SeededClientDataFlags(rawValue: 1 << 2)
    static let punchYaw = SeededClientDataFlags(rawValue: 1 << 3)
    static let punchRoll = SeededClientDataFlags(rawValue: 1 << 4)
    static let velocityX = SeededClientDataFlags(rawValue: 1 << 5)
    static let velocityY = SeededClientDataFlags(rawValue: 1 << 6)
    static let velocityZ = SeededClientDataFlags(rawValue: 1 << 7)
    static let aimEntity = SeededClientDataFlags(rawValue: 1 << 8)
    static let items = SeededClientDataFlags(rawValue: 1 << 9)
    static let onGround = SeededClientDataFlags(rawValue: 1 << 10)
    static let inWater = SeededClientDataFlags(rawValue: 1 << 11)
    static let weaponFrame = SeededClientDataFlags(rawValue: 1 << 12)
    static let armor = SeededClientDataFlags(rawValue: 1 << 13)
    static let weapon = SeededClientDataFlags(rawValue: 1 << 14)

    static let punchAxes: [SeededClientDataFlags] = [.punchPitch, .punchYaw, .punchRoll]
    static let velocityAxes: [SeededClientDataFlags] = [.velocityX, .velocityY, .velocityZ]
}
