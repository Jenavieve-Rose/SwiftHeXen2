// SPDX-License-Identifier: GPL-2.0-or-later
// From Raven's HeXen II Menu.c (M_Menu_Quit_f, M_Quit_Draw: LinePos, LineTimes, MaxLines, LineText,
// SoundPlayed, QUIT_SIZE).

/// The quit menu's scrolling credits: the real credits twice, then the joke credits with CD track 12.
struct QuitCredits: Sendable, Equatable {
    /// `QUIT_SIZE`: lines in view.
    static let visibleLines = 18
    /// Lines a second (`LinePos += host_frametime * 1.75`).
    static let speed = 1.75
    /// The CD track the joke credits start, once (`CDAudio_Play (12, false)`).
    static let jokeCreditsTrack = 12

    /// `LinePos`: lines scrolled, kept as the C's `float`.
    private(set) var position: Float = 0
    /// `LineTimes`: how many times the credits have run to the end.
    private var loops = 0
    /// `LineText == Credit2Text`.
    private(set) var showsJokeCredits = false
    /// `SoundPlayed`.
    private var hasPlayedSound = false

    var lines: [String] { showsJokeCredits ? QuitCreditText.second : QuitCreditText.first }

    /// M_Quit_Draw's update before it draws: the scroll, the switch to the joke credits and the sound that
    /// goes with them. Returns the sounds to play and the CD track to start.
    mutating func advance(frameTime: Double) -> (sounds: [String], cdTrack: Int?) {
        var cdTrack: Int?
        position = Float(Double(position) + frameTime * Self.speed)
        if position > Float(lines.count + Self.visibleLines + 2) {
            position = 0
            hasPlayedSound = false
            loops += 1
            if loops >= 2 {
                // The C starts the track again each time the joke credits run out.
                showsJokeCredits = true
                cdTrack = Self.jokeCreditsTrack
            }
        }
        guard position > 55, !hasPlayedSound, showsJokeCredits else { return ([], cdTrack) }
        hasPlayedSound = true
        return ([MenuSound.credits], cdTrack)
    }
}
