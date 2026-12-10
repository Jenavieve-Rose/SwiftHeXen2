// SPDX-License-Identifier: GPL-2.0-or-later
// From Raven's HeXen II Menu.c (ScrollTitle and the TitlePercent, LogoPercent statics M_ToggleMenu_f resets).

/// The menus' sliding title and plaque: a new title waits for the old one to slide up out of view, then slides
/// down; the plaque slides down once each time the menu is opened.
///
/// The C keeps this in function statics and moves it while drawing; here a frame that draws a titled menu calls
/// `advance` once before the drawing reads it.
struct TitleScroll: Sendable, Equatable {
    static let plaque = "gfx/menu/hplaque.lmp"

    /// `TitlePercent`: the fraction of the title's height in view.
    private(set) var titleShown: Float = 0
    private var titleTarget: Float = 1
    /// `LogoPercent`: the same for the plaque.
    private(set) var plaqueShown: Float = 0
    private var plaqueTarget: Float = 1
    /// `LastName`: the title in view, which is not yet the page's while the old one slides away.
    private(set) var title = ""
    /// `CanSwitch`: the old title is out of view, so the next frame may change it.
    private var canSwitch = true

    /// M_ToggleMenu_f: the title and plaque start again from above the screen.
    mutating func restart() {
        titleShown = 0
        titleTarget = 1
        plaqueShown = 0
        plaqueTarget = 1
    }

    /// ScrollTitle's arithmetic, in its mix of `float` state and `double` frame time.
    mutating func advance(toward name: String, frameTime: Double) {
        if titleShown < titleTarget {
            var delta = Float(Double(titleTarget - titleShown) / 0.5 * frameTime)
            if Double(delta) < 0.004 { delta = Float(0.004) }
            titleShown = min(titleShown + delta, titleTarget)
        } else if titleShown > titleTarget {
            var delta = Float(Double(titleShown - titleTarget) / 0.15 * frameTime)
            if Double(delta) < 0.02 { delta = Float(0.02) }
            titleShown -= delta
            if titleShown <= titleTarget {
                titleShown = titleTarget
                canSwitch = true
            }
        }
        if plaqueShown < plaqueTarget {
            var delta = Float(Double(plaqueTarget - plaqueShown) / 0.15 * frameTime)
            if Double(delta) < 0.02 { delta = Float(0.02) }
            plaqueShown = min(plaqueShown + delta, plaqueTarget)
        }
        // `strcmpi`: a different page sends the shown title away first.
        if title.lowercased() != name.lowercased(), titleTarget != 0 { titleTarget = 0 }
        if canSwitch {
            title = name
            canSwitch = false
            titleTarget = 1
        }
    }
}
