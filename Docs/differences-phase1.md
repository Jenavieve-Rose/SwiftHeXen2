<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 1 differences: HeXen II against WinQuake

Chunk 1.1. Each file of `hexen2/H2MP/code` that Phase 1 owns was compared with WinQuake 1.09
(`Quake_Mac/Quake/WinQuake`) with `diff -w`, after dropping carriage returns. Changes that only
swap Quake's `Q_str*`/`Q_mem*` helpers for the C library's, licence headers, Visual SourceSafe
logs and whitespace are not listed: they do not change behaviour.

One swap of that kind **does** change behaviour, and the Phase 1 console trace found it: Raven
replaced `Q_atof` and `Q_atoi` with the C library's `atof` and `atoi` everywhere (CMD.C's log:
*removed the slow "quake" version of common functions*). `Q_atof` read hexadecimal (`0x1F`) and
quoted characters (`'A`) and no exponent; `atof` reads leading space, a `+` sign and an exponent
(`12.5e3` is 12,500), and Visual C++ 5's, which the game shipped with, reads no hexadecimal. Ported:
`HexenNumber.value(of:)` is that `atof`, and the C reference is given the same one (decision D-12).
It reaches every module that reads numbers: console variables now, entity fields and commands in
the phases that adapt them.

Every other difference is below with what the port does about it. **Ported** means Phase 1 changes
the Swift code to match; **phase N** means the difference belongs to code another phase adapts, and
that phase's difference chunk picks it up; **not ported** says why.

## `CMD.C`, `CMD.H`

| Difference | Port |
| --- | --- |
| New command `list [prefix]` prints every command whose name starts with the prefix, ignoring case, newest first (`Cmd_List_f`, `ListCommands`) | Ported: built-in `list` (chunk 1.3) |
| Commands live in a fixed table of 170 (`MAX_CMDS`); the 171st prints `Could not add command <name>` | Not ported: a table size, not behaviour a player meets. The port's catalogue registers fewer than 170 |
| `Cmd_AddCommand` silently drops every command but `quit` when `LegitCopy` is false | Phase 2 (registered check, chunk 2.3). `LegitCopy` is only false in the CD-checking builds (`SECURE`, `ACTIVISION`); the released source sets neither |
| `WriteCommands` writes the command list to a file | Not ported: no caller in the source |
| `Cbuf_AddText`, `Cbuf_InsertText`, `Cbuf_Execute`, `Cmd_TokenizeString`, `Cmd_Alias_f`, `Cmd_Exec_f`, `Cmd_Echo_f`, `Cmd_StuffCmds_f`, `Cmd_Wait_f`: unchanged | None needed. The command buffer is still 8,192 bytes (`Cmd_Init`) |

## `CVAR.C`, `CVAR.H`

| Difference | Port |
| --- | --- |
| A commented-out `LegitCopy` check in `Cvar_RegisterVariable` | None needed |
| Everything else (`Cvar_Set`, `Cvar_Command`, `Cvar_WriteVariables`, the `archive` and `server` flags) is unchanged | None needed |

## `KEYS.C`, `KEYS.H`

| Difference | Port |
| --- | --- |
| No mouse wheel: `K_MWHEELUP` (239) and `K_MWHEELDOWN` (240), their names and their console scrolling are gone | Not ported, kept as an extension: decision D-11. Mac mice and trackpads scroll, the numbers are unused by HeXen II, and no HeXen II `config.cfg` can name them. The keys menu's next weapon (impulse 10) and previous weapon (impulse 12), which `impulse.hc` still reads that way, can be bound to them |
| `Key_Event` stops the engine with `ctrl-alt-del pressed` when Control, Alt and Delete are all down | Not ported: a DOS-era escape hatch. macOS reserves its own quit keys |
| `Key_Event` queues `map keep1` on any key press while `cl.intermission` is 12 (the end of the mission pack) | Phase 8 (chunk 8.6, intermissions) |
| Key names, `keyshift`, `consolekeys`, `menubound`, binding and the console line editor are otherwise unchanged | None needed |

## `HOST.C`

| Difference | Port |
| --- | --- |
| `Host_FilterTime` clamps a frame to 0.05 s (Quake: 0.1 s), and only when `sys_adaptive` is 0 | Ported: `HostClock` (chunk 1.5) |
| `_Host_Frame` (the `#if !FPS_20` path, the one that is built) runs the server, client and effects in **sub-steps** of at most 0.05 s while `sys_adaptive` is set. A frame longer than 1 s counts as one 0.05 s step. A remainder under 0.05 s is not simulated: it is taken off the frame's duration and pushed back onto `oldrealtime`, so the next frame covers it | Ported: `HostClock` returns the sub-steps and `GameHost` runs the stages of each one (chunk 1.5) |
| Each sub-step ends with `R_UpdateParticles` and `CL_UpdateEffects` | Ported as the host stage `clientEffects`; the client runs it in Phase 4 (chunks 4.7, 4.8) |
| `Host_ServerFrame` also runs `R_UpdateParticles` and `CL_UpdateEffects` after `SV_Physics` | Phase 4 (the client effects) and Phase 6 (the server frame) |
| New cvars `randomclass` (0), `sys_adaptive` (1, archived), `sys_quake2` (1, archived, registered here but defined in `SV_MAIN.C`); `developer` is now archived | Ported: the typed catalogue (chunk 1.3) |
| New command `saveconfig <name>`: writes the configuration to another file; refuses `..` and runs only when typed (`src_command`) | Ported (chunk 1.6) |
| `Host_WriteConfiguration` takes a file name, and ends the file with `+mlook` when mouse look is held | Ported (chunk 1.6) |
| `Host_WriteConfiguration` does nothing when `LegitCopy` is false | Phase 2 (chunk 2.3) |
| `SV_DropClient` clears the client's edict and sets `send_all_v` | Phase 6 |
| `Host_Init` starts `exec hexen.rc` (Quake: `quake.rc`) and initialises MIDI and the new status bar | Ported: `hexen.rc` (chunk 1.6). MIDI and the status bar are Phase 8 |
| `Host_Init` always demands `MINIMUM_MEMORY` | Not ported: the port has no hunk |
| `Host_Shutdown` writes `config.cfg` and shuts MIDI down | Ported for `config.cfg` (chunk 1.6); MIDI is Phase 8 |

The Win32 loop in `SYS_WIN.C`, which `HOST.C` relies on, adds two cvars: `sys_ticrate` (0.05), the
time a **dedicated** server waits between frames, and `sys_delay` (0, archived), milliseconds to
sleep each frame. Both are in the catalogue; the dedicated loop that reads `sys_ticrate` is
Phase 9, and `sys_delay` is not acted on (the display link paces the app).

## `COMMON.C`, `COMMON.H`

| Difference | Port |
| --- | --- |
| `COM_Parse`, `COM_CheckParm` and every `MSG_Read*`/`MSG_Write*` are unchanged | None needed |
| `SZ_GetSpace` counts bytes written while `effectdata` is set (`effectsize`), for the server's effect table | Phase 6 (chunk 6.6) |
| `SZ_GetSpace` overflow messages gain a newline and the buffer sizes | Not ported: the port's buffers report overflow as typed errors, not console text |
| Search path: `data1`, then `portals`; packs `pak0` to `pak9`, skipping missing numbers; `-savedir`; `oem` set when `pak2` mounts; `COM_FindFile`'s pack override | Phase 2 (chunk 2.2) and Phase 10 (chunk 10.2) |
| Registered check: new pack counts and CRCs, `Playing retail version.`, `pop.lmp` decrypted in Activision builds | Phase 2 (chunk 2.3) |
| CD and encryption checks (`FindCD`, `FindEncryption`, `DecryptFile`) | Not ported: only the `SECURE` and `ACTIVISION` builds define them, and the retail data is not encrypted |
| New cvars `oem` and `*gamedir` | Ported: the typed catalogue (chunk 1.3) |
| `COM_LoadFile` reports the file's size | Phase 2 |

## `Quakedef.h`, `NET.H`

| Difference | Port |
| --- | --- |
| `MAX_MSGLEN` is 20,000 (Quake: 8,000): the reliable message a client may queue, and the largest demo record | Ported (chunk 1.2) |
| `NET_MAXMESSAGE` is 16,384 (Quake: 8,192): the transport's message buffer, the loopback queue and the server's datagram buffers | Ported (chunk 1.2) |
| `MAX_DATAGRAM` is still 1,024 | None needed |
| `MAX_MODELS` and `MAX_SOUNDS` are 512, `MAX_EDICTS` 600, `MAX_SCOREBOARD` 16, new `MAX_INVENTORY`, `NUM_CLASSES`, artifact flags, `entity_state_t` with scale, draw flags and absolute light | Phases 3, 4 and 6 |
| `HX_FRAME_TIME` (0.05) and `HX_FPS` (20) | Ported: `HostClock.serverTickDuration` (chunk 1.5) |
| `GAMENAME` is `data1` | Phase 2 |

## `CL_INPUT.C` and `Sbar.c` (the commands chunk 1.4 needs)

| Difference | Port |
| --- | --- |
| New buttons `+crouch` and `+infoplaque`, registered after `+mlook` | Ported (chunk 1.4) |
| `+crouch`, `-crouch`, `+infoplaque` and `-infoplaque` act only while keys go to the game (`key_dest == key_game`); `+infoplaque` raises the objectives plaque and `-infoplaque` lowers it | Ported (chunk 1.4); drawing the plaque is Phase 8 |
| The status bar registers `+showinfo`, `-showinfo`, `+showdm`, `-showdm`, `invleft`, `invright`, `invuse`, `invoff` and `toggle_dm`, and the cvars `dm_mode`, `barspeed` and `sbtemp` | Registered and typed (chunk 1.4); what they do to the bar is Phase 8 (chunk 8.4) |
