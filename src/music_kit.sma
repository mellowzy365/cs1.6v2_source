#include <amxmodx>
#include <nvault>
#include <amxmisc>

#define PLUGIN  "Music Kit"
#define VERSION "1.8.2"
#define AUTHOR  "Mellowzy"

#define MAX_KITS   64
#define MAX_CLIENT 32
#define AUTH_LEN   34

#define TASK_R10   5100
#define TASK_B10   5200
#define TASK_TEAM  6000

enum {
    EV_START_ROUND = 0,
    EV_START_ACTION,
    EV_MATCH_START,
    EV_ROUND_10S,
    EV_BOMB_PLANTED,
    EV_BOMB_10S,
    EV_WON_ROUND,
    EV_LOST_ROUND,
    EV_DEATH_CAM,
    EV_CHOOSE_TEAM,
    EV_COUNT
}

// Key di music_kit.cfg (urutan harus sama dengan enum di atas)
new const g_keys[EV_COUNT][] = {
    "start_round", "start_action", "match_start", "round_10s", "bomb_planted",
    "bomb_10s", "won_round", "lost_round", "death_cam", "choose_team"
};

// Prioritas: event berprioritas lebih rendah tidak menimpa yang lebih tinggi
new const g_prio[EV_COUNT] = { 1, 2, 2, 3, 4, 5, 6, 6, 3, 1 };

new g_kitName[MAX_KITS][32];
new g_kitSnd[MAX_KITS][EV_COUNT][64];
new g_kitCount;

new g_kit[MAX_CLIENT + 1];
new g_cur[MAX_CLIENT + 1];
new bool:g_teamPlayed[MAX_CLIENT + 1];
new g_auth[MAX_CLIENT + 1][35];

new g_vault;
new bool:g_matchStart = true;
new g_maxplayers;

public plugin_precache() {
    LoadKits();
}

public plugin_init() {
    register_plugin(PLUGIN, VERSION, AUTHOR);

    register_clcmd("say /musickit", "CmdMenu");
    register_clcmd("say /mk", "CmdMenu");
    register_clcmd("musickit", "CmdMenu");

    register_event("HLTV", "EvNewRound", "a", "1=0", "2=0");
    register_logevent("EvRoundStart", 2, "1=Round_Start");
    register_logevent("EvPlanted", 3, "2=Planted_The_Bomb");
    register_logevent("EvDefused", 3, "2=Defused_The_Bomb");

    register_event("SendAudio", "EvTWin", "a", "2&%!MRAD_terwin");
    register_event("SendAudio", "EvCTWin", "a", "2&%!MRAD_ctwin");
    register_event("DeathMsg", "EvDeath", "a");

    register_event("TextMsg", "EvRestart", "a", "2&#Game_C");
    register_event("TextMsg", "EvRestart", "a", "2&#Game_w");

    register_message(get_user_msgid("VGUIMenu"), "MsgVGUIMenu");
    register_message(get_user_msgid("ShowMenu"), "MsgShowMenu");

    g_vault = nvault_open("musickit");
    g_maxplayers = get_maxplayers();
}

public plugin_end() {
    if (g_vault != -1) nvault_close(g_vault);
}

// ---------------------------------------------------------------- CFG

LoadKits() {
    new path[128];
    get_configsdir(path, charsmax(path));
    add(path, charsmax(path), "/music_kit.cfg");

    new f = fopen(path, "rt");
    if (!f) {
        log_amx("[%s] File not found: %s", PLUGIN, path);
        return;
    }

    new line[192], key[32], val[96];
    new cur = -1, pos, end, ev;

    while (!feof(f)) {
        fgets(f, line, charsmax(line));
        trim(line);

        if (!line[0] || line[0] == ';' || (line[0] == '/' && line[1] == '/'))
            continue;

        if (line[0] == '[') {
            if (g_kitCount >= MAX_KITS) break;
            end = contain(line, "]");
            if (end < 2) continue;
            copy(g_kitName[g_kitCount], min(end - 1, 31), line[1]);
            cur = g_kitCount++;
            continue;
        }

        if (cur < 0) continue;

        pos = contain(line, "=");
        if (pos < 1) continue;

        copy(key, min(pos, charsmax(key)), line);
        trim(key);
        copy(val, charsmax(val), line[pos + 1]);
        trim(val);

        for (ev = 0; ev < EV_COUNT; ev++) {
            if (equali(key, g_keys[ev])) {
                copy(g_kitSnd[cur][ev], 63, val);
                if (val[0]) PrecacheSound(val);
                break;
            }
        }
    }
    fclose(f);

    log_amx("[%s] %d music kit loaded.", PLUGIN, g_kitCount);
}

PrecacheSound(const val[]) {
    new file[96];
    formatex(file, charsmax(file), "sound/musickit/%s", val[equali(val, "loop:", 5) ? 5 : 0]);
    if (file_exists(file)) precache_generic(file);
    else log_amx("[%s] file not found: %s", PLUGIN, file);
}

// ---------------------------------------------------------------- PLAY

stock PlayEvent(id, ev) {
    if (!is_user_connected(id) || is_user_bot(id) || is_user_hltv(id)) return;

    new k = g_kit[id];
    if (k < 0 || !g_kitSnd[k][ev][0]) return;
    if (g_prio[ev] < g_cur[id]) return;

    g_cur[id] = g_prio[ev];
    client_cmd(id, "mp3 stop");

    if (equali(g_kitSnd[k][ev], "loop:", 5))
        client_cmd(id, "mp3 loop sound/musickit/%s", g_kitSnd[k][ev][5]);
    else
        client_cmd(id, "mp3 play sound/musickit/%s", g_kitSnd[k][ev]);
}

stock PlayAll(ev) {
    for (new id = 1; id <= g_maxplayers; id++)
        PlayEvent(id, ev);
}

StopAll() {
    for (new id = 1; id <= g_maxplayers; id++) {
        if (is_user_connected(id) && !is_user_bot(id)) {
            client_cmd(id, "mp3 stop");
            g_cur[id] = 0;
        }
    }
}

ClearTasks() {
    remove_task(TASK_R10);
    remove_task(TASK_B10);
}

// ---------------------------------------------------------------- EVENTS

public EvRestart() {
    g_matchStart = true;
    ClearTasks();
}

public EvNewRound() {
    ClearTasks();
    StopAll();

    if (g_matchStart) {
        g_matchStart = false;
        PlayAll(EV_MATCH_START);
    } else {
        PlayAll(EV_START_ROUND);
    }
}

public EvRoundStart() {
    PlayAll(EV_START_ACTION);

    new Float:t = get_cvar_float("mp_roundtime") * 60.0 - 10.0;
    if (t > 0.0) set_task(t, "TaskRound10", TASK_R10);
}

public TaskRound10() {
    PlayAll(EV_ROUND_10S);
}

public EvPlanted() {
    remove_task(TASK_R10);
    PlayAll(EV_BOMB_PLANTED);

    new Float:t = get_cvar_float("mp_c4timer") - 10.0;
    if (t > 0.0) set_task(t, "TaskBomb10", TASK_B10);
}

public TaskBomb10() {
    PlayAll(EV_BOMB_10S);
}

public EvDefused() {
    remove_task(TASK_B10);
}

public EvTWin()  { RoundEnd(1); }
public EvCTWin() { RoundEnd(2); }

RoundEnd(winTeam) {
    ClearTasks();

    new team;
    for (new id = 1; id <= g_maxplayers; id++) {
        if (!is_user_connected(id)) continue;
        team = get_user_team(id);
        if (team != 1 && team != 2) continue;
        PlayEvent(id, team == winTeam ? EV_WON_ROUND : EV_LOST_ROUND);
    }
}

public EvDeath() {
    new victim = read_data(2);
    if (victim >= 1 && victim <= g_maxplayers)
        PlayEvent(victim, EV_DEATH_CAM);
}

// Choose Team (menu pilih tim)
public MsgVGUIMenu(msgid, dest, id) {
    if (get_msg_arg_int(1) == 2) QueueTeamSound(id);
}

public MsgShowMenu(msgid, dest, id) {
    new txt[32];
    get_msg_arg_string(4, txt, charsmax(txt));
    if (containi(txt, "Team_Select") != -1) QueueTeamSound(id);
}

QueueTeamSound(id) {
    if (id < 1 || id > g_maxplayers || g_teamPlayed[id]) return;
    g_teamPlayed[id] = true;
    set_task(0.2, "TaskChooseTeam", TASK_TEAM + id);
}

public TaskChooseTeam(taskid) {
    PlayEvent(taskid - TASK_TEAM, EV_CHOOSE_TEAM);
}

// ---------------------------------------------------------------- CLIENT / NVAULT

public client_connect(id) {
    g_kit[id] = -1;
    g_cur[id] = 0;
    g_teamPlayed[id] = false;
    g_auth[id][0] = 0;
}

public client_authorized(id) {
    LoadPref(id);
}

public client_putinserver(id) {
    if (!g_auth[id][0]) LoadPref(id);
}

public client_disconnect(id) {
    remove_task(TASK_TEAM + id);
    g_kit[id] = -1;
    g_teamPlayed[id] = false;
}

LoadPref(id) {
    if (is_user_bot(id) || is_user_hltv(id)) return;

    get_user_authid(id, g_auth[id], AUTH_LEN);
    if (containi(g_auth[id], "LAN") != -1 || containi(g_auth[id], "PENDING") != -1)
        get_user_ip(id, g_auth[id], AUTH_LEN, 1);

    new saved[32];
    if (!nvault_get(g_vault, g_auth[id], saved, charsmax(saved))) return;

    for (new i = 0; i < g_kitCount; i++) {
        if (equal(saved, g_kitName[i])) {
            g_kit[id] = i;
            return;
        }
    }
}

SavePref(id) {
    if (!g_auth[id][0]) return;
    if (g_kit[id] < 0) nvault_set(g_vault, g_auth[id], "off");
    else nvault_set(g_vault, g_auth[id], g_kitName[g_kit[id]]);
}

// ---------------------------------------------------------------- MENU

public CmdMenu(id) {
    if (!g_kitCount) {
        client_print(id, print_chat, "[%s] none music kit available.", PLUGIN);
        return PLUGIN_HANDLED;
    }

    new title[96], cur[32], info[8];
    if (g_kit[id] < 0) copy(cur, charsmax(cur), "Off");
    else copy(cur, charsmax(cur), g_kitName[g_kit[id]]);

    formatex(title, charsmax(title), "\yMusic Kit \dv%s^n\wActive: \r%s", VERSION, cur);

    new menu = menu_create(title, "MenuHandler");
    menu_additem(menu, "\rOff \d(disable music)", "-1");

    for (new i = 0; i < g_kitCount; i++) {
        num_to_str(i, info, charsmax(info));
        menu_additem(menu, g_kitName[i], info);
    }

    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public MenuHandler(id, menu, item) {
    if (item == MENU_EXIT) {
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    new info[8], name[32], acc, cb;
    menu_item_getinfo(menu, item, acc, info, charsmax(info), name, charsmax(name), cb);
    menu_destroy(menu);

    g_kit[id] = str_to_num(info);
    SavePref(id);

    if (g_kit[id] < 0) {
        client_cmd(id, "mp3 stop");
        client_print(id, print_chat, "[%s] Music Disabled.", PLUGIN);
    } else {
        client_print(id, print_chat, "[%s] music choosed: %s", PLUGIN, g_kitName[g_kit[id]]);
        Preview(id);
    }
    return PLUGIN_HANDLED;
}

Preview(id) {
    new k = g_kit[id];
    g_cur[id] = 0;
    // Preview: pakai suara pertama yang terisi
    for (new ev = 0; ev < EV_COUNT; ev++) {
        if (g_kitSnd[k][ev][0]) {
            PlayEvent(id, ev);
            g_cur[id] = 0;
            return;
        }
    }
}
