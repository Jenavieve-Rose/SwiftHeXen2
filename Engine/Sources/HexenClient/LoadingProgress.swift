// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Screen.c and SCREEN.H (`loading_stage`, `current_loading_size`, `total_loading_size`), which
// Host_Map_f, SV_SpawnServer and D_ShowLoadingSize advance while a level loads.

/// How far a level's loading has got, for the loading screen's two bars.
public struct LoadingProgress: Sendable, Equatable {
    /// `loading_stage`: 1 while the first bar fills, 2 while the second does (the first then shows full).
    public var stage: Int
    public var current: Int
    public var total: Int

    public init(stage: Int, current: Int, total: Int) {
        self.stage = stage
        self.current = current
        self.total = total
    }
}
