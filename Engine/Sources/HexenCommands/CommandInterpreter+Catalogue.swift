// SPDX-License-Identifier: GPL-2.0-or-later
// The order is HeXen II's `Host_Init`, as the reference capture `command-list.txt` lists it (newest first there).
// Cmd_Init's own commands come first and are registered by `CommandInterpreter` itself. ZONE.C's memory commands
// (`flush`, `sys_memory`, `sys_cache`, `sys_stats`) are not ported: the port has no hunk or cache.

extension CommandInterpreter {
    /// The commands `Cmd_Init` registers, in order. `cmd` forwards text to the server, so the caller runs it.
    static let commandsRegisteredFirst = ["stuffcmds", "exec", "echo", "alias", "cmd", "wait", "list"]

    /// Every other command HeXen II registers, in registration order. One the port has not implemented yet
    /// does nothing until the phase that ports it, as `list`, bindings and scripts need it to exist.
    public static let hexenCommandCatalogue: [String] = [
        "v_cshift", "bf", "df", "wf", "centerview", "path", "saveconfig", "status", "quit", "god", "notarget", "map",
        "restart", "changelevel", "changelevel2", "connect", "reconnect", "name", "playerclass", "noclip", "version",
        "say", "say_team", "tell", "color", "kill", "pause", "spawn", "begin", "prespawn", "kick", "ping", "load",
        "save", "give", "startdemos", "demos", "stopdemo", "viewmodel", "viewframe", "viewnext", "viewprev", "mcache",
        "create", "commands", "bind", "unbind", "unbindall", "toggleconsole", "messagemode", "messagemode2", "clear",
        "togglemenu", "menu_main", "menu_singleplayer", "menu_load", "menu_save", "menu_multiplayer", "menu_setup",
        "menu_options", "menu_keys", "menu_video", "help", "menu_quit", "menu_class", "edict", "edicts", "edictcount",
        "profile", "slist", "listen", "maxplayers", "port", "sv_edicts", "screenshot", "sizeup", "sizedown",
        "timerefresh", "pointfile", "play", "playvol", "stopsound", "soundlist", "soundinfo", "+showinfo",
        "-showinfo", "+showdm", "-showdm", "invleft", "invright", "invuse", "invoff", "toggle_dm", "+moveup",
        "-moveup", "+movedown", "-movedown", "+left", "-left", "+right", "-right", "+forward", "-forward", "+back",
        "-back", "+lookup", "-lookup", "+lookdown", "-lookdown", "+strafe", "-strafe", "+moveleft", "-moveleft",
        "+moveright", "-moveright", "+speed", "-speed", "+attack", "-attack", "+use", "-use", "+jump", "-jump",
        "impulse", "+klook", "-klook", "+mlook", "-mlook", "+crouch", "-crouch", "+infoplaque", "-infoplaque",
        "entities", "disconnect", "record", "stop", "playdemo", "timedemo", "sensitivity_save",
    ]
}
