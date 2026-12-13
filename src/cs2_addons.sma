#include <amxmodx>
#include <engine>
#include <fakemeta>
#include <fakemeta_util>
#include <hamsandwich>
#include <xs>

#define PLUGIN  "CS2 Addons"
#define VERSION "2.4.1"
#define AUTHOR  "Mellowzy"

/* ======================================================================
 *  MARKING (mouse3 ping)
 * ====================================================================== */

#define MARK_SPR		"sprites/cs2/marking.spr"
#define MARK_SND		"sfx/marking.wav"

#define MARK_CLS		"cs2_mark"
#define MARK_KEY		10112		// pev_impulse tag used to recognise our marking entities
#define MARK_SCALE		0.1375		// sprite is 128x256, this keeps the old on-screen size
#define MARK_OFFSET		18.0		// units to push the sprite out of the surface (prevents wall clipping)
#define MARK_DUR		2.0			// seconds the marking stays (blinking) before it fades out
#define MARK_BLINK_PERIOD	0.7			// seconds for one slow blink cycle
#define MARK_ALPHA_MIN		200.0		// dimmest point of the blink (255 = fully bright)
#define MAX_ENTITIES		2048		// size of the entity lookup table (engine limit is lower)

/* ======================================================================
 *  CS2-STYLE SMOKE
 *
 *  The default smoke effect is replaced by a cloud of alpha sprites
 *  ("puffs") placed on a jittered lattice, so the density is even.
 *
 *  Holes are NOT stored per puff. Instead there is a small global list of
 *  "holes" (a capsule for a bullet tunnel, a sphere for an explosion).
 *  Every puff looks at the active holes and fades toward the alpha that
 *  its distance to them allows. Each hole opens fast, stays open for a
 *  moment, then shrinks back to nothing, so it closes from the edges
 *  inward like in CS2.
 * ====================================================================== */

#define SMOKE_SPR			"sprites/gas_puff_01.spr"	// stock sprite, no extra download needed
#define SMOKE_EVENT			"events/createsmoke.sc"		// client event the game uses for smoke grenades
#define SMOKE_CLS			"cs2_smoke"
#define SMOKE_KEY			10113		// pev_impulse tag used to recognise our puff entities

// Cloud shape / lifetime
#define SMOKE_DURATION		18.0		// seconds the smoke lasts
#define SMOKE_RADIUS		125.0		// cloud radius in units
#define SMOKE_Z_SCALE		0.8			// cloud height compared to its width
#define SMOKE_CENTER_Z		40.0		// cloud centre is raised this much above the grenade
#define SMOKE_SPACING		50.0		// distance between neighbouring puffs (about 0.6x the puff diameter)
#define SMOKE_JITTER		0.3			// random offset of each puff, as a fraction of the spacing
#define SMOKE_MAX_PUFFS		176			// hard cap of puff entities on the whole server (edict safety)
#define SMOKE_SPAWN_SPREAD	0.3			// puffs appear at random times within this many seconds (expanding look)

// Puff appearance (smaller puffs = neater holes, tune together with SMOKE_SPACING)
#define SMOKE_ALPHA_MIN		235.0		// each puff picks a random max alpha between these two values (255 = solid)
#define SMOKE_ALPHA_MAX		255.0
#define SMOKE_SCALE_MIN		0.9			// random sprite scale range
#define SMOKE_SCALE_MAX		2.5

// Fade speeds, in alpha units per think
#define SMOKE_THINK			0.03		// puff think interval
#define SMOKE_FADE_IN		100.0		// how fast a puff becomes visible again after a hole closes (about 0.08s)
#define SMOKE_FADE_HOLE		255.0		// how fast a puff vanishes when a hole reaches it (instant, one think)
#define SMOKE_FADE_END		30.0		// fade-out speed when the smoke expires (about 0.25s)

// Hole list
#define MAX_HOLES			24			// when full, the oldest hole is replaced
#define HOLE_NONE			0
#define HOLE_BULLET			1			// capsule along the bullet path
#define HOLE_EXPLOSION		2			// sphere around the blast

// Bullet tunnel: opens, stays, then shrinks. Total life = OPEN + HOLD + CLOSE
#define BULLET_RADIUS		28.0		// tunnel radius in units
#define BULLET_SOFT			14.0		// width of the soft edge (puffs fade gradually inside this band)
#define BULLET_OPEN			0.03		// seconds to reach full radius
#define BULLET_HOLD			0.15		// seconds at full radius
#define BULLET_CLOSE		0.35		// seconds to shrink back to zero
#define BULLET_RANGE		4096.0		// max trace distance for the bullet path

// Explosion (HE / C4) hole
#define HE_RADIUS			230.0		// sphere radius in units
#define HE_SOFT				40.0
#define HE_OPEN				0.08		// the blast sphere expands quickly instead of appearing instantly
#define HE_HOLD				1.2
#define HE_CLOSE			1.2

// Misc
#define PUFF_EF_NODRAW		128			// EF_NODRAW: hidden puffs are not sent to clients

/* ======================================================================
 *  TRACERS (all guns) and GRENADE TRAILS
 * ====================================================================== */

#define BEAM_SPR			"sprites/laserbeam.spr"	// stock sprite, no extra download needed

// Bullet tracer: translucent yellow
#define TRACER_MAX_PER_SHOT	4			// shotguns fire many pellets, only this many get a beam
#define TRACER_LIFE			1			// trail life in 0.1s units (streak length = TRACER_SPEED x this)
#define TRACER_WIDTH		1			// trail width in 0.1 unit steps
#define TRACER_R			255
#define TRACER_G			220
#define TRACER_B			60
#define TRACER_BRIGHT		140			// lower = more transparent
#define TRACER_OFS_FWD		24.0		// the beam starts near the muzzle instead of the eyes
#define TRACER_OFS_RIGHT	6.0
#define TRACER_OFS_UP		-5.0
#define TRACER_MIN_LENGTH	40.0		// shots that stop closer than this get no tracer
#define TRACER_SPEED		9999.0		// speed of the tracer entity in units/second
#define TRACER_CLS			"cs2_tracer"
#define TRACER_KEY			10114		// pev_impulse tag used to recognise tracer entities

// Grenade trail: translucent white (HE, flashbang, smoke)
#define GTRAIL_LIFE			6			// trail life in 0.1s units
#define GTRAIL_WIDTH		8
#define GTRAIL_BRIGHT		120
#define TASK_GTRAIL			7700		// task id offset, entity index is added to it


// Every weapon that shoots bullets (knife and grenades are excluded on purpose)
new const g_szWeapons[][] =
{
	"weapon_p228", "weapon_scout", "weapon_xm1014", "weapon_mac10", "weapon_aug",
	"weapon_elite", "weapon_fiveseven", "weapon_ump45", "weapon_sg550", "weapon_galil",
	"weapon_famas", "weapon_usp", "weapon_glock18", "weapon_awp", "weapon_mp5navy",
	"weapon_m249", "weapon_m3", "weapon_m4a1", "weapon_tmp", "weapon_g3sg1",
	"weapon_deagle", "weapon_sg552", "weapon_ak47", "weapon_p90"
}

new g_Puffs[SMOKE_MAX_PUFFS]			// entity index of every active puff (0 = free slot)
new g_EventSmoke						// precached index of the default smoke event
new Float:g_LastSmokeOrg[3]				// used to ignore duplicate smoke events of the same grenade
new Float:g_LastSmokeTime

// Marking: each player owns at most one marking, only visible to their own team
new g_iMarkOwner[MAX_ENTITIES]			// owner of a marking entity (0 = this entity is not a marking)
new g_iMarkTeam[MAX_ENTITIES]			// team the marking belongs to (fixed at creation, 1 = T, 2 = CT)
new g_iMark[33]							// the marking entity each player currently has (0 = none)

// C4 auto-crouch
new bool:g_bC4Duck[33]					// crouch is currently being forced for this player
new bool:g_bC4DuckCmd[33]				// we sent "+duck" to this client and still owe it a "-duck"

// Tracers
new g_sprBeam							// precached beam sprite
new g_hTraceForward						// handle of the temporary FM_TraceLine forward (0 = not registered)
new g_iShooter							// player whose gun is firing right now (0 = nobody)
new g_iTracerCount						// tracers already drawn for the current shot

// Active holes
new g_HoleType[MAX_HOLES]				// HOLE_NONE = free slot
new Float:g_HoleA[MAX_HOLES][3]			// capsule start (explosion: the centre)
new Float:g_HoleB[MAX_HOLES][3]			// capsule end   (explosion: same as the centre)
new Float:g_HoleStart[MAX_HOLES]		// game time when the hole was created
new bool:g_HoleVis[MAX_HOLES][SMOKE_MAX_PUFFS]	// explosion only: which puffs the blast can "see" (not behind walls)

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR)
	
	// One FM_Think hook dispatches thinking for all our custom entities
	register_forward(FM_Think, "fw_Entity_Think")
	
	// Marking
	register_clcmd("marking", "cmd_Marking")
	
	// Decides, per player, whether a marking entity is sent to them (team-only visibility)
	register_forward(FM_AddToFullPack, "fw_AddToFullPack")
	
	// Smoke: replace the default smoke effect and listen for explosions / new rounds
	register_forward(FM_PlaybackEvent, "fw_PlaybackEvent")
	register_message(SVC_TEMPENTITY, "msg_TempEntity")
	register_event("HLTV", "ev_NewRound", "a", "1=0", "2=0")
	
	// Grenade trails: catch grenades the moment they are thrown
	register_forward(FM_SetModel, "fw_SetModel")
	
	// Misc: auto-crouch while planting with the C4 (works for players and bots)
	register_forward(FM_CmdStart, "fw_CmdStart")
	
	// Hook every gun so we know when a bullet was fired
	for(new i = 0; i < sizeof g_szWeapons; i++)
	{
		RegisterHam(Ham_Weapon_PrimaryAttack, g_szWeapons[i], "fw_Weapon_Attack_Pre", 0)
		RegisterHam(Ham_Weapon_PrimaryAttack, g_szWeapons[i], "fw_Weapon_Attack_Post", 1)
	}
}

public client_putinserver(id)
{
	g_bC4Duck[id] = false
	g_bC4DuckCmd[id] = false
	
	client_cmd(id, "bind mouse3 marking")
}

public client_disconnect(id)
{
	g_bC4Duck[id] = false
	g_bC4DuckCmd[id] = false
	
	// A leaving player takes their marking with them
	if(g_iMark[id] && pev_valid(g_iMark[id]) && g_iMarkOwner[g_iMark[id]] == id)
		Mark_Remove(g_iMark[id])
	
	g_iMark[id] = 0
}

public plugin_precache()
{
	precache_sound(MARK_SND)
	precache_model(MARK_SPR)
	
	precache_model(SMOKE_SPR)
	
	g_sprBeam = precache_model(BEAM_SPR)
	
	// Events can only be precached here; we need the index to recognise the default smoke
	g_EventSmoke = engfunc(EngFunc_PrecacheEvent, 1, SMOKE_EVENT)
}

/* ======================================================================
 *  MARKING
 * ====================================================================== */

public cmd_Marking(id)
{
	// Only living players on a real team can mark (a dead player would reveal positions)
	new iTeam = get_user_team(id)
	if(!is_user_alive(id) || (iTeam != 1 && iTeam != 2))
		return
	
	// One marking per player: remove their previous one
	if(g_iMark[id] && pev_valid(g_iMark[id]) && g_iMarkOwner[g_iMark[id]] == id)
		Mark_Remove(g_iMark[id])
	
	new Float:vStart[3], Float:vEnd[3], Float:vAngle[3], Float:vFwd[3]
	new Float:vHit[3], Float:vNormal[3], Float:fFrac
	
	// Trace start = player's eyes
	pev(id, pev_origin, vStart)
	pev(id, pev_view_ofs, vEnd)
	xs_vec_add(vStart, vEnd, vStart)
	
	// Trace direction = where the player is looking
	pev(id, pev_v_angle, vAngle)
	engfunc(EngFunc_MakeVectors, vAngle)
	global_get(glb_v_forward, vFwd)
	
	xs_vec_mul_scalar(vFwd, 9999.0, vFwd)
	xs_vec_add(vStart, vFwd, vEnd)
	
	engfunc(EngFunc_TraceLine, vStart, vEnd, IGNORE_MONSTERS, id, 0)
	get_tr2(0, TR_flFraction, fFrac)
	if(fFrac >= 1.0) return		// nothing was hit, do not create a stray entity
	
	get_tr2(0, TR_vecEndPos, vHit)
	get_tr2(0, TR_vecPlaneNormal, vNormal)
	
	// Push the sprite out of the surface along its normal so it does not clip into walls
	xs_vec_mul_scalar(vNormal, MARK_OFFSET, vNormal)
	xs_vec_add(vHit, vNormal, vHit)
	
	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
	
	if(!pev_valid(ent)) return
	
	set_pev(ent, pev_owner, id)
	engfunc(EngFunc_SetOrigin, ent, vHit)
	
	// Remember who owns this entity, fw_AddToFullPack uses it to hide it from the enemy team
	g_iMarkOwner[ent] = id
	g_iMarkTeam[ent] = iTeam
	g_iMark[id] = ent
	
	engfunc(EngFunc_SetModel, ent, MARK_SPR)
	set_pev(ent, pev_classname, MARK_CLS)
	set_pev(ent, pev_impulse, MARK_KEY)
	set_pev(ent, pev_scale, MARK_SCALE)
	
	set_pev(ent, pev_movetype, MOVETYPE_NONE)
	set_pev(ent, pev_solid, SOLID_NOT)
	set_pev(ent, pev_rendermode, kRenderTransAdd)	// additive: black pixels are transparent
	set_pev(ent, pev_renderamt, 255.0)
	set_pev(ent, pev_frame, 0)
	set_pev(ent, pev_framerate, 5.0)
	
	// fuser1 = time when the fade-out begins, fuser2 = creation time (drives the blink)
	set_pev(ent, pev_fuser1, get_gametime() + MARK_DUR)
	set_pev(ent, pev_fuser2, get_gametime())
	
	// Only the owner and their teammates hear the marking sound
	Mark_PlaySound(iTeam)
	
	set_pev(ent, pev_nextthink, get_gametime() + 0.04)
}

public Entity_Mark_Think(ent)
{
	if(!pev_valid(ent)) return
	
	new Float:flNow = get_gametime()
	new Float:flDur; pev(ent, pev_fuser1, flDur)
	new Float:fRenderamt
	
	if(flNow >= flDur)
	{
		pev(ent, pev_renderamt, fRenderamt)
		if(fRenderamt <= 0.0)
		{
			// Fully faded, remove the entity
			Mark_Remove(ent)
			return
		}
		
		// Fade out
		fRenderamt -= 20.0
		
		set_pev(ent, pev_renderamt, fRenderamt)
	}
	else
	{
		// Slow blink while the marking is alive: brightness follows a cosine wave,
		// starting fully bright and dipping down to MARK_ALPHA_MIN
		new Float:flStart; pev(ent, pev_fuser2, flStart)
		new Float:flPhase = (flNow - flStart) * 6.2831853 / MARK_BLINK_PERIOD
		
		fRenderamt = MARK_ALPHA_MIN + (255.0 - MARK_ALPHA_MIN) * (0.5 + 0.5 * floatcos(flPhase, radian))
		set_pev(ent, pev_renderamt, fRenderamt)
	}
	
	set_pev(ent, pev_nextthink, flNow + 0.04)
}

// Called by the engine for every entity it is about to send to every player.
// A marking is only sent to its owner and to players of the team it was created for.
public fw_AddToFullPack(es_handle, e, ent, host, hostflags, player, pSet)
{
	// Fast path: almost every entity is not a marking
	if(ent < 1 || ent >= MAX_ENTITIES || !g_iMarkOwner[ent])
		return FMRES_IGNORED
	
	// Stale bookkeeping (entity slot was freed and reused by something else): forget it
	if(pev(ent, pev_impulse) != MARK_KEY)
	{
		g_iMarkOwner[ent] = 0
		g_iMarkTeam[ent] = 0
		return FMRES_IGNORED
	}
	
	// The owner always sees it; non-player receivers (e.g. HLTV) are left alone
	if(host == g_iMarkOwner[ent] || host < 1 || host > 32)
		return FMRES_IGNORED
	
	// Teammates (same team as the marking) see it, everybody else does not
	if(is_user_connected(host) && get_user_team(host) == g_iMarkTeam[ent])
		return FMRES_IGNORED
	
	forward_return(FMV_CELL, 0)
	return FMRES_SUPERCEDE
}

// Deletes a marking and clears its bookkeeping
stock Mark_Remove(ent)
{
	if(ent < 1 || ent >= MAX_ENTITIES) return
	
	new iOwner = g_iMarkOwner[ent]
	if(iOwner >= 1 && iOwner <= 32 && g_iMark[iOwner] == ent)
		g_iMark[iOwner] = 0
	
	g_iMarkOwner[ent] = 0
	g_iMarkTeam[ent] = 0
	
	set_pev(ent, pev_flags, FL_KILLME)
}

// Plays the marking sound to every connected player of the given team (including the owner)
stock Mark_PlaySound(iTeam)
{
	for(new i = 1; i <= 32; i++)
	{
		if(is_user_connected(i) && get_user_team(i) == iTeam)
			client_cmd(i, "spk ^"%s^"", MARK_SND)
	}
}

/* ======================================================================
 *  SMOKE: creation
 * ====================================================================== */

// Called every time the engine plays a client event. We catch the smoke grenade event,
// cancel it (so the default smoke never shows) and build our own cloud instead.
public fw_PlaybackEvent(flags, invoker, eventindex, Float:delay, Float:origin[3], Float:angles[3], Float:fparam1, Float:fparam2, iparam1, iparam2, bparam1, bparam2)
{
	if(!g_EventSmoke || eventindex != g_EventSmoke)
		return FMRES_IGNORED
	
	// The same grenade can fire the event more than once: ignore duplicates at the same spot
	new Float:flNow = get_gametime()
	if(flNow - g_LastSmokeTime < 1.0 && get_distance_f(origin, g_LastSmokeOrg) < 16.0)
		return FMRES_SUPERCEDE
	
	g_LastSmokeTime = flNow
	xs_vec_copy(origin, g_LastSmokeOrg)
	
	Smoke_Create(origin)
	
	return FMRES_SUPERCEDE
}

// Builds one smoke cloud: puffs sit on a jittered 3D lattice clipped to a flattened sphere,
// which gives an even density (no clumps, no gaps) and therefore cleaner holes.
stock Smoke_Create(const Float:vOrigin[3])
{
	new Float:vCenter[3], Float:vOff[3], Float:vEnd[3], Float:vNormal[3]
	new Float:flNow = get_gametime()
	new Float:flFrac, Float:flLenSq, iSlot
	
	new iSteps  = floatround(SMOKE_RADIUS / SMOKE_SPACING, floatround_floor)
	new iStepsZ = floatround((SMOKE_RADIUS * SMOKE_Z_SCALE) / SMOKE_SPACING, floatround_floor)
	
	xs_vec_copy(vOrigin, vCenter)
	vCenter[2] += SMOKE_CENTER_Z
	
	for(new ix = -iSteps; ix <= iSteps; ix++)
	{
		for(new iy = -iSteps; iy <= iSteps; iy++)
		{
			for(new iz = -iStepsZ; iz <= iStepsZ; iz++)
			{
				// Lattice position plus a random offset
				vOff[0] = float(ix) * SMOKE_SPACING + random_float(-1.0, 1.0) * SMOKE_SPACING * SMOKE_JITTER
				vOff[1] = float(iy) * SMOKE_SPACING + random_float(-1.0, 1.0) * SMOKE_SPACING * SMOKE_JITTER
				vOff[2] = float(iz) * SMOKE_SPACING + random_float(-1.0, 1.0) * SMOKE_SPACING * SMOKE_JITTER
				
				// Skip points outside the flattened sphere
				flLenSq = (vOff[0] / SMOKE_RADIUS) * (vOff[0] / SMOKE_RADIUS)
				flLenSq += (vOff[1] / SMOKE_RADIUS) * (vOff[1] / SMOKE_RADIUS)
				flLenSq += (vOff[2] / (SMOKE_RADIUS * SMOKE_Z_SCALE)) * (vOff[2] / (SMOKE_RADIUS * SMOKE_Z_SCALE))
				if(flLenSq > 1.0) continue
				
				iSlot = Puff_FindFreeSlot()
				if(iSlot == -1) return		// global puff cap reached
				
				xs_vec_add(vCenter, vOff, vEnd)
				
				// Keep puffs inside the map: if a wall/floor is in the way, stop just before it
				engfunc(EngFunc_TraceLine, vCenter, vEnd, IGNORE_MONSTERS, 0, 0)
				get_tr2(0, TR_flFraction, flFrac)
				if(flFrac < 1.0)
				{
					get_tr2(0, TR_vecEndPos, vEnd)
					get_tr2(0, TR_vecPlaneNormal, vNormal)
					xs_vec_mul_scalar(vNormal, 10.0, vNormal)
					xs_vec_add(vEnd, vNormal, vEnd)
				}
				
				// Puff stays hidden for a random time, so the cloud grows gradually
				Puff_Create(iSlot, vEnd, flNow + random_float(0.0, SMOKE_SPAWN_SPREAD), flNow + SMOKE_DURATION)
			}
		}
	}
}

// Creates a single smoke puff and stores it in the given slot
stock Puff_Create(iSlot, const Float:vPos[3], Float:flSpawnTime, Float:flSmokeEnd)
{
	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
	if(!pev_valid(ent)) return 0
	
	new Float:vColor[3] = {190.0, 190.0, 190.0}
	
	set_pev(ent, pev_classname, SMOKE_CLS)
	set_pev(ent, pev_impulse, SMOKE_KEY)
	
	engfunc(EngFunc_SetModel, ent, SMOKE_SPR)
	engfunc(EngFunc_SetOrigin, ent, vPos)
	
	set_pev(ent, pev_movetype, MOVETYPE_NONE)
	set_pev(ent, pev_solid, SOLID_NOT)
	
	set_pev(ent, pev_rendermode, kRenderTransAlpha)
	set_pev(ent, pev_rendercolor, vColor)
	set_pev(ent, pev_renderamt, 0.0)
	set_pev(ent, pev_scale, random_float(SMOKE_SCALE_MIN, SMOKE_SCALE_MAX))
	set_pev(ent, pev_frame, 0.0)
	set_pev(ent, pev_effects, PUFF_EF_NODRAW)		// invisible until it starts fading in
	
	// Per-puff data stored in free pev fields
	set_pev(ent, pev_iuser1, iSlot)					// slot index in g_Puffs
	set_pev(ent, pev_fuser1, flSmokeEnd)			// time when the whole smoke expires
	set_pev(ent, pev_fuser2, flSpawnTime)			// puff stays hidden until this time
	set_pev(ent, pev_fuser3, random_float(SMOKE_ALPHA_MIN, SMOKE_ALPHA_MAX))	// max alpha when no hole is nearby
	
	g_Puffs[iSlot] = ent
	
	set_pev(ent, pev_nextthink, get_gametime() + SMOKE_THINK)
	
	return ent
}

/* ======================================================================
 *  SMOKE: per-puff logic
 * ====================================================================== */

// Runs every SMOKE_THINK seconds for each puff: works out the alpha it should have
// (taking all holes into account) and moves toward it.
public Smoke_Puff_Think(ent)
{
	if(!pev_valid(ent)) return
	
	new Float:flNow = get_gametime()
	new Float:flSmokeEnd, Float:flSpawnTime, Float:flMaxAlpha, Float:flAlpha, Float:flTarget
	new Float:vPos[3]
	
	pev(ent, pev_fuser1, flSmokeEnd)
	pev(ent, pev_fuser2, flSpawnTime)
	pev(ent, pev_fuser3, flMaxAlpha)
	pev(ent, pev_renderamt, flAlpha)
	
	if(flNow >= flSmokeEnd)
	{
		// Smoke expired: fade out slowly, then delete the puff
		flAlpha -= SMOKE_FADE_END
		if(flAlpha <= 0.0)
		{
			Puff_Remove(ent)
			return
		}
	}
	else if(flNow >= flSpawnTime)
	{
		// Alpha this puff is allowed to have right now (0 inside a hole, max outside)
		pev(ent, pev_origin, vPos)
		flTarget = flMaxAlpha * Smoke_VisibilityAt(pev(ent, pev_iuser1), vPos, flNow)
		
		if(flAlpha > flTarget)
		{
			// Hole reached the puff: vanish quickly
			flAlpha -= SMOKE_FADE_HOLE
			if(flAlpha < flTarget) flAlpha = flTarget
		}
		else if(flAlpha < flTarget)
		{
			// Hole moved away / closed: become visible again
			flAlpha += SMOKE_FADE_IN
			if(flAlpha > flTarget) flAlpha = flTarget
		}
	}
	
	set_pev(ent, pev_renderamt, flAlpha)
	
	// Hide fully transparent puffs so they are not sent to clients (saves bandwidth and entity slots)
	new iEffects = pev(ent, pev_effects)
	if(flAlpha <= 0.0)
		iEffects |= PUFF_EF_NODRAW
	else
		iEffects &= ~PUFF_EF_NODRAW
	set_pev(ent, pev_effects, iEffects)
	
	set_pev(ent, pev_nextthink, flNow + SMOKE_THINK)
}

// Frees the slot and deletes the puff entity
stock Puff_Remove(ent)
{
	new iSlot = pev(ent, pev_iuser1)
	if(iSlot >= 0 && iSlot < SMOKE_MAX_PUFFS && g_Puffs[iSlot] == ent)
		g_Puffs[iSlot] = 0
	
	set_pev(ent, pev_flags, FL_KILLME)
}

// A slot is valid only if it holds a live entity that is really one of our puffs
stock bool:Puff_IsValid(ent)
{
	return (ent > 0 && pev_valid(ent) && pev(ent, pev_impulse) == SMOKE_KEY)
}

// Returns the index of a free (or stale) slot, or -1 if all slots are in use
stock Puff_FindFreeSlot()
{
	for(new i = 0; i < SMOKE_MAX_PUFFS; i++)
	{
		if(!Puff_IsValid(g_Puffs[i]))
		{
			g_Puffs[i] = 0
			return i
		}
	}
	return -1
}

// Removes every puff and hole (used on a new round, like CS2 clears smoke between rounds)
stock Smoke_ClearAll()
{
	for(new i = 0; i < SMOKE_MAX_PUFFS; i++)
	{
		if(Puff_IsValid(g_Puffs[i]))
			set_pev(g_Puffs[i], pev_flags, FL_KILLME)
		
		g_Puffs[i] = 0
	}
	
	for(new h = 0; h < MAX_HOLES; h++)
		g_HoleType[h] = HOLE_NONE
}

public ev_NewRound()
{
	Smoke_ClearAll()
}

/* ======================================================================
 *  SMOKE: hole system
 * ====================================================================== */

// Returns a free hole slot, or the oldest hole if the list is full
stock Hole_Alloc()
{
	new iOldest = 0
	
	for(new h = 0; h < MAX_HOLES; h++)
	{
		if(g_HoleType[h] == HOLE_NONE)
			return h
		
		if(g_HoleStart[h] < g_HoleStart[iOldest])
			iOldest = h
	}
	return iOldest
}

// Current radius of a hole: grows during OPEN, stays during HOLD, shrinks during CLOSE.
// Returns -1.0 when the hole has ended.
stock Float:Hole_GetRadius(h, Float:flNow)
{
	new Float:flMaxR, Float:flOpen, Float:flHold, Float:flClose
	new Float:t = flNow - g_HoleStart[h]
	
	if(g_HoleType[h] == HOLE_BULLET)
	{
		flMaxR = BULLET_RADIUS
		flOpen = BULLET_OPEN
		flHold = BULLET_HOLD
		flClose = BULLET_CLOSE
	}
	else
	{
		flMaxR = HE_RADIUS
		flOpen = HE_OPEN
		flHold = HE_HOLD
		flClose = HE_CLOSE
	}
	
	if(t < 0.0) return 0.0
	
	if(t < flOpen)
		return flMaxR * (t / flOpen)
	t -= flOpen
	
	if(t < flHold)
		return flMaxR
	t -= flHold
	
	if(t < flClose)
		return flMaxR * (1.0 - t / flClose)
	
	return -1.0
}

// Width of the soft edge around a hole
stock Float:Hole_GetSoft(h)
{
	if(g_HoleType[h] == HOLE_BULLET)
		return BULLET_SOFT
	
	return HE_SOFT
}

// Returns 0.0 .. 1.0: how visible a puff at vPos may be.
// 0.0 = completely inside a hole, 1.0 = no hole nearby, in between = soft edge.
stock Float:Smoke_VisibilityAt(iSlot, const Float:vPos[3], Float:flNow)
{
	new Float:flResult = 1.0
	new Float:flRadius, Float:flSoft, Float:flLimit, Float:flDist2, Float:f
	
	for(new h = 0; h < MAX_HOLES; h++)
	{
		if(g_HoleType[h] == HOLE_NONE) continue
		
		flRadius = Hole_GetRadius(h, flNow)
		if(flRadius < 0.0)
		{
			// Hole finished, free its slot
			g_HoleType[h] = HOLE_NONE
			continue
		}
		
		// An explosion does not affect puffs that are behind a wall
		if(g_HoleType[h] == HOLE_EXPLOSION && !g_HoleVis[h][iSlot]) continue
		
		flSoft = Hole_GetSoft(h)
		flLimit = flRadius + flSoft
		
		// Cheap early-out using squared distance
		flDist2 = Dist2_PointToSegment(vPos, g_HoleA[h], g_HoleB[h])
		if(flDist2 >= flLimit * flLimit) continue
		
		// 0.0 inside the hole, 1.0 outside the soft edge, smooth in between
		f = (floatsqroot(flDist2) - flRadius) / flSoft
		if(f < 0.0) f = 0.0
		f = f * f * (3.0 - 2.0 * f)		// smoothstep
		
		if(f < flResult) flResult = f
	}
	
	return flResult
}

// Squared distance between a point and the line segment A-B
stock Float:Dist2_PointToSegment(const Float:vP[3], const Float:vA[3], const Float:vB[3])
{
	new Float:vAB[3], Float:vAP[3], Float:vClosest[3]
	new Float:flLenSq, Float:t
	
	xs_vec_sub(vB, vA, vAB)
	xs_vec_sub(vP, vA, vAP)
	
	flLenSq = vAB[0] * vAB[0] + vAB[1] * vAB[1] + vAB[2] * vAB[2]
	
	t = 0.0
	if(flLenSq > 0.0)
		t = (vAP[0] * vAB[0] + vAP[1] * vAB[1] + vAP[2] * vAB[2]) / flLenSq
	
	// Clamp to the segment
	if(t < 0.0) t = 0.0
	if(t > 1.0) t = 1.0
	
	xs_vec_mul_scalar(vAB, t, vClosest)
	xs_vec_add(vA, vClosest, vClosest)
	
	vClosest[0] -= vP[0]
	vClosest[1] -= vP[1]
	vClosest[2] -= vP[2]
	
	return vClosest[0] * vClosest[0] + vClosest[1] * vClosest[1] + vClosest[2] * vClosest[2]
}

/* ======================================================================
 *  WEAPON FIRE: tracers + smoke bullet tunnels
 *
 *  While a gun is firing, every engine trace made by the shooter is one of
 *  its real bullets (spread and wall penetration included). We listen to
 *  those traces to draw tracers and to cut tunnels in smoke.
 * ====================================================================== */

// Called right before a gun fires: start listening to the shooter's traces
public fw_Weapon_Attack_Pre(ent)
{
	new id = pev(ent, pev_owner)
	if(id < 1 || id > 32 || !is_user_alive(id))
		return HAM_IGNORED
	
	// Safety net: drop a forward left behind by an attack that never reached its post hook
	if(g_hTraceForward)
		unregister_forward(FM_TraceLine, g_hTraceForward, 1)
	
	g_iShooter = id
	g_iTracerCount = 0
	g_hTraceForward = register_forward(FM_TraceLine, "fw_TraceLine_Post", 1)
	
	return HAM_IGNORED
}

// Called right after the gun fired: stop listening (keeps the cost of the hook to a minimum)
public fw_Weapon_Attack_Post(ent)
{
	if(g_hTraceForward)
	{
		unregister_forward(FM_TraceLine, g_hTraceForward, 1)
		g_hTraceForward = 0
	}
	
	g_iShooter = 0
	
	return HAM_IGNORED
}

// One bullet trace. Never call a trace from in here, it would trigger this hook again.
public fw_TraceLine_Post(const Float:vStart[3], const Float:vEnd[3], noMonsters, pentToSkip, ptr)
{
	if(!g_iShooter || pentToSkip != g_iShooter)
		return FMRES_IGNORED
	
	new Float:vHit[3]
	get_tr2(ptr, TR_vecEndPos, vHit)
	
	Smoke_AddBulletHole(vStart, vHit)
	Tracer_Draw(vStart, vHit)
	
	return FMRES_IGNORED
}

// Spawns a tiny invisible entity at the muzzle that flies to the impact point.
// A TE_BEAMFOLLOW trail is attached to it, so the player sees a short yellow streak
// travelling along the bullet path (a real tracer) instead of a static laser line.
stock Tracer_Draw(const Float:vStart[3], const Float:vHit[3])
{
	if(g_iTracerCount >= TRACER_MAX_PER_SHOT) return
	
	new Float:vAngle[3], Float:vFwd[3], Float:vRight[3], Float:vUp[3], Float:vFrom[3]
	new Float:vDir[3], Float:vVel[3], Float:flDist
	
	pev(g_iShooter, pev_v_angle, vAngle)
	engfunc(EngFunc_MakeVectors, vAngle)
	global_get(glb_v_forward, vFwd)
	global_get(glb_v_right, vRight)
	global_get(glb_v_up, vUp)
	
	// Move the start from the eyes to roughly where the muzzle is
	xs_vec_add_scaled(vStart, vFwd, TRACER_OFS_FWD, vFrom)
	xs_vec_add_scaled(vFrom, vRight, TRACER_OFS_RIGHT, vFrom)
	xs_vec_add_scaled(vFrom, vUp, TRACER_OFS_UP, vFrom)
	
	// Too short to look like a tracer
	flDist = get_distance_f(vFrom, vHit)
	if(flDist < TRACER_MIN_LENGTH) return
	
	// Velocity toward the impact point
	xs_vec_sub(vHit, vFrom, vDir)
	xs_vec_normalize(vDir, vDir)
	xs_vec_mul_scalar(vDir, TRACER_SPEED, vVel)
	
	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
	if(!pev_valid(ent)) return
	
	g_iTracerCount++
	
	set_pev(ent, pev_classname, TRACER_CLS)
	set_pev(ent, pev_impulse, TRACER_KEY)
	
	// The entity needs a model to be sent to clients; it is made practically invisible
	engfunc(EngFunc_SetModel, ent, BEAM_SPR)
	engfunc(EngFunc_SetOrigin, ent, vFrom)
	
	set_pev(ent, pev_movetype, MOVETYPE_NOCLIP)
	set_pev(ent, pev_solid, SOLID_NOT)
	set_pev(ent, pev_rendermode, kRenderTransAdd)
	set_pev(ent, pev_renderamt, 1.0)
	set_pev(ent, pev_scale, 0.01)
	set_pev(ent, pev_velocity, vVel)
	
	// Remove the entity when it reaches the impact point
	set_pev(ent, pev_nextthink, get_gametime() + flDist / TRACER_SPEED)
	
	// Attach the trail (only players that can see the muzzle receive it)
	engfunc(EngFunc_MessageBegin, MSG_PVS, SVC_TEMPENTITY, vFrom, 0)
	write_byte(TE_BEAMFOLLOW)
	write_short(ent)
	write_short(g_sprBeam)
	write_byte(TRACER_LIFE)
	write_byte(TRACER_WIDTH)
	write_byte(TRACER_R)
	write_byte(TRACER_G)
	write_byte(TRACER_B)
	write_byte(TRACER_BRIGHT)
	message_end()
}

// The tracer reached the impact point: delete it (its trail fades out by itself)
public Tracer_Think(ent)
{
	if(!pev_valid(ent)) return
	
	set_pev(ent, pev_flags, FL_KILLME)
}

// Adds a tunnel-shaped hole along a bullet path, but only if the path goes through smoke
stock Smoke_AddBulletHole(const Float:vStart[3], const Float:vEnd[3])
{
	new Float:vPos[3]
	new Float:flLimit = BULLET_RADIUS + BULLET_SOFT + 10.0
	new ent, h
	new bool:bThroughSmoke = false
	
	// Do nothing if the bullet does not pass near any puff (keeps the hole list free for real hits)
	for(new i = 0; i < SMOKE_MAX_PUFFS; i++)
	{
		ent = g_Puffs[i]
		if(!Puff_IsValid(ent)) continue
		
		pev(ent, pev_origin, vPos)
		
		if(Dist2_PointToSegment(vPos, vStart, vEnd) <= flLimit * flLimit)
		{
			bThroughSmoke = true
			break
		}
	}
	
	if(!bThroughSmoke) return
	
	h = Hole_Alloc()
	g_HoleType[h] = HOLE_BULLET
	g_HoleStart[h] = get_gametime()
	xs_vec_copy(vStart, g_HoleA[h])
	xs_vec_copy(vEnd, g_HoleB[h])
}

/* ======================================================================
 *  SMOKE: explosion holes
 * ====================================================================== */

// HE grenades (and C4) announce their blast with a TE_EXPLOSION temp entity message
public msg_TempEntity(msg_id, msg_dest, msg_entity)
{
	if(get_msg_arg_int(1) != TE_EXPLOSION)
		return PLUGIN_CONTINUE
	
	new Float:vOrigin[3]
	vOrigin[0] = get_msg_arg_float(2)
	vOrigin[1] = get_msg_arg_float(3)
	vOrigin[2] = get_msg_arg_float(4)
	
	Smoke_ExplosionHole(vOrigin)
	
	return PLUGIN_CONTINUE
}

// Adds a spherical hole at the blast. Puffs behind walls are marked as unaffected.
stock Smoke_ExplosionHole(const Float:vOrigin[3])
{
	new Float:vPos[3], Float:flFrac
	new bool:bVis[SMOKE_MAX_PUFFS]
	new bool:bAny = false
	new ent, h
	new Float:flLimit = HE_RADIUS + HE_SOFT
	
	for(new i = 0; i < SMOKE_MAX_PUFFS; i++)
	{
		bVis[i] = false
		
		ent = g_Puffs[i]
		if(!Puff_IsValid(ent)) continue
		
		pev(ent, pev_origin, vPos)
		if(get_distance_f(vPos, vOrigin) > flLimit) continue
		
		// Is there a clear line between the blast and this puff?
		engfunc(EngFunc_TraceLine, vOrigin, vPos, IGNORE_MONSTERS, 0, 0)
		get_tr2(0, TR_flFraction, flFrac)
		if(flFrac < 0.98) continue
		
		bVis[i] = true
		bAny = true
	}
	
	if(!bAny) return	// the blast is not near any smoke
	
	h = Hole_Alloc()
	g_HoleType[h] = HOLE_EXPLOSION
	g_HoleStart[h] = get_gametime()
	xs_vec_copy(vOrigin, g_HoleA[h])
	xs_vec_copy(vOrigin, g_HoleB[h])
	
	for(new i = 0; i < SMOKE_MAX_PUFFS; i++)
		g_HoleVis[h][i] = bVis[i]
}

/* ======================================================================
 *  GRENADE TRAILS
 * ====================================================================== */

// A grenade is being given its world model: this happens when it is thrown
public fw_SetModel(ent, const szModel[])
{
	if(!pev_valid(ent)) return FMRES_IGNORED
	
	if(!equal(szModel, "models/w_hegrenade.mdl") && !equal(szModel, "models/w_flashbang.mdl") && !equal(szModel, "models/w_smokegrenade.mdl"))
		return FMRES_IGNORED
	
	// The classname may not be set yet, so check it a moment later
	set_task(0.05, "task_GrenadeTrail", ent + TASK_GTRAIL)
	
	return FMRES_IGNORED
}

// Attaches a white translucent trail that follows the thrown grenade
public task_GrenadeTrail(iTaskId)
{
	new ent = iTaskId - TASK_GTRAIL
	if(!pev_valid(ent)) return
	
	// Dropped grenades (weaponbox) use the same model, only thrown ones are "grenade"
	new szClass[16]
	pev(ent, pev_classname, szClass, charsmax(szClass))
	if(!equal(szClass, "grenade")) return
	
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(TE_BEAMFOLLOW)
	write_short(ent)
	write_short(g_sprBeam)
	write_byte(GTRAIL_LIFE)
	write_byte(GTRAIL_WIDTH)
	write_byte(255)				// white
	write_byte(255)
	write_byte(255)
	write_byte(GTRAIL_BRIGHT)
	message_end()
}

/* ======================================================================
 *  MISC: C4 AUTO-CROUCH
 *
 *  While a player or bot holds the C4 and keeps the fire button pressed,
 *  crouch is forced. As soon as the fire button is released (or the C4 is
 *  put away, or the player dies) the forced crouch stops and they stand up.
 *
 *  Bots: the crouch button is forced in their command (server side only).
 *  Humans: the client predicts its own movement and would override a
 *  server-only crouch, so "+duck" / "-duck" is also sent to their console.
 * ====================================================================== */

public fw_CmdStart(id, uc_handle, seed)
{
	if(id < 1 || id > 32)
		return FMRES_IGNORED
	
	new iButtons = get_uc(uc_handle, UC_Buttons)
	
	// Fast path: nothing pressed and nothing to release
	if(!(iButtons & IN_ATTACK) && !g_bC4Duck[id])
		return FMRES_IGNORED
	
	if((iButtons & IN_ATTACK) && is_user_alive(id) && get_user_weapon(id) == CSW_C4)
	{
		// Holding the C4 with fire pressed: keep crouching
		set_uc(uc_handle, UC_Buttons, iButtons | IN_DUCK)
		
		if(!g_bC4Duck[id])
		{
			g_bC4Duck[id] = true
			
			// Humans: make the client crouch too (skip if they already hold crouch themselves)
			if(!is_user_bot(id) && !(iButtons & IN_DUCK))
			{
				g_bC4DuckCmd[id] = true
				client_cmd(id, "+duck")
			}
		}
	}
	else if(g_bC4Duck[id])
	{
		// Fire released, C4 put away or player died: stand up again
		g_bC4Duck[id] = false
		
		if(g_bC4DuckCmd[id])
		{
			g_bC4DuckCmd[id] = false
			client_cmd(id, "-duck")
		}
	}
	
	return FMRES_IGNORED
}

/* ======================================================================
 *  SHARED
 * ====================================================================== */

// Dispatches think calls to the right handler using the pev_impulse tag
public fw_Entity_Think(ent)
{
	if(!pev_valid(ent))
		return FMRES_IGNORED
	
	switch(pev(ent, pev_impulse))
	{
		case MARK_KEY: Entity_Mark_Think(ent)
		case SMOKE_KEY: Smoke_Puff_Think(ent)
		case TRACER_KEY: Tracer_Think(ent)
	}
	
	return FMRES_IGNORED
}

// Marks the first entity of the given class for removal
stock remove_ent_class(const szClas[])
{
	new ent = find_ent_by_class(-1, szClas)
	if(!pev_valid(ent)) return
	
	set_pev(ent, pev_flags, FL_KILLME)
}
