/*
 * All Weapons Accuracy
 *
 * Every bullet goes exactly where the crosshair points (no spread), for all guns,
 * and the weapon recoil (view punch) is reduced.
 * Knife, grenades and C4 are not touched.
 *
 * How it works:
 *   - While a gun's ItemPostFrame runs (that is where CS fires bullets, including
 *     FAMAS / Glock burst follow-up shots) we remember who the shooter is.
 *   - Every TraceLine made by that shooter during that time is redirected
 *     along the straight aim direction, keeping the original trace length.
 *   - The view punch before and after the gun's frame is compared, and the kick
 *     the gun added is scaled down by RECOIL_SCALE.
 *
 * Needs modules: fakemeta, hamsandwich
 */

#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>

/* ===================== CONFIG ===================== */

#define RECOIL_SCALE    0.3     // share of the original recoil that is kept (1.0 = normal, 0.0 = no recoil)

#define m_pPlayer       41      // CBasePlayerItem -> owner
#define XO_WEAPON       4       // linux extra offset for weapons

// Every gun that fires bullets (no knife, no grenades, no C4)
new const g_szWeapons[][] =
{
    "weapon_p228", "weapon_scout", "weapon_xm1014", "weapon_mac10", "weapon_aug",
    "weapon_elite", "weapon_fiveseven", "weapon_ump45", "weapon_sg550", "weapon_galil",
    "weapon_famas", "weapon_usp", "weapon_glock18", "weapon_awp", "weapon_mp5navy",
    "weapon_m249", "weapon_m3", "weapon_m4a1", "weapon_tmp", "weapon_g3sg1",
    "weapon_deagle", "weapon_sg552", "weapon_ak47", "weapon_p90"
}

/* ===================== GLOBALS ===================== */

new g_iShooter              // player whose gun is processing right now (0 = nobody)
new bool:g_bInTrace         // recursion guard for our own TraceLine call
new Float:g_vPunchBefore[33][3] // view punch right before the gun's frame, used to find the recoil it added

/* ===================== INIT ===================== */

public plugin_init()
{
    register_plugin("All Weapons Accuracy", "1.0", "Mellowzy")

    for (new i = 0; i < sizeof g_szWeapons; i++)
    {
        RegisterHam(Ham_Item_PostFrame, g_szWeapons[i], "fw_ItemPostFrame_Pre", 0)
        RegisterHam(Ham_Item_PostFrame, g_szWeapons[i], "fw_ItemPostFrame_Post", 1)
    }

    register_forward(FM_TraceLine, "fw_TraceLine")
}

public client_disconnected(id)
{
    if (g_iShooter == id)
        g_iShooter = 0
}

/* ===================== WEAPON HOOKS ===================== */

public fw_ItemPostFrame_Pre(ent)
{
    new id = get_pdata_cbase(ent, m_pPlayer, XO_WEAPON)

    // Weapon without a valid owner (dropped, etc.)
    if (id < 1 || id > 32)
    {
        g_iShooter = 0
        return HAM_IGNORED
    }

    g_iShooter = id
    pev(id, pev_punchangle, g_vPunchBefore[id])
    return HAM_IGNORED
}

public fw_ItemPostFrame_Post(ent)
{
    new id = g_iShooter
    g_iShooter = 0

    if (id < 1 || id > 32 || !is_user_alive(id))
        return HAM_IGNORED

    // Only the gun changes the punch inside its own frame, so the difference is the recoil it just added
    new Float:vPunch[3]
    pev(id, pev_punchangle, vPunch)

    for (new i = 0; i < 3; i++)
        vPunch[i] = g_vPunchBefore[id][i] + (vPunch[i] - g_vPunchBefore[id][i]) * RECOIL_SCALE

    set_pev(id, pev_punchangle, vPunch)
    return HAM_IGNORED
}

/* ===================== TRACE REDIRECT ===================== */

public fw_TraceLine(const Float:vStart[3], const Float:vEnd[3], iNoMonsters, id, ptr)
{
    // Only touch traces made by the shooter while their gun is firing
    if (!g_iShooter || id != g_iShooter || g_bInTrace)
        return FMRES_IGNORED

    if (!is_user_alive(id))
        return FMRES_IGNORED

    new Float:vAngles[3], Float:vPunch[3], Float:vFwd[3], Float:vNewEnd[3]
    pev(id, pev_v_angle, vAngles)
    pev(id, pev_punchangle, vPunch)

    // Bullets follow the (already reduced) view punch, only the random spread is removed
    vAngles[0] += vPunch[0]
    vAngles[1] += vPunch[1]
    vAngles[2] += vPunch[2]

    angle_vector(vAngles, ANGLEVECTOR_FORWARD, vFwd)

    // Keep the original trace length, only the direction changes
    new Float:flDist = get_distance_f(vStart, vEnd)

    vNewEnd[0] = vStart[0] + vFwd[0] * flDist
    vNewEnd[1] = vStart[1] + vFwd[1] * flDist
    vNewEnd[2] = vStart[2] + vFwd[2] * flDist

    g_bInTrace = true
    engfunc(EngFunc_TraceLine, vStart, vNewEnd, iNoMonsters, id, ptr)
    g_bInTrace = false

    return FMRES_SUPERCEDE
}
