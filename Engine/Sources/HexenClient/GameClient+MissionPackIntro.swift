// SPDX-License-Identifier: GPL-2.0-or-later
// From Raven's HeXen II Menu.c (M_Difficulty_Key with m_enter_portals) and KEYS.C (Key_Event's `map keep1`).

extension GameClient {
    /// The mission pack's opening text: intermission screen 12.
    public static let missionPackIntroScreen = 12

    /// `cl.intermission`, 0 when no intermission screen is up.
    public var intermissionScreen: Int { state.intermission }

    /// M_Difficulty_Key starting the mission pack: `cl.intermission = 12`, `cl.completed_time = cl.time`, with no
    /// level loaded. The next key press starts `keep1`, whose sign-on clears the screen again.
    public mutating func showMissionPackIntro() {
        state.intermission = Self.missionPackIntroScreen
        state.completedTime = state.time
    }
}
