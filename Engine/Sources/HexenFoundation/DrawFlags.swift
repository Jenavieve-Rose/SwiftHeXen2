// SPDX-License-Identifier: GPL-2.0-or-later
// Bit layout from Raven's Server.h (MLS_*, SCALE_TYPE_*, SCALE_ORIGIN_*, DRF_*).

/// How an entity's model is lit, scaled and blended: the byte `drawflags` the server sends with its skin.
///
/// The low three bits pick a model light style, the next two how the scale applies, the next two where the
/// scaling is anchored, and the top bit makes the model translucent.
public struct DrawFlags: Sendable, Hashable, Codable {
    /// The model light style (`MLS_*`).
    public enum LightStyle: UInt8, Sendable, CaseIterable, Codable {
        case normal = 0
        case fullBright = 1
        /// The weapon glows while the Tome of Power is active.
        case powerMode = 2
        case torch = 3
        case totalDark = 4
        /// Lit at the entity's `abslight` instead of by the world.
        case absoluteLight = 7
    }

    /// Which axes `scale` stretches (`SCALE_TYPE_*`).
    public enum ScaleAxes: UInt8, Sendable, CaseIterable, Codable {
        case all = 0
        case horizontal = 8
        case vertical = 16
    }

    /// The point that stays fixed while the model is scaled (`SCALE_ORIGIN_*`).
    public enum ScaleAnchor: UInt8, Sendable, CaseIterable, Codable {
        case center = 0
        case bottom = 32
        case top = 64
    }

    static let lightStyleMask: UInt8 = 7
    static let scaleAxesMask: UInt8 = 24
    static let scaleAnchorMask: UInt8 = 96
    static let translucentBit: UInt8 = 128

    /// The byte as sent. Bits that name no style are kept so the byte round-trips.
    public var rawValue: UInt8

    public init(rawValue: UInt8) { self.rawValue = rawValue }

    /// The light style, or `nil` for the unused values 5 and 6.
    public var lightStyle: LightStyle? {
        get { LightStyle(rawValue: rawValue & Self.lightStyleMask) }
        set { rawValue = (rawValue & ~Self.lightStyleMask) | (newValue ?? .normal).rawValue }
    }

    /// The scaled axes, or `nil` for the unused value 24.
    public var scaleAxes: ScaleAxes? { ScaleAxes(rawValue: rawValue & Self.scaleAxesMask) }

    /// The scaling anchor, or `nil` for the unused value 96.
    public var scaleAnchor: ScaleAnchor? { ScaleAnchor(rawValue: rawValue & Self.scaleAnchorMask) }

    /// `DRF_TRANSLUCENT`: drawn through the translucency table.
    public var isTranslucent: Bool { rawValue & Self.translucentBit != 0 }

    /// Sets the bits of `other` (`svc_set_view_flags`).
    public mutating func insert(_ other: DrawFlags) { rawValue |= other.rawValue }

    /// Clears the bits of `other` (`svc_clear_view_flags`).
    public mutating func remove(_ other: DrawFlags) { rawValue &= ~other.rawValue }
}
