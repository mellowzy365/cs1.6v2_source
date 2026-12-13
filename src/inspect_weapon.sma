#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>

#define PLUGIN  "Weapon Inspect"
#define VERSION "1.0.0"
#define AUTHOR  "Mellowzy"

/* ======================================================================
 *  WEAPON INSPECT (CS2 style)
 *
 *  Typing "inspect" in the console (or pressing a bound key) plays an
 *  inspect animation on the weapon the player is holding.
 *
 *  IMPORTANT: stock CS 1.6 view models do NOT contain an inspect sequence.
 *  Your custom v_*.mdl must have one; this plugin only tells the client
 *  which sequence number to play. Open the model in Half-Life Model Viewer
 *  to see the sequence numbers (they start at 0).
 *
 *  The animation of every weapon is set in:
 *      addons/amxmodx/configs/inspect_weapon.ini
 *  Format (one weapon per line, the sound is optional):
 *      "weapon_classname"  sequence  duration_in_seconds  "sound/path.wav"
 *  Example:
 *      "weapon_ak47"  9  4.5  "weapons/inspect_ak47.wav"
 *
 *  USP and M4A1 can have a silencer. Add a second line with the suffix "_silenced"
 *  for the animation to use while the silencer is attached:
 *      "weapon_usp"            9  3.5      (silencer off)
 *      "weapon_usp_silenced"   10 3.5      (silencer on)
 *  If the "_silenced" line is missing, the normal line is used for both states.
 *
 *  CVARs:
 *      inspect_enabled 1     - master switch
 *      inspect_bind ""       - key to bind automatically on join (e.g. "f"), empty = do not bind
 *      inspect_notify 1      - tell the player when a weapon has no inspect animation
 * ====================================================================== */

#define CONFIG_FILE			"inspect_weapon.ini"
#define MAX_ENTRIES			40			// maximum number of weapons in the config
#define DEFAULT_DURATION	3.0			// used when the config has no valid duration

#define MSG_WEAPONANIM		35			// SVC_WEAPONANIM: tells the client to play a view model sequence

// Memory offsets (CS 1.6). The second number is the extra offset for linux.
#define XO_PLAYER				5
#define XO_WEAPON				4
#define OFFSET_ACTIVE_ITEM		373		// CBasePlayer::m_pActiveItem
#define OFFSET_PLAYER_NEXT_ATK	83		// CBasePlayer::m_flNextAttack
#define OFFSET_NEXT_PRIMARY		46		// CBasePlayerWeapon::m_flNextPrimaryAttack
#define OFFSET_IDLE				48		// CBasePlayerWeapon::m_flTimeWeaponIdle
#define OFFSET_IN_RELOAD		54		// CBasePlayerWeapon::m_fInReload
#define OFFSET_WEAPON_STATE		74		// CBasePlayerWeapon::m_iWeaponState (silencer, burst mode...)

// Bits of m_iWeaponState
#define WPNSTATE_USP_SILENCED	(1<<0)
#define WPNSTATE_M4A1_SILENCED	(1<<2)

// Every weapon entity, used to cancel the inspect when the player does something else
new const g_szWeapons[][] =
{
	"weapon_p228", "weapon_scout", "weapon_hegrenade", "weapon_xm1014", "weapon_c4",
	"weapon_mac10", "weapon_aug", "weapon_smokegrenade", "weapon_elite", "weapon_fiveseven",
	"weapon_ump45", "weapon_sg550", "weapon_galil", "weapon_famas", "weapon_usp",
	"weapon_glock18", "weapon_awp", "weapon_mp5navy", "weapon_m249", "weapon_m3",
	"weapon_m4a1", "weapon_tmp", "weapon_g3sg1", "weapon_flashbang", "weapon_deagle",
	"weapon_sg552", "weapon_ak47", "weapon_knife", "weapon_p90"
}

// Config data, one slot per weapon
new g_iEntryCount
new g_szClass[MAX_ENTRIES][24]			// weapon classname
new g_iSeq[MAX_ENTRIES]					// view model sequence to play
new Float:g_flDur[MAX_ENTRIES]			// how long the animation lasts
new g_szSound[MAX_ENTRIES][64]			// optional sound ("" = none)

// Per-player state
new g_iInspectEnt[33]					// weapon entity that is being inspected
new Float:g_flInspectEnd[33]			// game time when the inspect animation ends (0 = not inspecting)

// CVAR pointers
new g_cvEnabled, g_cvBind, g_cvNotify

public plugin_precache()
{
	// Loaded here because custom sounds can only be precached at this stage
	Config_Load()
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR)
	
	g_cvEnabled = register_cvar("inspect_enabled", "1")
	g_cvBind = register_cvar("inspect_bind", "")
	g_cvNotify = register_cvar("inspect_notify", "1")
	
	register_clcmd("inspect", "cmd_Inspect")
	register_clcmd("say /inspect", "cmd_Inspect")
	
	// Anything that plays another view model animation ends the inspect
	for(new i = 0; i < sizeof g_szWeapons; i++)
	{
		RegisterHam(Ham_Item_Deploy, g_szWeapons[i], "fw_CancelInspect_Post", 1)
		RegisterHam(Ham_Weapon_Reload, g_szWeapons[i], "fw_CancelInspect_Post", 1)
		RegisterHam(Ham_Weapon_PrimaryAttack, g_szWeapons[i], "fw_CancelInspect_Post", 1)
		RegisterHam(Ham_Weapon_SecondaryAttack, g_szWeapons[i], "fw_CancelInspect_Post", 1)
	}
	
	RegisterHam(Ham_Spawn, "player", "fw_PlayerReset_Post", 1)
	RegisterHam(Ham_Killed, "player", "fw_PlayerReset_Post", 1)
}

public client_putinserver(id)
{
	g_iInspectEnt[id] = 0
	g_flInspectEnd[id] = 0.0
	
	// Optional automatic key bind
	new szKey[16]
	get_pcvar_string(g_cvBind, szKey, charsmax(szKey))
	if(szKey[0])
		client_cmd(id, "bind %s inspect", szKey)
}

public client_disconnected(id)
{
	g_iInspectEnt[id] = 0
	g_flInspectEnd[id] = 0.0
}

/* ======================================================================
 *  CONFIG
 * ====================================================================== */

// Reads inspect_weapon.ini. If it does not exist, a commented template is created.
stock Config_Load()
{
	new szPath[128]
	get_localinfo("amxx_configsdir", szPath, charsmax(szPath))
	format(szPath, charsmax(szPath), "%s/%s", szPath, CONFIG_FILE)
	
	if(!file_exists(szPath))
		Config_WriteTemplate(szPath)
	
	new iFile = fopen(szPath, "rt")
	if(!iFile) return
	
	new szLine[192], szClass[24], szSeq[8], szDur[16], szSound[64]
	new Float:flDur
	
	while(!feof(iFile))
	{
		fgets(iFile, szLine, charsmax(szLine))
		trim(szLine)
		
		// Skip empty lines and comments
		if(!szLine[0] || szLine[0] == ';' || (szLine[0] == '/' && szLine[1] == '/'))
			continue
		
		szSound[0] = 0
		
		// Needs at least the classname and the sequence number
		if(parse(szLine, szClass, charsmax(szClass), szSeq, charsmax(szSeq), szDur, charsmax(szDur), szSound, charsmax(szSound)) < 2)
			continue
		
		if(g_iEntryCount >= MAX_ENTRIES)
			break
		
		flDur = floatstr(szDur)
		if(flDur <= 0.0) flDur = DEFAULT_DURATION
		
		copy(g_szClass[g_iEntryCount], charsmax(g_szClass[]), szClass)
		g_iSeq[g_iEntryCount] = str_to_num(szSeq)
		g_flDur[g_iEntryCount] = flDur
		copy(g_szSound[g_iEntryCount], charsmax(g_szSound[]), szSound)
		
		if(szSound[0])
			precache_sound(szSound)
		
		g_iEntryCount++
	}
	
	fclose(iFile)
}

// Creates a template with every weapon commented out, ready to be filled in
stock Config_WriteTemplate(const szPath[])
{
	write_file(szPath, "; Weapon Inspect config", -1)
	write_file(szPath, "; Format:  ^"weapon_classname^"  sequence  duration_seconds  ^"optional/sound.wav^"", -1)
	write_file(szPath, "; sequence = number of the inspect animation inside the weapon's v_ model (starts at 0)", -1)
	write_file(szPath, "; duration = how long the animation lasts, the idle animation returns after that", -1)
	write_file(szPath, "; Remove the ';' in front of a line once your model has the animation.", -1)
	write_file(szPath, "", -1)
	
	new szLine[96]
	for(new i = 0; i < sizeof g_szWeapons; i++)
	{
		formatex(szLine, charsmax(szLine), ";^"%s^"  9  4.0", g_szWeapons[i])
		write_file(szPath, szLine, -1)
	}
	
	// Silenced variants
	write_file(szPath, ";^"weapon_usp_silenced^"  10  4.0", -1)
	write_file(szPath, ";^"weapon_m4a1_silenced^"  10  4.0", -1)
}

// Returns the config slot of a weapon classname, or -1 if it is not configured
stock Config_Find(const szClass[])
{
	for(new i = 0; i < g_iEntryCount; i++)
	{
		if(equal(g_szClass[i], szClass))
			return i
	}
	return -1
}

/* ======================================================================
 *  INSPECT
 * ====================================================================== */

public cmd_Inspect(id)
{
	if(!get_pcvar_num(g_cvEnabled) || !is_user_alive(id))
		return PLUGIN_HANDLED
	
	new iWeapon = get_pdata_cbase(id, OFFSET_ACTIVE_ITEM, XO_PLAYER)
	if(iWeapon <= 0 || !pev_valid(iWeapon))
		return PLUGIN_HANDLED
	
	// Not while scoped in
	new Float:flFov
	pev(id, pev_fov, flFov)
	if(flFov > 0.0 && flFov < 89.0)
		return PLUGIN_HANDLED
	
	// Not while reloading, firing or drawing the weapon (those timers count down to 0)
	if(get_pdata_int(iWeapon, OFFSET_IN_RELOAD, XO_WEAPON))
		return PLUGIN_HANDLED
	if(get_pdata_float(iWeapon, OFFSET_NEXT_PRIMARY, XO_WEAPON) > 0.0)
		return PLUGIN_HANDLED
	if(get_pdata_float(id, OFFSET_PLAYER_NEXT_ATK, XO_PLAYER) > 0.0)
		return PLUGIN_HANDLED
	
	// Already inspecting this weapon: do not restart the animation
	if(g_iInspectEnt[id] == iWeapon && g_flInspectEnd[id] > get_gametime())
		return PLUGIN_HANDLED
	
	new szClass[24]
	pev(iWeapon, pev_classname, szClass, charsmax(szClass))
	
	// A USP / M4A1 with its silencer on looks for its own "_silenced" entry first
	new iState = get_pdata_int(iWeapon, OFFSET_WEAPON_STATE, XO_WEAPON)
	new iEntry = -1
	
	if((equal(szClass, "weapon_usp") && (iState & WPNSTATE_USP_SILENCED))
	|| (equal(szClass, "weapon_m4a1") && (iState & WPNSTATE_M4A1_SILENCED)))
	{
		add(szClass, charsmax(szClass), "_silenced")
		iEntry = Config_Find(szClass)
		
		// No dedicated entry: fall back to the normal one
		pev(iWeapon, pev_classname, szClass, charsmax(szClass))
	}
	
	if(iEntry == -1)
		iEntry = Config_Find(szClass)
	
	if(iEntry == -1)
	{
		if(get_pcvar_num(g_cvNotify))
			client_print(id, print_center, "No inspect animation for this weapon")
		
		return PLUGIN_HANDLED
	}
	
	Inspect_Play(id, iWeapon, iEntry)
	
	return PLUGIN_HANDLED
}

// Plays the configured sequence on the player's view model
stock Inspect_Play(id, iWeapon, iEntry)
{
	new iSeq = g_iSeq[iEntry]
	new Float:flDur = g_flDur[iEntry]
	
	// Tell the client to play the sequence (body 0)
	set_pev(id, pev_weaponanim, iSeq)
	message_begin(MSG_ONE, MSG_WEAPONANIM, _, id)
	write_byte(iSeq)
	write_byte(0)
	message_end()
	
	// Push back the weapon's own idle animation so it does not cut the inspect short
	set_pdata_float(iWeapon, OFFSET_IDLE, flDur, XO_WEAPON)
	
	if(g_szSound[iEntry][0])
		emit_sound(id, CHAN_ITEM, g_szSound[iEntry], VOL_NORM, ATTN_NORM, 0, PITCH_NORM)
	
	g_iInspectEnt[id] = iWeapon
	g_flInspectEnd[id] = get_gametime() + flDur
}

// Weapon deployed / reloaded / fired: the inspect is over
public fw_CancelInspect_Post(ent)
{
	if(!pev_valid(ent))
		return HAM_IGNORED
	
	new id = pev(ent, pev_owner)
	if(id >= 1 && id <= 32)
		g_flInspectEnd[id] = 0.0
	
	return HAM_IGNORED
}

// Player spawned or died
public fw_PlayerReset_Post(id)
{
	if(id >= 1 && id <= 32)
	{
		g_iInspectEnt[id] = 0
		g_flInspectEnd[id] = 0.0
	}
	
	return HAM_IGNORED
}
