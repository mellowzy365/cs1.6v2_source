/*
 * CS2 HUD (MetaDrawer) - AMX Mod X 1.8.2
 *
 * Font   : cstrike/gfx/test/StratumNo2.ttf
 * Gambar : cstrike/gfx/cs2_hud720/  dan  cstrike/gfx/cs2_hud720/weapons/
 *
 * Gambar : cstrike/gfx/cs2_hud720/, cs2_hud900/, cs2_hud1080/
 * Resolusi tiap pemain dibaca otomatis (client MetaDrawer tidak membaca ukuran
 * custom, jadi tiap ukuran punya set gambar sendiri).
 *
 * Modul server metadrawer_amxx.dll mengirim data yang tidak cocok dengan plugin
 * client metadrawer.dll 1.3 (centerX/centerY 2 byte, seharusnya 1; ukuran/style font
 * 1 byte, seharusnya lebih besar). Karena itu pesan gambar, teks, kotak, dan font
 * dikirim sendiri oleh plugin ini lewat message "MetaDrawer".
 *
 * Cvar:
 *   cs2hud_freezedim        1    layar redup saat freeze time, normal di sisa waktu terakhir
 *   cs2hud_freezedim_alpha  110  tingkat gelap (0 ~ 255)
 *   cs2hud_freezedim_sec    5    layar kembali normal saat sisa freeze time sebesar ini
 *   cs2hud_hide   1     sembunyikan HP, armor, timer, uang bawaan
 */

#include <amxmodx>
#include <fakemeta>
#include <cstrike>
#include <metadrawer>

#define MAX_DRAW_PER_TICK 6     /* batas gambar per pemain tiap 0.1 detik */

#define TASK_TICK  7100
#define TASK_READY 7200

#define WL_MAX 3        /* baris: primary, secondary, knife */
#define AV_MAX 10       /* avatar per tim */
#define SETS 3          /* jumlah set resolusi */

/* satu elemen = satu channel (gambar, teks, dan kotak punya channel masing-masing) */
enum
{
	E_NONE,
	E_BG, E_ARMOR_I, E_ARMOR_T, E_HP_I, E_HP_T, E_CLIP, E_BPAMMO,
	E_MONEY_I, E_MONEY_T, E_BUY, E_C4,
	E_TIMER_R, E_TIMER_I, E_TIMER_T, E_SCORE_R, E_SCORE_T, E_SCORE_CT,
	E_ALIVE_R, E_ALIVE_T, E_ALIVE_CT,
	E_NOTE_ROUND, E_NOTE_BOMB, E_WNAME,
	E_WIMG0, E_WIMG1, E_WIMG2,
	E_WTXT0, E_WTXT1, E_WTXT2,
	E_WN0, E_WN1, E_WN2, E_NUM4, E_NUM5,     /* nomor slot */
	E_SL0, E_SL1, E_SL2, E_SL3,              /* baris bawah: C4, flash, smoke, HE */
	E_DP_BG, E_DP_AV, E_DP_W, E_DP_BAR, E_DP_NAME, E_DP_KILL, E_DP_DMG,   /* panel "killed you" */
	E_HP_L, E_CLIP_L, E_KILLS, E_MAG,
	E_ALIVE_I_T, E_ALIVE_I_CT,
	E_AV_T, E_AV_T_END = E_AV_T + AV_MAX - 1,
	E_AV_CT, E_AV_CT_END = E_AV_CT + AV_MAX - 1,
	E_HIT, E_MVP_BG, E_MVP_AV, E_MVP_TAG, E_MVP_TAGT, E_MVP_NAME,     /* kotak MVP di bawah round won/lost */
	E_COUNT
};

/* channel teks = elemen + set * E_COUNT harus tetap di bawah 256 */
#assert E_COUNT * SETS < 256

enum
{
	I_BG_TR, I_BG_CT, I_ARMOR, I_HEALTH, I_DOLLAR, I_BUY, I_BOMB, I_TIMER,
	I_PLANTED, I_PICKED, I_DROPPED, I_WON, I_LOST, I_BOMB_S, I_LINE, I_AV_T, I_AV_CT, I_ALIVE, I_BOX36, I_BOX34,
	I_KILL1, I_KILL2, I_KILL3, I_KILL4, I_KILL5, I_MAG, I_SL_C4, I_SL_FLASH, I_SL_SMOKE, I_SL_HE,
	I_DP_BG, I_DP_AV_T, I_DP_AV_CT, I_DP_BAR,
	I_HIT, I_MVP_BG_T, I_MVP_BG_CT, I_MVP_AV_T, I_MVP_AV_CT, I_MVP_TAG,
	I_COUNT
};

new const IMAGES[I_COUNT][] =
{
	"gfx/cs2_hud720/hudbg_tr.tga",
	"gfx/cs2_hud720/hudbg_ct.tga",
	"gfx/cs2_hud720/armor_b.png",
	"gfx/cs2_hud720/health.png",
	"gfx/cs2_hud720/dollar_sign.png",
	"gfx/cs2_hud720/buyzone.png",
	"gfx/cs2_hud720/bomb_icon.png",
	"gfx/cs2_hud720/timer.png",
	"gfx/cs2_hud720/bomplanted.png",
	"gfx/cs2_hud720/pickedbomb.png",
	"gfx/cs2_hud720/droppedbomb.png",
	"gfx/cs2_hud720/wonround.png",
	"gfx/cs2_hud720/lostround.png",
	"gfx/cs2_hud720/bomb_small.png",
	"gfx/cs2_hud720/line.png",
	"gfx/cs2_hud720/avatar_t.png",
	"gfx/cs2_hud720/avatar_ct.png",
	"gfx/cs2_hud720/alive.png",
	"gfx/cs2_hud720/box36.png",
	"gfx/cs2_hud720/box34.png",
	"gfx/cs2_hud720/kill1.png",
	"gfx/cs2_hud720/kill2.png",
	"gfx/cs2_hud720/kill3.png",
	"gfx/cs2_hud720/kill4.png",
	"gfx/cs2_hud720/kill5.png",
	"gfx/cs2_hud720/mag.png",
	"gfx/cs2_hud720/sl_c4.png",
	"gfx/cs2_hud720/sl_flash.png",
	"gfx/cs2_hud720/sl_smoke.png",
	"gfx/cs2_hud720/sl_he.png",
	"gfx/cs2_hud720/dp_bg.png",
	"gfx/cs2_hud720/dp_av_t.png",
	"gfx/cs2_hud720/dp_av_ct.png",
	"gfx/cs2_hud720/dp_bar.png",
	"gfx/cs2_hud720/takedamage.png",
	"gfx/cs2_hud720/mvp_bg_t.png",
	"gfx/cs2_hud720/mvp_bg_ct.png",
	"gfx/cs2_hud720/mvp_av_t.png",
	"gfx/cs2_hud720/mvp_av_ct.png",
	"gfx/cs2_hud720/mvp_tag.png"
};

/* urutan mengikuti nomor CSW_*. "" = tidak ada senjata / tidak ada gambar */
new const WPN_FILE[31][] =
{
	"", "P228", "", "SCOUT", "HEGRENADE", "XM1014", "C4", "MAC10", "AUG",
	"SMOKEGRENADE", "ELITE", "", "UMP45", "SG550", "GALIL", "FAMAS", "USP",
	"GLOCK18", "AWP", "MP5", "M249", "M3", "M4A1", "TMP", "G3SG1",
	"FLASHBANG", "DEAGLE", "SG552", "AK47", "KNIFE", "P90"
};

new const WPN_NAME[31][] =
{
	"", "P250", "", "SSG-08", "HE GRENADE", "XM1014", "C4", "MAC-10", "AUG",
	"SMOKE GRENADE", "DUAL BERRETAS", "FIVE-SEVEN", "UMP45", "SCAR-20", "GALIL-AR", "FAMAS", "USP-S",
	"GLOCK-18", "AWP", "MP7", "M249", "NOVA", "M4A1-S", "MP9", "G3SG1",
	"FLASHBANG", "DESSERT EAGLE", "SG553", "AK-47", "KNIFE", "P90"
};

/* urutan tampil dari atas ke bawah: primary, secondary, pisau, granat */
new const WPN_ORDER[] =
{
	CSW_SCOUT, CSW_XM1014, CSW_MAC10, CSW_AUG, CSW_UMP45, CSW_SG550, CSW_GALIL,
	CSW_FAMAS, CSW_AWP, CSW_MP5NAVY, CSW_M249, CSW_M3, CSW_M4A1, CSW_TMP,
	CSW_G3SG1, CSW_SG552, CSW_AK47, CSW_P90,
	CSW_P228, CSW_ELITE, CSW_FIVESEVEN, CSW_USP, CSW_GLOCK18, CSW_DEAGLE,
	CSW_KNIFE, CSW_HEGRENADE, CSW_FLASHBANG, CSW_SMOKEGRENADE
};

/* baris bawah weapon list, urut dari kiri: C4 (slot 5), flash, smoke, HE (slot 4).
 * SL_X = jarak tepi kanan ikon ke tepi kanan layar (piksel acuan 1080p) */
new const SL_CSW[4] = { CSW_C4, CSW_FLASHBANG, CSW_SMOKEGRENADE, CSW_HEGRENADE };
new const SL_IMG[4] = { I_SL_C4, I_SL_FLASH, I_SL_SMOKE, I_SL_HE };
new const SL_X[4] = { 180, 110, 60, 10 };

new const FONT_FILE[] = "gfx/test/StratumNo2.ttf";
new const FONT_NAME[] = "StratumNo2";

new g_key[33][E_COUNT];          /* 0 = tidak tampil */
new bool:g_ready[33];
new g_budget;
new g_maxplayers, g_msgHide;
new g_cvHide;
new g_size[SETS * E_COUNT];

new g_screenW = 1280;
new g_screenH = 720;
new g_msgMD;
new Float:g_scale = 0.8333;

new const SET_H[SETS] = { 720, 900, 1080 };

new g_set;                       /* set milik pemain yang sedang digambar */
new g_pset[33], g_pw[33], g_ph[33];

new g_kills[33];

/* panel "killed you": data pembunuh, senjata, dan damage yang kita terima */
new g_dmg[33][33], g_hits[33][33];
new g_dpKiller[33], g_dpWid[33], g_dpTeam[33], g_dpSerial[33];
new g_dpName[33][32];
new Float:g_dpEnd[33];
new g_cvDeath;

/* MVP ronde: pemain dengan kill terbanyak, ditampilkan di bawah round won/lost */
new g_mvpTeam, g_mvpSerial;
new g_mvpName[32];
new Float:g_mvpEnd;

/* ring merah saat terkena damage apapun */
new Float:g_hitEnd[33];
#define HIT_TIME 0.8

/* layar digelapkan saat freeze time selama sisa waktunya masih di atas batas detik */
new g_cvDim, g_cvDimAlpha, g_cvDimSec;
new g_msgFade;
new bool:g_dimmed[33];
new Float:g_freezeEnd;

/* koordinat panel ditulis dalam piksel asli 1080p, dikonversi ke satuan plugin (x 0.8) */
#define DPX(%1) ((%1) * 4 / 5)

new g_scoreT, g_scoreCT, g_aliveT, g_aliveCT;
new bool:g_planted, bool:g_freeze;
new Float:g_timerEnd, Float:g_bombEnd, Float:g_buyEnd;

new g_roundNote[33], Float:g_roundNoteEnd[33];
new g_bombNote[33], Float:g_bombNoteEnd[33];

/* ganti folder cs2_hud720 sesuai set resolusi */
set_path(const file[], set, out[], len)
{
	new folder[16];
	formatex(folder, charsmax(folder), "cs2_hud%d", SET_H[set]);
	copy(out, len, file);
	replace(out, len, "cs2_hud720", folder);
}

/* precache (load = false) atau md_loadimage (load = true) semua gambar */
all_images(bool:load)
{
	new base[64], path[64];

	for (new set = 0; set < SETS; set++)
	{
		for (new i = 0; i < I_COUNT + sizeof WPN_FILE; i++)
		{
			if (i < I_COUNT)
				copy(base, charsmax(base), IMAGES[i]);
			else if (WPN_FILE[i - I_COUNT][0])
				formatex(base, charsmax(base), "gfx/cs2_hud720/weapons/d_%s.tga", WPN_FILE[i - I_COUNT]);
			else
				continue;

			set_path(base, set, path, charsmax(path));

			if (load)
				md_loadimage(path);
			else
				precache_file(path);
		}
	}
}

public plugin_precache()
{
	precache_file(FONT_FILE);
	all_images(false);
}

precache_file(const file[])
{
	if (file_exists(file))
		precache_generic(file);
	else
		log_amx("File tidak ada: %s", file);
}

public plugin_init()
{
	register_plugin("CS2 HUD", "2.0", "Mellowzy");

	md_loadfontfile(FONT_FILE);
	all_images(true);

	g_cvHide = register_cvar("cs2hud_hide", "1");
	register_event("DeathMsg", "ev_death", "a");
	register_event("Damage", "ev_damage", "b", "2!0");
	g_cvDeath = register_cvar("cs2hud_deathtime", "7");
	g_cvDim = register_cvar("cs2hud_freezedim", "1");
	g_cvDimAlpha = register_cvar("cs2hud_freezedim_alpha", "110");
	g_cvDimSec = register_cvar("cs2hud_freezedim_sec", "5");
	g_msgFade = get_user_msgid("ScreenFade");

	g_maxplayers = get_maxplayers();
	g_msgMD = find_md_msg();

	if (!g_msgMD)
		set_fail_state("ID message MetaDrawer tidak ketemu");

	log_amx("ID message MetaDrawer: %d", g_msgMD);

	/* font harus didaftarkan di sini (MSG_INIT), setelah md_loadfontfile */
	init_fonts();
	g_msgHide = get_user_msgid("HideWeapon");

	if (g_msgHide)
		register_message(g_msgHide, "msg_hideweapon");

	if (get_user_msgid("StatusIcon"))
		register_message(get_user_msgid("StatusIcon"), "msg_statusicon");

	register_event("ResetHUD", "ev_resethud", "b");
	register_event("HLTV", "ev_new_round", "a", "1=0", "2=0");
	register_event("RoundTime", "ev_roundtime", "bc");
	register_event("TeamScore", "ev_teamscore", "a");
	register_event("SendAudio", "ev_win_t", "a", "2=%!MRAD_terwin");
	register_event("SendAudio", "ev_win_ct", "a", "2=%!MRAD_ctwin");

	register_logevent("ev_round_start", 2, "1=Round_Start");
	register_logevent("ev_planted", 3, "2=Planted_The_Bomb");
	register_logevent("ev_defused", 3, "2=Defused_The_Bomb");
	register_logevent("ev_got_bomb", 3, "2=Got_The_Bomb");
	register_logevent("ev_dropped_bomb", 3, "2=Dropped_The_Bomb");

	set_task(0.1, "task_tick", TASK_TICK, _, _, "b");
}

public client_putinserver(id)
{
	player_clear(id);

	if (!is_user_bot(id) && !is_user_hltv(id))
		set_task(3.0, "task_ready", TASK_READY + id);
}

public client_disconnect(id)
{
	player_clear(id);
}

player_clear(id)
{
	remove_task(TASK_READY + id);
	g_ready[id] = false;
	g_dimmed[id] = false;
	g_hitEnd[id] = 0.0;
	g_kills[id] = 0;
	g_roundNote[id] = 0;
	g_bombNote[id] = 0;
	arrayset(g_key[id], 0, E_COUNT);
}

public on_screen(id, const cvar[], const value[])
{
	new v = str_to_num(value);

	if (v <= 0 || !is_user_connected(id))
		return;

	if (equal(cvar, "md_screenwidth"))
		g_pw[id] = v;
	else
	{
		g_ph[id] = v;
		g_pset[id] = (v >= 1040) ? 2 : ((v >= 880) ? 1 : 0);
	}

	log_amx("Pemain %d: %dx%d, set %d", id, g_pw[id], g_ph[id], SET_H[g_pset[id]]);
	redraw(id);
}

public task_ready(taskid)
{
	new id = taskid - TASK_READY;

	if (!is_user_connected(id))
		return;

	/* default 720p, lalu tanya resolusi ke client */
	g_pset[id] = 0;
	g_pw[id] = 1280;
	g_ph[id] = 720;

	query_client_cvar(id, "md_screenwidth", "on_screen");
	query_client_cvar(id, "md_screenheight", "on_screen");

	g_ready[id] = true;
}

init_fonts()
{
	for (g_set = 0; g_set < SETS; g_set++)
	{
		g_scale = float(SET_H[g_set]) / 1080.0 * 1.25;
		set_fonts();
	}
}

set_fonts()
{
	font(E_ARMOR_T, 18);
	font(E_HP_T, 46);
	font(E_CLIP, 46);
	font(E_BPAMMO, 28);
	font(E_MONEY_T, 40);
	font(E_TIMER_T, 34);
	font(E_SCORE_T, 34);
	font(E_SCORE_CT, 34);
	font(E_ALIVE_T, 24);
	font(E_ALIVE_CT, 24);
	font(E_WNAME, 22);

	for (new k = 0; k < WL_MAX; k++)
	{
		font(E_WTXT0 + k, 24);
		font(E_WN0 + k, 16);
	}

	font(E_NUM4, 16);
	font(E_NUM5, 16);

	font(E_DP_NAME, 19);
	font(E_DP_KILL, 14);
	font(E_DP_DMG, 14);

	font(E_MVP_TAGT, 16);
	font(E_MVP_NAME, 26);
}

font(channel, size)
{

	g_size[channel + g_set * E_COUNT] = px(size);

	msg_start(MSG_INIT, 0);
	write_string("InitFont");
	write_short(channel + g_set * E_COUNT);
	write_string(FONT_NAME);
	write_short(px(size));
	write_short(0);
	write_long(_:FS_ANTIALIAS | _:FS_DROPSHADOW);
	write_long(_:FW_BOLD);
	message_end();
}

/* ---------------- event ---------------- */

redraw(id)
{
	for (new e = 1; e < E_COUNT; e++)
	{
		if (g_key[id][e])
			g_key[id][e] = -1;
	}
}

public ev_resethud(id)
{
	if (!is_user_connected(id) || is_user_bot(id))
		return;

	if (g_msgHide && get_pcvar_num(g_cvHide))
	{
		message_begin(MSG_ONE, g_msgHide, _, id);
		write_byte(hide_flags());
		message_end();
	}

	/* hidup lagi: damage dan panel "killed you" dihapus */
	arrayset(g_dmg[id], 0, 33);
	arrayset(g_hits[id], 0, 33);
	g_dpEnd[id] = 0.0;
	g_hitEnd[id] = 0.0;
	g_dimmed[id] = false;     /* ResetHUD menghapus efek layar, kirim ulang kalau perlu */

	redraw(id);
}

hide_flags()
{
	/* radar+HP+armor, timer, uang. Flag senjata tidak dipakai (tombol 1-5 jadi mati) */
	return (1<<3) | (1<<4) | (1<<5);
}

public msg_hideweapon()
{
	if (get_pcvar_num(g_cvHide))
		set_msg_arg_int(1, ARG_BYTE, get_msg_arg_int(1) | hide_flags());
}

/* ikon c4 dan buyzone bawaan dibuat hitam (tidak terlihat) tanpa memblokir message */
public msg_statusicon()
{
	if (!get_pcvar_num(g_cvHide) || get_msg_args() < 5 || !get_msg_arg_int(1))
		return;

	new icon[8];
	get_msg_arg_string(2, icon, charsmax(icon));

	if (equal(icon, "c4") || equal(icon, "buyzone"))
	{
		set_msg_arg_int(3, ARG_BYTE, 0);
		set_msg_arg_int(4, ARG_BYTE, 0);
		set_msg_arg_int(5, ARG_BYTE, 0);
	}
}

public ev_new_round()
{
	arrayset(g_kills, 0, sizeof g_kills);

	for (new i = 1; i <= g_maxplayers; i++)
	{
		arrayset(g_dmg[i], 0, 33);
		arrayset(g_hits[i], 0, 33);
		g_dpEnd[i] = 0.0;
	}

	g_planted = false;
	g_mvpEnd = 0.0;
	g_freeze = true;
	g_freezeEnd = get_gametime() + get_cvar_float("mp_freezetime");

	arrayset(g_roundNote, 0, sizeof g_roundNote);
	arrayset(g_bombNote, 0, sizeof g_bombNote);

}

/* damage yang diterima tiap pemain dari tiap penyerang, untuk panel "killed you" */
public ev_damage(id)
{
	/* damage apapun (musuh, teman, jatuh, dll) memunculkan ring di tengah layar */
	if (is_user_alive(id))
		g_hitEnd[id] = get_gametime() + HIT_TIME;

	new attacker = get_user_attacker(id);

	if (attacker < 1 || attacker > g_maxplayers || attacker == id)
		return;

	g_dmg[id][attacker] += read_data(2);
	g_hits[id][attacker]++;
}

/* panel "killed you" + kill count untuk kartu (direset tiap round, team kill tidak dihitung) */
public ev_death()
{
	new killer = read_data(1);
	new victim = read_data(2);
	new weapon[24];

	read_data(4, weapon, charsmax(weapon));

	/* mati: ring langsung dihapus (juga saat bunuh diri / kena world) */
	if (victim >= 1 && victim <= g_maxplayers)
		g_hitEnd[victim] = 0.0;

	if (victim < 1 || victim > g_maxplayers || killer < 1 || killer > g_maxplayers || killer == victim)
		return;

	if (!is_user_connected(killer) || !is_user_connected(victim))
		return;

	new wid;

	if (equal(weapon, "grenade"))
		wid = CSW_HEGRENADE;
	else
	{
		new full[32];
		formatex(full, charsmax(full), "weapon_%s", weapon);
		wid = get_weaponid(full);
	}

	g_dpKiller[victim] = killer;
	g_dpWid[victim] = (wid > 0 && wid < 31) ? wid : 0;
	g_dpTeam[victim] = (cs_get_user_team(killer) == CS_TEAM_T) ? 0 : 1;
	g_dpSerial[victim]++;
	g_dpEnd[victim] = get_gametime() + get_pcvar_float(g_cvDeath);
	get_user_name(killer, g_dpName[victim], charsmax(g_dpName[]));

	if (cs_get_user_team(killer) != cs_get_user_team(victim))
		g_kills[killer]++;
}

public ev_roundtime(id)
{
	g_timerEnd = get_gametime() + float(read_data(1));
}

public ev_round_start()
{
	g_freeze = false;
	g_freezeEnd = 0.0;
	g_buyEnd = get_gametime() + get_cvar_float("mp_buytime") * 60.0;
}

public ev_teamscore()
{
	new team[2];
	read_data(1, team, charsmax(team));

	if (team[0] == 'T')
		g_scoreT = read_data(2);
	else if (team[0] == 'C')
		g_scoreCT = read_data(2);
}

public ev_win_t()
{
	round_note(CS_TEAM_T);
}

public ev_win_ct()
{
	round_note(CS_TEAM_CT);
}

round_note(CsTeams:winner)
{
	g_planted = false;
	find_mvp();

	for (new id = 1; id <= g_maxplayers; id++)
	{
		if (!is_user_connected(id))
			continue;

		new CsTeams:team = cs_get_user_team(id);

		if (team != CS_TEAM_T && team != CS_TEAM_CT)
			continue;

		g_roundNote[id] = (team == winner) ? I_WON : I_LOST;
		g_roundNoteEnd[id] = get_gametime() + 4.0;
	}
}

/* MVP = kill terbanyak di ronde ini (seri: damage terbanyak). Tanpa kill tidak ada MVP.
 * g_kills sudah direset tiap ronde baru, jadi MVP tidak terbawa ke ronde berikutnya. */
find_mvp()
{
	new best, bestKills, bestDmg;

	g_mvpEnd = 0.0;

	for (new i = 1; i <= g_maxplayers; i++)
	{
		if (!is_user_connected(i) || g_kills[i] < 1)
			continue;

		new CsTeams:team = cs_get_user_team(i);

		if (team != CS_TEAM_T && team != CS_TEAM_CT)
			continue;

		new dmg;

		for (new v = 1; v <= g_maxplayers; v++)
			dmg += g_dmg[v][i];

		if (g_kills[i] > bestKills || (g_kills[i] == bestKills && dmg > bestDmg))
		{
			best = i;
			bestKills = g_kills[i];
			bestDmg = dmg;
		}
	}

	if (!best)
		return;

	get_user_name(best, g_mvpName, charsmax(g_mvpName));

	if (strlen(g_mvpName) > 22)
		g_mvpName[22] = 0;

	g_mvpTeam = (cs_get_user_team(best) == CS_TEAM_T) ? 0 : 1;
	g_mvpSerial++;
	g_mvpEnd = get_gametime() + 4.0;
}

public ev_planted()
{
	g_planted = true;
	g_bombEnd = get_gametime() + get_cvar_float("mp_c4timer");

	for (new id = 1; id <= g_maxplayers; id++)
		bomb_note(id, I_PLANTED);
}

public ev_defused()
{
	g_planted = false;
}

public ev_got_bomb()
{
	bomb_note(log_player(), I_PICKED);
}

public ev_dropped_bomb()
{
	bomb_note(log_player(), I_DROPPED);
}

log_player()
{
	new loguser[80], name[32];

	read_logargv(0, loguser, charsmax(loguser));
	parse_loguser(loguser, name, charsmax(name));

	return get_user_index(name);
}

bomb_note(id, img)
{
	if (id < 1 || id > g_maxplayers)
		return;

	g_bombNote[id] = img;
	g_bombNoteEnd[id] = get_gametime() + 3.0;
}

/* ---------------- gambar ---------------- */

public task_tick()
{
	new players[32], num;

	get_players(players, num, "ae", "TERRORIST");
	g_aliveT = num;
	get_players(players, num, "ae", "CT");
	g_aliveCT = num;

	new bool:dim = (g_freeze && get_pcvar_num(g_cvDim) && g_freezeEnd - get_gametime() > get_pcvar_float(g_cvDimSec));

	for (new id = 1; id <= g_maxplayers; id++)
	{
		if (!g_ready[id] || !is_user_connected(id))
			continue;

		update_dim(id, dim);

		g_budget = MAX_DRAW_PER_TICK;
		g_set = g_pset[id];
		g_screenW = g_pw[id];
		g_screenH = g_ph[id];
		g_scale = float(SET_H[g_set]) / 1080.0 * 1.25;
		update_top(id);
		update_bottom(id);
		update_notes(id);
		update_weapons(id);
		update_death(id);
		update_mvp(id);
		update_hit(id);
	}
}

update_top(id)
{
	new text[16];
	new Float:now = get_gametime();
	new left = floatround((g_planted ? g_bombEnd : g_timerEnd) - now, floatround_ceil);

	if (left < 0)
		left = 0;

	new blink = g_planted ? (floatround(now * 2.0, floatround_floor) & 1) : 0;


	/* latar memakai gambar, bukan kotak: kotak MetaDrawer menimpa ikon sehingga gelap */
	image(id, E_TIMER_R, g_planted ? 2 : 1, IMAGES[I_BOX36], 0, top_x(0), top_y(24), 124, 36, g_planted ? 0x781414 : 0x000000, 160);
	image(id, E_SCORE_R, 1, IMAGES[I_BOX34], 0, top_x(0), top_y(62), 124, 34, 0x000000, 160);
	image(id, E_ALIVE_R, 1, IMAGES[I_BOX34], 0, top_x(0), top_y(98), 124, 34, 0x000000, 160);

	if (g_planted)
	{
		/* bomb terpasang: hanya logo C4 di tengah, tanpa hitung mundur */
		label_off(id, E_TIMER_T);
		image(id, E_TIMER_I, 2 + blink, IMAGES[I_BOMB_S], 0, top_x(0), top_y(24), 32, 32, blink ? 0xFF4646 : 0xFFFFFF);
	}
	else
	{
		image(id, E_TIMER_I, 1, IMAGES[I_TIMER], 0, top_x(-40), top_y(24), 26, 26, 0xFFFFFF);

		formatex(text, charsmax(text), "%d:%02d", left / 60, left % 60);
		label(id, E_TIMER_T, 1 + left * 2 + (g_freeze ? 1 : 0), text,
			0, top_x(14), top_y(24), 1, g_freeze ? 0xEDC464 : 0xFFFFFF);
	}

	/* T di kiri, CT di kanan */
	formatex(text, charsmax(text), "%d", g_scoreT);
	label(id, E_SCORE_T, g_scoreT + 1, text, 0, top_x(-32), top_y(62), 1, 0xEDC464);
	formatex(text, charsmax(text), "%d", g_scoreCT);
	label(id, E_SCORE_CT, g_scoreCT + 1, text, 0, top_x(32), top_y(62), 1, 0x96C8FA);

	image(id, E_ALIVE_I_T, 1, IMAGES[I_ALIVE], 0, top_x(-44), top_y(98), 22, 22, 0xEDC464);
	formatex(text, charsmax(text), "%d", g_aliveT);
	label(id, E_ALIVE_T, g_aliveT + 1, text, 0, top_x(-18), top_y(98), 1, 0xEDC464);

	image(id, E_ALIVE_I_CT, 1, IMAGES[I_ALIVE], 0, top_x(18), top_y(98), 22, 22, 0x96C8FA);
	formatex(text, charsmax(text), "%d", g_aliveCT);
	label(id, E_ALIVE_CT, g_aliveCT + 1, text, 0, top_x(44), top_y(98), 1, 0x96C8FA);

	/* satu avatar per pemain hidup, berkurang dari sisi terluar */
	for (new i = 0; i < AV_MAX; i++)
	{
		new offset = 84 + i * 42;

		if (i < g_aliveT)
			image(id, E_AV_T + i, 1, IMAGES[I_AV_T], 0, top_x(-offset), top_y(44), 40, 40, 0xFFFFFF);
		else
			image_off(id, E_AV_T + i);

		if (i < g_aliveCT)
			image(id, E_AV_CT + i, 1, IMAGES[I_AV_CT], 0, top_x(offset), top_y(44), 40, 40, 0xFFFFFF);
		else
			image_off(id, E_AV_CT + i);
	}
}

/* pemain yang datanya ditampilkan: diri sendiri atau yang sedang di-spectate */
viewed_player(id)
{
	if (is_user_alive(id))
		return id;

	new target = pev(id, pev_iuser2);

	if (!pev(id, pev_iuser1) || target < 1 || target > g_maxplayers || !is_user_alive(target))
		return 0;

	return target;
}

team_color(CsTeams:team)
{
	return (team == CS_TEAM_T) ? 0xEDC464 : 0x96C8FA;
}

update_bottom(id)
{
	new text[16];
	new target = viewed_player(id);

	if (target)
	{
		new CsTeams:team = cs_get_user_team(target);
		new t = (team == CS_TEAM_T) ? 0 : 1;
		new color = team_color(team);
		new hp = get_user_health(target);
		new armor = get_user_armor(target);
		new hpColor = (hp <= 20) ? 0xFF3C3C : color;

		image(id, E_BG, 1 + t, IMAGES[t ? I_BG_CT : I_BG_TR], 0, top_x(0), bottom_y(54), 568, 107, 0xFFFFFF);
		image(id, E_ARMOR_I, 1, IMAGES[I_ARMOR], 0, top_x(-410), bottom_y(52), 42, 42, 0xFFFFFF);
		formatex(text, charsmax(text), "%d", armor);
		label(id, E_ARMOR_T, 1 + armor * 2 + t, text, 0, top_x(-410), bottom_y(53), 1, color);

		image(id, E_HP_I, (hp <= 20) ? 2 : 1, IMAGES[I_HEALTH], 0, top_x(-320), bottom_y(52), 30, 30, (hp <= 20) ? 0xFF3C3C : 0xFFFFFF);
		formatex(text, charsmax(text), "%d", hp);
		label(id, E_HP_T, 1 + hp * 2 + t, text, 0, top_x(-298), bottom_y(52), 0, hpColor);

		image(id, E_HP_L, 1 + t + ((hp <= 20) ? 2 : 0), IMAGES[I_LINE], 0, top_x(-265), bottom_y(24), 76, 5, hpColor);

		/* kartu kill count di atas logo tim, maksimal 5 */
		new kills = min(g_kills[target], 5);

		if (kills > 0)
			image(id, E_KILLS, kills * 2 + t, IMAGES[I_KILL1 + kills - 1], 0, top_x(0), bottom_y(116), 120, 72, color);
		else
			image_off(id, E_KILLS);

		new clip, ammo;
		new weapon = get_user_weapon(target, clip, ammo);

		if (has_ammo(weapon))
		{
			image(id, E_CLIP_L, 1 + t, IMAGES[I_LINE], 0, top_x(290), bottom_y(24), 76, 5, color);
			formatex(text, charsmax(text), "%d", clip);
			label(id, E_CLIP, 1 + clip * 2 + t, text, 0, top_x(290), bottom_y(52), 1, clip ? color : 0xFF3C3C);
			formatex(text, charsmax(text), "%d", ammo);
			label(id, E_BPAMMO, 1 + ammo * 2 + t, text, 0, top_x(332), bottom_y(46), 0, color);

			/* ikon magazine di kanan angka cadangan, bergeser sesuai jumlah digit */
			new digits = strlen(text);
			image(id, E_MAG, 1 + digits * 2 + t, IMAGES[I_MAG], 0, top_x(332 + digits * 14 + 18), bottom_y(46), 30, 30, color);
		}
		else
		{
			image_off(id, E_CLIP_L);
			image_off(id, E_MAG);
			label_off(id, E_CLIP);
			label_off(id, E_BPAMMO);
		}
	}
	else
	{
		image_off(id, E_BG);
		image_off(id, E_BG);
		image_off(id, E_MAG);

		image_off(id, E_HP_I);
		image_off(id, E_HP_L);
		image_off(id, E_CLIP_L);
		label_off(id, E_ARMOR_T);
		label_off(id, E_HP_T);
		label_off(id, E_CLIP);
		label_off(id, E_BPAMMO);
	}

	new CsTeams:team = cs_get_user_team(id);

	if (team == CS_TEAM_T || team == CS_TEAM_CT)
	{
		new money = cs_get_user_money(id);
		new t = (team == CS_TEAM_T) ? 0 : 1;

		image(id, E_MONEY_I, 1 + t, IMAGES[I_DOLLAR], 0, left_x(36), bottom_y(46), 44, 44, 0xFFFFFF);
		formatex(text, charsmax(text), "%d", money);
		label(id, E_MONEY_T, 1 + money * 2 + t, text, 0, left_x(64), bottom_y(46), 0, team_color(team));

		if (is_user_alive(id) && cs_get_user_buyzone(id) && (g_freeze || get_gametime() < g_buyEnd))
			{
			/* layar sempit (mis. 1080x720): ikon dipindah ke atas uang agar tidak menimpa armor */
			new bool:narrow = (g_screenW * 10 < g_screenH * 16);

			image(id, E_BUY, 1 + t, IMAGES[I_BUY], 0, left_x(narrow ? 36 : 220), bottom_y(narrow ? 100 : 46), 40, 40, 0xFFFFFF);
		}
		else
			image_off(id, E_BUY);
	}
	else
	{
		image_off(id, E_MONEY_I);
		label_off(id, E_MONEY_T);
		image_off(id, E_BUY);
	}
}

bool:has_ammo(weapon)
{
	switch (weapon)
	{
		case 0, CSW_KNIFE, CSW_C4, CSW_HEGRENADE, CSW_FLASHBANG, CSW_SMOKEGRENADE: return false;
	}

	return true;
}

update_notes(id)
{
	new Float:now = get_gametime();

	if (g_roundNote[id] && now < g_roundNoteEnd[id])
		image(id, E_NOTE_ROUND, g_roundNote[id], IMAGES[g_roundNote[id]], 0, top_x(0), top_y(200), 400, 77, 0xFFFFFF);
	else
		image_off(id, E_NOTE_ROUND);

	new note = g_bombNote[id];

	if (note && now < g_bombNoteEnd[id])
	{
		new h = (note == I_PLANTED) ? 55 : ((note == I_PICKED) ? 34 : 41);

		image(id, E_NOTE_BOMB, note, IMAGES[note], 0, top_x(0), bottom_y(280), 302, h, 0xFFFFFF);
	}
	else
		image_off(id, E_NOTE_BOMB);
}

/* weapon list kanan bawah: primary (1), secondary (2), knife (3) bertumpuk,
 * lalu baris bawah: C4 (5) di kiri, flash, smoke, HE (4) di kanan */
update_weapons(id)
{
	new target = viewed_player(id);
	new mask, selected, clip, ammo, color, t;

	if (target)
	{
		mask = pev(target, pev_weapons);
		selected = get_user_weapon(target, clip, ammo);
		color = team_color(cs_get_user_team(target));
		t = (cs_get_user_team(target) == CS_TEAM_T) ? 0 : 1;
	}

	/* satu senjata per slot: slot 1 = i 0..17, slot 2 = 18..23, slot 3 = pisau */
	new list[WL_MAX], slot[WL_MAX], n;
	new bool:seen[4];

	for (new i = 0; i < 25; i++)
	{
		new g = (i < 18) ? 1 : ((i < 24) ? 2 : 3);

		if (!seen[g] && (mask & (1<<WPN_ORDER[i])))
		{
			seen[g] = true;
			list[n] = WPN_ORDER[i];
			slot[n] = g;
			n++;
		}
	}

	new path[64], text[4];
	new bool:named = false;

	for (new k = 0; k < WL_MAX; k++)
	{
		if (k >= n)
		{
			image_off(id, E_WIMG0 + k);
			label_off(id, E_WTXT0 + k);
			label_off(id, E_WN0 + k);
			continue;
		}

		new w = list[k];
		new bool:sel = (w == selected);
		new y = 195 + (n - 1 - k) * 75;
		new key = 1 + w + y * 64 + (sel ? 0x100000 : 0) + t * 0x200000;

		if (WPN_FILE[w][0])
		{
			label_off(id, E_WTXT0 + k);
			formatex(path, charsmax(path), "gfx/cs2_hud720/weapons/d_%s.tga", WPN_FILE[w]);
			image(id, E_WIMG0 + k, key, path, 1, right_x(10), bottom_y(y), 200, 51, color, sel ? 255 : 130);
		}
		else
		{
			image_off(id, E_WIMG0 + k);
			label(id, E_WTXT0 + k, key, WPN_NAME[w], 1, right_x(30), bottom_y(y), 0, color, sel ? 255 : 130);
		}

		formatex(text, charsmax(text), "%d", slot[k]);
		label(id, E_WN0 + k, key, text, 1, right_x(6), bottom_y(y + 34), 0, color, sel ? 255 : 130);

		if (sel && WPN_FILE[w][0])
		{
			label(id, E_WNAME, key, WPN_NAME[w], 1, right_x(30), bottom_y(y - 31), 0, color);
			named = true;
		}
	}

	if (!named)
		label_off(id, E_WNAME);

	/* baris bawah */
	new bool:grenades, bool:grenadeSel;

	for (new j = 0; j < 4; j++)
	{
		if (mask & (1<<SL_CSW[j]))
		{
			new bool:sel = (SL_CSW[j] == selected);

			image(id, E_SL0 + j, 1 + (sel ? 1 : 0) + t * 2, IMAGES[SL_IMG[j]], 1, right_x(SL_X[j]), bottom_y(120), 40, 44,
				color, sel ? 255 : 130);

			if (j > 0)
			{
				grenades = true;

				if (sel)
					grenadeSel = true;
			}
			else
				label(id, E_NUM5, 1 + (sel ? 1 : 0) + t * 2, "5", 1, right_x(SL_X[0] + 6), bottom_y(154), 0, color, sel ? 255 : 130);
		}
		else
		{
			image_off(id, E_SL0 + j);

			if (j == 0)
				label_off(id, E_NUM5);
		}
	}

	if (grenades)
		label(id, E_NUM4, 1 + (grenadeSel ? 1 : 0) + t * 2, "4", 1, right_x(6), bottom_y(154), 0, color, grenadeSel ? 255 : 130);
	else
		label_off(id, E_NUM4);
}

/* panel "killed you" di tengah layar (seperti CS2): avatar tim pembunuh, nama, senjata, damage */
update_death(id)
{
	if (g_dpEnd[id] <= get_gametime())
	{
		image_off(id, E_DP_BG);
		image_off(id, E_DP_AV);
		image_off(id, E_DP_W);
		image_off(id, E_DP_BAR);
		label_off(id, E_DP_NAME);
		label_off(id, E_DP_KILL);
		label_off(id, E_DP_DMG);
		return;
	}

	new serial = g_dpSerial[id];
	new killer = g_dpKiller[id];
	new wid = g_dpWid[id];
	new dmg = g_dmg[id][killer];
	new hits = g_hits[id][killer];
	new text[64], path[64];

	image(id, E_DP_BG, serial, IMAGES[I_DP_BG], 0, top_x(0), top_y(DPX(597)), 760, 105, 0x000000, 170);
	image(id, E_DP_AV, serial, IMAGES[g_dpTeam[id] ? I_DP_AV_CT : I_DP_AV_T], 0, top_x(DPX(-338)), top_y(DPX(580)), 64, 64, 0xFFFFFF);
	image(id, E_DP_BAR, serial, IMAGES[I_DP_BAR], 0, top_x(DPX(-255)), top_y(DPX(649)), 250, 3, 0xE02020);

	label(id, E_DP_NAME, serial, g_dpName[id], 0, top_x(DPX(-290)), top_y(DPX(572)), 0, 0xFFFFFF);

	if (wid && WPN_NAME[wid][0])
		formatex(text, charsmax(text), "killed you with the %s", WPN_NAME[wid]);
	else
		copy(text, charsmax(text), "killed you");

	label(id, E_DP_KILL, serial, text, 0, top_x(DPX(-290)), top_y(DPX(597)), 0, 0xFF4646);

	formatex(text, charsmax(text), "Damage taken: %d  in %d %s", dmg, hits, (hits == 1) ? "hit" : "hits");
	label(id, E_DP_DMG, serial * 100000 + dmg * 100 + min(hits, 99), text, 0, top_x(DPX(-290)), top_y(DPX(636)), 0, 0xC8C8C8);

	if (wid && WPN_FILE[wid][0])
	{
		formatex(path, charsmax(path), "gfx/cs2_hud720/weapons/d_%s.tga", WPN_FILE[wid]);
		image(id, E_DP_W, serial, path, 0, top_x(DPX(215)), top_y(DPX(590)), 200, 51, 0xFFFFFF);
	}
	else
		image_off(id, E_DP_W);
}

/* ring damage di tengah layar, hilang sendiri setelah HIT_TIME detik atau saat mati */
update_hit(id)
{
	if (g_hitEnd[id] > get_gametime() && is_user_alive(id))
		image(id, E_HIT, 1, IMAGES[I_HIT], 0, top_x(0), top_y(432), 300, 300, 0xFFFFFF, 230);
	else
		image_off(id, E_HIT);
}

/* kotak MVP di bawah round won/lost: avatar, tag MVP, nama. Warna mengikuti tim si MVP */
update_mvp(id)
{
	if (g_mvpEnd <= get_gametime())
	{
		image_off(id, E_MVP_BG);
		image_off(id, E_MVP_AV);
		image_off(id, E_MVP_TAG);
		label_off(id, E_MVP_TAGT);
		label_off(id, E_MVP_NAME);
		return;
	}

	new key = g_mvpSerial;
	new t = g_mvpTeam;

	image(id, E_MVP_BG, key, IMAGES[t ? I_MVP_BG_CT : I_MVP_BG_T], 0, top_x(0), top_y(DPX(350)), 560, 84, 0xFFFFFF);
	image(id, E_MVP_AV, key, IMAGES[t ? I_MVP_AV_CT : I_MVP_AV_T], 0, top_x(DPX(-150)), top_y(DPX(350)), 76, 76, 0xFFFFFF);
	image(id, E_MVP_TAG, key, IMAGES[I_MVP_TAG], 0, top_x(DPX(-59)), top_y(DPX(331)), 72, 28, team_color(t ? CS_TEAM_CT : CS_TEAM_T));
	label(id, E_MVP_TAGT, key, "MVP", 0, top_x(DPX(-59)), top_y(DPX(331)), 1, t ? 0x0B2338 : 0x2A1F08);
	label(id, E_MVP_NAME, key, g_mvpName, 0, top_x(DPX(-95)), top_y(DPX(369)), 0, 0xFFFFFF);
}

/* redupkan layar (ScreenFade hitam, bertahan) atau kembalikan normal dengan fade singkat */
update_dim(id, bool:want)
{
	if (g_dimmed[id] == want || !g_msgFade)
		return;

	g_dimmed[id] = want;

	new alpha = clamp(get_pcvar_num(g_cvDimAlpha), 0, 255);

	message_begin(MSG_ONE_UNRELIABLE, g_msgFade, _, id);
	write_short(want ? (1<<10) : (1<<11));   /* lama fade: 0.25 detik / 0.5 detik */
	write_short(0);
	write_short(want ? 0x0005 : 0x0000);     /* OUT + STAYOUT = redup dan bertahan, IN = kembali normal */
	write_byte(0);
	write_byte(0);
	write_byte(0);
	write_byte(alpha);
	message_end();
}

/* ---------------- posisi: piksel acuan 1080p -> koordinat layar ---------------- */

px(value)
{
	return max(1, floatround(float(value) * g_scale));
}

Float:top_x(offset)        /* dihitung dari tengah layar */
{
	return 0.5 + float(offset) * g_scale / float(g_screenW);
}

Float:left_x(offset)
{
	return float(offset) * g_scale / float(g_screenW);
}

Float:right_x(offset)      /* dipakai bersama ALIGN_RIGHT */
{
	return float(offset) * g_scale / float(g_screenW);
}

Float:top_y(offset)
{
	return float(offset) * g_scale / float(g_screenH);
}

Float:bottom_y(offset)
{
	return 1.0 - float(offset) * g_scale / float(g_screenH);
}

/* true kalau elemen perlu digambar sekarang */
bool:need(id, element, key)
{
	if (g_key[id][element] == key || g_budget <= 0)
		return false;

	g_key[id][element] = key;
	g_budget--;
	return true;
}

/* Modul MetaDrawer mendaftarkan messagenya langsung ke engine, jadi Metamod tidak
 * mencatatnya: ID-nya adalah nomor pertama (mulai 64) yang tidak punya nama.
 * Jangan didaftarkan ulang dengan RegUserMsg, hasilnya ID baru yang tidak dikenal client. */
find_md_msg()
{
	new name[32];

	for (new msg = 64; msg < 256; msg++)
	{
		if (!get_user_msgname(msg, name, charsmax(name)))
			return msg;
	}

	return 0;
}

/* message_begin milik AMXX menolak id ini ("invalid message id"), jadi dipakai
 * versi engine lewat fakemeta. write_* dan message_end tetap biasa. */
msg_start(dest, id)
{
	new Float:origin[3];
	engfunc(EngFunc_MessageBegin, dest, g_msgMD, origin, id);
}

/* awal message yang sama untuk gambar, teks, dan kotak */
md_begin(id, const command[], channel)
{
	msg_start(MSG_ONE, id);
	write_string(command);
	write_short(channel);
	write_byte(1);
}

/* posisi (0.0 ~ 1.0), center, warna, waktu, align: sesuai yang dibaca client */
md_end(Float:x, Float:y, centerX, color, alpha, align)
{
	write_short(floatround(x * 800.0));
	write_short(floatround(y * 800.0));
	write_byte(centerX);
	write_byte(1);
	write_byte((color >> 16) & 255);
	write_byte((color >> 8) & 255);
	write_byte(color & 255);
	write_byte(alpha);
	write_short(0);     /* fade in */
	write_short(0);     /* fade out */
	write_short(0);     /* hold: 0 = terus tampil */
	write_byte(align);
	message_end();
}

image(id, element, key, const file[], right, Float:x, Float:y, w, h, color, alpha = 255)
{
	#pragma unused w, h

	if (!need(id, element, key))
		return;

	new path[64];
	set_path(file, g_set, path, charsmax(path));

	md_begin(id, "DrawImage", element);
	write_byte(0);      /* bukan dari hud.txt */
	write_string(path);
	md_end(x, y, right ? 0 : 1, color, alpha, right ? ALIGN_RIGHT : ALIGN_NORMAL);
}

label(id, element, key, const text[], right, Float:x, Float:y, center, color, alpha = 255)
{
	if (!need(id, element, key))
		return;

	md_begin(id, "DrawText", element + g_set * E_COUNT);
	write_string(text);
	md_end(x, y, center, color, alpha, right ? ALIGN_RIGHT : ALIGN_NORMAL);
}

image_off(id, element)
{
	if (need(id, element, 0))
		md_removedrawing(id, 1, element);
}

label_off(id, element)
{
	if (need(id, element, 0))
		md_removedrawing(id, 0, element + g_set * E_COUNT);
}
