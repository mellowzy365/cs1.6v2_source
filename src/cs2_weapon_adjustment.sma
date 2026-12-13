/*
 * cs2_weapon_adjustment
 * Versi   : 1.0
 * Author  : mellowzy
 * AMXX    : 1.9.0
 * Modul   : fakemeta, hamsandwich, cstrike
 *
 * Fitur:
 *  - Damage semua senjata bawaan CS 1.6 bisa diatur lewat cvar (multiplier).
 *  - One-shot headshot untuk: USP (hanya jika korban TANPA helm), Deagle,
 *    AK47, Scout, AWP, G3SG1, SG550.
 *  - Kecepatan tembak AUG & SG552 saat zoom (klik kanan) sama seperti
 *    saat tanpa scope.
 *  - M4A1 dan USP otomatis silencer saat dibeli/didapat (tetap bisa lepas-pasang).
 *  - Famas tidak bisa masuk burst mode (klik kanan diblok).
 *  - Layar meredup saat freezetime, kembali normal saat sisa N detik
 *    (seperti freezetime di CS2).
 *  - Fade merah sebentar di layar pemain yang mati.
 *  - Sound otomatis diputar 1x saat last round (mp_winlimit tinggal 1 kemenangan).
 *  - Kecepatan tembak (RPM) per senjata untuk SMG, AR, dan MG (default mengikuti CS2).
 *
 * Cvar (taruh di amxx.cfg / server.cfg):
 *  cs2wa_dmg_<senjata>  1.0   multiplier damage, contoh: cs2wa_dmg_ak47 1.2
 *  cs2wa_hs_oneshot     1     1 = aktifkan one-shot headshot, 0 = mati
 *  cs2wa_zoom_rate      1     1 = refire zoom AUG/SG552 disamakan, 0 = default
 *  cs2wa_auto_silencer  1     1 = M4A1 & USP otomatis silencer saat didapat, 0 = default
 *  cs2wa_famas_noburst  1     1 = Famas blok burst mode, 0 = default
 *  cs2wa_freeze_dim     1     1 = layar redup saat freezetime, 0 = mati
 *  cs2wa_dim_alpha      110   tingkat gelap 0-255 (makin besar makin gelap)
 *  cs2wa_dim_color      "0 0 0"  warna redup "R G B" (0-255 tiap angka)
 *  cs2wa_dim_end        5.0   redup dilepas saat sisa freezetime sekian detik
 *  cs2wa_death_fade     1     1 = fade merah saat mati, 0 = mati
 *  cs2wa_death_alpha    130   tingkat merah 0-255
 *  cs2wa_death_color    "255 0 0"  warna fade mati "R G B"
 *  cs2wa_lastround_snd  1     1 = sound last round aktif, 0 = mati
 *  cs2wa_rpm            1     1 = custom kecepatan tembak aktif, 0 = bawaan CS 1.6
 *  cs2wa_rpm_<senjata>        tembakan per menit (RPM), 0 = bawaan CS 1.6
 *  cs2wa_rpm_debug      0     1 = tampilkan RPM terukur tiap tembakan di console pemain
 *     senjata: mac10 tmp mp5navy ump45 p90 ak47 m4a1 galil famas aug sg552 m249
 *
 * File sound yang dibutuhkan (server & client / FastDL):
 *   sound/csgo/cs_stinger.wav
 *
 * Nama <senjata>: p228 scout hegrenade xm1014 mac10 aug elite fiveseven
 *   ump45 sg550 galil famas usp glock18 awp mp5navy m249 m3 m4a1 tmp
 *   g3sg1 deagle sg552 ak47 knife p90
 */

#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>
#include <cstrike>

#define PLUGIN  "cs2_weapon_adjustment"
#define VERSION "1.0"
#define AUTHOR  "mellowzy"

#define MAX_WEAPONS             31
#define HITGROUP_HEAD           1
#define HS_DAMAGE               9999.0

// Redup freezetime
#define TASK_UNDIM              7701
#define TASK_LASTROUND          7702
#define FFADE_IN                0x0000
#define FFADE_STAYOUT           0x0004

// Sound last round (relatif terhadap folder sound/)
#define SOUND_LASTROUND         "csgo/cs_stinger.wav"

// Refire AUG / SG552 saat tanpa scope (detik). Ubah kalau mau lebih cepat/lambat.
#define NOSCOPE_REFIRE          0.0825

// Offset weapon entity
#define XTRA_OFS_WEAPON         4
#define m_flNextPrimaryAttack   46
#define m_iWeaponState          74

// Bit state weapon
#define WPNSTATE_USP_SILENCED   (1<<0)
#define WPNSTATE_M4A1_SILENCED  (1<<2)
#define WPNSTATE_FAMAS_BURST    (1<<4)

// Nama cvar per senjata, index = CSW_* id. Kosong = tidak dipakai.
new const g_szWeaponName[MAX_WEAPONS][] =
{
    "",          // 0
    "p228",      // 1  CSW_P228
    "",          // 2  shield
    "scout",     // 3  CSW_SCOUT
    "hegrenade", // 4  CSW_HEGRENADE
    "xm1014",    // 5  CSW_XM1014
    "",          // 6  C4
    "mac10",     // 7  CSW_MAC10
    "aug",       // 8  CSW_AUG
    "",          // 9  smoke
    "elite",     // 10 CSW_ELITE
    "fiveseven", // 11 CSW_FIVESEVEN
    "ump45",     // 12 CSW_UMP45
    "sg550",     // 13 CSW_SG550
    "galil",     // 14 CSW_GALIL
    "famas",     // 15 CSW_FAMAS
    "usp",       // 16 CSW_USP
    "glock18",   // 17 CSW_GLOCK18
    "awp",       // 18 CSW_AWP
    "mp5navy",   // 19 CSW_MP5NAVY
    "m249",      // 20 CSW_M249
    "m3",        // 21 CSW_M3
    "m4a1",      // 22 CSW_M4A1
    "tmp",       // 23 CSW_TMP
    "g3sg1",     // 24 CSW_G3SG1
    "",          // 25 flashbang
    "deagle",    // 26 CSW_DEAGLE
    "sg552",     // 27 CSW_SG552
    "ak47",      // 28 CSW_AK47
    "knife",     // 29 CSW_KNIFE
    "p90"        // 30 CSW_P90
};

new g_pDmg[MAX_WEAPONS];
new g_pHsOneShot, g_pZoomRate, g_pSilencer, g_pFamasBlock;
new g_pDimOn, g_pDimAlpha, g_pDimColor, g_pDimEnd;
new g_msgScreenFade;
new bool:g_bFreeze;
new g_pDeathFade, g_pDeathAlpha, g_pDeathColor, g_pLastRoundSnd;
new g_iTeamScore[2];            // 0 = T, 1 = CT
new bool:g_bLastRoundPlayed, bool:g_bSoundOk;
new g_iMaxPlayers;

// Custom kecepatan tembak (RPM): SMG, AR, MG (nilai default custom mellowzy)
new const g_iRateWeapons[] =
{
    CSW_MAC10, CSW_TMP, CSW_MP5NAVY, CSW_UMP45, CSW_P90,                 // SMG
    CSW_AK47, CSW_M4A1, CSW_GALIL, CSW_FAMAS, CSW_AUG, CSW_SG552,        // AR
    CSW_M249                                                             // MG
};
new const g_szRateDefault[][] =
{
    "880", "880", "880", "880", "885",     // mac10, tmp, mp5navy, ump45, p90
    "645", "650", "667", "667", "580", "580",  // ak47, m4a1, galil, famas, aug, sg552
    "820"                                  // m249
};
new g_pRate[MAX_WEAPONS];
new g_pRateOn, g_pRateDebug;
new Float:g_flLastFire[2048];   // waktu tembakan terakhir per weapon entity
new Float:g_flPrevDelay[2048];  // delay yang dipakai pada tembakan terakhir

public plugin_precache()
{
    new szPath[96];
    formatex(szPath, charsmax(szPath), "sound/%s", SOUND_LASTROUND);

    if (file_exists(szPath))
    {
        precache_sound(SOUND_LASTROUND);
        g_bSoundOk = true;
    }
    else
        log_amx("[cs2wa] File sound/%s tidak ditemukan, sound last round dimatikan.", SOUND_LASTROUND);
}

public plugin_init()
{
    register_plugin(PLUGIN, VERSION, AUTHOR);

    new szCvar[32];
    for (new i = 1; i < MAX_WEAPONS; i++)
    {
        if (!g_szWeaponName[i][0])
            continue;

        formatex(szCvar, charsmax(szCvar), "cs2wa_dmg_%s", g_szWeaponName[i]);
        g_pDmg[i] = register_cvar(szCvar, "1.0");
    }

    g_pHsOneShot = register_cvar("cs2wa_hs_oneshot", "1");
    g_pZoomRate  = register_cvar("cs2wa_zoom_rate", "1");
    g_pSilencer  = register_cvar("cs2wa_auto_silencer", "1");
    g_pFamasBlock = register_cvar("cs2wa_famas_noburst", "1");

    g_pDimOn    = register_cvar("cs2wa_freeze_dim", "1");
    g_pDimAlpha = register_cvar("cs2wa_dim_alpha", "110");
    g_pDimColor = register_cvar("cs2wa_dim_color", "0 0 0");
    g_pDimEnd   = register_cvar("cs2wa_dim_end", "5.0");

    g_pDeathFade    = register_cvar("cs2wa_death_fade", "1");
    g_pDeathAlpha   = register_cvar("cs2wa_death_alpha", "130");
    g_pDeathColor   = register_cvar("cs2wa_death_color", "255 0 0");
    g_pLastRoundSnd = register_cvar("cs2wa_lastround_snd", "1");

    g_msgScreenFade = get_user_msgid("ScreenFade");
    g_iMaxPlayers   = get_maxplayers();

    // Custom kecepatan tembak SMG / AR / MG
    g_pRateOn    = register_cvar("cs2wa_rpm", "1");
    g_pRateDebug = register_cvar("cs2wa_rpm_debug", "0");

    new szName[32];
    for (new i = 0; i < sizeof g_iRateWeapons; i++)
    {
        new wid = g_iRateWeapons[i];

        formatex(szName, charsmax(szName), "cs2wa_rpm_%s", g_szWeaponName[wid]);
        g_pRate[wid] = register_cvar(szName, g_szRateDefault[i]);

        formatex(szName, charsmax(szName), "weapon_%s", g_szWeaponName[wid]);
        RegisterHam(Ham_Weapon_PrimaryAttack, szName, "fw_PrimaryAttack_Post", 1);
    }

    RegisterHam(Ham_TraceAttack, "player", "fw_TraceAttack");
    RegisterHam(Ham_TakeDamage,  "player", "fw_TakeDamage");


    // USP & M4A1: otomatis silencer saat senjata dibuat (beli/spawn), tetap bisa lepas-pasang
    RegisterHam(Ham_Spawn, "weapon_usp",  "fw_Spawn_USP_Post",  1);
    RegisterHam(Ham_Spawn, "weapon_m4a1", "fw_Spawn_M4A1_Post", 1);

    // Famas: blok burst mode
    RegisterHam(Ham_Item_Deploy,            "weapon_famas", "fw_Famas_Deploy_Pre");
    RegisterHam(Ham_Weapon_SecondaryAttack, "weapon_famas", "fw_Famas_Secondary_Pre");

    // Redup freezetime
    register_event("HLTV", "ev_NewRound", "a", "1=0", "2=0");
    register_logevent("ev_RoundStart", 2, "1=Round_Start");
    RegisterHam(Ham_Spawn, "player", "fw_PlayerSpawn_Post", 1);

    // Fade merah saat mati
    register_event("DeathMsg", "ev_DeathMsg", "a");

    // Skor tim, untuk deteksi last round
    register_event("TeamScore", "ev_TeamScore", "a");
}

/* ------------------------------------------------------------------
 * Peluru & knife: custom damage + one-shot headshot
 * ------------------------------------------------------------------ */
public fw_TraceAttack(victim, attacker, Float:damage, Float:direction[3], tracehandle, damagebits)
{
    if (!(1 <= attacker <= g_iMaxPlayers) || attacker == victim)
        return HAM_IGNORED;

    if (!is_user_alive(attacker) || !is_user_alive(victim))
        return HAM_IGNORED;

    // Teman satu tim: biarkan perilaku default (ikut mp_friendlyfire)
    if (get_user_team(attacker) == get_user_team(victim))
        return HAM_IGNORED;

    new wid = get_user_weapon(attacker);
    if (wid <= 0 || wid >= MAX_WEAPONS || !g_pDmg[wid])
        return HAM_IGNORED;

    // One-shot headshot
    if (get_pcvar_num(g_pHsOneShot)
        && get_tr2(tracehandle, TR_iHitgroup) == HITGROUP_HEAD
        && is_oneshot_weapon(wid, victim))
    {
        SetHamParamFloat(3, HS_DAMAGE);
        return HAM_HANDLED;
    }

    // Custom damage (multiplier)
    new Float:mult = get_pcvar_float(g_pDmg[wid]);
    if (mult != 1.0)
    {
        SetHamParamFloat(3, damage * mult);
        return HAM_HANDLED;
    }

    return HAM_IGNORED;
}

/* ------------------------------------------------------------------
 * Granat HE: custom damage
 * ------------------------------------------------------------------ */
public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damagebits)
{
    if (!(damagebits & DMG_GRENADE))
        return HAM_IGNORED;

    if (!(1 <= attacker <= g_iMaxPlayers) || attacker == victim)
        return HAM_IGNORED;

    if (get_user_team(attacker) == get_user_team(victim))
        return HAM_IGNORED;

    if (!g_pDmg[CSW_HEGRENADE])
        return HAM_IGNORED;

    new Float:mult = get_pcvar_float(g_pDmg[CSW_HEGRENADE]);
    if (mult != 1.0)
    {
        SetHamParamFloat(4, damage * mult);
        return HAM_HANDLED;
    }

    return HAM_IGNORED;
}

/* ------------------------------------------------------------------
 * Kecepatan tembak (RPM) SMG / AR / MG
 * AUG & SG552 saat zoom: refire disamakan dengan tanpa scope
 * ------------------------------------------------------------------ */
public fw_PrimaryAttack_Post(ent)
{
    if (!pev_valid(ent))
        return HAM_IGNORED;

    new wid = cs_get_weapon_id(ent);

    // 1) RPM custom (kalau diatur > 0), berlaku zoom maupun tidak
    if (get_pcvar_num(g_pRateOn) && 0 < wid < MAX_WEAPONS && g_pRate[wid])
    {
        new Float:rpm = get_pcvar_float(g_pRate[wid]);
        if (rpm > 0.0 && ent < 2048)
        {
            new Float:target = 60.0 / rpm;
            new Float:now    = get_gametime();
            new Float:gap    = now - g_flLastFire[ent];
            new Float:delay  = target;
            new bool:burst   = (g_flLastFire[ent] > 0.0 && gap < target + 0.1);

            // Kompensasi frame server (seperti GetNextAttackDelay bawaan game):
            // kalau tembakan sebelumnya telat sekian ms, delay berikutnya
            // dipersingkat sebesar itu, supaya RPM rata-rata tetap akurat.
            if (burst)
            {
                delay = target - (gap - g_flPrevDelay[ent]);
                if (delay < 0.0)    delay = 0.0;
                if (delay > target) delay = target;
            }

            set_pdata_float(ent, m_flNextPrimaryAttack, delay, XTRA_OFS_WEAPON);

            if (burst && get_pcvar_num(g_pRateDebug) && gap > 0.0)
            {
                new owner = pev(ent, pev_owner);
                if (1 <= owner <= g_iMaxPlayers)
                    client_print(owner, print_console, "[cs2wa] %s: %.1f RPM terukur (target %.1f)",
                        g_szWeaponName[wid], 60.0 / gap, rpm);
            }

            g_flLastFire[ent]  = now;
            g_flPrevDelay[ent] = delay;
            return HAM_IGNORED;
        }
    }

    // 2) RPM = 0 (bawaan): AUG/SG552 saat zoom pakai refire tanpa scope
    if ((wid == CSW_AUG || wid == CSW_SG552) && get_pcvar_num(g_pZoomRate))
    {
        new id = pev(ent, pev_owner);
        if (1 <= id <= g_iMaxPlayers && is_user_alive(id))
        {
            new Float:fov;
            pev(id, pev_fov, fov);

            if (fov > 0.0 && fov < 90.0)
                set_pdata_float(ent, m_flNextPrimaryAttack, NOSCOPE_REFIRE, XTRA_OFS_WEAPON);
        }
    }

    return HAM_IGNORED;
}

/* ------------------------------------------------------------------
 * USP & M4A1: silencer otomatis terpasang saat senjata baru didapat.
 * Hanya di-set sekali saat entity dibuat, jadi pemain tetap bisa
 * lepas/pasang silencer dengan klik kanan.
 * ------------------------------------------------------------------ */
public fw_Spawn_USP_Post(ent)
{
    if (pev_valid(ent) && get_pcvar_num(g_pSilencer))
    {
        new wpn_state = get_pdata_int(ent, m_iWeaponState, XTRA_OFS_WEAPON);
        set_pdata_int(ent, m_iWeaponState, wpn_state | WPNSTATE_USP_SILENCED, XTRA_OFS_WEAPON);
    }
    return HAM_IGNORED;
}

public fw_Spawn_M4A1_Post(ent)
{
    if (pev_valid(ent) && get_pcvar_num(g_pSilencer))
    {
        new wpn_state = get_pdata_int(ent, m_iWeaponState, XTRA_OFS_WEAPON);
        set_pdata_int(ent, m_iWeaponState, wpn_state | WPNSTATE_M4A1_SILENCED, XTRA_OFS_WEAPON);
    }
    return HAM_IGNORED;
}

/* ------------------------------------------------------------------
 * Famas: burst mode OFF saat deploy, dan klik kanan diblok
 * ------------------------------------------------------------------ */
public fw_Famas_Deploy_Pre(ent)
{
    if (pev_valid(ent) && get_pcvar_num(g_pFamasBlock))
    {
        new wpn_state = get_pdata_int(ent, m_iWeaponState, XTRA_OFS_WEAPON);
        set_pdata_int(ent, m_iWeaponState, wpn_state & ~WPNSTATE_FAMAS_BURST, XTRA_OFS_WEAPON);
    }
    return HAM_IGNORED;
}

public fw_Famas_Secondary_Pre(ent)
{
    if (get_pcvar_num(g_pFamasBlock))
        return HAM_SUPERCEDE;

    return HAM_IGNORED;
}

/* ------------------------------------------------------------------
 * Redup layar saat freezetime (ala CS2)
 * ------------------------------------------------------------------ */
public ev_NewRound()
{
    remove_task(TASK_UNDIM);
    remove_task(TASK_LASTROUND);
    g_bFreeze = false;

    // Tunda 1 detik supaya skor tim (TeamScore) sudah pasti ter-update
    set_task(1.0, "task_check_last_round", TASK_LASTROUND);

    if (!get_pcvar_num(g_pDimOn))
        return;

    new Float:freeze  = get_cvar_float("mp_freezetime");
    new Float:endtime = get_pcvar_float(g_pDimEnd);

    // Tidak ada gunanya meredup kalau freezetime lebih pendek dari waktu lepas
    if (freeze <= endtime)
        return;

    g_bFreeze = true;
    screen_dim_all(true);
    set_task(freeze - endtime, "task_undim", TASK_UNDIM);
}

public task_undim()
{
    g_bFreeze = false;
    screen_dim_all(false);
}

public ev_RoundStart()
{
    remove_task(TASK_UNDIM);

    if (g_bFreeze)
    {
        g_bFreeze = false;
        screen_dim_all(false);
    }
}

// Pemain yang respawn di awal ronde ikut diredupkan
public fw_PlayerSpawn_Post(id)
{
    if (g_bFreeze && is_user_alive(id))
        set_task(0.1, "task_dim_player", id);

    return HAM_IGNORED;
}

public task_dim_player(id)
{
    if (g_bFreeze && is_user_connected(id))
        screen_dim(id, true);
}

stock screen_dim_all(bool:dim)
{
    for (new id = 1; id <= g_iMaxPlayers; id++)
    {
        if (is_user_connected(id))
            screen_dim(id, dim);
    }
}

stock screen_dim(id, bool:dim)
{
    new r, g, b;
    get_cvar_rgb(g_pDimColor, r, g, b);
    new a = clamp(get_pcvar_num(g_pDimAlpha), 0, 255);

    message_begin(MSG_ONE_UNRELIABLE, g_msgScreenFade, _, id);
    if (dim)
    {
        write_short(1 << 10);       // durasi fade ke gelap
        write_short(1 << 10);       // hold (diabaikan karena STAYOUT)
        write_short(FFADE_STAYOUT); // warna tertahan sampai dilepas
    }
    else
    {
        write_short(1 << 12);       // lepas pelan ~1 detik
        write_short(0);
        write_short(FFADE_IN);
    }
    write_byte(r);
    write_byte(g);
    write_byte(b);
    write_byte(a);
    message_end();
}

/* ------------------------------------------------------------------
 * Fade merah sebentar untuk pemain yang mati
 * ------------------------------------------------------------------ */
public ev_DeathMsg()
{
    if (!get_pcvar_num(g_pDeathFade))
        return;

    new victim = read_data(2);
    if (!(1 <= victim <= g_iMaxPlayers) || !is_user_connected(victim))
        return;

    new r, g, b;
    get_cvar_rgb(g_pDeathColor, r, g, b);
    new a = clamp(get_pcvar_num(g_pDeathAlpha), 0, 255);

    message_begin(MSG_ONE_UNRELIABLE, g_msgScreenFade, _, victim);
    write_short(1 << 12);   // memudar ~1 detik
    write_short(0);
    write_short(FFADE_IN);
    write_byte(r);
    write_byte(g);
    write_byte(b);
    write_byte(a);
    message_end();
}

stock get_cvar_rgb(pcvar, &r, &g, &b)
{
    new szColor[16], szR[5], szG[5], szB[5];
    get_pcvar_string(pcvar, szColor, charsmax(szColor));
    parse(szColor, szR, charsmax(szR), szG, charsmax(szG), szB, charsmax(szB));

    r = clamp(str_to_num(szR), 0, 255);
    g = clamp(str_to_num(szG), 0, 255);
    b = clamp(str_to_num(szB), 0, 255);
}

/* ------------------------------------------------------------------
 * Last round (mp_winlimit tinggal 1 kemenangan): sound 1x
 * ------------------------------------------------------------------ */
public ev_TeamScore()
{
    new szTeam[2];
    read_data(1, szTeam, charsmax(szTeam));

    g_iTeamScore[(szTeam[0] == 'T') ? 0 : 1] = read_data(2);
}

public task_check_last_round()
{
    if (!g_bSoundOk || !get_pcvar_num(g_pLastRoundSnd))
        return;

    new winlimit = get_cvar_num("mp_winlimit");
    if (winlimit <= 0)
    {
        g_bLastRoundPlayed = false;
        return;
    }

    new best = max(g_iTeamScore[0], g_iTeamScore[1]);

    // Match sudah selesai (winlimit tercapai), map segera ganti: jangan diputar
    if (best >= winlimit)
        return;

    // Salah satu tim sudah di (winlimit - 1) => ronde ini bisa jadi penentu
    if (best < winlimit - 1)
    {
        g_bLastRoundPlayed = false;   // skor di-reset (restart), siap diputar lagi
        return;
    }

    if (g_bLastRoundPlayed)
        return;

    g_bLastRoundPlayed = true;
    client_cmd(0, "spk ^"%s^"", SOUND_LASTROUND);
}

public client_putinserver(id)
{
    client_cmd(id, "mp_c4timer 40")
	set_cvar_num("mp_c4timer", 40);
	client_cmd(id, "cl_bob 0.0012");
}

/* ------------------------------------------------------------------
 * Daftar senjata one-shot headshot
 * ------------------------------------------------------------------ */
bool:is_oneshot_weapon(wid, victim)
{
    switch (wid)
    {
        case CSW_DEAGLE, CSW_AK47, CSW_SCOUT, CSW_AWP, CSW_G3SG1, CSW_SG550:
            return true;

        case CSW_USP:
        {
            // USP hanya one-shot jika korban TIDAK pakai helm
            new CsArmorType:armor;
            cs_get_user_armor(victim, armor);
            return (armor != CS_ARMOR_VESTHELM);
        }
    }
    return false;
}
