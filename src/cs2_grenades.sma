#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>

#define PLUGIN  "CS2 Style Grenades"
#define VERSION "1.0"
#define AUTHOR  "Mellowzy"

// Ganti kalau mau pakai sprite asap sendiri
new const SMOKE_SPRITE[] = "sprites/gas_puff_01.spr"

#define MAX_SMOKES   5
#define MAX_PUFFS    32
#define UPDATE_TIME  0.1
#define TASK_UPDATE  7100
#define TASK_BOT     7200

#define ANIM_PULLPIN 1
#define ANIM_THROW   2

enum { THROW_LONG = 0, THROW_MEDIUM, THROW_SHORT }

new bool:g_active[MAX_SMOKES]
new Float:g_center[MAX_SMOKES][3]
new Float:g_start[MAX_SMOKES]
new Float:g_end[MAX_SMOKES]
new Float:g_blown[MAX_SMOKES]

new g_puff[MAX_SMOKES][MAX_PUFFS]
new Float:g_puffPos[MAX_SMOKES][MAX_PUFFS][3]
new Float:g_puffAlpha[MAX_SMOKES][MAX_PUFFS]
new Float:g_puffHole[MAX_SMOKES][MAX_PUFFS]

new g_throwMode[33]
new Float:g_bothTime[33]
new bool:g_pinByRight[33]
new bool:g_usedRight[33]
new Float:g_flashUntil[33]

new g_smokeEvent
new bool:g_botHooked

new cvDuration, cvRadius, cvScale, cvAlpha, cvBlowTime, cvBlowRange
new cvHoleTime, cvHoleRadius, cvInside, cvShort, cvMedium

public plugin_precache()
{
	precache_model(SMOKE_SPRITE)
	g_smokeEvent = engfunc(EngFunc_PrecacheEvent, 1, "events/createsmoke.sc")
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR)

	cvDuration   = register_cvar("csg_smoke_duration", "5.0")
	cvRadius     = register_cvar("csg_smoke_radius", "140.0")
	cvScale      = register_cvar("csg_smoke_scale", "2.0")
	cvAlpha      = register_cvar("csg_smoke_alpha", "235")
	cvBlowTime   = register_cvar("csg_he_clear_time", "3.0")
	cvBlowRange  = register_cvar("csg_he_range", "250.0")
	cvHoleTime   = register_cvar("csg_hole_time", "2.0")
	cvHoleRadius = register_cvar("csg_hole_radius", "75.0")
	cvInside     = register_cvar("csg_inside_alpha", "230")
	cvShort      = register_cvar("csg_throw_short", "0.35")
	cvMedium     = register_cvar("csg_throw_medium", "0.65")

	register_forward(FM_PlaybackEvent, "fw_PlaybackEvent")
	register_forward(FM_EmitSound, "fw_EmitSound")
	register_forward(FM_SetModel, "fw_SetModel_Post", 1)
	register_forward(FM_CmdStart, "fw_CmdStart")

	RegisterHam(Ham_Think, "grenade", "fw_GrenadeThink")

	new const grenades[][] = { "weapon_hegrenade", "weapon_flashbang", "weapon_smokegrenade" }
	for (new i = 0; i < sizeof grenades; i++)
	{
		RegisterHam(Ham_Weapon_SecondaryAttack, grenades[i], "fw_GrenadeSecondary")
		RegisterHam(Ham_Item_Deploy, grenades[i], "fw_GrenadeDeploy", 1)
	}

	new const targets[][] = { "worldspawn", "player", "func_wall", "func_breakable",
		"func_door", "func_door_rotating" }
	for (new i = 0; i < sizeof targets; i++)
		RegisterHam(Ham_TraceAttack, targets[i], "fw_TraceAttack_Post", 1)

	register_event("HLTV", "ev_NewRound", "a", "1=0", "2=0")
	register_event("ScreenFade", "ev_Flash", "be", "4=255", "5=255", "6=255", "7>199")

	set_task(UPDATE_TIME, "task_Update", TASK_UPDATE, _, _, "b")
}

// Bot tidak ikut ter-hook lewat "player", jadi di-hook terpisah
public client_putinserver(id)
{
	g_throwMode[id] = THROW_LONG
	g_pinByRight[id] = false
	g_usedRight[id] = false
	g_flashUntil[id] = 0.0

	if (!g_botHooked && is_user_bot(id))
		set_task(0.1, "task_HookBot", TASK_BOT + id)
}

public task_HookBot(taskid)
{
	new id = taskid - TASK_BOT

	if (g_botHooked || !is_user_connected(id))
		return

	RegisterHamFromEntity(Ham_TraceAttack, id, "fw_TraceAttack_Post", 1)
	g_botHooked = true
}

public ev_NewRound()
{
	for (new s = 0; s < MAX_SMOKES; s++)
		remove_smoke(s)
}

public ev_Flash(id)
{
	g_flashUntil[id] = get_gametime() + (read_data(1) + read_data(2)) / 4096.0
}

/* ================= SMOKE ================= */

// Matikan asap bawaan (client-side, tidak bisa dihilangkan dari server)
public fw_PlaybackEvent(flags, invoker, eventindex)
{
	if (eventindex == g_smokeEvent)
		return FMRES_SUPERCEDE

	return FMRES_IGNORED
}

public fw_EmitSound(ent, channel, const sample[])
{
	if (!equal(sample, "weapons/sg_explode.wav") || !pev_valid(ent))
		return FMRES_IGNORED

	new Float:origin[3]
	pev(ent, pev_origin, origin)
	create_smoke(origin)

	return FMRES_IGNORED
}

create_smoke(const Float:origin[3])
{
	// cari slot kosong, kalau penuh pakai yang paling tua
	new slot = 0
	for (new s = 0; s < MAX_SMOKES; s++)
	{
		if (!g_active[s])
		{
			slot = s
			break
		}
		if (g_start[s] < g_start[slot])
			slot = s
	}
	remove_smoke(slot)

	new Float:now = get_gametime()
	new Float:radius = get_pcvar_float(cvRadius)

	g_active[slot] = true
	g_start[slot] = now
	g_end[slot] = now + get_pcvar_float(cvDuration)
	g_blown[slot] = 0.0
	g_center[slot][0] = origin[0]
	g_center[slot][1] = origin[1]
	g_center[slot][2] = origin[2] + 40.0

	new Float:pos[3], Float:hit[3], Float:ang, Float:dist, Float:height, Float:frac

	for (new p = 0; p < MAX_PUFFS; p++)
	{
		// sebaran spiral, 3 lapis tinggi, supaya rata
		ang = p * 137.5
		dist = radius * floatsqroot((p + 0.5) / MAX_PUFFS)
		height = (p % 3) * 40.0 - 20.0

		pos[0] = g_center[slot][0] + floatcos(ang, degrees) * dist
		pos[1] = g_center[slot][1] + floatsin(ang, degrees) * dist
		pos[2] = g_center[slot][2] + height

		// jangan tembus tembok
		engfunc(EngFunc_TraceLine, g_center[slot], pos, IGNORE_MONSTERS, 0, 0)
		get_tr2(0, TR_flFraction, frac)
		if (frac < 1.0)
		{
			get_tr2(0, TR_vecEndPos, hit)
			for (new i = 0; i < 3; i++)
				pos[i] = g_center[slot][i] + (hit[i] - g_center[slot][i]) * 0.85
		}

		g_puffPos[slot][p][0] = pos[0]
		g_puffPos[slot][p][1] = pos[1]
		g_puffPos[slot][p][2] = pos[2]
		g_puffAlpha[slot][p] = 0.0
		g_puffHole[slot][p] = 0.0
		g_puff[slot][p] = create_puff(pos)
	}
}

create_puff(const Float:pos[3])
{
	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
	if (!pev_valid(ent))
		return 0

	set_pev(ent, pev_classname, "csg_puff")
	engfunc(EngFunc_SetModel, ent, SMOKE_SPRITE)
	engfunc(EngFunc_SetOrigin, ent, pos)
	set_pev(ent, pev_movetype, MOVETYPE_NONE)
	set_pev(ent, pev_solid, SOLID_NOT)
	set_pev(ent, pev_rendermode, kRenderTransAlpha)
	set_pev(ent, pev_renderamt, 0.0)

	new Float:color[3]
	color[0] = color[1] = color[2] = random_float(150.0, 175.0)
	set_pev(ent, pev_rendercolor, color)
	set_pev(ent, pev_scale, get_pcvar_float(cvScale) * random_float(0.9, 1.1))

	return ent
}

remove_smoke(s)
{
	g_active[s] = false

	for (new p = 0; p < MAX_PUFFS; p++)
	{
		if (g_puff[s][p] && pev_valid(g_puff[s][p]))
			engfunc(EngFunc_RemoveEntity, g_puff[s][p])

		g_puff[s][p] = 0
	}
}

public task_Update()
{
	new Float:now = get_gametime()
	new Float:maxAlpha = get_pcvar_float(cvAlpha)
	new Float:target

	for (new s = 0; s < MAX_SMOKES; s++)
	{
		if (!g_active[s])
			continue

		if (now >= g_end[s] + 1.5)
		{
			remove_smoke(s)
			continue
		}

		for (new p = 0; p < MAX_PUFFS; p++)
		{
			if (!g_puff[s][p] || !pev_valid(g_puff[s][p]))
				continue

			if (now >= g_end[s] || now < g_blown[s] || now < g_puffHole[s][p])
				target = 0.0
			else
				target = maxAlpha

			// muncul lagi pelan-pelan, hilang agak cepat
			if (g_puffAlpha[s][p] < target)
				g_puffAlpha[s][p] = floatmin(target, g_puffAlpha[s][p] + maxAlpha * 0.2)
			else
				g_puffAlpha[s][p] = floatmax(target, g_puffAlpha[s][p] - maxAlpha * 0.1)

			set_pev(g_puff[s][p], pev_renderamt, g_puffAlpha[s][p])
		}
	}

	update_inside()
}

// Layar abu-abu kalau mata pemain berada di dalam asap
update_inside()
{
	static msgFade
	if (!msgFade)
		msgFade = get_user_msgid("ScreenFade")

	new players[32], num, id, s, p
	new Float:eye[3], Float:ofs[3]
	new Float:now = get_gametime()
	new alpha = get_pcvar_num(cvInside)
	new bool:inside

	if (alpha <= 0)
		return

	get_players(players, num, "ach")

	for (new n = 0; n < num; n++)
	{
		id = players[n]
		if (now < g_flashUntil[id])
			continue

		pev(id, pev_origin, eye)
		pev(id, pev_view_ofs, ofs)
		for (new i = 0; i < 3; i++)
			eye[i] += ofs[i]

		inside = false
		for (s = 0; s < MAX_SMOKES && !inside; s++)
		{
			if (!g_active[s] || get_distance_f(eye, g_center[s]) > get_pcvar_float(cvRadius))
				continue

			for (p = 0; p < MAX_PUFFS; p++)
			{
				if (g_puffAlpha[s][p] > 120.0 && get_distance_f(eye, g_puffPos[s][p]) < 55.0)
				{
					inside = true
					break
				}
			}
		}

		if (!inside)
			continue

		message_begin(MSG_ONE_UNRELIABLE, msgFade, _, id)
		write_short(1<<10)
		write_short(1<<9)
		write_short(0) // FFADE_IN
		write_byte(160)
		write_byte(160)
		write_byte(160)
		write_byte(min(alpha, 255))
		message_end()
	}
}

/* ================= HE meniup asap ================= */

public fw_GrenadeThink(ent)
{
	if (!pev_valid(ent) || pev(ent, pev_iuser4))
		return HAM_IGNORED

	static model[64]
	pev(ent, pev_model, model, charsmax(model))
	if (!equal(model, "models/w_hegrenade.mdl"))
		return HAM_IGNORED

	new Float:dmgtime
	pev(ent, pev_dmgtime, dmgtime)
	if (dmgtime <= 0.0 || dmgtime > get_gametime())
		return HAM_IGNORED

	set_pev(ent, pev_iuser4, 1) // cukup sekali

	new Float:origin[3]
	pev(ent, pev_origin, origin)

	for (new s = 0; s < MAX_SMOKES; s++)
	{
		if (g_active[s] && get_distance_f(origin, g_center[s]) <= get_pcvar_float(cvBlowRange))
			g_blown[s] = get_gametime() + get_pcvar_float(cvBlowTime)
	}

	return HAM_IGNORED
}

/* ================= Lubang peluru ================= */

public fw_TraceAttack_Post(victim, attacker, Float:damage, Float:dir[3], tr, bits)
{
	if (attacker < 1 || attacker > 32 || !is_user_alive(attacker))
		return HAM_IGNORED

	new clip, ammo
	if (!(bits & DMG_BULLET) || get_user_weapon(attacker, clip, ammo) == CSW_KNIFE)
		return HAM_IGNORED

	new Float:from[3], Float:ofs[3], Float:to[3]
	pev(attacker, pev_origin, from)
	pev(attacker, pev_view_ofs, ofs)
	for (new i = 0; i < 3; i++)
		from[i] += ofs[i]

	get_tr2(tr, TR_vecEndPos, to)

	new Float:now = get_gametime()
	new Float:radius = get_pcvar_float(cvHoleRadius)

	for (new s = 0; s < MAX_SMOKES; s++)
	{
		if (!g_active[s])
			continue

		// lewati asap yang jauh dari jalur peluru
		if (dist_to_segment(g_center[s], from, to) > get_pcvar_float(cvRadius) + radius)
			continue

		for (new p = 0; p < MAX_PUFFS; p++)
		{
			if (!g_puff[s][p] || !pev_valid(g_puff[s][p]))
				continue

			if (dist_to_segment(g_puffPos[s][p], from, to) > radius)
				continue

			g_puffHole[s][p] = now + get_pcvar_float(cvHoleTime)
			g_puffAlpha[s][p] = 0.0
			set_pev(g_puff[s][p], pev_renderamt, 0.0)
		}
	}

	return HAM_IGNORED
}

Float:dist_to_segment(const Float:point[3], const Float:a[3], const Float:b[3])
{
	new Float:ab[3], Float:ap[3], Float:closest[3]
	new Float:len, Float:dot, Float:t

	for (new i = 0; i < 3; i++)
	{
		ab[i] = b[i] - a[i]
		ap[i] = point[i] - a[i]
		len += ab[i] * ab[i]
		dot += ab[i] * ap[i]
	}

	if (len > 0.0)
		t = floatclamp(dot / len, 0.0, 1.0)

	for (new i = 0; i < 3; i++)
		closest[i] = a[i] + ab[i] * t

	return get_distance_f(point, closest)
}

/* ================= Lemparan ================= */

public fw_GrenadeDeploy(ent)
{
	new id = pev(ent, pev_owner)
	if (id >= 1 && id <= 32)
	{
		g_pinByRight[id] = false
		g_usedRight[id] = false
		g_throwMode[id] = THROW_LONG
	}
}

public fw_CmdStart(id, uc)
{
	if (!is_user_alive(id))
		return

	new clip, ammo
	new weapon = get_user_weapon(id, clip, ammo)
	if (weapon != CSW_HEGRENADE && weapon != CSW_FLASHBANG && weapon != CSW_SMOKEGRENADE)
		return

	new buttons = get_uc(uc, UC_Buttons)
	new bool:left = (buttons & IN_ATTACK) ? true : false
	new bool:right = (buttons & IN_ATTACK2) ? true : false
	new Float:now = get_gametime()

	if (right)
		g_usedRight[id] = true

	if (left && right)
	{
		g_throwMode[id] = THROW_MEDIUM
		g_bothTime[id] = now
	}
	else if ((left || right) && now - g_bothTime[id] > 0.2)
	{
		// toleransi 0.2 detik kalau dua tombol dilepas tidak bersamaan
		g_throwMode[id] = right ? THROW_SHORT : THROW_LONG
	}
}

// Klik kanan = cabut pin, lalu game melempar sendiri saat tombol dilepas
public fw_GrenadeSecondary(ent)
{
	new id = pev(ent, pev_owner)
	if (id < 1 || id > 32 || g_pinByRight[id])
		return HAM_IGNORED

	ExecuteHamB(Ham_Weapon_PrimaryAttack, ent)

	g_pinByRight[id] = true
	if (!(pev(id, pev_button) & IN_ATTACK))
		send_anim(id, ANIM_PULLPIN)

	return HAM_IGNORED
}

public fw_SetModel_Post(ent, const model[])
{
	if (!pev_valid(ent))
		return

	if (!equal(model, "models/w_hegrenade.mdl") && !equal(model, "models/w_flashbang.mdl")
		&& !equal(model, "models/w_smokegrenade.mdl"))
		return

	new id = pev(ent, pev_owner)
	if (id < 1 || id > 32 || !is_user_alive(id))
		return

	new Float:dmgtime
	pev(ent, pev_dmgtime, dmgtime)
	if (dmgtime <= 0.0) // grenade jatuh di lantai, bukan dilempar
		return

	// prediksi client tidak menampilkan animasi lempar untuk klik kanan
	if (g_usedRight[id])
		send_anim(id, ANIM_THROW)

	new Float:mult = 1.0
	if (g_throwMode[id] == THROW_SHORT)
		mult = get_pcvar_float(cvShort)
	else if (g_throwMode[id] == THROW_MEDIUM)
		mult = get_pcvar_float(cvMedium)

	if (mult != 1.0)
	{
		new Float:vel[3], Float:pvel[3]
		pev(ent, pev_velocity, vel)
		pev(id, pev_velocity, pvel)

		// kecepatan lari pemain tetap ikut, hanya tenaga lempar yang dikurangi
		for (new i = 0; i < 3; i++)
			vel[i] = (vel[i] - pvel[i]) * mult + pvel[i]

		set_pev(ent, pev_velocity, vel)
	}

	g_pinByRight[id] = false
	g_usedRight[id] = false
	g_throwMode[id] = THROW_LONG
}

send_anim(id, anim)
{
	set_pev(id, pev_weaponanim, anim)

	message_begin(MSG_ONE_UNRELIABLE, SVC_WEAPONANIM, _, id)
	write_byte(anim)
	write_byte(0)
	message_end()
}
