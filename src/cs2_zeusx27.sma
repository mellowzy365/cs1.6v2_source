// Sounds and range adapted from "CS:GO Zeus" by wopox1337 & O'Zone
#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>
#include <xs>
#include <cstrike>

#define PLUGIN_NAME		"CS2 Zeus X27"
#define PLUGIN_VERSION		"1.6"
#define PLUGIN_AUTHOR		"Mellowzy"

#define CSW_REFERENCE		CSW_P228
#define WEAPON_REFERENCE	"weapon_p228"
#define WEAPON_HOOK		"weapon_zeus"
#define WEAPON_IMPULSE		6900
#define OLD_REFERENCE		"models/w_p228.mdl"

#define PLAYERMODEL		"models/cs2/p_zeus.mdl"
#define VIEWMODEL_TR		"models/cs2/v_zeus_t.mdl"
#define VIEWMODEL_CT		"models/cs2/v_zeus_ct.mdl"
#define WORLDMODEL		"models/cs2/w_zeus.mdl"
#define WEAPON_GENERIC		"sprites/weapon_zeus.txt"
#define SPR_LASER		"sprites/laserbeam.spr"
#define SND_SHOOT		"weapons/zeus_hit.wav"
#define SND_MISS		"weapons/zeus_hitwall.wav"
#define SND_DEPLOY		"weapons/zeus_deploy.wav"

#define WEAPON_COMMANDS		"give_weapons_zeus"

#define ZEUS_DAMAGE		150.0
#define ZEUS_RANGE		230.0	// max distance to hit a player
#define ZEUS_MISS_RANGE		50.0	// short spark when nothing is in range
#define ZEUS_DELAY		0.5
#define WP_CHARGE_MAX		100
#define WP_CHARGE_TIME		0.8	// seconds per +1 charge

#define m_pPlayer		41
#define m_pNext			42
#define m_flNextPrimaryAttack	46
#define m_flNextSecondaryAttack	47
#define m_flTimeWeaponIdle	48
#define m_iClip			51
#define m_flNextAttack		83
#define m_rgpPlayerItems_slot0	367
#define m_pActiveItem		373

#define KNIFE_SLOT		3

// Set to 0 to test whether the custom HUD (weapon_zeus.txt) causes the crash
#define USE_CUSTOM_HUD		1

enum
{
	ANIM_IDLE = 0,
	ANIM_SHOOTA,
	ANIM_SHOOTB,
	ANIM_DRAW
}

new g_sprLaser, g_msgWeaponList, g_cvarFF

public plugin_precache()
{
	util_precache_model(PLAYERMODEL)
	util_precache_model(VIEWMODEL_CT)
	util_precache_model(VIEWMODEL_TR)
	util_precache_model(WORLDMODEL)
	g_sprLaser = util_precache_model_game(SPR_LASER)

	util_precache_sounds_from_model(VIEWMODEL_CT)
	util_precache_sounds_from_model(VIEWMODEL_TR)
	precache_sound(SND_SHOOT)
	precache_sound(SND_MISS)
	precache_sound(SND_DEPLOY)

	// Sprites listed inside this txt must be precached too if they are custom
	precache_generic(WEAPON_GENERIC)
}

public plugin_init()
{
	register_plugin(PLUGIN_NAME, PLUGIN_VERSION, PLUGIN_AUTHOR)

	register_forward(FM_UpdateClientData, "fw_UpdateClientData_Post", 1)
	register_forward(FM_SetModel, "fw_SetModel")
	register_forward(FM_PlayerPreThink, "fw_PlayerPreThink")

	RegisterHam(Ham_Item_ItemSlot, WEAPON_REFERENCE, "Ham_ItemSlot")
	RegisterHam(Ham_Item_Deploy, WEAPON_REFERENCE, "Ham_Deploy_Post", 1)
	RegisterHam(Ham_Item_AddToPlayer, WEAPON_REFERENCE, "Ham_AddToPlayer_Post", 1)
	RegisterHam(Ham_Item_PostFrame, WEAPON_REFERENCE, "Ham_PostFrame")
	RegisterHam(Ham_Weapon_WeaponIdle, WEAPON_REFERENCE, "Ham_Idle")
	RegisterHam(Ham_Weapon_Reload, WEAPON_REFERENCE, "Ham_Block")
	RegisterHam(Ham_Weapon_PrimaryAttack, WEAPON_REFERENCE, "Ham_PrimaryAttack")
	RegisterHam(Ham_Weapon_SecondaryAttack, WEAPON_REFERENCE, "Ham_Block")

	register_clcmd(WEAPON_COMMANDS, "cmd_Give")
	register_clcmd(WEAPON_HOOK, "cmd_Hook")

	g_msgWeaponList = get_user_msgid("WeaponList")
	g_cvarFF = get_cvar_pointer("mp_friendlyfire")
}

/* ---------- Helpers ---------- */

bool:is_zeus(ent)
{
	return pev_valid(ent) == 2 && pev(ent, pev_impulse) == WEAPON_IMPULSE
}

get_owner(ent)
{
	return get_pdata_cbase(ent, m_pPlayer, 4)
}

// Charge lives on the weapon entity, so drop and pickup keep it
get_charge(ent)
{
	new Float:flLast
	pev(ent, pev_fuser1, flLast)
	return clamp(floatround((get_gametime() - flLast) / WP_CHARGE_TIME, floatround_floor), 0, WP_CHARGE_MAX)
}

get_zeus(id)
{
	new item = get_pdata_cbase(id, m_rgpPlayerItems_slot0 + KNIFE_SLOT, 5)
	while (item > 0 && pev_valid(item) == 2)
	{
		if (is_zeus(item))
			return item

		item = get_pdata_cbase(item, m_pNext, 4)
	}
	return 0
}

bool:has_zeus(id)
{
	return get_zeus(id) > 0
}

update_ammo(id, ent)
{
	set_pdata_int(ent, m_iClip, -1, 4) // no clip

	new charge = get_charge(ent)
	if (cs_get_user_bpammo(id, CSW_REFERENCE) != charge)
		cs_set_user_bpammo(id, CSW_REFERENCE, charge)
}

/* ---------- Commands ---------- */

public cmd_Give(id)
{
	if (!is_user_alive(id) || has_zeus(id))
		return PLUGIN_HANDLED

	// Zeus is built on P228, a player cannot carry both
	if (user_has_weapon(id, CSW_REFERENCE))
		engclient_cmd(id, "drop", WEAPON_REFERENCE)

	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, WEAPON_REFERENCE))
	if (!pev_valid(ent))
		return PLUGIN_HANDLED

	new Float:origin[3]
	pev(id, pev_origin, origin)
	set_pev(ent, pev_origin, origin)
	set_pev(ent, pev_spawnflags, pev(ent, pev_spawnflags) | SF_NORESPAWN)
	set_pev(ent, pev_impulse, WEAPON_IMPULSE)
	set_pev(ent, pev_fuser1, get_gametime() - WP_CHARGE_MAX * WP_CHARGE_TIME) // start full
	dllfunc(DLLFunc_Spawn, ent)
	dllfunc(DLLFunc_Touch, ent, id)

	if (pev(ent, pev_owner) != id)
		engfunc(EngFunc_RemoveEntity, ent)
	else
		engclient_cmd(id, WEAPON_REFERENCE)

	return PLUGIN_HANDLED
}

public cmd_Hook(id)
{
	engclient_cmd(id, WEAPON_REFERENCE)
	return PLUGIN_HANDLED
}

// P228 is replaced by Zeus: block buying it (menu and console)
public CS_OnBuyAttempt(id, item)
{
	if (item != CSW_P228)
		return PLUGIN_CONTINUE

	client_print(id, print_center, "P228 diganti Zeus X27")
	return PLUGIN_HANDLED
}

/* ---------- Weapon hooks ---------- */

// Put Zeus into the knife slot, so buying pistols does not replace it
public Ham_ItemSlot(ent)
{
	if (!is_zeus(ent))
		return HAM_IGNORED

	SetHamReturnInteger(KNIFE_SLOT)
	return HAM_SUPERCEDE
}

public Ham_AddToPlayer_Post(ent, id)
{
	if (pev_valid(ent) != 2 || !is_user_connected(id))
		return

	new bool:zeus = is_zeus(ent)

#if !USE_CUSTOM_HUD
	if (zeus)
		return
#endif

	message_begin(MSG_ONE, g_msgWeaponList, _, id)
	write_string(zeus ? WEAPON_HOOK : WEAPON_REFERENCE)
	write_byte(9)			// ammo id (.357 SIG)
	write_byte(zeus ? WP_CHARGE_MAX : 52)
	write_byte(-1)
	write_byte(-1)
	write_byte(zeus ? 2 : 1)	// HUD slot (0 based)
	write_byte(zeus ? 2 : 3)	// position in slot
	write_byte(CSW_REFERENCE)
	write_byte(zeus ? 1 : 0)	// 1 = selectable while empty
	message_end()
}

public Ham_Deploy_Post(ent)
{
	if (!is_zeus(ent))
		return

	new id = get_owner(ent)
	if (!is_user_alive(id))
		return

	set_pev(id, pev_viewmodel2, cs_get_user_team(id) == CS_TEAM_CT ? VIEWMODEL_CT : VIEWMODEL_TR)
	set_pev(id, pev_weaponmodel2, PLAYERMODEL)
	send_weapon_anim(id, ANIM_DRAW)
	emit_sound(id, CHAN_ITEM, SND_DEPLOY, VOL_NORM, ATTN_NORM, 0, PITCH_NORM)
	update_ammo(id, ent)

	set_pdata_float(id, m_flNextAttack, 0.8, 5)
	set_pdata_float(ent, m_flTimeWeaponIdle, 1.5, 4)
}

public Ham_PostFrame(ent)
{
	if (!is_zeus(ent))
		return

	new id = get_owner(ent)
	if (is_user_alive(id))
		update_ammo(id, ent)
}

public Ham_Idle(ent)
{
	if (!is_zeus(ent))
		return HAM_IGNORED

	if (get_pdata_float(ent, m_flTimeWeaponIdle, 4) <= 0.0)
	{
		send_weapon_anim(get_owner(ent), ANIM_IDLE)
		set_pdata_float(ent, m_flTimeWeaponIdle, 20.0, 4)
	}
	return HAM_SUPERCEDE
}

// Block reload and right click
public Ham_Block(ent)
{
	return is_zeus(ent) ? HAM_SUPERCEDE : HAM_IGNORED
}

public Ham_PrimaryAttack(ent)
{
	if (!is_zeus(ent))
		return HAM_IGNORED

	new id = get_owner(ent)
	if (!is_user_alive(id))
		return HAM_SUPERCEDE

	if (get_charge(ent) < WP_CHARGE_MAX)
	{
		set_pdata_float(ent, m_flNextPrimaryAttack, 0.2, 4)
		return HAM_SUPERCEDE
	}

	set_pev(ent, pev_fuser1, get_gametime())
	update_ammo(id, ent)

	new bool:hit = fire_zeus(id, ent)

	send_weapon_anim(id, hit ? ANIM_SHOOTA : ANIM_SHOOTB)
	emit_sound(id, CHAN_WEAPON, hit ? SND_SHOOT : SND_MISS, VOL_NORM, ATTN_NORM, 0, PITCH_NORM)

	set_pdata_float(ent, m_flNextPrimaryAttack, ZEUS_DELAY, 4)
	set_pdata_float(ent, m_flNextSecondaryAttack, ZEUS_DELAY, 4)
	set_pdata_float(ent, m_flTimeWeaponIdle, ZEUS_DELAY + 1.0, 4)
	set_pdata_float(id, m_flNextAttack, ZEUS_DELAY, 5)

	return HAM_SUPERCEDE
}

bool:fire_zeus(id, ent)
{
	new Float:start[3], Float:ofs[3], Float:angle[3], Float:punch[3], Float:dir[3], Float:end[3]
	pev(id, pev_origin, start)
	pev(id, pev_view_ofs, ofs)
	xs_vec_add(start, ofs, start)

	pev(id, pev_v_angle, angle)
	pev(id, pev_punchangle, punch)
	xs_vec_add(angle, punch, angle)
	angle_vector(angle, ANGLEVECTOR_FORWARD, dir)

	xs_vec_mul_scalar(dir, ZEUS_RANGE, end)
	xs_vec_add(start, end, end)

	new tr = create_tr2()
	engfunc(EngFunc_TraceLine, start, end, DONT_IGNORE_MONSTERS, id, tr)
	new target = get_tr2(tr, TR_pHit)
	new Float:hitpos[3]
	get_tr2(tr, TR_vecEndPos, hitpos)
	free_tr2(tr)

	new bool:hit = false
	if (1 <= target <= 32 && is_user_alive(target)
	&& (cs_get_user_team(target) != cs_get_user_team(id) || get_pcvar_num(g_cvarFF)))
		hit = true

	if (!hit)
	{
		// Miss: draw only a short spark in front of the player
		xs_vec_mul_scalar(dir, ZEUS_MISS_RANGE, hitpos)
		xs_vec_add(start, hitpos, hitpos)
	}

	draw_laser(id, hitpos)

	if (hit)
	{
		// Armor must not reduce the shock damage
		new Float:armor, Float:health
		pev(target, pev_armorvalue, armor)
		set_pev(target, pev_armorvalue, 0.0)
		ExecuteHamB(Ham_TakeDamage, target, ent, id, ZEUS_DAMAGE, DMG_SHOCK)
		pev(target, pev_health, health)
		if (health > 0.0)
			set_pev(target, pev_armorvalue, armor)
	}
	return hit
}

draw_laser(id, const Float:end[3])
{
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(TE_BEAMENTPOINT)
	write_short(id | 0x1000)	// weapon attachment of the player
	engfunc(EngFunc_WriteCoord, end[0])
	engfunc(EngFunc_WriteCoord, end[1])
	engfunc(EngFunc_WriteCoord, end[2])
	write_short(g_sprLaser)
	write_byte(0)		// start frame
	write_byte(0)		// frame rate
	write_byte(1)		// life (0.1s)
	write_byte(8)		// width
	write_byte(20)		// noise, electric look
	write_byte(100)		// red
	write_byte(180)		// green
	write_byte(255)		// blue
	write_byte(220)		// brightness
	write_byte(0)		// scroll speed
	message_end()
}

/* ---------- Fakemeta ---------- */

public fw_UpdateClientData_Post(id, sendweapons, cd_handle)
{
	if (!is_user_alive(id))
		return FMRES_IGNORED

	// Stop client side P228 fire prediction
	if (!is_zeus(get_pdata_cbase(id, m_pActiveItem, 5)))
		return FMRES_IGNORED

	set_cd(cd_handle, CD_flNextAttack, get_gametime() + 0.001)
	return FMRES_HANDLED
}

// Ammo keeps recharging on the HUD even while Zeus is holstered
public fw_PlayerPreThink(id)
{
	if (!is_user_alive(id))
		return

	new ent = get_zeus(id)
	if (ent)
		update_ammo(id, ent)
}

public fw_SetModel(entity, const model[])
{
	if (!pev_valid(entity) || !equal(model, OLD_REFERENCE))
		return FMRES_IGNORED

	new classname[16]
	pev(entity, pev_classname, classname, charsmax(classname))
	if (!equal(classname, "weaponbox"))
		return FMRES_IGNORED

	new weapon = -1
	while ((weapon = engfunc(EngFunc_FindEntityByString, weapon, "classname", WEAPON_REFERENCE)) > 0)
	{
		if (pev(weapon, pev_owner) == entity && is_zeus(weapon))
		{
			engfunc(EngFunc_SetModel, entity, WORLDMODEL)
			return FMRES_SUPERCEDE
		}
	}
	return FMRES_IGNORED
}

/* ---------- Stocks ---------- */

stock send_weapon_anim(id, anim)
{
	set_pev(id, pev_weaponanim, anim)

	message_begin(MSG_ONE, SVC_WEAPONANIM, _, id)
	write_byte(anim)
	write_byte(pev(id, pev_body))
	message_end()
}

stock util_precache_model(const file[])
{
	if (!file_exists(file))
		set_fail_state("Model not found, plugin stopped")

	return precache_model(file)
}

// For files that ship with the game (may live inside pak/valve folders)
stock util_precache_model_game(const file[])
{
	return precache_model(file)
}

// Precache every sound used by model animation events (5004)
stock util_precache_sounds_from_model(const path[])
{
	new file = fopen(path, "rb")
	if (!file)
		return

	new sound[64], full[128]
	new numseq, seqindex, numevents, eventindex, event

	fseek(file, 164, SEEK_SET)
	fread(file, numseq, BLOCK_INT)
	fread(file, seqindex, BLOCK_INT)

	for (new i = 0; i < numseq; i++)
	{
		fseek(file, seqindex + 48 + 176 * i, SEEK_SET)
		fread(file, numevents, BLOCK_INT)
		fread(file, eventindex, BLOCK_INT)

		for (new k = 0; k < numevents; k++)
		{
			fseek(file, eventindex + 4 + 76 * k, SEEK_SET)
			fread(file, event, BLOCK_INT)
			fseek(file, 4, SEEK_CUR)

			if (event != 5004)
				continue

			fread_blocks(file, sound, 64, BLOCK_CHAR)
			if (!sound[0])
				continue

			strtolower(sound)
			formatex(full, charsmax(full), "sound/%s", sound)
			if (file_exists(full))
				precache_generic(full)
		}
	}
	fclose(file)
}
