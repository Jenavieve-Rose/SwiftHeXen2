// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Sbar.c (BarTargetHeight, sb_ShowInfo, sb_ShowDM, ShowInfoDown_f, ShowInfoUp_f,
// SB_ViewSizeChanged). These are statics in C, so they survive level changes.

/// What the player asked of the status bar: how tall it should be and which overlays are up.
public struct StatusBarControls: Sendable, Equatable {
    /// `BAR_TOP_HEIGHT`: the top bar alone.
    public static let topHeight: Float = 46
    /// `BAR_TOTAL_HEIGHT`: the top bar and the information panel below it.
    public static let totalHeight: Float = 144
    /// `-BAR_BUMP_HEIGHT`: only the bumps show, at view size 110 or in an intermission.
    public static let hiddenHeight: Float = -23

    /// The height the bar slides toward (`BarTargetHeight`).
    public internal(set) var targetHeight = topHeight
    /// `+showinfo` is held (`sb_ShowInfo`).
    public internal(set) var showsInformation = false
    /// `+showdm` is held (`sb_ShowDM`).
    public internal(set) var showsScores = false

    public init() {}

    /// SB_ViewSizeChanged: the bar hides its panel at view size 110 or above and during an intermission.
    mutating func viewSizeChanged(viewSize: Float, isAtIntermission: Bool) {
        targetHeight = isAtIntermission || viewSize >= 110 ? Self.hiddenHeight : Self.topHeight
    }
}
