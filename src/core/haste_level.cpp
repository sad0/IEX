// See haste_level.h. Engine evidence (sad0/ee-decomp-private): opcodes 16 / 317 (opcodes_e06.cpp Haste()) write
// STATE_HASTED into m_derivedStats.m_generalState and m_nImprovedhaste (CDerivedStats +0x230, stat 155) /
// m_nAnimationOnlyHaste (+0x2ac, stat 185); the same offsets in Baldur.exe 2.7.3 (the opcode 16 writes at
// sprite +0x1350 / +0x13cc, m_derivedStats at +0x1120). Spells that haste without opcode 16 (Spell Revisions'
// Haste / Improved Haste, kit abilities) are listed in IEXHASTE.2DA.
#include "haste_level.h"

#include "engine_types.h"
#include "game_files.h"
#include "haste_rules.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "lua_objects.h"
#include "opcodes.h"

#include <cctype>
#include <cstdio>
#include <cstring>
#include <string>
#include <unordered_map>
#include <vector>

namespace iex {

namespace {

using Word = std::uintptr_t;

template <typename T>
T Read(Word address)
{
    T v;
    std::memcpy(&v, reinterpret_cast<const void*>(address), sizeof(T));
    return v;
}

std::uint32_t FieldOffset(const char* type, const char* field, bool& found)
{
    const TypeDesc* t = engineTypes.Get(type);
    std::uint32_t offset = 0;
    found = t && t->Find(field, offset);
    return found ? offset : 0;
}

struct Offsets {
    std::uint32_t id = 0, objectType = 0, derived = 0, generalState = 0, improved = 0, animOnly = 0;
    std::uint32_t lists[2] = {}, head = 0, next = 0, data = 0x10, sourceRes = 0;
    bool ok = false;
} g_off;

// IEXHASTE.2DA: spell resref (upper case, 8 bytes, zero padded) -> level.
struct Listed {
    char res[8];
    int level;
};
std::vector<Listed> g_listed;
int g_statId = 0;
std::unordered_map<std::int32_t, std::int8_t> g_levels;  // sprite id -> level of the last effect pass

std::string Upper(std::string s)
{
    for (char& c : s)
        c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
    return s;
}

void Add(const std::string& res, int level)
{
    if (res.empty() || res.size() > 8 || level <= 0)
        return;
    Listed l{};
    std::memcpy(l.res, Upper(res).data(), res.size());
    l.level = level > 2 ? 2 : level;
    g_listed.push_back(l);
}

// Spells listed when the game has no IEXHASTE.2DA (the IEX installer writes the same rows).
void AddDefaults()
{
    Add("SPCL521", 1);  // Offensive Spin
    Add("SPWI305", 1);  // Haste (Spell Revisions: no opcode 16)
    Add("SPRA301", 1);
    Add("SPWI613", 2);  // Improved Haste (Spell Revisions: no opcode 16)
}

bool LoadTable()
{
    // Game folder, any case (not the working directory: the game may be started from elsewhere).
    std::FILE* f = std::fopen(GameFile("override/IEXHASTE.2DA").c_str(), "rb");
    if (!f)
        return false;
    std::string text;
    char buf[4096];
    std::size_t n;
    while ((n = std::fread(buf, 1, sizeof(buf), f)) > 0)
        text.append(buf, n);
    std::fclose(f);
    std::vector<std::vector<std::string>> lines;
    std::vector<std::string> cur;
    std::string tok;
    for (char c : text + "\n") {
        if (c == '\n' || c == '\r') {
            if (!tok.empty())
                cur.push_back(tok), tok.clear();
            if (!cur.empty())
                lines.push_back(cur), cur.clear();
        } else if (c == ' ' || c == '\t') {
            if (!tok.empty())
                cur.push_back(tok), tok.clear();
        } else {
            tok += c;
        }
    }
    // 2DA V1.0 / default / column names (LEVEL), then "<resref> <level>" rows.
    for (std::size_t i = 3; i < lines.size(); ++i)
        if (lines[i].size() >= 2)
            Add(lines[i][0], static_cast<int>(std::strtol(lines[i][1].c_str(), nullptr, 0)));
    return true;
}

int ListedLevel(Word sprite)
{
    if (g_listed.empty())
        return 0;
    int best = 0;
    for (std::uint32_t list : g_off.lists) {
        Word node = Read<Word>(sprite + list + g_off.head);
        for (int guard = 0; node && guard < 100000; ++guard) {
            const Word effect = Read<Word>(node + g_off.data);
            if (effect) {
                char res[8];
                std::memcpy(res, reinterpret_cast<const void*>(effect + g_off.sourceRes), 8);
                for (char& c : res)
                    c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
                for (const Listed& l : g_listed)
                    if (l.level > best && std::memcmp(l.res, res, 8) == 0)
                        best = l.level;
                if (best >= 2)
                    return best;
            }
            node = Read<Word>(node + g_off.next);
        }
    }
    return best;
}

int Compute(Word sprite)
{
    if (!sprite || !g_off.ok)
        return 0;
    const Word stats = sprite + g_off.derived;
    const int engine = haste::EngineLevel(Read<std::uint32_t>(stats + g_off.generalState),
                                          Read<std::uint32_t>(stats + g_off.improved),
                                          Read<std::uint32_t>(stats + g_off.animOnly));
    return haste::Combine(engine, engine >= 2 ? 0 : ListedLevel(sprite));
}

// IEX_Sprite_GetHasteLevel(sprite) -> 0 none, 1 haste, 2 improved haste.
int LuaGetHasteLevel(lua_State* L)
{
    const Word sprite = ToObjectAddress(L, 1);
    const bool isSprite = sprite && g_off.ok && Read<std::uint8_t>(sprite + g_off.objectType) == 0x31;
    lua.pushinteger(L, isSprite ? Compute(sprite) : 0);
    return 1;
}

} // namespace

void HasteAfterEffectPass(Word sprite)
{
    if (g_statId <= 0 || !g_off.ok || !sprite)
        return;
    g_levels[Read<std::int32_t>(sprite + g_off.id)] = static_cast<std::int8_t>(Compute(sprite));
}

bool HasteStatOverride(std::int32_t spriteId, int stat, std::int32_t& value)
{
    if (g_statId <= 0 || stat != g_statId)
        return false;
    auto it = g_levels.find(spriteId);
    if (it != g_levels.end() && it->second > value)
        value = it->second;
    return true;
}

void InstallHasteLevel()
{
    bool a, b, c, d, e, f, g, h, i, j, found = false;
    g_off.id = FieldOffset("CGameObject", "m_id", a);
    g_off.derived = FieldOffset("CGameSprite", "m_derivedStats", b);
    g_off.objectType = FieldOffset("CGameObject", "m_objectType", found);
    j = found;
    g_off.generalState = FieldOffset("CDerivedStats", "m_generalState", c);
    g_off.improved = FieldOffset("CDerivedStats", "m_nImprovedhaste", d);
    g_off.animOnly = FieldOffset("CDerivedStats", "m_nAnimationOnlyHaste", e);
    g_off.lists[0] = FieldOffset("CGameSprite", "m_timedEffectList", f);
    g_off.lists[1] = FieldOffset("CGameSprite", "m_equipedEffectList", g);
    g_off.head = FieldOffset("CPtrList", "m_pNodeHead", h);
    g_off.sourceRes = FieldOffset("CGameEffect", "m_sourceRes", i);
    if (const std::uint32_t o = FieldOffset("CPtrList::CNode", "data", found); found)
        g_off.data = o;
    if (const std::uint32_t o = FieldOffset("CPtrList::CNode", "pNext", found); found)
        g_off.next = o;
    g_off.ok = a && b && c && d && e && f && g && h && i && j;
    Log("Haste level: %s", g_off.ok ? "on" : "description incomplete, off");
}

void OpenLuaHasteLevel(lua_State* L)
{
    // The extended stats and override tables are read when the engine's Lua state opens (OpenLuaOpcodes first).
    g_listed.clear();
    const bool table = LoadTable();
    if (!table)
        AddDefaults();
    g_statId = ExtendedStatId("IEX_HASTE_LEVEL");
    g_levels.clear();
    Log("Haste level: %zu listed spells (%s), stat IEX_HASTE_LEVEL %s", g_listed.size(),
        table ? "IEXHASTE.2DA" : "built-in list", g_statId > 0 ? "defined" : "not defined");
    lua.pushcclosure(L, &LuaGetHasteLevel, 0);
    lua.setglobal(L, "IEX_Sprite_GetHasteLevel");
    lua.getglobal(L, "IEX_Features");
    if (lua.type(L, -1) != LUA_TTABLE) {
        lua.settop(L, -2);
        lua.createtable(L, 0, 4);
        lua.pushvalue(L, -1);
        lua.setglobal(L, "IEX_Features");
    }
    lua.pushboolean(L, g_off.ok ? 1 : 0);
    lua.setfield(L, -2, "hasteLevel");
    lua.settop(L, -2);
}

} // namespace iex
