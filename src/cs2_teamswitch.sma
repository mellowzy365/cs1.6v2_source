/*
 * CS2 Halftime (tanpa ReGameDLL/ReAPI) - AMX Mod X 1.8.3
 *
 * mp_maxrounds 12 -> SFX di awal ronde 6, tukar tim + skor saat ronde 7 dimulai.
 *
 * Cvar:
 *   cs2ht_enable  1
 *   cs2ht_money   800
 *   cs2ht_delay   1.0   jeda SFX setelah ronde 6 dimulai (detik)
 */

#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>
#include <cstrike>
#include <fun>

/* file: cstrike/sound/csgo/cs_stinger.wav */
new const SFX[] = "csgo/cs_stinger.wav"

new const RULES[] = "CHalfLifeMultiplay"

new g_cvEnable, g_cvMoney, g_cvDelay, g_cvRounds
new bool:g_swapped, bool:g_played, bool:g_reset[33]

public plugin_precache()
{
	precache_sound(SFX)
}

public plugin_init()
{
	register_plugin("CS2 Team Switch", "1.0", "Mellowzy")

	g_cvEnable = register_cvar("cs2ht_enable", "1")
	g_cvMoney = register_cvar("cs2ht_money", "800")
	g_cvDelay = register_cvar("cs2ht_delay", "1.0")
	g_cvRounds = get_cvar_pointer("mp_maxrounds")

	register_event("HLTV", "ev_new_round", "a", "1=0", "2=0")
	RegisterHam(Ham_Spawn, "player", "fw_spawn_post", 1)
}

/* setting server, dijalankan setelah semua config selesai dibaca */
public plugin_cfg()
{
	set_task(3.0, "task_settings")
}

public task_settings()
{
	set_cvar_num("mp_maxrounds", 12)
	set_cvar_num("mp_timelimit", 25)
	set_cvar_num("mp_winlimit", 13)
	set_cvar_num("mp_autoteambalance", 0)
	set_cvar_num("mp_limitteams", 0)
}

/* cl_bob itu cvar client, jadi dikirim ke tiap player */
public client_putinserver(id)
{
	if (!is_user_bot(id) && !is_user_hltv(id))
		client_cmd(id, "cl_bob 0.0012")
}

public client_disconnect(id)
{
	g_reset[id] = false
}

rounds_played()
{
	return get_gamerules_int(RULES, "m_iNumCTWins") + get_gamerules_int(RULES, "m_iNumTerroristWins")
}

half_rounds()
{
	return get_pcvar_num(g_cvRounds) / 2
}

public task_sfx()
{
	client_cmd(0, "spk ^"%s^"", SFX)
}

public ev_new_round()
{
	arrayset(g_reset, false, sizeof g_reset)

	if (!get_pcvar_num(g_cvEnable) || half_rounds() < 1)
		return

	new total = rounds_played()

	/* skor di-reset (restart / map baru) */
	if (total < half_rounds())
	{
		g_swapped = false

		if (total < half_rounds() - 1)
			g_played = false
	}

	/* awal ronde terakhir sebelum tukar (ronde 6): mainkan SFX sekali */
	if (total == half_rounds() - 1 && !g_played)
	{
		g_played = true
		set_task(get_pcvar_float(g_cvDelay), "task_sfx")
	}

	if (total < half_rounds() || g_swapped)
		return

	g_swapped = true
	swap_teams()
	swap_scores()
}

swap_teams()
{
	new players[32], num, id
	get_players(players, num, "h")

	for (new i = 0; i < num; i++)
	{
		id = players[i]

		switch (cs_get_user_team(id))
		{
			case CS_TEAM_T: cs_set_user_team(id, CS_TEAM_CT)
			case CS_TEAM_CT: cs_set_user_team(id, CS_TEAM_T)
			default: continue
		}

		g_reset[id] = true
	}
}

swap_scores()
{
	new ct = get_gamerules_int(RULES, "m_iNumCTWins")
	new t = get_gamerules_int(RULES, "m_iNumTerroristWins")

	set_gamerules_int(RULES, "m_iNumCTWins", t)
	set_gamerules_int(RULES, "m_iNumTerroristWins", ct)

	/* loss bonus mulai dari awal */
	set_gamerules_int(RULES, "m_iNumConsecutiveCTLoses", 0)
	set_gamerules_int(RULES, "m_iNumConsecutiveTerroristLoses", 0)
	set_gamerules_int(RULES, "m_iLoserBonus", 1400)

	send_score("CT", t)
	send_score("TERRORIST", ct)
}

/* emessage: supaya register_event "TeamScore" di cs2hud ikut terpanggil */
send_score(const team[], score)
{
	emessage_begin(MSG_ALL, get_user_msgid("TeamScore"))
	ewrite_string(team)
	ewrite_short(score)
	emessage_end()
}

/* dijalankan sebelum C4 dibagikan, jadi bom tidak ikut terhapus */
public fw_spawn_post(id)
{
	if (!g_reset[id] || !is_user_alive(id))
		return

	g_reset[id] = false

	strip_user_weapons(id)
	set_pdata_int(id, 116, 0)        /* m_fHasPrimary */
	give_item(id, "weapon_knife")

	if (cs_get_user_team(id) == CS_TEAM_T)
	{
		give_item(id, "weapon_glock18")
		cs_set_user_bpammo(id, CSW_GLOCK18, 40)
	}
	else
	{
		give_item(id, "weapon_usp")
		cs_set_user_bpammo(id, CSW_USP, 24)
	}

	set_user_armor(id, 0)
	cs_set_user_defuse(id, 0)
	cs_set_user_money(id, get_pcvar_num(g_cvMoney), 0)
}
