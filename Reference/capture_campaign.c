// SPDX-License-Identifier: GPL-2.0-or-later
// The `campaign` capture mode (design doc 10.1, T10.1): one level's checkpoint, as a player starting it sees it.
//
// It writes play-steps.txt for the `play` mode (capture_play.c), `playerclass <class>; map <level>` and then
// HEXEN2_REFERENCE_FRAMES host frames, and runs it: the menu is closed, nothing is drawn, each host frame is one
// server tick. When the play capture returns it writes captures/campaign.tsv, one row: the level, the class, the
// skill, the program's statement count (Reference/verify_campaign.py names the program from it), the edicts
// allocated, the model and sound precaches, the sign-on size, the host frame the player signed on in, then the
// last frame's server time and the player's origin, view angles, health, experience, level, weapon and flags.
// `hexentool campaign` writes the same row from the Swift session (Engine/Sources/HexenHost/ScriptedPlay+Campaign.swift).
#include "quakedef.h"

void Ref_PlayCapture(void);

static const char *campaign_setting(const char *name, const char *fallback) {
    const char *value = getenv(name);
    return value && *value ? value : fallback;
}

static int names_in(char **names, int capacity) {
    int count = 0;
    while (count < capacity && names[count]) ++count;
    return count;
}

// The first row of play.tsv after its header is the host frame the player signed on in.
static int signed_on_frame(void) {
    char line[1024];
    int frame = 0;
    FILE *table = fopen("captures/play.tsv", "r");
    if (!table) Sys_Error("campaign: no play.tsv");
    if (fgets(line, sizeof(line), table) && fgets(line, sizeof(line), table)) frame = atoi(line);
    fclose(table);
    return frame;
}

void Ref_CampaignCapture(void) {
    const char *map = campaign_setting("HEXEN2_REFERENCE_MAP", "demo1");
    const char *player_class = campaign_setting("HEXEN2_REFERENCE_CLASS", "1");
    int frames = atoi(campaign_setting("HEXEN2_REFERENCE_FRAMES", "200"));
    entvars_t *player;
    FILE *file = fopen("play-steps.txt", "wb");

    if (!file) Sys_Error("campaign: cannot write play-steps.txt");
    fprintf(file, "%d\tplayerclass %s; map %s\n", frames, player_class, map);
    fclose(file);
    Ref_PlayCapture();
    if (!sv.active || strcmp(sv.name, map)) Sys_Error("campaign: %s is not running", map);

    player = &EDICT_NUM(1)->v;
    file = fopen("captures/campaign.tsv", "wb");
    if (!file) Sys_Error("campaign: cannot write campaign.tsv");
    fprintf(file, "%s\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%.9g", sv.name, (int)cl_playerclass.value, current_skill,
            progs->numstatements, sv.num_edicts, names_in(sv.model_precache, MAX_MODELS),
            names_in(sv.sound_precache, MAX_SOUNDS), sv.signon.cursize, signed_on_frame(), frames, sv.time);
    fprintf(file, "\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g", player->origin[0], player->origin[1], player->origin[2],
            player->v_angle[0], player->v_angle[1], player->v_angle[2]);
    fprintf(file, "\t%.9g\t%.9g\t%.9g\t%.9g\t%d\n", player->health, player->experience, player->level, player->weapon,
            (int)player->flags);
    if (fclose(file)) Sys_Error("Cannot write campaign.tsv");
}
