#define NAME	"Leegs"
#define VERSION	"1.4"
#define AUTH	"Mellowzy"

#include <amxmodx>
#include <cstrike>
#include <hamsandwich>
#include <fakemeta>

// Nama file model sesuai hasil potongan: tr_leegs.mdl & ct_leegs.mdl
#define LEEGS_CT	"models/legs/ct_leegs.mdl"
#define LEEGS_T		"models/legs/tr_leegs.mdl"

#define LEGS_CLASSNAME	"leeeegs"
#define LEGS_IMPULSE	1003

// 0 = kaki digerakkan manual dari server (default, pasti terlihat)
// 1 = kaki ditempel ke pemain (MOVETYPE_FOLLOW + aiment). Di tes, entity jadi tidak terlihat di first person.
#define LEGS_FOLLOW_PLAYER	0

// Jarak kaki digeser (hanya dipakai kalau LEGS_FOLLOW_PLAYER 0) ke belakang pemain (supaya sisi potongan di pinggang tidak kelihatan)
#define LEGS_BACK_OFFSET	12.0

// Nomor sequence di model (sudah dicek dari file mdl)
#define SEQ_IDLE		1
#define SEQ_CROUCH_IDLE	2
#define SEQ_WALK		3
#define SEQ_RUN			4
#define SEQ_CROUCH_RUN	5
#define SEQ_JUMP		6
#define SEQ_SWIM		8
#define SEQ_TREAD		9

// Kecepatan gerak asli tiap sequence (units/detik), dipakai untuk menyamakan kecepatan animasi
#define GSPEED_WALK			52.0
#define GSPEED_RUN			224.0
#define GSPEED_CROUCH_RUN	65.0

#define WALK_MAX_SPEED	140.0	// di atas ini dianggap lari
#define MOVE_MIN_SPEED	10.0	// di bawah ini dianggap diam

new g_Legs[33]			// entity kaki milik tiap pemain
new g_Seq[33]			// sequence yang sedang dimainkan
new Float:g_Rate[33]	// framerate yang sedang dipakai
new Float:g_Frame[33]	// posisi frame saat ini (dalam satuan frame)
new Float:g_Last[33]	// waktu update animasi terakhir
new g_MaxPlayers

public plugin_init()
{
	register_plugin(NAME, VERSION, AUTH)

	RegisterHam(Ham_Spawn, "player", "fw_PlayerSpawn_Post", 1)
	RegisterHam(Ham_Killed, "player", "fw_PlayerKilled_Post", 1)

	// Update posisi + animasi tiap frame lewat owner-nya (bukan FM_Think untuk semua entity)
	register_forward(FM_PlayerPostThink, "fw_PlayerPostThink")

	// Kaki hanya dikirim/digambar untuk pemilik-nya sendiri
	register_forward(FM_AddToFullPack, "fw_AddToFullPack_Post", 1)

	g_MaxPlayers = get_maxplayers()
}

public plugin_precache()
{
	precache_model(LEEGS_CT)
	precache_model(LEEGS_T)
}

public client_putinserver(id)
{
	g_Legs[id] = 0
}

public client_disconnect(id)
{
	removeLegs(id)
}

public fw_PlayerSpawn_Post(id)
{
	if (!is_user_alive(id))
		return

	new CsTeams:team = cs_get_user_team(id)

	if (team == CS_TEAM_CT)
		createLegs(id, LEEGS_CT)
	else if (team == CS_TEAM_T)
		createLegs(id, LEEGS_T)
	else
		removeLegs(id)
}

public fw_PlayerKilled_Post(victim, attacker, shouldgib)
{
	removeLegs(victim)
}

createLegs(id, const model[])
{
	removeLegs(id)

	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
	if (!pev_valid(ent))
		return

	engfunc(EngFunc_SetModel, ent, model)

	set_pev(ent, pev_classname, LEGS_CLASSNAME)
	set_pev(ent, pev_owner, id)
	set_pev(ent, pev_impulse, LEGS_IMPULSE)

	set_pev(ent, pev_solid, SOLID_NOT)

#if LEGS_FOLLOW_PLAYER
	set_pev(ent, pev_movetype, MOVETYPE_FOLLOW)
	set_pev(ent, pev_aiment, id)
	set_pev(ent, pev_sequence, SEQ_IDLE)
#else
	set_pev(ent, pev_movetype, MOVETYPE_NONE)
#endif

	set_pev(ent, pev_rendermode, kRenderNormal)
	set_pev(ent, pev_renderamt, 255.0)

	g_Legs[id] = ent
	g_Seq[id] = -1		// paksa set sequence pertama di PostThink
	g_Rate[id] = 0.0

#if !LEGS_FOLLOW_PLAYER
	updateLegs(id, ent)
#endif
}

removeLegs(id)
{
	new ent = g_Legs[id]
	g_Legs[id] = 0

	if (ent && pev_valid(ent) && pev(ent, pev_impulse) == LEGS_IMPULSE)
		engfunc(EngFunc_RemoveEntity, ent)
}

public fw_PlayerPostThink(id)
{
	new ent = g_Legs[id]
	if (!ent)
		return FMRES_IGNORED

	if (!is_user_alive(id) || !pev_valid(ent) || pev(ent, pev_impulse) != LEGS_IMPULSE)
	{
		removeLegs(id)
		return FMRES_IGNORED
	}

#if !LEGS_FOLLOW_PLAYER
	updateLegs(id, ent)
#endif
	return FMRES_IGNORED
}

updateLegs(id, ent)
{
	new Float:origin[3], Float:angles[3], Float:vel[3]
	pev(id, pev_origin, origin)
	pev(id, pev_angles, angles)
	pev(id, pev_velocity, vel)

	new flags = pev(id, pev_flags)
	new bool:onGround = (flags & FL_ONGROUND) ? true : false
	new bool:ducking = (flags & FL_DUCKING) ? true : false
	new waterLevel = pev(id, pev_waterlevel)
	new Float:speed = floatsqroot(vel[0] * vel[0] + vel[1] * vel[1])

	/* ---------- Posisi & arah ---------- */

	// Origin model ada di telapak kaki, origin pemain ada di tengah hull:
	// berdiri = 36 unit di atas lantai, jongkok = 18 unit.
	origin[2] -= ducking ? -1.0 : -1.0

	// Hanya ikuti yaw badan, tanpa pitch/roll (pitch kamera tidak ikut memiringkan kaki)
	angles[0] = 0.0
	angles[2] = 0.0

	// Geser ke belakang searah hadap badan
	origin[0] -= floatcos(angles[1], degrees) * LEGS_BACK_OFFSET
	origin[1] -= floatsin(angles[1], degrees) * LEGS_BACK_OFFSET

	engfunc(EngFunc_SetOrigin, ent, origin)
	set_pev(ent, pev_angles, angles)

	/* ---------- Pilih animasi sesuai kondisi pemain ---------- */

	new seq, Float:rate = 1.0
	new bool:moving = (speed > MOVE_MIN_SPEED) ? true : false

	if (waterLevel >= 2)
	{
		seq = moving ? SEQ_SWIM : SEQ_TREAD
	}
	else if (!onGround && pev(id, pev_movetype) != MOVETYPE_FLY)
	{
		seq = SEQ_JUMP
	}
	else if (ducking)
	{
		if (moving)
		{
			seq = SEQ_CROUCH_RUN
			rate = speed / GSPEED_CROUCH_RUN
		}
		else
			seq = SEQ_CROUCH_IDLE
	}
	else if (moving)
	{
		if (speed <= WALK_MAX_SPEED)
		{
			seq = SEQ_WALK
			rate = speed / GSPEED_WALK
		}
		else
		{
			seq = SEQ_RUN
			rate = speed / GSPEED_RUN
		}
	}
	else
	{
		seq = SEQ_IDLE
	}

	if (rate < 0.4) rate = 0.4
	if (rate > 2.5) rate = 2.5

	/* ---------- Majukan animasi manual (seperti StudioFrameAdvance milik monster HL) ----------
	 * animtime dikirim ke klien sebagai selisih waktu yang terbatas (~2.5 detik). Kalau animtime
	 * tidak diperbarui terus, animasi di klien membeku/loncat. Jadi frame dihitung di server dan
	 * frame + animtime diperbarui setiap kali update. */

	new Float:now = get_gametime()
	new Float:fps, frames
	getSeqInfo(seq, fps, frames)
	new Float:len = float(frames - 1)

	if (seq != g_Seq[id])
	{
		g_Seq[id] = seq
		g_Frame[id] = 0.0
		set_pev(ent, pev_sequence, seq)
	}
	else
	{
		new Float:dt = now - g_Last[id]
		if (dt < 0.0) dt = 0.0
		if (dt > 0.25) dt = 0.25

		g_Frame[id] += dt * rate * fps
	}

	if (seq == SEQ_JUMP)
	{
		// tidak looping: berhenti di frame terakhir
		if (g_Frame[id] > len)
			g_Frame[id] = len
	}
	else if (g_Frame[id] >= len)
	{
		g_Frame[id] -= len * float(floatround(g_Frame[id] / len, floatround_floor))
	}

	new Float:fr = g_Frame[id] * 256.0 / len
	if (fr > 255.9) fr = 255.9

	g_Last[id] = now
	g_Rate[id] = rate

	set_pev(ent, pev_frame, fr)
	set_pev(ent, pev_animtime, now)
	set_pev(ent, pev_framerate, rate)
}

// fps dan jumlah frame tiap sequence (diambil dari model)
getSeqInfo(seq, &Float:fps, &frames)
{
	switch (seq)
	{
		case SEQ_IDLE:			{ fps = 15.0; frames = 61; }
		case SEQ_CROUCH_IDLE:	{ fps = 10.0; frames = 31; }
		case SEQ_WALK:			{ fps = 30.0; frames = 33; }
		case SEQ_RUN:			{ fps = 60.0; frames = 37; }
		case SEQ_CROUCH_RUN:	{ fps = 30.0; frames = 31; }
		case SEQ_SWIM:			{ fps = 30.0; frames = 51; }
		case SEQ_TREAD:			{ fps = 24.0; frames = 61; }
		default:				{ fps = 30.0; frames = 61; }
	}
}

// Kaki tidak digambar untuk pemain lain (hanya pemilik yang hidup yang melihatnya)
public fw_AddToFullPack_Post(es, e, ent, host, hostflags, player, pSet)
{
	// Entity yang tidak jadi dikirim ke klien (return 0) atau tidak valid dilewati
	if (player || ent <= g_MaxPlayers || !get_orig_retval() || !pev_valid(ent))
		return FMRES_IGNORED

	if (pev(ent, pev_impulse) != LEGS_IMPULSE)
		return FMRES_IGNORED

	if (host != pev(ent, pev_owner) || !is_user_alive(host))
		set_es(es, ES_Effects, get_es(es, ES_Effects) | EF_NODRAW)

	return FMRES_IGNORED
}
