/*
 * PLUGIN  : CS2 Grenade Physics
 * VERSION : 1.0
 * AUTHOR  : Mellowzy
 * AMXX    : 1.8.3
 *
 * Fitur:
 *  - Semua granat (HE, Flashbang, Smoke) berputar (tumbling) selama di udara.
 *  - Granat yang mengenai pemain (musuh / teman / diri sendiri) memberi damage
 *    kecil sesuai kecepatan granat, lalu memantul balik seperti di CS2.
 *
 * Modules yang dibutuhkan: fakemeta, hamsandwich
 *
 * Semua pengaturan ada di bagian #define di bawah (tanpa cvar).
 */

#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>

#define PLUGIN  "CS2 Grenade Physics"
#define VERSION "1.0"
#define AUTHOR  "Mellowzy"

/* ===================== PENGATURAN ===================== */
#define SPIN_SPEED      800.0   // Kecepatan putar maksimum granat (derajat/detik)
#define MIN_SPEED       120.0   // Kecepatan minimum granat agar bisa memberi damage
#define DMG_SCALE       0.03    // Damage = kecepatan granat * nilai ini
#define DMG_MINIMUM     5.0     // Damage minimum
#define DMG_MAXIMUM     25.0    // Damage maksimum
#define TEAM_DAMAGE     1       // 1 = teman satu tim juga kena damage, 0 = tidak
#define SELF_DAMAGE     1       // 1 = pelempar juga bisa kena granatnya sendiri, 0 = tidak
#define SELF_DELAY      0.5     // Jeda (detik) setelah lempar sebelum bisa kena diri sendiri
#define BOUNCE_POWER    0.35    // Kekuatan pantulan setelah kena pemain
#define HIT_COOLDOWN    0.4     // Jeda antar hit untuk 1 granat (detik)
/* ====================================================== */

#if !defined DMG_CLUB
	#define DMG_CLUB (1<<7)
#endif

#define MAX_ENTS   2048
#define TASK_SPIN  5000

new const g_szHitSounds[][] =
{
	"player/bhit_flesh-1.wav",
	"player/bhit_flesh-2.wav",
	"player/bhit_flesh-3.wav"
}

new Float:g_fSpin[MAX_ENTS][3]
new Float:g_fBorn[MAX_ENTS]
new Float:g_fNextHit[MAX_ENTS]

new g_iBounceEnt
new Float:g_fHitVel[3]

new g_iMaxPlayers
new g_pFriendlyFire

public plugin_precache()
{
	for(new i = 0; i < sizeof g_szHitSounds; i++)
		precache_sound(g_szHitSounds[i])
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR)

	g_pFriendlyFire = get_cvar_pointer("mp_friendlyfire")
	g_iMaxPlayers   = get_maxplayers()

	register_forward(FM_SetModel, "fw_SetModel_Post", 1)
	register_forward(FM_Touch,    "fw_Touch")
	register_forward(FM_Touch,    "fw_Touch_Post", 1)
}

/* ------------------------------------------------------------------ */
/*  Saat granat dibuat -> mulai efek berputar                          */
/* ------------------------------------------------------------------ */
public fw_SetModel_Post(ent, const model[])
{
	if(!pev_valid(ent) || ent >= MAX_ENTS)
		return FMRES_IGNORED

	static szClass[16]
	pev(ent, pev_classname, szClass, charsmax(szClass))

	if(!equal(szClass, "grenade"))
		return FMRES_IGNORED

	if(contain(model, "w_hegrenade") == -1
	&& contain(model, "w_flashbang") == -1
	&& contain(model, "w_smokegrenade") == -1)
		return FMRES_IGNORED

	g_fBorn[ent]    = get_gametime()
	g_fNextHit[ent] = 0.0
	g_iBounceEnt    = 0

	RandomizeSpin(ent)
	set_pev(ent, pev_avelocity, g_fSpin[ent])

	remove_task(ent + TASK_SPIN)
	set_task(0.1, "task_Spin", ent + TASK_SPIN, _, _, "b")

	return FMRES_IGNORED
}

RandomizeSpin(ent)
{
	g_fSpin[ent][0] = -random_float(SPIN_SPEED * 0.6, SPIN_SPEED)
	g_fSpin[ent][1] =  random_float(-SPIN_SPEED * 0.3, SPIN_SPEED * 0.3)
	g_fSpin[ent][2] =  random_float(-SPIN_SPEED * 0.3, SPIN_SPEED * 0.3)
}

/* Jaga granat tetap berputar selama masih di udara */
public task_Spin(taskid)
{
	new ent = taskid - TASK_SPIN

	if(!pev_valid(ent))
	{
		remove_task(taskid)
		return
	}

	static szClass[16]
	pev(ent, pev_classname, szClass, charsmax(szClass))

	if(!equal(szClass, "grenade"))
	{
		remove_task(taskid)
		return
	}

	// Kalau sudah di tanah, biarkan engine yang menghentikan putaran
	if(pev(ent, pev_flags) & FL_ONGROUND)
		return

	set_pev(ent, pev_avelocity, g_fSpin[ent])
}

/* ------------------------------------------------------------------ */
/*  Granat menyentuh pemain -> damage                                  */
/* ------------------------------------------------------------------ */
public fw_Touch(ent, ptd)
{
	if(ptd < 1 || ptd > g_iMaxPlayers)
		return FMRES_IGNORED

	if(!is_user_alive(ptd))
		return FMRES_IGNORED

	if(ent <= g_iMaxPlayers || ent >= MAX_ENTS || !pev_valid(ent))
		return FMRES_IGNORED

	if(g_fBorn[ent] == 0.0)
		return FMRES_IGNORED

	static szClass[16]
	pev(ent, pev_classname, szClass, charsmax(szClass))

	if(!equal(szClass, "grenade"))
		return FMRES_IGNORED

	new Float:fNow = get_gametime()
	if(fNow < g_fNextHit[ent])
		return FMRES_IGNORED

	new attacker = pev(ent, pev_owner)
	if(attacker < 1 || attacker > g_iMaxPlayers || !is_user_connected(attacker))
		return FMRES_IGNORED

	new bool:bSelf = (attacker == ptd)
	new bool:bTeam = (!bSelf && get_user_team(attacker) == get_user_team(ptd))

	if(bSelf)
	{
		if(!SELF_DAMAGE)
			return FMRES_IGNORED

		if(fNow - g_fBorn[ent] < SELF_DELAY)
			return FMRES_IGNORED
	}

	if(bTeam && !TEAM_DAMAGE)
		return FMRES_IGNORED

	new Float:vVel[3]
	pev(ent, pev_velocity, vVel)

	new Float:fSpeed = vector_length(vVel)
	if(fSpeed < MIN_SPEED)
		return FMRES_IGNORED

	// Hitung damage berdasarkan kecepatan granat
	new Float:fDamage = fSpeed * DMG_SCALE

	if(fDamage < DMG_MINIMUM) fDamage = DMG_MINIMUM
	if(fDamage > DMG_MAXIMUM) fDamage = DMG_MAXIMUM

	// Paksa friendly fire sementara agar damage ke teman tetap masuk
	new bool:bForceFF = false
	if(bTeam && g_pFriendlyFire && !get_pcvar_num(g_pFriendlyFire))
	{
		bForceFF = true
		set_pcvar_num(g_pFriendlyFire, 1)
	}

	ExecuteHamB(Ham_TakeDamage, ptd, ent, attacker, fDamage, DMG_CLUB)

	if(bForceFF)
		set_pcvar_num(g_pFriendlyFire, 0)

	g_fNextHit[ent] = fNow + HIT_COOLDOWN

	// Simpan data untuk efek pantulan di post-hook
	g_iBounceEnt = ent
	g_fHitVel[0] = vVel[0]
	g_fHitVel[1] = vVel[1]
	g_fHitVel[2] = vVel[2]

	emit_sound(ptd, CHAN_BODY, g_szHitSounds[random(sizeof g_szHitSounds)], VOL_NORM, ATTN_NORM, 0, PITCH_NORM)

	return FMRES_IGNORED
}

/* Pantulan setelah engine selesai memproses touch */
public fw_Touch_Post(ent, ptd)
{
	if(g_iBounceEnt == 0 || g_iBounceEnt != ent)
		return FMRES_IGNORED

	g_iBounceEnt = 0

	if(!pev_valid(ent))
		return FMRES_IGNORED

	new Float:vNew[3]

	vNew[0] = -g_fHitVel[0] * BOUNCE_POWER
	vNew[1] = -g_fHitVel[1] * BOUNCE_POWER
	vNew[2] = g_fHitVel[2] * 0.2

	if(vNew[2] < 80.0)
		vNew[2] = 80.0

	set_pev(ent, pev_velocity, vNew)

	// Putaran baru setelah memantul
	RandomizeSpin(ent)
	set_pev(ent, pev_avelocity, g_fSpin[ent])

	return FMRES_IGNORED
}
