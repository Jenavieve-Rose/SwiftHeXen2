// SPDX-License-Identifier: GPL-2.0-or-later
// The `host` capture mode (design doc Phase 1): what the engine registers, how HOST.C turns wall
// time into frames and sub-steps, how CMD.C runs text, and how the console, keys and buttons
// behave. Run with -simsound rather than -nosound, so S_Init registers its variables and commands
// without opening a device.
#include "quakedef.h"

extern cvar_t *cvar_vars;
extern cvar_t sys_adaptive, host_framerate, sensitivity, volume, bgmvolume;
extern double oldrealtime;
extern sizebuf_t cmd_text;
extern void *cmd_alias;
extern kbutton_t in_mlook, in_klook, in_left, in_right, in_forward, in_back, in_lookup, in_lookdown;
extern kbutton_t in_moveleft, in_moveright, in_strafe, in_speed, in_use, in_jump, in_attack, in_up, in_down;
extern kbutton_t in_crouch, in_infoplaque;
void ListCommands(char *prefix);

// Console text goes to this file while it is set (Ref_ConsolePrint, from Con_Printf).
static FILE *console_file;
void Ref_ConsolePrint(const char *text) {
    if (console_file) fputs(text, console_file);
}

static FILE *open_capture(const char *name) {
    char path[128];
    FILE *file;
    snprintf(path, sizeof(path), "captures/%s", name);
    file = fopen(path, "wb");
    if (!file) Sys_Error("Cannot open %s", path);
    return file;
}

static void close_capture(FILE *file, const char *name) {
    if (fclose(file)) Sys_Error("Cannot write %s", name);
}

// Every registered variable, newest first as cvar_vars links them, at its value after Host_Init:
// name, value, archived, announced to players (cvar_t.server).
static void registered_variables(void) {
    FILE *file = open_capture("variables.tsv");
    cvar_t *variable;
    fprintf(file, "name\tvalue\tarchive\tserver\n");
    for (variable = cvar_vars; variable; variable = variable->next)
        fprintf(file, "%s\t%s\t%d\t%d\n", variable->name, variable->string, variable->archive, variable->server);
    close_capture(file, "variables.tsv");
}

// What `list` prints with no prefix: every command, newest first. refmark is the harness's own.
static void registered_commands(void) {
    console_file = open_capture("command-list.txt");
    ListCommands("");
    close_capture(console_file, "command-list.txt");
    console_file = NULL;
}

// Sub-steps of the frame being traced (Ref_HostStep, from _Host_Frame through the capture-hook patch).
static int host_steps;
static double host_step_duration;
void Ref_HostStep(double frame_duration) {
    ++host_steps;
    host_step_duration = frame_duration;
}

// One call of Host_Frame per row. The columns after the inputs are the engine's state after the call.
static void clock_trace(void) {
    static const struct { float delta; int timedemo; const char *framerate; const char *adaptive; } rows[] = {
        {0.004f, 0, "0", "1"}, {0.004f, 0, "0", "1"}, {0.008f, 0, "0", "1"},  // three short frames add up to one
        {0.02f, 0, "0", "1"}, {0.05f, 0, "0", "1"},                          // ordinary frames, one sub-step
        {0.12f, 0, "0", "1"},                                                // two sub-steps, 0.02 s pushed back
        {0.01f, 0, "0", "1"},                                                // the pushed-back time is run now
        {0.3f, 0, "0", "1"}, {0.1f, 0, "0", "1"},                            // six and two sub-steps
        {1.5f, 0, "0", "1"},                                                 // over a second: one sub-step
        {0.0001f, 1, "0", "1"},                                              // timedemo: no rate limit
        {0.02f, 0, "0.125", "1"},                                            // host_framerate, sub-stepped
        {0.12f, 0, "0", "0"}, {0.0005f, 0, "0", "0"}, {0.02f, 0, "0", "0"},  // sys_adaptive 0: clamped
    };
    FILE *file = open_capture("host-time.tsv");
    int row;
    fprintf(file, "step\tdelta\ttimedemo\tframerate\tadaptive\taccepted\trealtime\toldrealtime\tframetime\thost_time\tsubsteps\tsubstep\n");
    for (row = 0; row < (int)(sizeof(rows) / sizeof(rows[0])); ++row) {
        int frames_before = host_framecount;
        cls.timedemo = rows[row].timedemo;
        Cvar_Set("host_framerate", (char *)rows[row].framerate);
        Cvar_Set("sys_adaptive", (char *)rows[row].adaptive);
        host_steps = 0;
        host_step_duration = 0;
        Host_Frame(rows[row].delta);
        fprintf(file, "%d\t%.9g\t%d\t%s\t%s\t%d\t%.17g\t%.17g\t%.17g\t%.17g\t%d\t%.17g\n", row, rows[row].delta,
                rows[row].timedemo, rows[row].framerate, rows[row].adaptive, host_framecount != frames_before,
                realtime, oldrealtime, host_frametime, host_time, host_steps, host_step_duration);
    }
    close_capture(file, "host-time.tsv");
    cls.timedemo = false;
    Cvar_Set("host_framerate", "0");
    Cvar_Set("sys_adaptive", "1");
}

// The command trace: aliases, a quoted semicolon and wait, read by Cbuf_Execute over two frames.
static FILE *command_trace;
static void mark(void) {
    int i;
    for (i = 1; i < Cmd_Argc(); ++i) fprintf(command_trace, "%s%s", i == 1 ? "" : "|", Cmd_Argv(i));
    fputc('\n', command_trace);
}
void Ref_RegisterHostCommands(void) { Cmd_AddCommand("refmark", mark); }

static void command_fixture(void) {
    command_trace = open_capture("commands.txt");
    Cbuf_InsertText("refmark first;alias href \"refmark middle;wait;refmark resumed\"\nhref\nrefmark \"last;quoted\"\nwait\n");
    Cbuf_Execute();
    fputs("-- next host frame --\n", command_trace);
    Cbuf_Execute();
    close_capture(command_trace, "commands.txt");
}

// The console trace: console-steps.txt replayed through the real console, key and button code. After each
// frame it lists the buttons that are held or have impulses, and four variables.
static void console_frame_state(int frame) {
    static const struct { const char *name; kbutton_t *button; } buttons[] = {
        {"moveup", &in_up}, {"movedown", &in_down}, {"left", &in_left}, {"right", &in_right},
        {"forward", &in_forward}, {"back", &in_back}, {"lookup", &in_lookup}, {"lookdown", &in_lookdown},
        {"strafe", &in_strafe}, {"moveleft", &in_moveleft}, {"moveright", &in_moveright}, {"speed", &in_speed},
        {"attack", &in_attack}, {"use", &in_use}, {"jump", &in_jump}, {"klook", &in_klook}, {"mlook", &in_mlook},
        {"crouch", &in_crouch}, {"infoplaque", &in_infoplaque},
    };
    cvar_t *variables[] = {&host_framerate, &sensitivity, &volume, &bgmvolume};
    int i;
    fprintf(console_file, "-- frame %d\n", frame);
    for (i = 0; i < (int)(sizeof(buttons) / sizeof(buttons[0])); ++i) {
        kbutton_t *b = buttons[i].button;
        if (b->state || b->down[0] || b->down[1])
            fprintf(console_file, "button %s %d %d %d\n", buttons[i].name, b->state, b->down[0], b->down[1]);
    }
    for (i = 0; i < 4; ++i) fprintf(console_file, "value %s %.9g\n", variables[i]->name, variables[i]->value);
}

static void console_fixture(void) {
    static char *arguments[64];
    static char argument_text[1024];
    char line[4096];
    int frame = 0;
    FILE *steps = fopen("console-steps.txt", "rb");
    if (!steps) Sys_Error("Cannot open console-steps.txt");
    cmd_alias = NULL;
    console_file = open_capture("console.txt");
    while (fgets(line, sizeof(line), steps)) {
        line[strcspn(line, "\n")] = 0;
        if (!line[0] || line[0] == '#') continue;
        if (!strncmp(line, "text ", 5)) {
            Cbuf_AddText(line + 5);
            Cbuf_AddText("\n");
        } else if (!strncmp(line, "args", 4)) {
            char *word;
            com_argc = 0;
            arguments[com_argc++] = "hexen2";
            strcpy(argument_text, line + 4);
            for (word = strtok(argument_text, " "); word && com_argc < 63; word = strtok(NULL, " "))
                arguments[com_argc++] = word;
            com_argv = arguments;
        } else if (!strncmp(line, "key ", 4)) {
            int key;
            char state[8];
            if (sscanf(line + 4, "%d %7s", &key, state) != 2) Sys_Error("Bad key step: %s", line);
            // Con_Printf redraws the screen, which forces the console down while no level is loaded.
            // Keys go to the game, as in a level.
            key_dest = key_game;
            con_forcedup = false;
            Key_Event(key, !strcmp(state, "down"));
        } else if (!strcmp(line, "frame")) {
            Cbuf_Execute();
            console_frame_state(++frame);
        } else Sys_Error("Unknown console step: %s", line);
    }
    fclose(steps);
    close_capture(console_file, "console.txt");
    console_file = NULL;
}

void Ref_HostCapture(void) {
    registered_variables();
    registered_commands();
    SZ_Clear(&cmd_text);  // Drop the pending "exec hexen.rc": only the traces run.
    clock_trace();
    command_fixture();
    key_dest = key_game;
    console_fixture();
}
