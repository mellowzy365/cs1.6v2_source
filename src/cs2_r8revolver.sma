#include <amxmodx>
#include <cstrike>
#include <fakemeta>
#include <hamsandwich>

#define PLUGIN  "CS2_Revolver"
#define VERSION "1.0"
#define AUTHOR  "Mellowzy"

// ---------------- Wpndata ----------------
new const V_MODEL_CT[] = "models/cs2/v_revolver_ct.mdl"
new const V_MODEL_T[]  = "models/cs2/v_revolver_t.mdl"
new const P_MODEL[]    = "models/cs2/p_revolver.mdl"
new const W_MODEL[]    = "models/cs2/w_revolver.mdl"
new const W_OLD[]      = "models/w_deagle.mdl"
new const WPN_LIST[]   = "weapon_revolver"
new const SOUND_FIRE[] = "weapons/revolver-1.wav"

// ---------------- Weapon tune ----------------
const Float:SPEED_A     = 0.8    // left click delay (seconds)
const Float:SPEED_B     = 0.4    // right click delay (seconds)
const Float:DAMAGE_HEAD = 150.0
const Float:DAMAGE_BODY = 50.0
const Float:RELOAD_TIME = 2.5
const Float:INSPECT_TIME = 8.5   // must match the inspect animation length
const CLIP   = 8
const BPAMMO = 16

#define WEAPON_KEY      10332    // pev_impulse marker for the custom deagle
#define TASK_CHECKTEAM  10331
#define PrecacheSoundsFromModel 1

// ---------------- Offsets ----------------
const OFF_WEAPON = 4
const OFF_PLAYER = 5
#define linux_diff_weapon OFF_WEAPON
#define linux_diff_player OFF_PLAYER

const m_rgpPlayerItems_box2  = 36   // weaponbox, pistol slot
const m_rgpPlayerItems_slot0 = 367
const m_pNext                = 42
const m_pActiveItem          = 373
const m_pPlayer              = 41
const m_flNextPrimaryAttack  = 46
const m_flNextSecondaryAttack = 47
const m_flTimeWeaponIdle     = 48
const m_iClip                = 51
const m_fInReload            = 54
const m_iShotsFired          = 64
const m_LastHitGroup         = 75
const m_flNextAttack         = 83

enum
{
	TEAM_NONE = 0,
	TEAM_CT,
	TEAM_T
}

enum
{
	ANIM_IDLE = 0,
	ANIM_SHOOTA,
	ANIM_SHOOTB,
	ANIM_RELOAD,
	ANIM_DRAW,
	ANIM_INSPECT
}

new bool:g_ActiveWpn[33]
new g_Team[33]
new bool:g_Inspecting[33]
new g_Firing                // id of the player currently firing the revolver
new g_EventDeagle
new g_MsgWeaponList
new bool:g_HasHudTxt

public plugin_precache()
{
	util_precache_model(V_MODEL_CT)
	util_precache_model(V_MODEL_T)
	util_precache_model(P_MODEL)
	util_precache_model(W_MODEL)
	util_precache_sound(SOUND_FIRE)
	util_precache_model("sprites/640csws02.spr")
	util_precache_model("sprites/640csws02_s.spr")
	
#if PrecacheSoundsFromModel == 1
	util_precache_sounds_from_model(V_MODEL_CT)
	util_precache_sounds_from_model(V_MODEL_T)
#endif

	// Sprites listed in the txt must exist on both server and client
	if (file_exists("sprites/weapon_revolver.txt"))
	{
		precache_generic("sprites/weapon_revolver.txt")
		g_HasHudTxt = true
		// Precache custom sprites used by the txt here, for example:
		// precache_generic("sprites/cs2/640hud_revolver.spr")
	}

	g_EventDeagle = precache_event(1, "events/deagle.sc")
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR)
	register_message(get_user_msgid("DeathMsg"), "message_DeathMsg")

	register_clcmd("cs2_get_revolver", "give_weapon")
	register_clcmd(WPN_LIST, "weapon_hook")

	RegisterHam(Ham_Item_Deploy, "weapon_deagle", "fw_Deploy_Post", 1)
	RegisterHam(Ham_Item_Holster, "weapon_deagle", "fw_Holster_Post", 1)
	RegisterHam(Ham_Item_AddToPlayer, "weapon_deagle", "fw_AddToPlayer_Post", 1)
	RegisterHam(Ham_Item_PostFrame, "weapon_deagle", "fw_PostFrame")
	RegisterHam(Ham_Weapon_WeaponIdle, "weapon_deagle", "fw_Idle")
	RegisterHam(Ham_Weapon_Reload, "weapon_deagle", "fw_Reload")
	RegisterHam(Ham_Weapon_PrimaryAttack, "weapon_deagle", "fw_PrimaryAttack")

	// RegisterHamPlayer (AMXX 1.9+) also covers CZ bots
	RegisterHamPlayer(Ham_Spawn, "fw_Spawn_Post", 1)
	RegisterHamPlayer(Ham_Killed, "fw_Killed_Post", 1)
	RegisterHamPlayer(Ham_TakeDamage, "fw_TakeDamage")

	// Bullet decals (lost because the deagle event is blocked)
	RegisterHam(Ham_TraceAttack, "worldspawn", "fw_TraceAttack_Post", 1)
	RegisterHam(Ham_TraceAttack, "func_wall", "fw_TraceAttack_Post", 1)
	RegisterHam(Ham_TraceAttack, "func_breakable", "fw_TraceAttack_Post", 1)

	register_forward(FM_SetModel, "fw_SetModel")
	register_forward(FM_PlaybackEvent, "fw_PlaybackEvent")
	register_forward(FM_UpdateClientData, "fw_UpdateClientData_Post", 1)

	g_MsgWeaponList = get_user_msgid("WeaponList")
}

public message_DeathMsg(msg_id, msg_dest, msg_ent)
{
	static szWeapon[64]
	get_msg_arg_string(4, szWeapon, charsmax(szWeapon))

	if (!equal(szWeapon, "deagle"))
		return PLUGIN_CONTINUE

	static iKiller; iKiller = get_msg_arg_int(1)
	if (!is_user_connected(iKiller))
		return PLUGIN_CONTINUE

	if (!has_revolver(iKiller) || !g_ActiveWpn[iKiller] || get_user_weapon(iKiller) != CSW_DEAGLE)
		return PLUGIN_CONTINUE

	set_msg_arg_string(4, "revolver")
	return PLUGIN_CONTINUE
}

public client_disconnected(id)
{
	remove_task(id + TASK_CHECKTEAM)
	g_ActiveWpn[id] = false
	g_Inspecting[id] = false
	g_Team[id] = TEAM_NONE
}

// ================= Give / HUD =================
public give_weapon(id)
{
	if (!is_user_alive(id))
		return PLUGIN_CONTINUE

	new iMoney = cs_get_user_money(id)
	new iBpammo = cs_get_user_bpammo(id, CSW_DEAGLE)
	
	if(iMoney < 600)
	{
		client_print(id, print_center, "You have not enough money!")
		return PLUGIN_CONTINUE
	}else{
		cs_set_user_money(id, iMoney -= 600)
	}
	
	if (has_revolver(id))
	{
		if(iBpammo < BPAMMO)
		{
			cs_set_user_bpammo(id, CSW_DEAGLE, BPAMMO)
		}
	}

	// drop whatever is in the pistol slot
	Stock_DropSlot(id, 2)

	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "weapon_deagle"))
	if (!pev_valid(ent))
		return PLUGIN_CONTINUE

	new Float:origin[3]
	pev(id, pev_origin, origin)
	set_pev(ent, pev_origin, origin)
	set_pev(ent, pev_spawnflags, pev(ent, pev_spawnflags) | SF_NORESPAWN)
	dllfunc(DLLFunc_Spawn, ent)

	// mark before pickup so Deploy uses the custom model right away
	set_pev(ent, pev_impulse, WEAPON_KEY)
	set_pdata_int(ent, m_iClip, CLIP, OFF_WEAPON)

	new solid = pev(ent, pev_solid)
	dllfunc(DLLFunc_Touch, ent, id)

	// pickup failed, remove the entity
	if (pev(ent, pev_solid) == solid)
	{
		engfunc(EngFunc_RemoveEntity, ent)
		return PLUGIN_CONTINUE
	}

	cs_set_user_bpammo(id, CSW_DEAGLE, BPAMMO)
	engclient_cmd(id, "weapon_deagle")

	return PLUGIN_HANDLED
}

public weapon_hook(id)
{
	engclient_cmd(id, "weapon_deagle")
	return PLUGIN_HANDLED
}

// client_command runs before every register_clcmd handler, so the revolver
// gets "inspect" first no matter how plugins.ini is ordered
public client_command(id)
{
	// not holding the revolver: leave the command to other inspect plugins
	if (!g_ActiveWpn[id] || !is_user_alive(id))
		return PLUGIN_CONTINUE

	new cmd[16]
	read_argv(0, cmd, charsmax(cmd))

	if (equali(cmd, "say"))
	{
		read_argv(1, cmd, charsmax(cmd))
		if (!equali(cmd, "/inspect"))
			return PLUGIN_CONTINUE
	}
	else if (!equali(cmd, "inspect"))
		return PLUGIN_CONTINUE

	cmd_Inspect(id)
	return PLUGIN_HANDLED
}

cmd_Inspect(id)
{
	if (g_Inspecting[id])
		return

	new ent = get_pdata_cbase(id, m_pActiveItem, OFF_PLAYER)
	if (!is_revolver(ent))
		return

	// not allowed while drawing, reloading or between shots
	if (get_pdata_int(ent, m_fInReload, OFF_WEAPON)
	|| get_pdata_float(id, m_flNextAttack, OFF_PLAYER) > 0.0
	|| get_pdata_float(ent, m_flNextPrimaryAttack, OFF_WEAPON) > 0.0)
		return

	g_Inspecting[id] = true
	set_weapon_anim(id, ANIM_INSPECT)
	set_pdata_float(ent, m_flTimeWeaponIdle, INSPECT_TIME, OFF_WEAPON)
}

public fw_AddToPlayer_Post(ent, id)
{
	if (!pev_valid(ent) || !is_user_connected(id) || !g_HasHudTxt)
		return

	new bool:custom = is_revolver(ent)

	message_begin(MSG_ONE, g_MsgWeaponList, _, id)
	write_string(custom ? WPN_LIST : "weapon_deagle")
	write_byte(8)                       // ammo id (.50AE)
	write_byte(custom ? BPAMMO : 35)    // max ammo
	write_byte(-1)
	write_byte(-1)
	write_byte(1)                       // slot
	write_byte(1)                       // position in slot
	write_byte(CSW_DEAGLE)
	write_byte(0)                       // flags
	message_end()
}

// ================= Draw / Idle / Reload =================
public fw_Deploy_Post(ent)
{
	if (!is_revolver(ent))
		return

	new id = get_pdata_cbase(ent, m_pPlayer, OFF_WEAPON)
	if (!is_user_alive(id))
		return

	g_ActiveWpn[id] = true
	g_Inspecting[id] = false
	apply_models(id)
	set_weapon_anim(id, ANIM_DRAW)
	set_pdata_float(ent, m_flTimeWeaponIdle, 1.2, OFF_WEAPON)
}

public fw_Holster_Post(ent)
{
	if (!is_revolver(ent))
		return

	new id = get_pdata_cbase(ent, m_pPlayer, OFF_WEAPON)
	if (1 <= id <= 32)
	{
		g_ActiveWpn[id] = false
		g_Inspecting[id] = false
	}
}

public fw_Idle(ent)
{
	if (!is_revolver(ent))
		return HAM_IGNORED

	ExecuteHam(Ham_Weapon_ResetEmptySound, ent)

	if (get_pdata_float(ent, m_flTimeWeaponIdle, OFF_WEAPON) <= 0.0)
	{
		new id = get_pdata_cbase(ent, m_pPlayer, OFF_WEAPON)
		g_Inspecting[id] = false
		set_weapon_anim(id, ANIM_IDLE)
		set_pdata_float(ent, m_flTimeWeaponIdle, 20.0, OFF_WEAPON)
	}

	return HAM_SUPERCEDE
}

public fw_Reload(ent)
{
	if (!is_revolver(ent))
		return HAM_IGNORED

	new id = get_pdata_cbase(ent, m_pPlayer, OFF_WEAPON)

	if (get_pdata_int(ent, m_fInReload, OFF_WEAPON)
	|| get_pdata_int(ent, m_iClip, OFF_WEAPON) >= CLIP
	|| cs_get_user_bpammo(id, CSW_DEAGLE) <= 0)
	{
		cancel_inspect(id, ent)
		return HAM_SUPERCEDE
	}

	g_Inspecting[id] = false

	set_pdata_int(ent, m_fInReload, 1, OFF_WEAPON)
	set_pdata_float(id, m_flNextAttack, RELOAD_TIME, OFF_PLAYER)
	set_pdata_float(ent, m_flTimeWeaponIdle, RELOAD_TIME, OFF_WEAPON)
	set_weapon_anim(id, ANIM_RELOAD)

	return HAM_SUPERCEDE
}

// Runs again once m_flNextAttack expires = reload finished
public fw_PostFrame(ent)
{
	if (!is_revolver(ent))
		return HAM_IGNORED

	new id = get_pdata_cbase(ent, m_pPlayer, OFF_WEAPON)
	new bpammo = cs_get_user_bpammo(id, CSW_DEAGLE)

	if (get_pdata_int(ent, m_fInReload, OFF_WEAPON))
	{
		new clip = get_pdata_int(ent, m_iClip, OFF_WEAPON)
		new amount = min(CLIP - clip, bpammo)

		set_pdata_int(ent, m_iClip, clip + amount, OFF_WEAPON)
		set_pdata_int(ent, m_fInReload, 0, OFF_WEAPON)
		bpammo -= amount
		cs_set_user_bpammo(id, CSW_DEAGLE, bpammo)
	}

	// cap backpack ammo (e.g. after buying ammo)
	if (bpammo > BPAMMO)
		cs_set_user_bpammo(id, CSW_DEAGLE, BPAMMO)

	// deagle has no native secondary fire, so read right click here
	new buttons = pev(id, pev_button)

	if ((buttons & IN_ATTACK2) && get_pdata_float(ent, m_flNextSecondaryAttack, OFF_WEAPON) <= 0.0)
	{
		fire_revolver(ent, ANIM_SHOOTB, SPEED_B)

		// stop the game from handling this click again
		set_pev(id, pev_button, buttons & ~IN_ATTACK2)
	}

	return HAM_IGNORED
}

// ================= Attack =================
public fw_PrimaryAttack(ent)
{
	if (!is_revolver(ent))
		return HAM_IGNORED

	fire_revolver(ent, ANIM_SHOOTA, SPEED_A)
	return HAM_SUPERCEDE
}

fire_revolver(ent, anim, Float:delay)
{
	new id = get_pdata_cbase(ent, m_pPlayer, OFF_WEAPON)
	new clip = get_pdata_int(ent, m_iClip, OFF_WEAPON)

	// reset so the button can be held down
	set_pdata_int(ent, m_iShotsFired, 0, OFF_WEAPON)

	g_Firing = id
	ExecuteHam(Ham_Weapon_PrimaryAttack, ent)   // ammo is consumed here
	g_Firing = 0

	if (clip <= 0)
	{
		cancel_inspect(id, ent)
		set_pdata_float(ent, m_flNextPrimaryAttack, 0.2, OFF_WEAPON)
		set_pdata_float(ent, m_flNextSecondaryAttack, 0.2, OFF_WEAPON)
		return
	}

	set_pdata_float(ent, m_flNextPrimaryAttack, delay, OFF_WEAPON)
	set_pdata_float(ent, m_flNextSecondaryAttack, delay, OFF_WEAPON)
	set_pdata_float(ent, m_flTimeWeaponIdle, delay + 0.5, OFF_WEAPON)

	g_Inspecting[id] = false
	// last bullet uses the empty shoot animation
	set_weapon_anim(id, anim)
	emit_sound(id, CHAN_WEAPON, SOUND_FIRE, VOL_NORM, ATTN_NORM, 0, PITCH_NORM)
	set_pev(id, pev_effects, pev(id, pev_effects) | EF_MUZZLEFLASH)
}

public fw_PlaybackEvent(flags, invoker, eventid)
{
	if (eventid == g_EventDeagle && g_Firing && invoker == g_Firing)
		return FMRES_SUPERCEDE

	return FMRES_IGNORED
}

// Disable client prediction so the original deagle animations do not clash
public fw_UpdateClientData_Post(id, sendweapons, cd_handle)
{
	if (!g_ActiveWpn[id] || !is_user_alive(id))
		return FMRES_IGNORED

	set_cd(cd_handle, CD_flNextAttack, get_gametime() + 0.001)
	return FMRES_HANDLED
}

public fw_TraceAttack_Post(victim, attacker, Float:damage, Float:dir[3], tr, bits)
{
	if (!g_Firing || attacker != g_Firing)
		return

	new Float:end[3]
	get_tr2(tr, TR_vecEndPos, end)

	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(TE_GUNSHOTDECAL)
	engfunc(EngFunc_WriteCoord, end[0])
	engfunc(EngFunc_WriteCoord, end[1])
	engfunc(EngFunc_WriteCoord, end[2])
	write_short(victim)
	write_byte(engfunc(EngFunc_DecalIndex, "{shot1"))
	message_end()
}

// ================= Damage =================
public fw_TakeDamage(victim, inflictor, attacker, Float:damage, bits)
{
	if (inflictor != attacker || !(1 <= attacker <= 32) || !(bits & DMG_BULLET))
		return HAM_IGNORED

	if (!g_ActiveWpn[attacker])
		return HAM_IGNORED

	new hitgroup = get_pdata_int(victim, m_LastHitGroup, OFF_PLAYER)
	SetHamParamFloat(4, hitgroup == HIT_HEAD ? DAMAGE_HEAD : DAMAGE_BODY)

	return HAM_HANDLED
}

// ================= World model =================
public fw_SetModel(ent, const model[])
{
	if (!pev_valid(ent) || !equal(model, W_OLD))
		return FMRES_IGNORED

	new classname[32]
	pev(ent, pev_classname, classname, charsmax(classname))
	if (!equal(classname, "weaponbox"))
		return FMRES_IGNORED

	new weapon = get_pdata_cbase(ent, m_rgpPlayerItems_box2, OFF_WEAPON)
	if (!pev_valid(weapon) || !is_revolver(weapon))
		return FMRES_IGNORED

	engfunc(EngFunc_SetModel, ent, W_MODEL)
	return FMRES_SUPERCEDE
}

// ================= Spawn / Team =================
public fw_Spawn_Post(id)
{
	if (!is_user_alive(id))
		return

	remove_task(id + TASK_CHECKTEAM)
	set_task(0.1, "task_checkteam", id + TASK_CHECKTEAM)
}

public fw_Killed_Post(id)
{
	remove_task(id + TASK_CHECKTEAM)
	g_ActiveWpn[id] = false
	g_Inspecting[id] = false
}

public task_checkteam(id)
{
	id -= TASK_CHECKTEAM

	if (!is_user_alive(id))
		return

	switch (cs_get_user_team(id))
	{
		case CS_TEAM_CT: g_Team[id] = TEAM_CT
		case CS_TEAM_T:  g_Team[id] = TEAM_T
		default:         g_Team[id] = TEAM_NONE
	}

	// refresh the view model if the revolver is out
	if (g_ActiveWpn[id])
		apply_models(id)
}

// ================= Stocks =================
apply_models(id)
{
	set_pev(id, pev_viewmodel2, g_Team[id] == TEAM_CT ? V_MODEL_CT : V_MODEL_T)
	set_pev(id, pev_weaponmodel2, P_MODEL)
}

cancel_inspect(id, ent)
{
	if (!g_Inspecting[id])
		return

	g_Inspecting[id] = false
	set_weapon_anim(id, ANIM_IDLE)
	set_pdata_float(ent, m_flTimeWeaponIdle, 20.0, OFF_WEAPON)
}

set_weapon_anim(id, anim)
{
	set_pev(id, pev_weaponanim, anim)

	message_begin(MSG_ONE, SVC_WEAPONANIM, _, id)
	write_byte(anim)
	write_byte(pev(id, pev_body))
	message_end()
}

bool:is_revolver(ent)
{
	return pev_valid(ent) && pev(ent, pev_impulse) == WEAPON_KEY
}

bool:has_revolver(id)
{
	new ent = -1
	while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", "weapon_deagle")) > 0)
	{
		if (pev(ent, pev_owner) == id && is_revolver(ent))
			return true
	}
	return false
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
	if (file_exists(fmt("sound/%s", szFileName)))
	{
		return engfunc(EngFunc_PrecacheSound, szFileName)
	}

	set_fail_state("Sound <%s> not found. The plugin has been stopped.", szFileName)
	return 0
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

stock Stock_DropSlot(iPlayer, Slot)
{
	new item = get_pdata_cbase(iPlayer, m_rgpPlayerItems_slot0 + Slot, linux_diff_player)
	while(pev_valid(item))
	{
		static classname[24]
		pev(item, pev_classname, classname, charsmax(classname))

		new next = get_pdata_cbase(item, m_pNext, linux_diff_weapon)

		engclient_cmd(iPlayer, "drop", classname)
		item = next
	}
}
