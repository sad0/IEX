// See casting.h. Engine evidence (our own reverse engineering of the game binaries, Linux 2.7.3):
//   - CGameSprite::GetCasterLevel @0x41ee90 and GCC's local copy of it @0x408240 (no symbol); the copy is what
//     CGameSprite::Spell / SpellPoint call: with wildSurge = 1 on the first tick of the cast (Spell 0x438767,
//     SpellPoint 0x43bd14: `mov edx, 1`), with 0 for the "level changed" feedback; m_casterLevel then goes into
//     every effect of the spell (pEffect->m_casterLevel = m_casterLevel at release).
//   - CDerivedStats::GetCastingTime @0x15d210, read every casting tick (Spell 0x438801, SpellPoint 0x43b40d).
//   - the effects of the spell reach each target through CGameSprite::AddEffect (vtable) with m_sourceId = the
//     caster and m_sourceRes = the spell, before CheckAdd rolls the save (m_saveMod is added to the roll).
// Windows (Baldur.exe 2.7.3): GetCasterLevel @0x39cc30 has no local copy, Spell / SpellPoint call it directly
// (0x3b4de1, 0x3b6a8f, wildSurge in r8d = 1); GetCastingTime @0x152540 (0x3b4f25, 0x3b6bc5).
// Sites: the "casting" block of each engine/*.iexd: `callsite` records of GetCasterLevel and (Linux) of
// IEX_Fn_GetCasterLevelLocal, start-of-cast sites left out of both lists; IEX_Site_CastStart* and IEX_Site_CastTime*.
#include "casting.h"

#include "callsite_hook.h"
#include "casting_rules.h"
#include "engine_types.h"
#include "hook_points.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "lua_objects.h"
#include "opcodes.h"

#include <cstring>
#include <string>
#include <unordered_map>

namespace iex {

namespace {

using Word = std::uintptr_t;
namespace cr = casting;

template <typename T>
T Read(Word address)
{
    T v;
    std::memcpy(&v, reinterpret_cast<const void*>(address), sizeof(T));
    return v;
}

template <typename T>
void Write(Word address, T v)
{
    std::memcpy(reinterpret_cast<void*>(address), &v, sizeof(T));
}

std::uint32_t FieldOffset(const char* type, const char* field)
{
    const TypeDesc* t = engineTypes.Get(type);
    std::uint32_t offset = 0;
    return t && t->Find(field, offset) ? offset : 0;
}

Word Abs(std::uint32_t rva) { return rva ? EngineImageBase() + rva : 0; }

// Target of the E8 call at `site` (0 if it is not one).
Word CallTarget(Word site)
{
    const auto* b = reinterpret_cast<const std::uint8_t*>(site);
    if (b[0] != 0xE8)
        return 0;
    std::int32_t rel;
    std::memcpy(&rel, b + 1, 4);
    return site + 5 + rel;
}

// --- Engine data ---

constexpr std::uint32_t kSpellResRef = 0x08;  // CSpell (CResHelper<CResSpell, 1006>): m_pRes +0, m_resRef +8
std::uint32_t g_offId = 0, g_offDerived = 0, g_offTemp = 0;
std::uint32_t g_offEffSaveMod = 0, g_offEffSourceId = 0, g_offEffSourceRes = 0;
Word g_casterTypeFn = 0, g_schoolFn = 0;  // CSpell::GetCasterType, CSpell::GetSchool
const TypeDesc* g_spriteType = nullptr;

std::int32_t GameTime()
{
    static const Word chitin = Abs(engineTypes.Symbol("g_pBaldurChitin"));
    static const std::uint32_t gameOffset = FieldOffset("CBaldurChitin", "m_pObjectGame");
    static const std::uint32_t timeOffset = FieldOffset("CInfGame", "m_worldTime");
    if (!chitin || !gameOffset || !timeOffset)
        return 0;
    const Word object = Read<Word>(chitin);
    const Word game = object ? Read<Word>(object + gameOffset) : 0;
    return game ? Read<std::int32_t>(game + timeOffset) : 0;
}

std::string SpellResRef(Word spell)
{
    char buf[9] = {};
    std::memcpy(buf, reinterpret_cast<const void*>(spell + kSpellResRef), 8);
    return buf;
}

int CasterType(Word spell)
{
    return g_casterTypeFn ? static_cast<std::uint16_t>(reinterpret_cast<Word (*)(Word)>(g_casterTypeFn)(spell)) : 0;
}

int School(Word spell)
{
    return g_schoolFn ? static_cast<std::uint8_t>(reinterpret_cast<Word (*)(Word)>(g_schoolFn)(spell)) : 0;
}

// --- Extended stats (opcode 401) ---

enum Stat {
    kSchoolFirst = 0,  // IEX_CASTER_LEVEL_<school>, schools 1..10
    kComboRounds = cr::kSchoolCount, kComboLevel, kComboSave, kComboSpeed, kStatCount
};
constexpr const char* kStatNames[kStatCount] = {
    "IEX_CASTER_LEVEL_ABJURATION", "IEX_CASTER_LEVEL_CONJURATION", "IEX_CASTER_LEVEL_DIVINATION",
    "IEX_CASTER_LEVEL_ENCHANTMENT", "IEX_CASTER_LEVEL_ILLUSION",    "IEX_CASTER_LEVEL_EVOCATION",
    "IEX_CASTER_LEVEL_NECROMANCY",  "IEX_CASTER_LEVEL_TRANSMUTATION", "IEX_CASTER_LEVEL_GENERALIST",
    "IEX_CASTER_LEVEL_WILD_MAGIC",  "IEX_COMBO_ROUNDS", "IEX_COMBO_CASTER_LEVEL", "IEX_COMBO_SAVE_PENALTY",
    "IEX_COMBO_CASTING_SPEED"};
int g_statIds[kStatCount] = {};
bool g_statsLooked = false, g_anyStat = false;

bool AnyStat()
{
    if (!g_statsLooked) {
        g_statsLooked = true;
        for (int i = 0; i < kStatCount; ++i) {
            g_statIds[i] = ExtendedStatId(kStatNames[i]);
            g_anyStat = g_anyStat || g_statIds[i] > 0;
        }
    }
    return g_anyStat;
}

std::int32_t Stat(Word sprite, int stat)
{
    if (!AnyStat() || g_statIds[stat] <= 0)
        return 0;
    std::int32_t v = 0;
    return SpriteExtendedStat(sprite, g_statIds[stat], v) ? v : 0;
}

// --- Per-caster combo state ---

struct Caster {
    cr::ComboState combo;
    Word sprite = 0;
    std::string spell;          // resref of the spell whose cast started last
    std::int32_t start = 0;     // its start time
    bool boosted = false;       // that spell has the combo
    std::int32_t level = 0, save = 0, speed = 0;  // the combo's bonuses, read at the start of the cast
};
std::unordered_map<std::int32_t, Caster> g_casters;  // sprite id -> state
int g_speedCasters = 0;  // casters with a boosted cast and a speed bonus (GetCastingTime fast path)

constexpr std::int32_t kEffectWindowRounds = 20;  // the save penalty reaches effects arriving this long after the start

std::int32_t IdOf(Word sprite) { return Read<std::int32_t>(sprite + g_offId); }

void FireCombo(Word sprite, const std::string& spell, int type)
{
    if (!hp::Active(hp::kSpellCombo))
        return;
    hp::FireVoid(hp::kSpellCombo, [&](lua_State* L) {
        PushObject(L, sprite, g_spriteType);
        lua.pushstring(L, spell.c_str());
        lua.pushinteger(L, type);
        return 3;
    });
}

// castStart listeners (Cast Warnings, lua/IEX_CastWarnings.lua): the cast is about to show its casting graphics.
void FireCastStart(Word sprite, const std::string& spell, int type)
{
    if (!hp::Active(hp::kCastStart))
        return;
    hp::FireVoid(hp::kCastStart, [&](lua_State* L) {
        PushObject(L, sprite, g_spriteType);
        lua.pushstring(L, spell.c_str());
        lua.pushinteger(L, type);
        return 3;
    });
}

// The level the engine computed, after the school stat, the combo of the cast in progress and the Lua listeners.
Word Adjust(Word sprite, Word spell, Word engineLevel)
{
    if (!sprite || !spell)
        return engineLevel;
    const bool listening = hp::Active(hp::kCasterLevel);
    if (!listening && !AnyStat() && g_casters.empty())
        return engineLevel;
    const int level = static_cast<std::int16_t>(engineLevel);
    const int school = School(spell);
    const int schoolBonus = school >= 1 && school <= cr::kSchoolCount ? Stat(sprite, kSchoolFirst + school - 1) : 0;
    int comboBonus = 0;
    const std::string res = SpellResRef(spell);
    if (auto it = g_casters.find(IdOf(sprite)); it != g_casters.end() && it->second.boosted && it->second.spell == res)
        comboBonus = it->second.level;
    int v = cr::CasterLevel(level, schoolBonus, comboBonus);
    if (listening) {
        std::int64_t r = 0;
        if (hp::FireValue(hp::kCasterLevel, [&](lua_State* L) {
                PushObject(L, sprite, g_spriteType);
                lua.pushstring(L, res.c_str());
                lua.pushinteger(L, CasterType(spell));
                lua.pushinteger(L, school);
                lua.pushinteger(L, v);
                return 5;
            }, r))
            v = static_cast<int>(r) < 1 ? 1 : static_cast<int>(r);
    }
    return (engineLevel & ~static_cast<Word>(0xFFFF)) | static_cast<std::uint16_t>(v);
}

Word g_casterFn = 0, g_localFn = 0, g_castingTimeFn = 0;

// CGameSprite::GetCasterLevel(this, spell, wildSurge) -> short.
Word HookCasterLevel(Word sprite, Word spell, Word wild)
{
    return Adjust(sprite, spell, reinterpret_cast<Word (*)(Word, Word, Word)>(g_casterFn)(sprite, spell, wild));
}

// GCC's local copy (same arguments).
Word HookCasterLevelLocal(Word sprite, Word spell, Word wild)
{
    return Adjust(sprite, spell, reinterpret_cast<Word (*)(Word, Word, Word)>(g_localFn)(sprite, spell, wild));
}

// First tick of a cast (Spell / SpellPoint): the combo is decided here, then the level as above.
Word HookCastStart(Word sprite, Word spell, Word wild)
{
    if (sprite && spell) {
        const std::int32_t id = IdOf(sprite);
        Caster& c = g_casters[id];
        if (c.boosted && c.speed > 0)
            --g_speedCasters;
        c.sprite = sprite;
        c.spell = SpellResRef(spell);
        c.start = GameTime();
        const int type = CasterType(spell);
        c.boosted = cr::OnCastStart(c.combo, type, c.start, Stat(sprite, kComboRounds));
        if (c.boosted) {
            c.level = Stat(sprite, kComboLevel);
            c.save = Stat(sprite, kComboSave);
            c.speed = Stat(sprite, kComboSpeed);
            if (c.speed > 0)
                ++g_speedCasters;
            FireCombo(sprite, c.spell, type);
        }
        FireCastStart(sprite, c.spell, type);
    }
    return HookCasterLevelLocal(sprite, spell, wild);
}

// CDerivedStats::GetCastingTime(this, time) -> short, in Spell / SpellPoint: `this` is the caster's active stats.
Word HookCastingTime(Word stats, Word time)
{
    Word r = reinterpret_cast<Word (*)(Word, Word)>(g_castingTimeFn)(stats, time);
    if (g_speedCasters <= 0)
        return r;
    for (const auto& [id, c] : g_casters) {
        if (!c.boosted || c.speed <= 0 || !c.sprite)
            continue;
        if (stats != c.sprite + g_offDerived && stats != c.sprite + g_offTemp)
            continue;
        const int v = cr::CastingTime(static_cast<std::int16_t>(r), c.speed);
        return (r & ~static_cast<Word>(0xFFFF)) | static_cast<std::uint16_t>(v);
    }
    return r;
}

bool g_levelReady = false, g_comboReady = false;

} // namespace

void CastingBeforeAddEffect(Word sprite, Word effect)
{
    (void)sprite;
    if (!g_comboReady || !effect || g_casters.empty() || !g_offEffSaveMod || !g_offEffSourceId || !g_offEffSourceRes)
        return;
    auto it = g_casters.find(Read<std::int32_t>(effect + g_offEffSourceId));
    if (it == g_casters.end() || !it->second.boosted || it->second.save == 0)
        return;
    const Caster& c = it->second;
    char res[9] = {};
    std::memcpy(res, reinterpret_cast<const void*>(effect + g_offEffSourceRes), 8);
    if (c.spell != res)
        return;
    const std::int32_t elapsed = GameTime() - c.start;
    if (elapsed < 0 || elapsed > kEffectWindowRounds * cr::kTicksPerRound)
        return;
    Write<std::int32_t>(effect + g_offEffSaveMod, Read<std::int32_t>(effect + g_offEffSaveMod) - c.save);
}

void InstallCastingHooks()
{
    g_spriteType = engineTypes.Get("CGameSprite");
    g_offId = FieldOffset("CGameObject", "m_id");
    g_offDerived = FieldOffset("CGameSprite", "m_derivedStats");
    g_offTemp = FieldOffset("CGameSprite", "m_tempStats");
    g_offEffSaveMod = FieldOffset("CGameEffect", "m_saveMod");
    g_offEffSourceId = FieldOffset("CGameEffect", "m_sourceId");
    g_offEffSourceRes = FieldOffset("CGameEffect", "m_sourceRes");
    g_casterTypeFn = Abs(engineTypes.Symbol("_ZNK6CSpell13GetCasterTypeEv"));
    g_schoolFn = Abs(engineTypes.Symbol("_ZNK6CSpell9GetSchoolEv"));
    const bool data = g_offId && g_casterTypeFn && g_schoolFn;

    auto chainAll = [&](const char* fn, Word& original, const void* replacement) {
        int n = 0;
        for (std::uint32_t s : engineTypes.CallSitesOf(fn)) {
            const Word site = EngineImageBase() + s;
            const Word target = CallTarget(site);
            if (target && HookCallSite(site, target, replacement)) {
                original = target;
                ++n;
            }
        }
        return n;
    };
    auto chainOne = [&](const char* name, Word& original, const void* replacement) {
        const Word site = Abs(engineTypes.Symbol(name));
        const Word target = site ? CallTarget(site) : 0;
        if (!target || !HookCallSite(site, target, replacement))
            return false;
        original = target;
        return true;
    };

    int levelSites = 0, startSites = 0, timeSites = 0;
    if (data) {
        levelSites += chainAll("_ZN11CGameSprite14GetCasterLevelEPK6CSpelli", g_casterFn,
                               reinterpret_cast<const void*>(&HookCasterLevel));
        levelSites += chainAll("IEX_Fn_GetCasterLevelLocal", g_localFn,
                               reinterpret_cast<const void*>(&HookCasterLevelLocal));
        // The start-of-cast sites call the local copy too; with no other local-copy site hooked, take its address
        // from them.
        for (const char* name : {"IEX_Site_CastStartSpell", "IEX_Site_CastStartSpellPoint"}) {
            Word target = 0;
            const Word site = Abs(engineTypes.Symbol(name));
            if (site && !g_localFn)
                g_localFn = CallTarget(site);
            if (g_localFn && chainOne(name, target, reinterpret_cast<const void*>(&HookCastStart)))
                ++startSites;
        }
        if (g_offDerived && g_offTemp)
            for (const char* name : {"IEX_Site_CastTimeSpell", "IEX_Site_CastTimeSpellPoint"})
                timeSites += chainOne(name, g_castingTimeFn, reinterpret_cast<const void*>(&HookCastingTime)) ? 1 : 0;
    }
    g_levelReady = levelSites > 0 || startSites > 0;
    g_comboReady = startSites == 2 && g_offEffSaveMod && g_offEffSourceId && g_offEffSourceRes;
    hp::MarkInstalled(hp::kCasterLevel, g_levelReady, levelSites + startSites,
                      g_levelReady ? nullptr : "GetCasterLevel call sites not in this build's engine description");
    hp::MarkInstalled(hp::kSpellCombo, g_comboReady, startSites,
                      g_comboReady ? nullptr : "start-of-cast sites not in this build's engine description");
    hp::MarkInstalled(hp::kCastStart, startSites > 0, startSites,
                      startSites > 0 ? nullptr : "start-of-cast sites not in this build's engine description");
    Log("Casting: caster level %d call sites, cast start %d/2, casting time %d/2", levelSites, startSites, timeSites);
}

void OpenLuaCasting(lua_State* L)
{
    // IEX_Features.casting = { casterLevel = bool, combo = bool }: the hooks are in place on this build (the stats
    // still need their STATS.IDS / X-STATS.2DA rows, which the IEX installer adds).
    lua.getglobal(L, "IEX_Features");
    if (lua.type(L, -1) != LUA_TTABLE) {
        lua.settop(L, -2);
        lua.createtable(L, 0, 4);
        lua.pushvalue(L, -1);
        lua.setglobal(L, "IEX_Features");
    }
    lua.createtable(L, 0, 2);
    lua.pushboolean(L, g_levelReady ? 1 : 0);
    lua.setfield(L, -2, "casterLevel");
    lua.pushboolean(L, g_comboReady ? 1 : 0);
    lua.setfield(L, -2, "combo");
    lua.setfield(L, -2, "casting");
    lua.settop(L, -2);
}

} // namespace iex
