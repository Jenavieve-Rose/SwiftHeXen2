// SPDX-License-Identifier: GPL-2.0-or-later
// r_origin and r_refdef.viewangles as the last frame left them, for host commands that act where the
// player looks (Host_Create_f in Raven's Host_cmd.c).

extension GameClient {
    /// The camera of the last frame drawn: `r_origin` and the view angles `vpn` comes from.
    public var lastCamera: Camera { view.camera }
}
