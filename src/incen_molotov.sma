#include <amxmodx>
#include <fakemeta>
#include <fakemeta_util>
#include <hamsandwich>
#include <xs>
#include <fun>
#include <cstrike>

#define PLUGIN_NAME    "IncendiaryMolotov"
#define PLUGIN_VERSION "1.0"
#define PLUGIN_AUTHOR  "Mellowzy"

#define PrecacheSoundsFromModel 1

// FIX: jumlah pantulan di lantai sebelum meledak (0 = langsung meledak)
#define MOLOTOV_MAX_BOUNCE 1

/*========================= CSW_Data ===================== */
#define CSW_REFERENCE		CSW_HEGRENADE
#define WEAPON_REFERENCE	"weapon_hegrenade"
#define WEAPON_TXT			"weapon_hegrenade"
#define WEAPON_HOOK			"weapon_hegrenade"
#define WEAPON_IMPULSE		112233
#define TASK_CHECK_TEAM		299100

#define P_INCENDIARY		"models/cs2/p_incendiarygrenade.mdl"
#define V_INCENDIARY		"models/cs2/v_incendiary.mdl"
#define W_INCENDIARY		"models/cs2/w_incendiarygrenade.mdl"

#define P_MOLOTOV		"models/cs2/p_molotovgrenade.mdl"
#define V_MOLOTOV		"models/cs2/v_molotov.mdl"
#define W_MOLOTOV		"models/cs2/w_molotovgrenade.mdl"

#define SND_EXP			"weapons/cs2_gren/molotov_explode.wav"
#define SND_EXTINGUISH	"weapons/cs2_gren/molotov_extinguish.wav"
#define SND_FIREGROUND	"weapons/cs2_gren/molotov_fire_ground.wav"
#define SND_FIREFADEOUT	"weapons/cs2_gren/molotov_fire_fadeout.wav"

/* ========================== Offset_and_macro's ============================  */
#define linux_diff_weapon						4
#define linux_diff_player						5

#define m_pPlayer								41
#define m_pNext									42
#define m_Weapon_flNextPrimaryAttack			46
#define m_Weapon_flNextSecondaryAttack			47
#define m_Weapon_flTimeWeaponIdle				48
#define m_Weapon_iPrimaryAmmoType				49
#define m_Weapon_iSecondaryAmmoType				50
#define m_Weapon_iClip							51
#define m_Weapon_fInReload						54
#define m_Weapon_flAccuracy						62
#define m_flNextAttack							83
#define m_rgpPlayerItems_slot0					367
#define m_pActiveItem							373
#define m_rgAmmo								376
#define SVC_WEAPONANIM_ID						35

// NOTE: no space is allowed between the macro name and (%1,%2)
#define Get_BitVar(%1,%2)						(%1 & (1 << (%2 & 31)))
#define Set_BitVar(%1,%2)						%1 |= (1 << (%2 & 31))
#define UnSet_BitVar(%1,%2)						%1 &= ~(1 << (%2 & 31))
#define IsValidPev(%0) 							(pev_valid(%0) == 2)

#define GetSecondaryAmmo(%0)       				get_pdata_int(%0, m_rgAmmo + WeaponSecondaryAmmoIndex, linux_diff_player)
#define SetSecondaryAmmo(%0,%1)    				set_pdata_int(%0, m_rgAmmo + WeaponSecondaryAmmoIndex, %1, linux_diff_player)
#define HIDEHUD_MONEY  							(1<<5)
#define SET_CUSTOM_HUD 							(HIDEHUD_MONEY)
#define RESET_HUD      							0

//TO DO: data untuk entity fireground
#define INCENDIARY_FIREGROUND_CLASSNAME			"cs2_incendiary_fireground"
#define INCENDIARY_FIREGROUND_RADIUS			60.0
#define INCENDIARY_FIREGROUND_DAMAGE			10.5
#define INCENDIARY_FIREGROUND_FRAMEMAX			10.0
#define INCENDIARY_FIREGROUND_FRAMERATE			1.0
#define INCENDIARY_FIREGROUND_SCALE				1.5
#define INCENDIARY_FIREGROUND_TICK				0.75
#define INCENDIARY_FIREGROUND_DURATION			8.0
#define INCENDIARY_FIREGROUND_RENDERMODE		kRenderTransAdd
#define INCENDIARY_FIREGROUND_RENDERAMT			255.0
#define INCENDIARY_FIREGROUND_MOVETYPE			MOVETYPE_NONE
#define INCENDIARY_FIREGROUND_SOLID				SOLID_NOT
#define INCENDIARY_FIREGROUND_NEXTTHINK			0.04
#define INCENDIARY_FIREGROUND_SPR				"sprites/cs2_gren/molotov_fire_ground.spr"

#define WEAPON_COST								300
// REVISI: padam kena smoke
#define SMOKE_CHECK_RADIUS						100.0
// REVISI: lama fade out di akhir durasi (detik)
#define INCENDIARY_FIREGROUND_FADETIME			1.0
// REVISI: sebaran api
// lingkaran dalam
#define FIRE_INNER_COUNT						6
#define FIRE_INNER_DIST							55.0
// lingkaran luar (besarkan DIST kalau mau lebih lebar)
#define FIRE_OUTER_COUNT						12
#define FIRE_OUTER_DIST							120.0
#define FIRE_SPREAD_MINSCALE					0.8
#define FIRE_SPREAD_MAXSCALE					1.2
// slot HUD sendiri: ID senjata dan tipe ammo yang tidak dipakai CS 1.6
#define MOLOTOV_HUD_ID							2
#define MOLOTOV_HUD_AMMO						15
#define MOLOTOV_HUD_NAME						"weapon_molotov"
#define MOLOTOV_HUD_TXT							"sprites/weapon_molotov.txt"
#define MAX_BURN_ENTS							4096
// tinggi sprite dari lantai, sesuaikan kalau api terlihat tenggelam/melayang
#define FIRE_SPRITE_ZOFFSET						10.0

/* =============================================================================  */
enum
{
	TEAM_NONE = 0,
	TEAM_T,
	TEAM_CT
}
/*========================= Var's ===================== */
new g_ActiveWpn, g_MaxPlayers, g_PlayerTeam[33]
new g_Exp, g_FireGroup
new g_MolotovMode		// bit: 1 = yang dipegang molotov, 0 = HE
new Float:g_flRoundStart
new Float:g_flNextBurn[MAX_BURN_ENTS]
// OFFSET
const PDATA_SAFE = 2
const OFFSET_LINUX_WEAPONS = 4
const OFFSET_WEAPONOWNER = 41

/*========================= Init ===================== */
public plugin_precache()
{
	util_precache_model(P_INCENDIARY)
	util_precache_model(V_INCENDIARY)
	util_precache_model(W_INCENDIARY)
	
	util_precache_model(P_MOLOTOV)
	util_precache_model(V_MOLOTOV)
	util_precache_model(W_MOLOTOV)
	
	util_precache_model(INCENDIARY_FIREGROUND_SPR)
	
	util_precache_sounds_from_model(V_INCENDIARY)
	util_precache_sounds_from_model(V_MOLOTOV)
	
	util_precache_sound(SND_EXP)
	util_precache_sound(SND_EXTINGUISH)
	util_precache_sound(SND_FIREGROUND)
	util_precache_sound(SND_FIREFADEOUT)
	
	if(!file_exists(MOLOTOV_HUD_TXT))
		set_fail_state("File <%s> not found.", MOLOTOV_HUD_TXT)
	precache_generic(MOLOTOV_HUD_TXT)
	
	g_Exp = engfunc(EngFunc_PrecacheModel, "sprites/cs2_gren/eexplo.spr")
}

public plugin_init()
{
	register_plugin(PLUGIN_NAME, PLUGIN_VERSION, PLUGIN_AUTHOR)
	register_message(get_user_msgid("DeathMsg"), "message_DeathMsg")
	
	register_forward(FM_SetModel, "fw_SetModel")
	register_forward(FM_Touch, "fw_Touch")
	register_forward(FM_Think, "fw_Think")
	
	RegisterHam(Ham_Item_AddToPlayer, WEAPON_REFERENCE, "fw_AddToPlayer_Post", true)
	RegisterHam(Ham_Item_Deploy, WEAPON_REFERENCE, "fw_Item_Deploy_Post", true)
	
	g_MaxPlayers = get_maxplayers()
	
	RegisterHam(Ham_Spawn, "player", "fw_Spawn_Post", true)
	RegisterHam(Ham_Killed, "player", "fw_Killed_Post", true)
	
	register_clcmd("weapon_cs2grenade", "cs2_wpngive")
	register_clcmd(WEAPON_HOOK, "cs2_wpnhook")
	
	register_clcmd(MOLOTOV_HUD_NAME, "cmd_SelectMolotov")
	register_message(get_user_msgid("CurWeapon"), "msg_CurWeapon")
	register_message(get_user_msgid("AmmoX"), "msg_AmmoX")
	register_forward(FM_UpdateClientData, "fw_UpdateClientData_Post", 1)
	register_logevent("ev_RoundStart", 2, "1=Round_Start")
	
	// FIX: api dari ronde sebelumnya dibersihkan saat ronde baru
	register_event("HLTV", "ev_NewRound", "a", "1=0", "2=0")
}

public message_DeathMsg(msg_id, msg_dest, msg_ent)
{
	static szWeapon[64]
	get_msg_arg_string(4, szWeapon, charsmax(szWeapon))

	if (!equal(szWeapon, "grenade"))
		return PLUGIN_CONTINUE

	static iKiller; iKiller = get_msg_arg_int(1)
	if (!is_user_connected(iKiller))
		return PLUGIN_CONTINUE

	if (!Get_BitVar(g_ActiveWpn, iKiller) || get_user_weapon(iKiller) != CSW_REFERENCE)
		return PLUGIN_CONTINUE

	set_msg_arg_string(4, "grenade")
	return PLUGIN_CONTINUE
}

public client_connected(id)
{
	UnSet_BitVar(g_ActiveWpn, id)
	g_PlayerTeam[id] = TEAM_NONE
}

// FIX: nama forward tadinya "client_disconnec", jadi tidak pernah terpanggil
public client_disconnected(id)
{
	UnSet_BitVar(g_ActiveWpn, id)
	g_PlayerTeam[id] = TEAM_NONE
	remove_task(id+TASK_CHECK_TEAM)
}

public ev_NewRound()
{
	util_destroy_entities_by_classname(INCENDIARY_FIREGROUND_CLASSNAME)
}

public cs2_wpngive(id)
{
	if(!is_user_alive(id))
		return PLUGIN_HANDLED
	
	if(Get_BitVar(g_ActiveWpn, id))
	{
		client_print(id, print_center, "you already have a molotov!")
		return PLUGIN_HANDLED
	}
	
	new iMoney = cs_get_user_money(id)
	if(iMoney < WEAPON_COST)
	{
		client_print(id, print_center, "you have not enough money!")
		return PLUGIN_HANDLED
	}
	
	cs_set_user_money(id, iMoney - WEAPON_COST)
		
	Set_BitVar(g_ActiveWpn, id)
	if(user_has_weapon(id, CSW_REFERENCE))
	{
		// sudah punya HE: tambah jadi 2
		cs_set_user_bpammo(id, CSW_REFERENCE, 2)
		show_molotov_slot(id)
	}
	else
	{
		Set_BitVar(g_MolotovMode, id)
		fm_give_item(id, WEAPON_REFERENCE)
		show_molotov_slot(id)
	}
	
	return PLUGIN_HANDLED
}

// beli HE saat sudah punya molotov (game menolak karena ammo sudah 1)
public CS_OnBuyAttempt(id, item)
{
	if(item != CSW_HEGRENADE || !is_user_alive(id) || !Get_BitVar(g_ActiveWpn, id))
		return PLUGIN_CONTINUE
	
	if(cs_get_user_bpammo(id, CSW_REFERENCE) != 1 || !cs_get_user_buyzone(id))
		return PLUGIN_CONTINUE
	
	if(get_gametime() - g_flRoundStart > get_cvar_float("mp_buytime") * 60.0)
		return PLUGIN_CONTINUE
	
	new iMoney = cs_get_user_money(id)
	if(iMoney < WEAPON_COST)
		return PLUGIN_CONTINUE
	
	cs_set_user_money(id, iMoney - WEAPON_COST)
	cs_set_user_bpammo(id, CSW_REFERENCE, 2)
	show_molotov_slot(id)
	return PLUGIN_HANDLED
}

public ev_RoundStart()
{
	g_flRoundStart = get_gametime()
}

bool:has_he(id)
{
	return cs_get_user_bpammo(id, CSW_REFERENCE) - (Get_BitVar(g_ActiveWpn, id) ? 1 : 0) > 0
}

// tampilkan slot molotov di HUD
show_molotov_slot(id)
{
	message_begin(MSG_ONE, get_user_msgid("WeaponList"), _, id)
	write_string(MOLOTOV_HUD_NAME)
	write_byte(MOLOTOV_HUD_AMMO)
	write_byte(1)
	write_byte(-1)
	write_byte(-1)
	write_byte(3)		// kategori granat
	write_byte(4)		// posisi setelah HE, flash, smoke
	write_byte(MOLOTOV_HUD_ID)
	write_byte(24)
	message_end()
	
	set_molotov_ammo(id, 1)
	set_pev(id, pev_weapons, pev(id, pev_weapons) | (1 << MOLOTOV_HUD_ID))
}

remove_molotov(id)
{
	UnSet_BitVar(g_ActiveWpn, id)
	UnSet_BitVar(g_MolotovMode, id)
	
	if(!is_user_connected(id))
		return
	
	set_pev(id, pev_weapons, pev(id, pev_weapons) & ~(1 << MOLOTOV_HUD_ID))
	set_molotov_ammo(id, 0)
}

set_molotov_ammo(id, amount)
{
	message_begin(MSG_ONE, get_user_msgid("AmmoX"), _, id)
	write_byte(MOLOTOV_HUD_AMMO)
	write_byte(amount)
	message_end()
}

// pemain memegang entity HE: gambar ulang sesuai pilihan
bool:redeploy_if_holding(id)
{
	new ent = get_pdata_cbase(id, m_pActiveItem, linux_diff_player)
	if(!pev_valid(ent) || get_user_weapon(id) != CSW_REFERENCE)
		return false
	
	// jangan ganti saat pin sedang ditarik
	if(!(pev(id, pev_button) & IN_ATTACK))
		ExecuteHamB(Ham_Item_Deploy, ent)
	
	return true
}

public cmd_SelectMolotov(id)
{
	if(!is_user_alive(id) || !Get_BitVar(g_ActiveWpn, id))
		return PLUGIN_HANDLED
	
	if(pev(id, pev_button) & IN_ATTACK)
		return PLUGIN_HANDLED
	
	Set_BitVar(g_MolotovMode, id)
	if(!redeploy_if_holding(id))
		engclient_cmd(id, WEAPON_REFERENCE)
	
	return PLUGIN_HANDLED
}

public msg_CurWeapon(msg, dest, id)
{
	if(get_msg_arg_int(2) == CSW_REFERENCE && Get_BitVar(g_ActiveWpn, id) && Get_BitVar(g_MolotovMode, id))
		set_msg_arg_int(2, ARG_BYTE, MOLOTOV_HUD_ID)
}

public msg_AmmoX(msg, dest, id)
{
	// jumlah HE di HUD tidak ikut menghitung molotov (12 = tipe ammo HE)
	if(get_msg_arg_int(1) == 12 && Get_BitVar(g_ActiveWpn, id))
		set_msg_arg_int(2, ARG_BYTE, max(get_msg_arg_int(2) - 1, 0))
}

public fw_UpdateClientData_Post(id, sendweapons, cd)
{
	// hanya punya molotov: sembunyikan slot HE
	if(is_user_alive(id) && Get_BitVar(g_ActiveWpn, id) && !has_he(id))
		set_cd(cd, CD_Weapons, get_cd(cd, CD_Weapons) & ~(1 << CSW_REFERENCE))
}

public cs2_wpnhook(id)
{
	if(is_user_alive(id) && Get_BitVar(g_ActiveWpn, id))
	{
		if(!has_he(id) || (pev(id, pev_button) & IN_ATTACK))
			return PLUGIN_HANDLED
		
		UnSet_BitVar(g_MolotovMode, id)
		if(redeploy_if_holding(id))
			return PLUGIN_HANDLED
	}
	engclient_cmd(id, WEAPON_REFERENCE)
	return PLUGIN_HANDLED
}

public fw_Item_Deploy_Post(ent)
{
	static id; id = fm_cs_get_weapon_ent_owner(ent)
	if (!pev_valid(id))
		return
	
	if(!Get_BitVar(g_ActiveWpn, id))
		return
	
	// tinggal satu jenis: pilih yang masih ada
	if(!has_he(id))
		Set_BitVar(g_MolotovMode, id)
	
	message_begin(MSG_ONE, get_user_msgid("CurWeapon"), _, id)
	write_byte(1)
	write_byte(Get_BitVar(g_MolotovMode, id) ? MOLOTOV_HUD_ID : CSW_REFERENCE)
	write_byte(-1)
	message_end()
	
	if(!Get_BitVar(g_MolotovMode, id))
		return
	
	set_pev(id, pev_viewmodel2, g_PlayerTeam[id] == TEAM_CT ? V_INCENDIARY : V_MOLOTOV)
	set_pev(id, pev_weaponmodel2, g_PlayerTeam[id] == TEAM_CT ? P_INCENDIARY : P_MOLOTOV)
}

public fw_SetModel(ent, const Model[])
{
	if(!pev_valid(ent))
		return FMRES_IGNORED
		
	static Classname[32]; pev(ent, pev_classname, Classname, sizeof(Classname))
	// FIX: hanya granat yang dilempar, bukan weaponbox saat HE di-drop
	if(equal(Classname, "grenade") && equal(Model, "models/w_hegrenade.mdl"))
	{
		static id; id = pev(ent, pev_owner)
		
		if(Get_BitVar(g_ActiveWpn, id) && !Get_BitVar(g_MolotovMode, id))
		{
			// HE biasa dilempar, fw_Item_Deploy_Post akan pindah ke molotov
		}
		else if(Get_BitVar(g_ActiveWpn, id))
		{
			engfunc(EngFunc_SetModel, ent, g_PlayerTeam[id] == TEAM_CT ? W_INCENDIARY : W_MOLOTOV)
			
			set_pev(ent, pev_impulse, WEAPON_IMPULSE)
			set_pev(ent, pev_dmgtime, 9999999.0)
			
			remove_molotov(id)
			
			return FMRES_SUPERCEDE
		}
	}
	return FMRES_IGNORED	
}

bool:trace_to_floor(const Float:fFrom[3], Float:fOut[3])
{
	new Float:fEnd[3], Float:fNormal[3], Float:fFraction
	xs_vec_copy(fFrom, fEnd)
	fEnd[2] -= 100.0
	
	engfunc(EngFunc_TraceLine, fFrom, fEnd, IGNORE_MONSTERS, 0, 0)
	get_tr2(0, TR_flFraction, fFraction)
	if(fFraction >= 1.0)
		return false
	
	get_tr2(0, TR_vecPlaneNormal, fNormal)
	if(fNormal[2] < 0.7)
		return false
	
	get_tr2(0, TR_vecEndPos, fOut)
	fOut[2] += 1.0
	return true
}

bool:is_floor_below(ent)
{
	new Float:fStart[3], Float:fEnd[3], Float:fNormal[3], Float:fFraction
	pev(ent, pev_origin, fStart)
	xs_vec_copy(fStart, fEnd)
	fEnd[2] -= 8.0
	
	engfunc(EngFunc_TraceLine, fStart, fEnd, IGNORE_MONSTERS, ent, 0)
	get_tr2(0, TR_flFraction, fFraction)
	if(fFraction >= 1.0)
		return false
	
	get_tr2(0, TR_vecPlaneNormal, fNormal)
	return fNormal[2] >= 0.7
}

bool:is_near_smoke(const Float:fOrigin[3])
{
	new i = -1, szClass[32]
	while((i = fm_find_ent_in_sphere(i, fOrigin, SMOKE_CHECK_RADIUS)) != 0)
	{
		pev(i, pev_classname, szClass, charsmax(szClass))
		if(equal(szClass, "csg_puff") || equal(szClass, "cs2_smoke"))
			return true
	}
	return false
}

public fw_Think(ent)
{
	if(!pev_valid(ent))
		return FMRES_IGNORED
	
	static Classname[32]; pev(ent, pev_classname, Classname, charsmax(Classname))
	new impulseID = pev(ent, pev_impulse)
	
	// FIX: granat yang sudah diam di tanah sebelum jatah pantulan habis tetap meledak
	if(equal(Classname, "grenade") && impulseID == WEAPON_IMPULSE)
	{
		if(pev(ent, pev_impulse) == WEAPON_IMPULSE && (pev(ent, pev_flags) & FL_ONGROUND))
		{
			explode_molotov(ent)
			return FMRES_SUPERCEDE
		}
		return FMRES_IGNORED
	}
	
	if(!equal(Classname, INCENDIARY_FIREGROUND_CLASSNAME))
		return FMRES_IGNORED
	
	new Float:eOrigin[3], Float:fFrame, Float:fDur, Float:fDamagetick
	new id = pev(ent, pev_owner)
	pev(ent, pev_origin, eOrigin)
	pev(ent, pev_frame, fFrame)
	pev(ent, pev_fuser1, fDamagetick)
	pev(ent, pev_fuser2, fDur)
	
	// FIX: cek waktu habis duluan
	if(get_gametime() >= fDur)
	{
		// hanya api tengah yang bersuara
		if(pev(ent, pev_iuser2))
			emit_sound(ent, CHAN_ITEM, SND_FIREFADEOUT, VOL_NORM, ATTN_NORM, 0, PITCH_NORM)
		set_pev(ent, pev_flags, FL_KILLME)
		return FMRES_IGNORED
	}
	
	// REVISI: padam kalau dekat smoke
	new Float:fSmokeCheck
	pev(ent, pev_fuser3, fSmokeCheck)
	if(get_gametime() >= fSmokeCheck)
	{
		if(is_near_smoke(eOrigin))
		{
			extinguish_group(pev(ent, pev_iuser3))
			return FMRES_IGNORED
		}
		set_pev(ent, pev_fuser3, get_gametime() + 0.1)
	}
	
	// REVISI: fade out menjelang habis
	new Float:fLeft = fDur - get_gametime()
	if(fLeft < INCENDIARY_FIREGROUND_FADETIME)
		set_pev(ent, pev_renderamt, INCENDIARY_FIREGROUND_RENDERAMT * (fLeft / INCENDIARY_FIREGROUND_FADETIME))
	
	fFrame += 0.8
	if(fFrame >= INCENDIARY_FIREGROUND_FRAMEMAX)
		fFrame = 0.0
	set_pev(ent, pev_frame, fFrame)
	
	if(get_gametime() >= fDamagetick)
	{
		// FIX: pemilik yang sudah keluar server tidak dipakai sebagai attacker
		if(is_user_connected(id))
			Radius_Damage(id, id, eOrigin, INCENDIARY_FIREGROUND_RADIUS, INCENDIARY_FIREGROUND_DAMAGE, DMG_BULLET | DMG_NEVERGIB)
		
		// cek tiap 0.1 detik; jeda damage per korban diatur di Radius_Damage
		set_pev(ent, pev_fuser1, get_gametime() + 0.1)
	}
	
	set_pev(ent, pev_nextthink, get_gametime() + INCENDIARY_FIREGROUND_NEXTTHINK)
	return FMRES_IGNORED
}

// FIX: pantul dulu di lantai, baru meledak
public fw_Touch(toucher, touched)
{
	if(!pev_valid(toucher))
		return
	
	if(pev(toucher, pev_impulse) != WEAPON_IMPULSE)
		return
	
	if(!is_floor_below(toucher))
		return // tembok/plafon: mantul biasa
	
	// supaya satu pantulan tidak terhitung dua kali
	new Float:fLast; pev(toucher, pev_fuser1, fLast)
	if(get_gametime() - fLast < 0.1)
		return
	set_pev(toucher, pev_fuser1, get_gametime())
	
	new iBounce = pev(toucher, pev_iuser1)
	if(iBounce < MOLOTOV_MAX_BOUNCE)
	{
		set_pev(toucher, pev_iuser1, iBounce + 1)
		return
	}
	
	explode_molotov(toucher)
}

explode_molotov(ent)
{
	new Float:fOrigin[3]
	pev(ent, pev_origin, fOrigin)
	
	Create_Explosion(fOrigin, g_Exp, 40)
	
	emit_sound(ent, CHAN_ITEM, SND_EXP, VOL_NORM, ATTN_NORM, 0, PITCH_NORM)
	spread_fire(pev(ent, pev_owner), fOrigin)
	
	set_pev(ent, pev_impulse, 0)
	set_pev(ent, pev_flags, FL_KILLME)
}

spread_fire(owner, const Float:fOrigin[3])
{
	new Float:fCenter[3], Float:fFloor[3]
	xs_vec_copy(fOrigin, fCenter)
	fCenter[2] += 10.0
	g_FireGroup++
	
	// api tengah
	if(!trace_to_floor(fCenter, fFloor))
		return
	create_fire(owner, fFloor, INCENDIARY_FIREGROUND_SCALE, true)
	
	spread_ring(owner, fCenter, FIRE_INNER_COUNT, FIRE_INNER_DIST)
	spread_ring(owner, fCenter, FIRE_OUTER_COUNT, FIRE_OUTER_DIST)
}

spread_ring(owner, const Float:fCenter[3], iCount, Float:fRadius)
{
	new Float:fTarget[3], Float:fHit[3], Float:fFloor[3], Float:fAngle, Float:fDist
	for(new i = 0; i < iCount; i++)
	{
		fAngle = (360.0 / iCount) * i + random_float(-10.0, 10.0)
		fDist = fRadius + random_float(-15.0, 15.0)
		
		xs_vec_copy(fCenter, fTarget)
		fTarget[0] += floatcos(fAngle, degrees) * fDist
		fTarget[1] += floatsin(fAngle, degrees) * fDist
		
		// jangan tembus tembok
		engfunc(EngFunc_TraceLine, fCenter, fTarget, IGNORE_MONSTERS, 0, 0)
		get_tr2(0, TR_vecEndPos, fHit)
		
		if(trace_to_floor(fHit, fFloor))
			create_fire(owner, fFloor, random_float(FIRE_SPREAD_MINSCALE, FIRE_SPREAD_MAXSCALE), false)
	}
}

create_fire(owner, const Float:fFloor[3], Float:fScale, bool:bCenter)
{
	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
	if(!pev_valid(ent))
		return
	
	new Float:fPos[3]
	xs_vec_copy(fFloor, fPos)
	fPos[2] += FIRE_SPRITE_ZOFFSET * fScale
	
	set_pev(ent, pev_classname, INCENDIARY_FIREGROUND_CLASSNAME)
	engfunc(EngFunc_SetModel, ent, INCENDIARY_FIREGROUND_SPR)
	engfunc(EngFunc_SetOrigin, ent, fPos)
	
	set_pev(ent, pev_owner, owner)
	set_pev(ent, pev_movetype, INCENDIARY_FIREGROUND_MOVETYPE)
	set_pev(ent, pev_solid, INCENDIARY_FIREGROUND_SOLID)
	set_pev(ent, pev_rendermode, INCENDIARY_FIREGROUND_RENDERMODE)
	set_pev(ent, pev_renderamt, INCENDIARY_FIREGROUND_RENDERAMT)
	set_pev(ent, pev_scale, fScale)
	set_pev(ent, pev_framerate, INCENDIARY_FIREGROUND_FRAMERATE)
	set_pev(ent, pev_frame, random_float(0.0, INCENDIARY_FIREGROUND_FRAMEMAX - 1.0))
	
	set_pev(ent, pev_iuser2, bCenter ? 1 : 0)
	set_pev(ent, pev_iuser3, g_FireGroup)
	set_pev(ent, pev_fuser1, get_gametime())
	set_pev(ent, pev_fuser2, get_gametime() + INCENDIARY_FIREGROUND_DURATION)
	set_pev(ent, pev_nextthink, get_gametime() + INCENDIARY_FIREGROUND_NEXTTHINK)
	
	if(bCenter)
		emit_sound(ent, CHAN_ITEM, SND_FIREGROUND, VOL_NORM, ATTN_NORM, 0, PITCH_NORM)
}

// padamkan semua api dari satu molotov
extinguish_group(group)
{
	new ent = -1
	while((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", INCENDIARY_FIREGROUND_CLASSNAME)) > 0)
	{
		if(pev(ent, pev_iuser3) != group || (pev(ent, pev_flags) & FL_KILLME))
			continue
		
		if(pev(ent, pev_iuser2))
			emit_sound(ent, CHAN_ITEM, SND_EXTINGUISH, VOL_NORM, ATTN_NORM, 0, PITCH_NORM)
		set_pev(ent, pev_flags, FL_KILLME)
	}
}

public fw_AddToPlayer_Post(ent, id)//TO DO bisa tambah slot lagi jadi ga nabrak slot normal grenade?
{
	if(!pev_valid(ent))
		return HAM_IGNORED
		
	message_begin(MSG_ONE_UNRELIABLE, get_user_msgid("WeaponList"), _, id)
	write_string(Get_BitVar(g_ActiveWpn, id)? WEAPON_TXT : "weapon_hegrenade")
	write_byte(12)
	write_byte(1)
	write_byte(-1)
	write_byte(-1)
	write_byte(3)
	write_byte(1)
	write_byte(Get_BitVar(g_ActiveWpn, id)? CSW_REFERENCE : CSW_REFERENCE)
	write_byte(24)
	message_end()			
	
	return HAM_HANDLED		
}

public fw_Spawn_Post(id)
{
	if(!is_user_connected(id))
		return

	set_task(0.1, "checkGetTeam", id+TASK_CHECK_TEAM)
}

public fw_Killed_Post(id)
{
	remove_molotov(id)
	remove_task(id+TASK_CHECK_TEAM)
}

public checkGetTeam(id)
{
	id -= TASK_CHECK_TEAM
	
	if (!is_user_connected(id))
		return
	
	// weapon hilang (restart / strip): lupakan molotov
	if(!user_has_weapon(id, CSW_REFERENCE))
		remove_molotov(id)
	
	new CsTeams:team = cs_get_user_team(id)
	
	if (team == CS_TEAM_T)
		g_PlayerTeam[id] = TEAM_T
	else if (team == CS_TEAM_CT)
		g_PlayerTeam[id] = TEAM_CT
	else if (team == CS_TEAM_SPECTATOR)
		g_PlayerTeam[id] = TEAM_NONE
}

stock util_sendweaponanim(id, anim)
{
	if(!is_user_alive(id))
		return

	set_pev(id, pev_weaponanim, anim)

	message_begin(MSG_ONE_UNRELIABLE, SVC_WEAPONANIM_ID, _, id)
	write_byte(anim)
	write_byte(pev(id, pev_body))
	message_end()
}

/* ~ [ Precache (Model) ] ~ */
stock util_precache_model(const szFileName[])
{
	if (file_exists(szFileName))
	{
		return engfunc(EngFunc_PrecacheModel, szFileName)
	}

	set_fail_state("Model/Sprite <%s> not found. The plugin has been stopped.", szFileName)
	return 0
}

/* ~ [ Precache (Sound) ] ~ */
stock util_precache_sound(const szFileName[])
{
	// FIX: formatex, karena fmt() tidak ada di sebagian build 1.8.3
	new szPath[128]
	formatex(szPath, charsmax(szPath), "sound/%s", szFileName)
	
	if (file_exists(szPath))
	{
		return engfunc(EngFunc_PrecacheSound, szFileName)
	}

	set_fail_state("Sound <%s> not found. The plugin has been stopped.", szFileName)
	return 0
}

stock Radius_Damage(id, inflictor, Float:vicOri[3], Float:fRadius, Float:fDamage, dmgbits)
{
	new i = -1

	while((i = fm_find_ent_in_sphere(i, vicOri, fRadius)) != 0)
	{
		if(pev(i, pev_takedamage) == DAMAGE_NO) continue
		if(pev(i, pev_spawnflags) == SF_BREAK_TRIGGER_ONLY) continue

		if(1 <= i <= g_MaxPlayers)
		{
			if(!is_user_alive(i)) continue
		}

		// REVISI: api yang bertumpuk tidak melipatgandakan damage
		if(i < MAX_BURN_ENTS)
		{
			if(get_gametime() < g_flNextBurn[i]) continue
			g_flNextBurn[i] = get_gametime() + INCENDIARY_FIREGROUND_TICK
		}

		// teman satu tim: attacker = world supaya tidak diblok mp_friendlyfire 0
		if(1 <= i <= g_MaxPlayers && i != id && get_user_team(i) == get_user_team(id))
			ExecuteHamB(Ham_TakeDamage, i, 0, 0, fDamage, dmgbits)
		else
			ExecuteHamB(Ham_TakeDamage, i, inflictor, id, fDamage, dmgbits)
	}
}

/* ~ [ Precache (Sounds From Model) ] ~ */
// Reads every animation event 5004 (sound) of the model and precaches the sound it plays.
#if PrecacheSoundsFromModel == 1
	stock util_precache_sounds_from_model(const szModelPath[])
	{
		new pFile

		if (!(pFile = fopen(szModelPath, "rb")))
		{
			return
		}

		new szSoundPath[64], szFullPath[128]
		new iNumSeq, iSeqIndex
		new iEvent, iNumEvents, iEventIndex

		fseek(pFile, 164, SEEK_SET)
		fread(pFile, iNumSeq, BLOCK_INT)
		fread(pFile, iSeqIndex, BLOCK_INT)

		for (new i = 0; i < iNumSeq; i++)
		{
			fseek(pFile, iSeqIndex + 48 + 176 * i, SEEK_SET)
			fread(pFile, iNumEvents, BLOCK_INT)
			fread(pFile, iEventIndex, BLOCK_INT)

			for (new k = 0; k < iNumEvents; k++)
			{
				fseek(pFile, iEventIndex + 4 + 76 * k, SEEK_SET)
				fread(pFile, iEvent, BLOCK_INT)
				fseek(pFile, 4, SEEK_CUR)

				if (iEvent != 5004)
				{
					continue
				}

				fread_blocks(pFile, szSoundPath, 64, BLOCK_CHAR)

				if (strlen(szSoundPath))
				{
					strtolower(szSoundPath)
					formatex(szFullPath, charsmax(szFullPath), "sound/%s", szSoundPath)

					// Only precache sounds that really exist (also checks the game's own files)
					if (file_exists(szFullPath, true))
						engfunc(EngFunc_PrecacheGeneric, szFullPath)
				}
			}
		}

		fclose(pFile)
	}
#endif

/* -> Kill Entity <- */
stock util_kill_entity(const pEntity)
{
	set_pev(pEntity, pev_flags, pev(pEntity, pev_flags) | FL_KILLME)
	set_pev(pEntity, pev_nextthink, get_gametime())
}

/* -> Destroy All Entities by ClassName <- */
stock util_destroy_entities_by_classname(const szClassName[])
{
	// FIX: NULLENT tidak ada di compiler ini, pakai -1
	static pEntity; pEntity = -1
	while ((pEntity = engfunc(EngFunc_FindEntityByString, pEntity, "classname", szClassName)) > 0)
		util_kill_entity(pEntity)
}

stock fm_cs_get_weapon_ent_owner(ent)
{
	if (pev_valid(ent) != PDATA_SAFE)
		return -1
	
	return get_pdata_cbase(ent, OFFSET_WEAPONOWNER, OFFSET_LINUX_WEAPONS)
}

stock Create_Explosion(Float:origin[3], spr, iScale = 10, iFramerate = 15)
{
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY);
	write_byte(TE_EXPLOSION);
	write_coord(floatround(origin[0]));
	write_coord(floatround(origin[1]));
	write_coord(floatround(origin[2]));
	write_short(spr);
	write_byte(iScale);
	write_byte(iFramerate);
	write_byte(TE_EXPLFLAG_NOSOUND | TE_EXPLFLAG_NODLIGHTS | TE_EXPLFLAG_NOPARTICLES);

	message_end();
}
