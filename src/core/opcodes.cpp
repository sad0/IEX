// EEex-compatible effects and script extensions (behavior from the public EEex docs and from how mods call them).
//
// Hooks (addresses: docs and IEX-data/engine/win/verified_opc.json):
//   - every call of CGameSprite::ProcessEffectList (+ Linux tail jumps): after it returns, if the effect lists
//     were re-evaluated during the call, dispatch "OpcodeListsResolved" with the sprite;
//   - the CDerivedStats::operator= call inside ProcessEffectList that starts a re-evaluation: marks the sprite
//     and resets its extended stats to their defaults (opcode 401 effects then apply on top);
//   - inert effects' ApplyEffect slot: opcode 401 (extended stat), 402 (call the Lua global named by the resref),
//     404 / 405 (action bar overrides, lua/IEX_ActionbarOverride.lua), 406 (render as flying, flying_render.cpp);
//     OnRemove slot: 400 (script back), 407 (spell cast on removal);
//   - CGameSprite vtable AddEffect: opcode 403 screening (each 403 effect on the sprite gets
//     FN(op403, incoming, sprite); true blocks the incoming effect), then the round's save rolls (dice.cpp);
//   - EvaluateStatusTrigger vtable slots (sprite + other script objects): EEex_LuaTrigger, EEex_IsImmuneToOpcode;
//   - CGameAIBase::ExecuteAction (sprite default call + other objects' vtable slots): EEex_LuaAction.
#include "opcodes.h"
#include "game_files.h"

#include "callsite_hook.h"
#include "casting.h"
#include "dice.h"
#include "effects.h"
#include "engine_types.h"
#include "events.h"
#include "flying_render.h"
#include "haste_level.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "lua_objects.h"
#include "metamagic.h"
#include "op406_407_rules.h"
#include "platform_memory.h"
#include "reg_hook.h"

#include <cctype>
#include <chrono>
#include <climits>
#include <cstdio>
#include <cstring>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace iex {

namespace {

using Word = std::uintptr_t;

lua_State* g_L = nullptr;

// Script ids (ACTION.IDS / TRIGGER.IDS numbers EEex-built mods compile with).
constexpr std::uint16_t kActionLuaAction = 472;
constexpr std::uint16_t kTriggerLuaTrigger = 0x410E;
constexpr std::uint16_t kTriggerIsImmuneToOpcode = 0x410F;
// EEex_MatchObject(S:Chunk*) and EEex_MatchObjectEx(S:Chunk*,I:Nth*,I:Range*,I:Flags*X-MATOBJ) share these numbers
// (the plain form leaves the integers at 0).
constexpr std::uint16_t kTriggerMatchObject = 0x4110;
constexpr std::uint16_t kActionMatchObject = 473;
constexpr std::int16_t kActionDone = -1;

// CGameEffect fields: the saved effect record (EFF V2 layout, IESDP offsets) starts at +0 of the object on both
// builds, so these offsets are the EFF V2 file offsets.
constexpr std::size_t kEffTiming = 0x24, kEffDone = 0x114;  // m_done: past the record (both AddEffect copies)
constexpr std::size_t kEffOpcode = 0x10, kEffParam1 = 0x1c, kEffParam2 = 0x20, kEffRes = 0x30, kEffSave = 0x40,
                      kEffSpecial = 0x48, kEffSchool = 0x4c, kEffResist = 0x5c, kEffSourceType = 0x90,
                      kEffSourceRes = 0x94, kEffProjectile = 0xa0, kEffSlotNum = 0xa4, kEffSecondary = 0xd0, kEffParam3 = 0x60;
constexpr std::size_t kEffMinLevel = 0x54, kEffMaxLevel = 0x58, kEffAmount3Field = 0x64, kEffAmount4Field = 0x68, kEffAmount5Field = 0x6c,
                      kEffRes2 = 0x70, kEffRes3Field = 0x78, kEffSourceFlags = 0x9c, kEffScriptName = 0xa8,
                      kEffScriptNameSize = 32, kEffCasterLevel2 = 0xc8;
// CAITrigger (same on both builds, read from both EvaluateStatusTrigger copies): id +0, int1 +4, object +8,
// flags +0x20, string1 +0x30 (CString).
constexpr std::size_t kTrigInt1 = 0x4, kTrigObject = 0x8, kTrigInt2 = 0x24, kTrigInt3 = 0x28, kTrigString1 = 0x30;
// CAIAction: m_string1 +0x60 (types).
constexpr std::size_t kActInt1 = 0x50, kActInt2 = 0x54, kActInt3 = 0x58, kActString1 = 0x60;
constexpr std::uint8_t kObjectTypeSprite = 0x31;

template <typename T>
T Engine(const char* name)
{
    const std::uint32_t rva = engineTypes.Symbol(name);
    return rva ? reinterpret_cast<T>(EngineImageBase() + rva) : nullptr;
}

template <typename T>
T Read(Word address)
{
    T value;
    std::memcpy(&value, reinterpret_cast<const void*>(address), sizeof(T));
    return value;
}

void Put32(Word address, std::uint32_t v) { std::memcpy(reinterpret_cast<void*>(address), &v, 4); }

std::uint32_t FieldOffset(const char* type, const char* field)
{
    const TypeDesc* t = engineTypes.Get(type);
    std::uint32_t offset = 0;
    return t && t->Find(field, offset) ? offset : 0;
}

struct Offsets {
    std::uint32_t objectType = 0, id = 0, curAction = 0, tempStats = 0, timedList = 0, equipedList = 0;
    std::uint32_t listHead = 0, nodeNext = 0, nodeData = 0;
    bool ok = false;
} g_off;
std::uint32_t g_offArea = 0;  // CGameObject::m_pArea

bool LoadOffsets()
{
    g_off.objectType = FieldOffset("CGameObject", "m_objectType");
    g_off.id = FieldOffset("CGameObject", "m_id");
    g_off.curAction = FieldOffset("CGameAIBase", "m_curAction");
    g_off.tempStats = FieldOffset("CGameSprite", "m_tempStats");
    g_off.timedList = FieldOffset("CGameSprite", "m_timedEffectList");
    g_off.equipedList = FieldOffset("CGameSprite", "m_equipedEffectList");
    g_off.listHead = FieldOffset("CPtrList", "m_pNodeHead");
    g_offArea = FieldOffset("CGameObject", "m_pArea");
    g_off.nodeNext = 0;
    g_off.nodeData = 0x10;
    const TypeDesc* node = engineTypes.Get("CPtrList::CNode");
    std::uint32_t o = 0;
    if (node && node->Find("data", o))
        g_off.nodeData = o;
    g_off.ok = g_off.id && g_off.curAction && g_off.tempStats && g_off.timedList && g_off.equipedList && g_off.listHead;
    return g_off.ok;
}

bool IsSprite(Word object)
{
    return object && Read<std::uint8_t>(object + g_off.objectType) == kObjectTypeSprite;
}

std::int32_t ObjectId(Word object) { return Read<std::int32_t>(object + g_off.id); }

template <typename F>
void ForEachEffect(Word sprite, F&& fn)
{
    for (std::uint32_t listOffset : {g_off.timedList, g_off.equipedList}) {
        for (Word node = Read<Word>(sprite + listOffset + g_off.listHead); node; node = Read<Word>(node + g_off.nodeNext)) {
            const Word effect = Read<Word>(node + g_off.nodeData);
            if (effect && !fn(effect))
                return;
        }
    }
}

std::string ResRef(Word address)
{
    char buf[9] = {};
    std::memcpy(buf, reinterpret_cast<const void*>(address), 8);
    std::string s(buf);
    for (char& c : s)
        c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
    return s;
}

const char* CStringText(Word address)
{
    const char* p = Read<const char*>(address);
    return p ? p : "";
}

const TypeDesc* TypeOf(Word object)
{
    static const TypeDesc* sprite = engineTypes.Get("CGameSprite");
    static const TypeDesc* aiBase = engineTypes.Get("CGameAIBase");
    return IsSprite(object) ? sprite : aiBase;
}

// Calls the Lua global `name` with values pushed by `push` (returns the count); returns the first result's
// truth. Errors are logged.
template <typename P>
bool CallLua(const char* name, P&& push)
{
    if (!g_L)
        return false;
    lua_State* L = g_L;
    const int top = lua.gettop(L);
    lua.getglobal(L, name);
    if (lua.type(L, -1) != LUA_TFUNCTION) {
        static std::unordered_set<std::string> reported;
        if (reported.insert(name).second)
            Log("Opcode callback: Lua function %s not defined", name);
        lua.settop(L, top);
        return false;
    }
    const int nargs = push(L);
    bool result = false;
    if (lua.pcallk(L, nargs, 1, 0, 0, nullptr) == 0) {
        result = lua.toboolean(L, -1) != 0;
    } else {
        const char* err = lua.tolstring(L, -1, nullptr);
        Log("Lua error in %s: %s", name, err ? err : "(unknown)");
    }
    lua.settop(L, top);
    return result;
}

// --- Extended stats (opcode 401) ---

struct StatDef {
    std::int32_t min = INT_MIN, max = INT_MAX, def = 0;
};
constexpr int kFirstExtendedStat = 203;
std::vector<StatDef> g_statDefs;                                       // index: id - 203
std::unordered_map<std::int32_t, std::vector<std::int32_t>> g_stats;  // sprite id -> current values
std::unordered_map<std::int32_t, std::vector<std::int32_t>> g_base;   // sprite id -> permanent (timing 1) values
std::unordered_map<std::string, int> g_statIds;                       // STATS.IDS name (upper case) -> id, defined ones

std::FILE* OpenOverride(const char* name)
{
    // Game folder, any case (not the working directory: the game may be started from elsewhere).
    return std::fopen(GameFile(std::string("override/") + name).c_str(), "rb");
}

std::vector<std::vector<std::string>> ReadTokens(std::FILE* f)
{
    std::vector<std::vector<std::string>> lines;
    std::string text;
    char buf[4096];
    std::size_t n;
    while ((n = std::fread(buf, 1, sizeof(buf), f)) > 0)
        text.append(buf, n);
    std::fclose(f);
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
    return lines;
}

std::string Upper(std::string s)
{
    for (char& c : s)
        c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
    return s;
}

void LoadExtendedStats()
{
    g_statDefs.clear();
    g_statIds.clear();
    std::FILE* ids = OpenOverride("STATS.IDS");
    std::FILE* table = OpenOverride("X-STATS.2DA");  // optional: rows only set min / max / default
    if (!ids) {
        if (table)
            std::fclose(table);
        Log("Extended stats: no override STATS.IDS, none defined");
        return;
    }
    std::unordered_map<std::string, int> idOf;
    for (const auto& line : ReadTokens(ids)) {
        if (line.size() < 2)
            continue;
        char* end = nullptr;
        const long id = std::strtol(line[0].c_str(), &end, 0);
        if (end && *end == 0 && id >= kFirstExtendedStat && id < kFirstExtendedStat + 0x10000)
            idOf[Upper(line[1])] = static_cast<int>(id);
    }
    // Every STATS.IDS id from 203 on is a stat, with or without an X-STATS.2DA row: mods such as OlvynSpells only
    // append STATS.IDS (ME_SPIRIT_OF_POWER 691...) and read / set the stat with opcode 401 and EEex_GetActorStat.
    // Without a row: no clamping (whole int32 range) and default 0 (IEX's choice).
    int rows = 0;
    for (const auto& name_id : idOf) {
        const std::size_t index = static_cast<std::size_t>(name_id.second - kFirstExtendedStat);
        if (g_statDefs.size() <= index)
            g_statDefs.resize(index + 1);
        StatDef& d = g_statDefs[index];
        d.min = INT_MIN;
        d.max = INT_MAX;
        d.def = 0;
        g_statIds[name_id.first] = name_id.second;
    }
    const auto lines = table ? ReadTokens(table) : std::vector<std::vector<std::string>>();
    for (std::size_t i = 3; i < lines.size(); ++i) {  // 2DA V1.0 / default / column names
        const auto& row = lines[i];
        if (row.size() < 4)
            continue;
        auto it = idOf.find(Upper(row[0]));
        if (it == idOf.end())
            continue;
        StatDef& d = g_statDefs[static_cast<std::size_t>(it->second - kFirstExtendedStat)];
        d.min = static_cast<std::int32_t>(std::strtol(row[1].c_str(), nullptr, 0));
        d.max = static_cast<std::int32_t>(std::strtol(row[2].c_str(), nullptr, 0));
        d.def = static_cast<std::int32_t>(std::strtol(row[3].c_str(), nullptr, 0));
        ++rows;
    }
    Log("Extended stats: %d defined, %d with an X-STATS.2DA row (ids %d..%d)", static_cast<int>(idOf.size()), rows,
        kFirstExtendedStat, kFirstExtendedStat + static_cast<int>(g_statDefs.size()) - 1);
}

void ResetExtendedStats(Word sprite)
{
    if (g_statDefs.empty())
        return;
    const std::int32_t id = ObjectId(sprite);
    auto& values = g_stats[id];
    values.resize(g_statDefs.size());
    auto it = g_base.find(id);
    for (std::size_t i = 0; i < g_statDefs.size(); ++i)
        values[i] = it != g_base.end() && i < it->second.size() ? it->second[i] : g_statDefs[i].def;
}

std::vector<std::int32_t>& Values(std::unordered_map<std::int32_t, std::vector<std::int32_t>>& table, std::int32_t id)
{
    auto& values = table[id];
    if (values.size() != g_statDefs.size()) {
        const std::size_t old = values.size();
        values.resize(g_statDefs.size());
        for (std::size_t i = old; i < values.size(); ++i)
            values[i] = g_statDefs[i].def;
    }
    return values;
}

bool ExtendedStat(std::int32_t spriteId, int stat, std::int32_t& value)
{
    if (stat < kFirstExtendedStat || static_cast<std::size_t>(stat - kFirstExtendedStat) >= g_statDefs.size())
        return false;
    const std::size_t index = static_cast<std::size_t>(stat - kFirstExtendedStat);
    auto it = g_stats.find(spriteId);
    value = it != g_stats.end() && index < it->second.size() ? it->second[index] : g_statDefs[index].def;
    HasteStatOverride(spriteId, stat, value);  // IEX_HASTE_LEVEL: computed after each effect pass (haste_level.h)
    return true;
}

void Modify(std::vector<std::int32_t>& values, std::size_t index, Word effect)
{
    const std::int64_t amount = Read<std::int32_t>(effect + kEffParam1);
    std::int64_t v = values[index];
    switch (Read<std::uint32_t>(effect + kEffParam2)) {
    case 0: v += amount; break;
    case 1: v = amount; break;
    case 2: v = v * amount / 100; break;
    default: return;
    }
    const StatDef& d = g_statDefs[index];
    if (v < d.min)
        v = d.min;
    if (v > d.max)
        v = d.max;
    values[index] = static_cast<std::int32_t>(v);
}

// Timing 1 (permanent) changes the creature's permanent value too (kept until the game is closed).
void ApplyExtendedStat(Word effect, Word sprite, bool permanent)
{
    const std::int32_t stat = Read<std::int32_t>(effect + kEffSpecial);
    if (stat < kFirstExtendedStat || static_cast<std::size_t>(stat - kFirstExtendedStat) >= g_statDefs.size())
        return;
    const std::size_t index = static_cast<std::size_t>(stat - kFirstExtendedStat);
    const std::int32_t id = ObjectId(sprite);
    if (permanent)
        Modify(Values(g_base, id), index, effect);
    Modify(Values(g_stats, id), index, effect);
}

// --- Inert effects' ApplyEffect (opcodes the engine does not know) ---

// --- Script levels (opcode 400, EEex_AIBase_SetScriptLevelResRef) ---

// CGameAIBase script slot of each SCRLEV.IDS level (CGameAIBase::SetScript switch: 0 override, 1 area, 2 specifics,
// 4 class, 5 race, 6 general, 7 default; 3 has no slot of its own here).
constexpr const char* kScriptFields[8] = {"m_overrideScript", "m_areaScript", "m_specificsScript", nullptr,
                                          "m_classScript", "m_raceScript", "m_generalScript", "m_defaultScript"};
constexpr const char* kScriptCtor = "_ZN9CAIScriptC1E7CResRefi";  // CAIScript(CResRef name, int playerScript)
constexpr std::size_t kScriptSize = 0x40;
std::uint64_t g_setScriptSlot = 0;  // CGameAIBase vtable: SetScript(short level, CAIScript*)

std::string ScriptLevelResRef(Word aiBase, int level)
{
    if (level < 0 || level > 7 || !kScriptFields[level])
        return std::string();
    const std::uint32_t offset = FieldOffset("CGameAIBase", kScriptFields[level]);
    const Word script = offset ? Read<Word>(aiBase + offset) : 0;
    return script ? ResRef(script) : std::string();
}

// Gives level `level` of the script object a new script `resref` (empty: an empty script, the slot runs nothing;
// the engine's SetScript needs a script object). The engine deletes the previous one.
bool SetScriptLevel(Word aiBase, int level, const std::string& resref, bool playerScript)
{
    const auto ctor = Engine<void (*)(Word, std::uint64_t, int)>(kScriptCtor);
    const auto alloc = Engine<void* (*)(std::size_t)>("SDL_malloc");
    if (!aiBase || !ctor || !alloc || !g_setScriptSlot || level < 0 || level > 7)
        return false;
    const Word script = reinterpret_cast<Word>(alloc(kScriptSize));
    if (!script)
        return false;
    std::uint64_t name = 0;  // CResRef: 8 chars, zero padded, passed by value in one register on both ABIs
    std::memcpy(&name, resref.data(), resref.size() < 8 ? resref.size() : 8);
    ctor(script, name, playerScript ? 1 : 0);
    const Word vtable = Read<Word>(aiBase);
    reinterpret_cast<void (*)(Word, Word, Word)>(Read<Word>(vtable + g_setScriptSlot))(
        aiBase, static_cast<Word>(static_cast<std::uint16_t>(level)), script);
    return true;
}

// Opcode 400 (Set Temporary AI Script): like opcode 82, but the script the level had is put back when the effect
// ends. The previous resref is kept in the effect itself (m_res3; m_effectAmount5 = kOp400Applied once applied), so
// it survives a save and reload.
constexpr std::size_t kEffAmount5 = 0x6c, kEffRes3 = 0x78;
constexpr std::uint32_t kOp400Applied = 0x49455834;  // 'IEX4'

void ApplyTemporaryScript(Word effect, Word sprite)
{
    if (Read<std::uint32_t>(effect + kEffAmount5) == kOp400Applied)
        return;
    const int level = static_cast<std::int16_t>(Read<std::uint32_t>(effect + kEffParam2));
    const std::string previous = ScriptLevelResRef(sprite, level);
    char saved[8] = {};
    std::memcpy(saved, previous.data(), previous.size() < 8 ? previous.size() : 8);
    std::memcpy(reinterpret_cast<void*>(effect + kEffRes3), saved, 8);
    Put32(effect + kEffAmount5, kOp400Applied);
    SetScriptLevel(sprite, level, ResRef(effect + kEffRes), false);
}

bool g_actionbarOverrides = false;  // an opcode 404 / 405 effect was applied (the action bar starts checking)
Word g_baseOnRemove = 0;
std::uint64_t g_onRemoveSlot = 0;

// --- Opcode 407 (cast a spell when the effect is removed) ---
// The inert effect does nothing while active. Its OnRemove (called by the engine only when an effect really ends,
// see op407::QueuesSpell) queues its resource; the queue is cast after the running ProcessEffectList call returns,
// outside every engine walk of the effect lists, as an opcode 146 effect (parameter 2 = 2: cast at once at the caster
// level in parameter 1, no casting animation) the creature applies to itself.

std::vector<op407::Pending> g_pending407;
op407::Limiter g_limit407;
bool g_flushing407 = false;
std::uint64_t g_queued407 = 0, g_cast407 = 0, g_dropped407 = 0;
std::string g_last407;
constexpr std::size_t kEffCasterLevel = 0xc8;

void QueueOnRemoveSpell(Word effect, Word sprite)
{
    const std::string spell = ResRef(effect + kEffRes);
    const bool inArea = g_offArea && Read<Word>(sprite + g_offArea) != 0;
    if (!op407::QueuesSpell(407, spell, IsSprite(sprite), inArea))
        return;
    op407::Pending p;
    p.sprite = ObjectId(sprite);
    p.spell = spell;
    p.level = op407::CastLevel(Read<std::int32_t>(effect + kEffCasterLevel));
    g_pending407.push_back(p);
    ++g_queued407;
}

Word SpriteOfId(std::int32_t id)
{
    static const auto getShare = Engine<std::uint8_t (*)(int, Word*, bool)>(
        "_ZN16CGameObjectArray8GetShareEiPP11CGameObjectb");
    Word object = 0;
    if (id == -1 || !getShare || getShare(id, &object, false) != 0)
        return 0;
    return IsSprite(object) ? object : 0;
}

// The creature casts `spell` on itself: opcode 146, parameter 2 = 2, through the sprite's (hooked) AddEffect, timed
// list, resolved at once (as EEex_GameObject_ApplyEffect does).
void CastOnSelf(Word sprite, const op407::Pending& p)
{
    static std::uint64_t addEffectSlot = 0;
    if (!addEffectSlot && !engineTypes.Const("IEX.vt.AddEffect", addEffectSlot))
        return;
    std::uint8_t item[0x30] = {};
    const std::uint16_t opcode = 146;
    std::memcpy(item + 0x0, &opcode, 2);
    item[0x2] = 1;                                 // target: self
    std::memcpy(item + 0x4, &p.level, 4);          // parameter 1: caster level
    const std::uint32_t mode = 2;                  // parameter 2: cast at once at that level
    std::memcpy(item + 0x8, &mode, 4);
    item[0xc] = 1;                                 // timing: instant / permanent
    item[0xd] = 2;                                 // not dispellable, bypasses magic resistance
    item[0x12] = 100;                              // probability 0..100
    std::memcpy(item + 0x14, p.spell.data(), p.spell.size() < 8 ? p.spell.size() : 8);
    const std::int32_t none[2] = {-1, -1};
    const Word effect = DecodeEffectAny(reinterpret_cast<Word>(item), reinterpret_cast<Word>(none),
                                        static_cast<Word>(static_cast<std::uint32_t>(p.sprite)),
                                        reinterpret_cast<Word>(none),
                                        static_cast<Word>(static_cast<std::uint32_t>(p.sprite)));
    if (!effect)
        return;
    const Word vtable = Read<Word>(sprite);
    reinterpret_cast<void (*)(Word, Word, Word, Word, Word)>(Read<Word>(vtable + addEffectSlot))(sprite, effect, 1, 0, 1);
}

// CInfGame::m_worldTime (game ticks; 0 when unknown).
std::int32_t CurrentGameTime()
{
    static const std::uint32_t chitinRva = engineTypes.Symbol("g_pBaldurChitin");
    static const std::uint32_t gameOffset = FieldOffset("CBaldurChitin", "m_pObjectGame");
    static const std::uint32_t timeOffset = FieldOffset("CInfGame", "m_worldTime");
    if (!chitinRva || !gameOffset || !timeOffset)
        return 0;
    const Word chitin = Read<Word>(EngineImageBase() + chitinRva);
    const Word game = chitin ? Read<Word>(chitin + gameOffset) : 0;
    return game ? Read<std::int32_t>(game + timeOffset) : 0;
}

void FlushOnRemoveSpells()
{
    if (g_flushing407 || g_pending407.empty())
        return;
    g_flushing407 = true;
    // A cast may remove more 407 effects (its own opcode 321...): those wait for the next flush.
    std::vector<op407::Pending> batch;
    batch.swap(g_pending407);
    const std::int32_t tick = CurrentGameTime();
    for (const op407::Pending& p : batch) {
        const Word sprite = SpriteOfId(p.sprite);
        if (!sprite || (g_offArea && !Read<Word>(sprite + g_offArea)))
            continue;
        if (!g_limit407.Allow(p.sprite, p.spell, tick)) {
            if (g_dropped407++ < 10)
                Log("Opcode 407: %s cast again by creature %d in the same tick, dropped (loop guard)",
                    p.spell.c_str(), p.sprite);
            continue;
        }
        CastOnSelf(sprite, p);
        ++g_cast407;
        g_last407 = p.spell;
    }
    g_flushing407 = false;
}

Word InertOnRemove(Word effect, Word sprite)
{
    if (effect && sprite && Read<std::uint32_t>(effect + kEffOpcode) == 407)
        QueueOnRemoveSpell(effect, sprite);
    if (effect && sprite && Read<std::uint32_t>(effect + kEffOpcode) == 400 &&
        Read<std::uint32_t>(effect + kEffAmount5) == kOp400Applied) {
        Put32(effect + kEffAmount5, 0);
        const int level = static_cast<std::int16_t>(Read<std::uint32_t>(effect + kEffParam2));
        SetScriptLevel(sprite, level, ResRef(effect + kEffRes3), false);
    }
    return g_baseOnRemove ? reinterpret_cast<Word (*)(Word, Word)>(g_baseOnRemove)(effect, sprite) : 0;
}

Word InertApplyEffect(Word effect, Word sprite)
{
    if (!effect || !sprite)
        return 1;
    // Timing 1 (permanent): applied once, then the engine drops the effect (m_done). Set after the call: a 402
    // function sees m_done as the engine left it (Radiant and Negative Energy's M_MOEN.lua returns at once when
    // m_done is already set, and sets it itself).
    const bool permanent = Read<std::uint32_t>(effect + kEffTiming) == 1;
    const std::uint32_t opcode = Read<std::uint32_t>(effect + kEffOpcode);
    switch (opcode) {
    case 400:
        if (IsSprite(sprite))
            ApplyTemporaryScript(effect, sprite);
        break;
    case 401:
        ApplyExtendedStat(effect, sprite, permanent);
        break;
    case 404:  // override button type / index: lua/IEX_ActionbarOverride.lua reads the effects
    case 405:
        g_actionbarOverrides = true;
        break;
    case 406:
        FlyingRenderApply(effect, sprite);
        break;
    case 402: {
        const std::string fn = ResRef(effect + kEffRes);
        if (!fn.empty())
            CallLua(fn.c_str(), [&](lua_State* L) {
                PushObject(L, effect, engineTypes.Get("CGameEffect"));
                PushObject(L, sprite, engineTypes.Get("CGameSprite"));
                return 2;
            });
        break;
    }
    default:
        break;
    }
    if (permanent && (opcode == 401 || opcode == 402))
        Put32(effect + kEffDone, 1);
    return 1;
}

// --- Extended stats read by the engine (CDerivedStats::GetAtOffset) ---
// Every engine read of a STATS.IDS stat by number goes through CDerivedStats::GetAtOffset(this, short stat): the
// CheckStat / CheckStatGT / CheckStatLT triggers (scripts and dialogues), TOKENTXT.2DA tokens, SPLPROT.2DA rows
// (opcodes 318 / 324 / 326), the item comparison rating, IEX_GetStat. Its switch has no case past 202 (an unsigned
// `stat > 202` jump to `return 0`), so an X-STATS.2DA stat (opcode 401) always read 0 there: a mod checking
// CheckStatGT(Player1,0,IS_SHADOW_ADEPT) never saw it. IEX sends that out-of-range jump (IEX_Site_StatRangeJump, a
// `ja rel32`) to a trampoline of its own: an X-STATS.2DA id gets IEX's value for the creature owning the stats, any
// other id still 0. Ids 0..202 never leave the engine's switch (no cost on the usual path).
// Fallback when that site is missing: only the SPLPROT call (IEX_Site_SplprotStat) is redirected, as before.

Word g_getAtOffset = 0;
std::uint32_t g_offDerived = 0;
std::unordered_set<Word> g_spriteAddrs;  // every sprite whose effect lists were re-evaluated (HookStatsCopy)

// The sprite owning `stats` (its m_derivedStats or m_tempStats), 0 for any other CDerivedStats (a copy, the bonus
// stats...). Only addresses of known sprites are read, so a CDerivedStats outside a sprite is never misread.
Word SpriteOfStats(Word stats)
{
    if (g_offDerived && stats > g_offDerived) {
        const Word a = stats - g_offDerived;
        if (g_spriteAddrs.count(a) && IsSprite(a))
            return a;
    }
    if (g_off.tempStats && stats > g_off.tempStats) {
        const Word b = stats - g_off.tempStats;
        if (g_spriteAddrs.count(b) && IsSprite(b))
            return b;
    }
    return 0;
}

bool IsExtendedStatId(int id)
{
    return id >= kFirstExtendedStat && static_cast<std::size_t>(id - kFirstExtendedStat) < g_statDefs.size();
}

// Value of extended stat `id` in `stats`; false for other ids or stats that belong to no known sprite.
bool StatsExtendedValue(Word stats, int id, std::int32_t& value)
{
    if (!IsExtendedStatId(id))
        return false;
    const Word sprite = SpriteOfStats(stats);
    return sprite && ExtendedStat(ObjectId(sprite), id, value);
}

// GetAtOffset's out-of-range path: registers as at the function's entry (the jump follows `cmp stat, 202`).
void HandleStatOutOfRange(RegContext& ctx, const RegHookSite&)
{
#ifdef _WIN32
    const Word stats = static_cast<Word>(ctx.rcx);
    const auto id = static_cast<std::int16_t>(ctx.rdx);
#else
    const Word stats = static_cast<Word>(ctx.rdi);
    const auto id = static_cast<std::int16_t>(ctx.rsi);
#endif
    std::int32_t value = 0;
    if (!StatsExtendedValue(stats, id, value))
        value = 0;
    ctx.rax = static_cast<std::uint32_t>(value);
}

// The out-of-range `ja rel32` (0F 87) of GetAtOffset at `site` must jump to `xor eax, eax; ret` (31/33 C0 C3); it is
// sent to a trampoline: a register-context hook (HookCodeSiteRegs, 5 bytes) then `ret`, which returns to
// GetAtOffset's caller with the handler's eax.
bool InstallStatRangeJump(Word site)
{
    const auto* b = reinterpret_cast<const std::uint8_t*>(site);
    if (b[0] != 0x0F || b[1] != 0x87) {
        Log("Extended stats: GetAtOffset range jump at +0x%llx is not a ja rel32 (%02x %02x)",
            static_cast<unsigned long long>(site - EngineImageBase()), b[0], b[1]);
        return false;
    }
    const Word target = site + 6 + static_cast<Word>(static_cast<std::intptr_t>(Read<std::int32_t>(site + 2)));
    const auto* t = reinterpret_cast<const std::uint8_t*>(target);
    if ((t[0] != 0x31 && t[0] != 0x33) || t[1] != 0xC0 || t[2] != 0xC3) {  // GCC 31 C0, MSVC 33 C0
        Log("Extended stats: GetAtOffset range jump target +0x%llx is not `xor eax, eax; ret` (patched by another mod?)",
            static_cast<unsigned long long>(target - EngineImageBase()));
        return false;
    }
    auto* tramp = static_cast<std::uint8_t*>(platform::AllocExecNear(site, 8));
    if (!tramp)
        return false;
    const std::uint8_t code[6] = {0x90, 0x90, 0x90, 0x90, 0x90, 0xC3};  // 5 bytes for the hook's call, then ret
    std::memcpy(tramp, code, sizeof(code));
    if (!HookCodeSiteRegs(reinterpret_cast<Word>(tramp), 5, &HandleStatOutOfRange, nullptr, 0))
        return false;
    const std::int64_t rel = reinterpret_cast<std::int64_t>(tramp) - static_cast<std::int64_t>(site + 6);
    if (rel < INT32_MIN || rel > INT32_MAX)
        return false;
    const auto rel32 = static_cast<std::int32_t>(rel);
    return platform::PatchCode(reinterpret_cast<void*>(site + 2), &rel32, 4);
}

// CDerivedStats::GetAtOffset(this, short stat) -> int, at the SPLPROT stat read (fallback only).
Word HookSplprotStat(Word stats, Word stat)
{
    std::int32_t value = 0;
    if (StatsExtendedValue(stats, static_cast<std::int16_t>(stat), value))
        return static_cast<Word>(static_cast<std::uint32_t>(value));
    return reinterpret_cast<Word (*)(Word, Word)>(g_getAtOffset)(stats, stat);
}

// "range jump" (every engine read), "SPLPROT only" (fallback) or nullptr (neither site in the description).
const char* InstallEngineStatReads()
{
    const Word base = EngineImageBase();
    g_offDerived = FieldOffset("CGameSprite", "m_derivedStats");
    const std::uint32_t fn = engineTypes.Symbol("_ZN13CDerivedStats11GetAtOffsetEs");
    if (!g_offDerived || !g_off.tempStats || !fn)
        return nullptr;
    g_getAtOffset = base + fn;
    if (const std::uint32_t jump = engineTypes.Symbol("IEX_Site_StatRangeJump"); jump && InstallStatRangeJump(base + jump))
        return "every engine read (GetAtOffset range jump)";
    const std::uint32_t site = engineTypes.Symbol("IEX_Site_SplprotStat");
    if (site && HookCallSite(base + site, g_getAtOffset, reinterpret_cast<const void*>(&HookSplprotStat)))
        return "SPLPROT only (GetAtOffset range jump not hooked)";
    return nullptr;
}

// --- Effect lists resolved ---

constexpr const char* kProcessEffectList = "_ZN11CGameSprite17ProcessEffectListEi";
constexpr const char* kStatsCopy = "_ZN13CDerivedStatsaSERKS_";
std::unordered_set<Word> g_reevaluated;  // sprites whose lists were re-evaluated in the current call
std::unordered_set<Word> g_dispatching;  // sprites whose listeners are running (no re-entry)

std::uint64_t g_effectPasses = 0;

Word HookStatsCopy(Word dst, Word src)
{
    const Word result = Engine<Word (*)(Word, Word)>(kStatsCopy)(dst, src);
    ++g_effectPasses;
    const Word sprite = dst - g_off.tempStats;
    g_reevaluated.insert(sprite);
    g_spriteAddrs.insert(sprite);
    ResetExtendedStats(sprite);
    FlyingRenderBeginPass(sprite);
    return result;
}

// Profiling (IEX_PerfCounters, tools/speedtest "perf" phase): off unless asked for, one flag test per call then.
struct PerfCounters {
    bool on = false;
    std::uint64_t calls = 0, reevals = 0;
    double totalUs = 0, dispatchUs = 0;
};
PerfCounters g_perf;

double PerfNowUs()
{
    using Clock = std::chrono::steady_clock;
    static const Clock::time_point start = Clock::now();
    return std::chrono::duration<double, std::micro>(Clock::now() - start).count();
}

void DispatchListsResolved(Word sprite)
{
    g_dispatching.insert(sprite);
    static const TypeDesc* const spriteType = engineTypes.Get("CGameSprite");
    DispatchObjectEvent("OpcodeListsResolved", sprite, spriteType);
    g_dispatching.erase(sprite);
}

// Stats IEX computes from the re-evaluated ones, before the OpcodeListsResolved listeners see the sprite:
// IEX_HASTE_LEVEL (haste_level.h), the silence / spell failure stats (metamagic.h).
void AfterEffectPass(Word sprite)
{
    MetaAfterEffectPass(sprite);
    HasteAfterEffectPass(sprite);
}

Word HookProcessEffectList(Word sprite, Word arg)
{
    const auto engineCall = Engine<Word (*)(Word, Word)>(kProcessEffectList);
    if (!g_perf.on) {
        const Word result = engineCall(sprite, arg);
        if (g_reevaluated.erase(sprite)) {
            AfterEffectPass(sprite);
            if (!g_dispatching.count(sprite))
                DispatchListsResolved(sprite);
        }
        FlushOnRemoveSpells();
        return result;
    }
    const double t0 = PerfNowUs();
    const Word result = engineCall(sprite, arg);
    ++g_perf.calls;
    const bool reevaluated = g_reevaluated.erase(sprite) != 0;
    if (reevaluated)
        AfterEffectPass(sprite);
    if (reevaluated && !g_dispatching.count(sprite)) {
        ++g_perf.reevals;
        const double t1 = PerfNowUs();
        DispatchListsResolved(sprite);
        g_perf.dispatchUs += PerfNowUs() - t1;
    }
    g_perf.totalUs += PerfNowUs() - t0;
    FlushOnRemoveSpells();
    return result;
}

// IEX_PerfNow() -> microseconds (float), for timing Lua code.
int LuaPerfNow(lua_State* L)
{
    lua.pushnumber(L, PerfNowUs());
    return 1;
}

// IEX_PerfCounters(true) resets and starts counting; IEX_PerfCounters(false) stops and returns
// ProcessEffectList calls, re-evaluations, total us (dispatch included), us in the OpcodeListsResolved dispatch.
int LuaPerfCounters(lua_State* L)
{
    const bool on = lua.toboolean(L, 1) != 0;
    if (on) {
        g_perf = PerfCounters{};
        g_perf.on = true;
        return 0;
    }
    g_perf.on = false;
    lua.pushnumber(L, static_cast<double>(g_perf.calls));
    lua.pushnumber(L, static_cast<double>(g_perf.reevals));
    lua.pushnumber(L, g_perf.totalUs);
    lua.pushnumber(L, g_perf.dispatchUs);
    return 4;
}

// Linux tail jumps (E9) to ProcessEffectList are hooked with HookJumpSite (callsite_hook.h).

// --- vtable slots ---

// Replaces the function pointer in the vtable slot named `slotName` (description symbol = slot address).
// Returns the previous pointer (0 if not done).
Word HookSlot(const char* slotName, const void* replacement)
{
    const std::uint32_t rva = engineTypes.Symbol(slotName);
    if (!rva)
        return 0;
    const Word slot = EngineImageBase() + rva;
    const Word original = Read<Word>(slot);
    if (!original)
        return 0;
    const Word value = reinterpret_cast<Word>(replacement);
    return platform::PatchCode(reinterpret_cast<void*>(slot), &value, sizeof(value)) ? original : 0;
}

// Hooks the numbered slots `prefix_0`.. that all hold the same function; returns it.
Word HookSlotFamily(const char* prefix, const void* replacement, int& count)
{
    Word original = 0;
    count = 0;
    for (int i = 0; i < 16; ++i) {
        const std::string name = std::string(prefix) + "_" + std::to_string(i);
        const std::uint32_t rva = engineTypes.Symbol(name);
        if (!rva)
            continue;
        const Word current = Read<Word>(EngineImageBase() + rva);
        if (original && current != original) {
            Log("%s holds 0x%llx, not the family's function, skipped", name.c_str(),
                static_cast<unsigned long long>(current - EngineImageBase()));
            continue;
        }
        const Word previous = HookSlot(name.c_str(), replacement);
        if (previous) {
            original = previous;
            ++count;
        }
    }
    return original;
}

// --- Opcode 403 (screen incoming effects) ---

Word g_spriteAddEffect = 0;
int g_deleteSlot = 0;  // byte offset of the deleting destructor in effect vtables

void DeleteEffect(Word effect)
{
    const Word vtable = Read<Word>(effect);
    reinterpret_cast<void (*)(Word, Word)>(Read<Word>(vtable + g_deleteSlot))(effect, 1);
}

void HookSpriteAddEffect(Word sprite, Word effect, Word list, Word noSave, Word immediate)
{
    if (effect && g_L) {
        std::vector<Word> screens;
        ForEachEffect(sprite, [&](Word e) {
            if (Read<std::uint32_t>(e + kEffOpcode) == 403)
                screens.push_back(e);
            return true;
        });
        for (Word screen : screens) {
            const std::string fn = ResRef(screen + kEffRes);
            if (fn.empty())
                continue;
            const bool block = CallLua(fn.c_str(), [&](lua_State* L) {
                PushObject(L, screen, engineTypes.Get("CGameEffect"));
                PushObject(L, effect, engineTypes.Get("CGameEffect"));
                PushObject(L, sprite, engineTypes.Get("CGameSprite"));
                return 3;
            });
            if (block) {
                DeleteEffect(effect);
                return;
            }
        }
    }
    if (effect) {
        DiceBeforeAddEffect(sprite);  // the round's saving throws: advantage / disadvantage / bonus die (dice.h)
        CastingBeforeAddEffect(sprite, effect);  // arcane / divine combo: save penalty (casting.h)
    }
    // Spell penetration: the round's magic resistance roll is raised for this effect's CheckAdd only (metamagic.h).
    const MetaAddEffectState meta = MetaBeforeAddEffect(sprite, effect);
    reinterpret_cast<void (*)(Word, Word, Word, Word, Word)>(g_spriteAddEffect)(sprite, effect, list, noSave, immediate);
    MetaAfterAddEffect(meta);
}

// --- Triggers ---

Word g_spriteEvalTrigger = 0;
Word g_baseEvalTrigger = 0;

bool IsMyself(Word objectType)
{
    // CAIObjectType: EA/General/Race/Class +8..+0xb, Instance +0xc, SpecialCase[5] +0x10, Specifics/Gender/Align
    // +0x15..+0x17. "Myself" = object function 1 alone.
    const auto* p = reinterpret_cast<const std::uint8_t*>(objectType);
    if (p[0x10] != 1 || p[0x11] || p[0x12] || p[0x13] || p[0x14])
        return false;
    for (int i = 0x8; i <= 0xb; ++i)
        if (p[i])
            return false;
    return p[0x15] == 0 && p[0x16] == 0 && p[0x17] == 0;
}

bool ImmuneToOpcode(Word sprite, std::uint32_t opcode)
{
    bool immune = false;
    ForEachEffect(sprite, [&](Word e) {
        if (Read<std::uint32_t>(e + kEffOpcode) == 101 && Read<std::uint32_t>(e + kEffParam2) == opcode)
            immune = true;
        return !immune;
    });
    return immune;
}

// Returns true and sets `result` when the trigger is one of ours.
bool EvaluateOurTrigger(Word self, Word trigger, Word& result)
{
    const auto id = Read<std::uint16_t>(trigger);
    if (id == kTriggerLuaTrigger) {
        const char* chunk = CStringText(trigger + kTrigString1);
        result = CallLua("IEX_Opcode_LuaTrigger", [&](lua_State* L) {
            lua.pushstring(L, chunk);
            PushObject(L, self, TypeOf(self));
            return 2;
        }) ? 1 : 0;
        return true;
    }
    if (id == kTriggerMatchObject) {
        const char* chunk = CStringText(trigger + kTrigString1);
        result = CallLua("IEX_Opcode_MatchObject", [&](lua_State* L) {
            lua.pushstring(L, chunk);
            PushObject(L, self, TypeOf(self));
            lua.pushinteger(L, Read<std::int32_t>(trigger + kTrigInt1));
            lua.pushinteger(L, Read<std::int32_t>(trigger + kTrigInt2));
            lua.pushinteger(L, Read<std::int32_t>(trigger + kTrigInt3));
            return 5;
        }) ? 1 : 0;
        return true;
    }
    if (id == kTriggerIsImmuneToOpcode) {
        const Word target = IsMyself(trigger + kTrigObject) ? self : 0;
        result = target && IsSprite(target) &&
                 ImmuneToOpcode(target, static_cast<std::uint32_t>(Read<std::int32_t>(trigger + kTrigInt1))) ? 1 : 0;
        return true;
    }
    return false;
}

Word HookSpriteEvalTrigger(Word self, Word trigger)
{
    Word result = 0;
    if (EvaluateOurTrigger(self, trigger, result))
        return result;
    return reinterpret_cast<Word (*)(Word, Word)>(g_spriteEvalTrigger)(self, trigger);
}

Word HookBaseEvalTrigger(Word self, Word trigger)
{
    Word result = 0;
    if (EvaluateOurTrigger(self, trigger, result))
        return result;
    return reinterpret_cast<Word (*)(Word, Word)>(g_baseEvalTrigger)(self, trigger);
}

// --- Actions ---

constexpr const char* kBaseExecuteAction = "_ZN11CGameAIBase13ExecuteActionEv";
Word g_baseExecuteAction = 0;

Word HookBaseExecuteAction(Word self)
{
    const Word action = self + g_off.curAction;
    if (Read<std::uint16_t>(action) == kActionLuaAction) {
        const char* chunk = CStringText(action + kActString1);
        CallLua("IEX_Opcode_LuaAction", [&](lua_State* L) {
            lua.pushstring(L, chunk);
            PushObject(L, self, TypeOf(self));
            return 2;
        });
        return static_cast<Word>(static_cast<std::uint16_t>(kActionDone));
    }
    if (Read<std::uint16_t>(action) == kActionMatchObject) {
        const char* chunk = CStringText(action + kActString1);
        CallLua("IEX_Opcode_MatchObject", [&](lua_State* L) {
            lua.pushstring(L, chunk);
            PushObject(L, self, TypeOf(self));
            lua.pushinteger(L, Read<std::int32_t>(action + kActInt1));
            lua.pushinteger(L, Read<std::int32_t>(action + kActInt2));
            lua.pushinteger(L, Read<std::int32_t>(action + kActInt3));
            return 5;
        });
        return static_cast<Word>(static_cast<std::uint16_t>(kActionDone));
    }
    return reinterpret_cast<Word (*)(Word)>(g_baseExecuteAction)(self);
}

// --- Lua functions ---

lua_Integer FieldInt(lua_State* L, int t, const char* key, lua_Integer def)
{
    lua.getfield(L, t, key);
    lua_Integer v = def;
    const int type = lua.type(L, -1);
    if (type == LUA_TNUMBER)
        v = lua.tointegerx(L, -1, nullptr);
    else if (type == LUA_TBOOLEAN)
        v = lua.toboolean(L, -1);
    lua.settop(L, -2);
    return v;
}

bool FieldResRef(lua_State* L, int t, const char* key, char out[8])
{
    lua.getfield(L, t, key);
    bool found = false;
    if (lua.type(L, -1) == LUA_TSTRING) {
        const char* s = lua.tolstring(L, -1, nullptr);
        std::memset(out, 0, 8);
        for (int i = 0; i < 8 && s && s[i]; ++i)
            out[i] = static_cast<char>(std::toupper(static_cast<unsigned char>(s[i])));
        found = true;
    }
    lua.settop(L, -2);
    return found;
}

bool FieldPresent(lua_State* L, int t, const char* key)
{
    lua.getfield(L, t, key);
    const bool present = lua.type(L, -1) != LUA_TNIL;
    lua.settop(L, -2);
    return present;
}

template <typename T>
void Put(std::uint8_t* base, std::size_t offset, lua_Integer v)
{
    const T x = static_cast<T>(v);
    std::memcpy(base + offset, &x, sizeof(T));
}

// IEX_ApplyEffect(object, table): EEex_GameObject_ApplyEffect. Builds an item effect from the table, decodes it
// like the engine and adds it to the creature (timed list, resolved now).
int LuaApplyEffect(lua_State* L)
{
    const Word object = ToObjectAddress(L, 1);
    if (!object || lua.type(L, 2) != LUA_TTABLE)
        LuaError(L, "EEex_GameObject_ApplyEffect: object and table expected");
    if (!IsSprite(object))
        return 0;  // only creatures hold effect lists

    std::uint8_t item[0x30] = {};
    Put<std::uint16_t>(item, 0x0, FieldInt(L, 2, "effectID", 0));
    Put<std::uint8_t>(item, 0x2, FieldInt(L, 2, "targetType", 1));
    Put<std::uint8_t>(item, 0x3, FieldInt(L, 2, "spellLevel", 0));
    Put<std::int32_t>(item, 0x4, FieldInt(L, 2, "effectAmount", 0));
    Put<std::uint32_t>(item, 0x8, FieldInt(L, 2, "dwFlags", 0));
    Put<std::uint16_t>(item, 0xc, FieldInt(L, 2, "durationType", 0));
    Put<std::uint32_t>(item, 0xe, FieldInt(L, 2, "duration", 0));
    Put<std::uint8_t>(item, 0x12, FieldInt(L, 2, "probabilityUpper", 100));
    Put<std::uint8_t>(item, 0x13, FieldInt(L, 2, "probabilityLower", 0));
    char res[8];
    if (FieldResRef(L, 2, "res", res))
        std::memcpy(item + 0x14, res, 8);
    Put<std::int32_t>(item, 0x1c, FieldInt(L, 2, "numDice", 0));
    Put<std::int32_t>(item, 0x20, FieldInt(L, 2, "diceSize", 0));
    Put<std::uint32_t>(item, 0x24, FieldInt(L, 2, "noSave", 0) ? 0 : FieldInt(L, 2, "savingThrow", 0));
    Put<std::int32_t>(item, 0x28, FieldInt(L, 2, "saveMod", 0));
    Put<std::int32_t>(item, 0x2c, FieldInt(L, 2, "special", 0));

    const std::int32_t source[2] = {static_cast<std::int32_t>(FieldInt(L, 2, "sourceX", -1)),
                                    static_cast<std::int32_t>(FieldInt(L, 2, "sourceY", -1))};
    const std::int32_t target[2] = {static_cast<std::int32_t>(FieldInt(L, 2, "targetX", -1)),
                                    static_cast<std::int32_t>(FieldInt(L, 2, "targetY", -1))};
    const auto sourceId = static_cast<std::int32_t>(FieldInt(L, 2, "sourceID", -1));
    const auto sourceTarget = static_cast<std::int32_t>(FieldInt(L, 2, "sourceTarget", -1));

    const Word effect = DecodeEffectAny(reinterpret_cast<Word>(item), reinterpret_cast<Word>(source),
                                        static_cast<Word>(static_cast<std::uint32_t>(sourceId)),
                                        reinterpret_cast<Word>(target),
                                        static_cast<Word>(static_cast<std::uint32_t>(sourceTarget)));
    if (!effect)
        return 0;
    auto* e = reinterpret_cast<std::uint8_t*>(effect);
    if (FieldResRef(L, 2, "m_sourceRes", res))
        std::memcpy(e + kEffSourceRes, res, 8);
    if (FieldPresent(L, 2, "m_sourceType"))
        Put<std::uint32_t>(e, kEffSourceType, FieldInt(L, 2, "m_sourceType", 0));
    if (FieldPresent(L, 2, "m_school"))
        Put<std::uint32_t>(e, kEffSchool, FieldInt(L, 2, "m_school", 0));
    if (FieldPresent(L, 2, "m_secondaryType"))
        Put<std::uint32_t>(e, kEffSecondary, FieldInt(L, 2, "m_secondaryType", 0));
    if (FieldPresent(L, 2, "m_slotNum"))
        Put<std::int32_t>(e, kEffSlotNum, static_cast<std::int32_t>(FieldInt(L, 2, "m_slotNum", -1)));
    if (FieldPresent(L, 2, "m_projectileType"))
        Put<std::uint32_t>(e, kEffProjectile, FieldInt(L, 2, "m_projectileType", 0));
    if (FieldPresent(L, 2, "m_flags"))
        Put<std::uint32_t>(e, kEffResist, FieldInt(L, 2, "m_flags", 0));
    if (FieldInt(L, 2, "noSave", 0))
        Put<std::uint32_t>(e, kEffSave, 0);
    // Parameter 3 (EFF V2 only; opcodes 219 / 333 under EEex 1.3.1 rules, see docs/EEEX_OPCODE_PARITY.md).
    for (const char* key : {"effectAmount2", "m_effectAmount2"})
        if (FieldPresent(L, 2, key))
            Put<std::int32_t>(e, kEffParam3, static_cast<std::int32_t>(FieldInt(L, 2, key, 0)));
    // The other EFF V2 fields of the documented argument table (eeex-docs, EEex_GameObject_ApplyEffect), written
    // into the decoded effect only when given (IEX #15: they were ignored, so e.g. a caster level never reached
    // opcode 326 / 146 effects). Offsets: CGameEffect, same on both builds (engine/*.iexd).
    struct IntField { const char* key; std::size_t offset; };
    for (const IntField& f : {IntField{"m_casterLevel", kEffCasterLevel2}, IntField{"m_minLevel", kEffMinLevel},
                              IntField{"m_maxLevel", kEffMaxLevel}, IntField{"m_effectAmount3", kEffAmount3Field},
                              IntField{"m_effectAmount4", kEffAmount4Field}, IntField{"m_effectAmount5", kEffAmount5Field},
                              IntField{"m_sourceFlags", kEffSourceFlags}})
        if (FieldPresent(L, 2, f.key))
            Put<std::int32_t>(e, f.offset, static_cast<std::int32_t>(FieldInt(L, 2, f.key, 0)));
    if (FieldResRef(L, 2, "m_res2", res))
        std::memcpy(e + kEffRes2, res, 8);
    if (FieldResRef(L, 2, "m_res3", res))
        std::memcpy(e + kEffRes3Field, res, 8);
    lua.getfield(L, 2, "m_scriptName");
    if (lua.type(L, -1) == LUA_TSTRING) {
        const char* name = lua.tolstring(L, -1, nullptr);
        std::memset(e + kEffScriptName, 0, kEffScriptNameSize);
        for (std::size_t i = 0; name && name[i] && i < kEffScriptNameSize - 1; ++i)
            e[kEffScriptName + i] = static_cast<std::uint8_t>(name[i]);
    }
    lua.settop(L, -2);
    // effectList (1 = timed, 0 = equipped) and immediateResolve, both 1 by default as documented.
    const Word list = static_cast<Word>(FieldInt(L, 2, "effectList", 1) ? 1 : 0);
    const Word resolve = static_cast<Word>(FieldInt(L, 2, "immediateResolve", 1) ? 1 : 0);

    // Through the (hooked) vtable, so opcode 403 screens apply: AddEffect(effect, timed list, 0, resolve now).
    static std::uint64_t addEffectSlot = 0;
    if (!addEffectSlot)
        engineTypes.Const("IEX.vt.AddEffect", addEffectSlot);
    const Word vtable = Read<Word>(object);
    reinterpret_cast<void (*)(Word, Word, Word, Word, Word)>(Read<Word>(vtable + addEffectSlot))(object, effect, list, 0, resolve);
    return 0;
}

// IEX_GetExtendedStat(sprite, id) -> value or nil (id not an extended stat).
int LuaGetExtendedStat(lua_State* L)
{
    const Word sprite = ToObjectAddress(L, 1);
    const auto stat = static_cast<int>(lua.tointegerx(L, 2, nullptr));
    std::int32_t value = 0;
    if (!sprite || !ExtendedStat(ObjectId(sprite), stat, value)) {
        lua.pushnil(L);
        return 1;
    }
    lua.pushinteger(L, value);
    return 1;
}

// IEX_IsImmuneToOpcode(sprite, opcode) -> bool (opcode 101 effect on the creature).
int LuaIsImmuneToOpcode(lua_State* L)
{
    const Word sprite = ToObjectAddress(L, 1);
    lua.pushboolean(L, sprite && IsSprite(sprite) &&
                           ImmuneToOpcode(sprite, static_cast<std::uint32_t>(lua.tointegerx(L, 2, nullptr))));
    return 1;
}

// IEX_ActionbarOverridesSeen() -> true once an opcode 404 / 405 effect was applied (lua/IEX_ActionbarOverride.lua).
int LuaActionbarOverridesSeen(lua_State* L)
{
    lua.pushboolean(L, g_actionbarOverrides ? 1 : 0);
    return 1;
}

// IEX_Op407Info() -> {queued=, cast=, dropped=, pending=, last=}: opcode 407 counters (tests, diagnostics).
int LuaOp407Info(lua_State* L)
{
    lua.createtable(L, 0, 5);
    lua.pushinteger(L, static_cast<lua_Integer>(g_queued407));
    lua.setfield(L, -2, "queued");
    lua.pushinteger(L, static_cast<lua_Integer>(g_cast407));
    lua.setfield(L, -2, "cast");
    lua.pushinteger(L, static_cast<lua_Integer>(g_dropped407));
    lua.setfield(L, -2, "dropped");
    lua.pushinteger(L, static_cast<lua_Integer>(g_pending407.size()));
    lua.setfield(L, -2, "pending");
    lua.pushstring(L, g_last407.c_str());
    lua.setfield(L, -2, "last");
    return 1;
}

// IEX_Op406Info([sprite]) -> {hooked=, flyers=, clipSites=, drawnLate=, clipsSkipped= [, flying=]}.
int LuaOp406Info(lua_State* L)
{
    const FlyingRenderInfo info = GetFlyingRenderInfo();
    const Word sprite = lua.gettop(L) >= 1 ? ToObjectAddress(L, 1) : 0;
    lua.createtable(L, 0, 6);
    lua.pushboolean(L, info.hooked ? 1 : 0);
    lua.setfield(L, -2, "hooked");
    lua.pushinteger(L, info.flyers);
    lua.setfield(L, -2, "flyers");
    lua.pushinteger(L, info.clipSites);
    lua.setfield(L, -2, "clipSites");
    lua.pushinteger(L, static_cast<lua_Integer>(info.drawnLate));
    lua.setfield(L, -2, "drawnLate");
    lua.pushinteger(L, static_cast<lua_Integer>(info.clipsSkipped));
    lua.setfield(L, -2, "clipsSkipped");
    if (sprite) {
        lua.pushboolean(L, sprite && IsSprite(sprite) && SpriteRendersFlying(ObjectId(sprite)) ? 1 : 0);
        lua.setfield(L, -2, "flying");
    }
    return 1;
}

} // namespace

// IEX_GetScriptLevelResRef(aiBase, level) -> resref ('' when the level is empty).
int LuaGetScriptLevelResRef(lua_State* L)
{
    const Word object = ToObjectAddress(L, 1);
    const std::string res = object ? ScriptLevelResRef(object, static_cast<int>(lua.tointegerx(L, 2, nullptr))) : "";
    lua.pushstring(L, res.c_str());
    return 1;
}

// IEX_SetScriptLevelResRef(aiBase, level, resref [, playerScript]).
int LuaSetScriptLevelResRef(lua_State* L)
{
    const Word object = ToObjectAddress(L, 1);
    const char* res = lua.tolstring(L, 3, nullptr);
    if (!object)
        LuaError(L, "IEX_SetScriptLevelResRef: CGameAIBase expected");
    if (!SetScriptLevel(object, static_cast<int>(lua.tointegerx(L, 2, nullptr)), res ? res : "",
                        lua.toboolean(L, 4) != 0))
        LuaError(L, "IEX_SetScriptLevelResRef: not available for this game build");
    return 0;
}

void OpenLuaOpcodes(lua_State* L)
{
    lua.pushcclosure(L, LuaGetScriptLevelResRef, 0);
    lua.setglobal(L, "IEX_GetScriptLevelResRef");
    lua.pushcclosure(L, LuaSetScriptLevelResRef, 0);
    lua.setglobal(L, "IEX_SetScriptLevelResRef");
    g_L = L;
    lua.pushcclosure(L, LuaApplyEffect, 0);
    lua.setglobal(L, "IEX_ApplyEffect");
    lua.pushcclosure(L, LuaGetExtendedStat, 0);
    lua.setglobal(L, "IEX_GetExtendedStat");
    lua.pushcclosure(L, LuaIsImmuneToOpcode, 0);
    lua.setglobal(L, "IEX_IsImmuneToOpcode");
    lua.pushcclosure(L, LuaActionbarOverridesSeen, 0);
    lua.setglobal(L, "IEX_ActionbarOverridesSeen");
    lua.pushcclosure(L, LuaOp407Info, 0);
    lua.setglobal(L, "IEX_Op407Info");
    lua.pushcclosure(L, LuaOp406Info, 0);
    lua.setglobal(L, "IEX_Op406Info");
    lua.pushcclosure(L, LuaPerfNow, 0);
    lua.setglobal(L, "IEX_PerfNow");
    lua.pushcclosure(L, LuaPerfCounters, 0);
    lua.setglobal(L, "IEX_PerfCounters");
    LoadExtendedStats();
}

void InstallOpcodeHooks()
{
    if (!LoadOffsets()) {
        Log("Opcodes: engine description lacks object/sprite/list fields, hooks skipped");
        return;
    }
    const Word base = EngineImageBase();
    std::uint64_t deleteSlot = 0;
    engineTypes.Const("IEX.vt.EffectDelete", deleteSlot);
    g_deleteSlot = static_cast<int>(deleteSlot);

    // Inert effects: 401 / 402.
    std::uint64_t applySlot = 0;
    const bool inert = engineTypes.Const("CGameEffect.vtable.apply", applySlot) &&
                       SetInertSlot(static_cast<std::size_t>(applySlot), reinterpret_cast<const void*>(&InertApplyEffect));
    Log("Opcodes 401/402: %s", inert ? "on" : "inert vtable unavailable");
    // 400: the inert effects' OnRemove puts the previous script back (other opcodes: the base OnRemove).
    engineTypes.Const("CGameAIBase.vtable.setScript", g_setScriptSlot);
    const bool remove = inert && engineTypes.Const("CGameEffect.vtable.onRemove", g_onRemoveSlot) &&
                        (g_baseOnRemove = GetInertSlot(static_cast<std::size_t>(g_onRemoveSlot))) != 0 &&
                        SetInertSlot(static_cast<std::size_t>(g_onRemoveSlot), reinterpret_cast<const void*>(&InertOnRemove));
    Log("Opcode 400: %s", remove && g_setScriptSlot && engineTypes.Symbol(kScriptCtor) ? "on" : "off");
    std::uint64_t addEffectSlot = 0;
    Log("Opcode 407 (cast on removal): %s",
        remove && g_offArea && engineTypes.Const("IEX.vt.AddEffect", addEffectSlot) ? "on" : "off");
    Log("Opcode 406 (render as flying): hooked with the first 406 effect");

    // Lists resolved + extended stat reset.
    int pel = 0, jumps = 0;
    const std::uint32_t pelRva = engineTypes.Symbol(kProcessEffectList);
    for (std::uint32_t site : engineTypes.CallSitesOf(kProcessEffectList))
        pel += HookCallSite(base + site, base + pelRva, reinterpret_cast<const void*>(&HookProcessEffectList)) ? 1 : 0;
    for (int i = 0; i < 16; ++i) {
        const std::uint32_t site = engineTypes.Symbol("IEX_JmpSite_PEL_" + std::to_string(i));
        if (site && pelRva)
            jumps += HookJumpSite(base + site, base + pelRva, reinterpret_cast<const void*>(&HookProcessEffectList)) ? 1 : 0;
    }
    const std::uint32_t resetSite = engineTypes.Symbol("IEX_Site_PEL_StatsReset");
    const std::uint32_t copyRva = engineTypes.Symbol(kStatsCopy);
    const bool reset = resetSite && copyRva &&
                       HookCallSite(base + resetSite, base + copyRva, reinterpret_cast<const void*>(&HookStatsCopy));
    Log("Opcode lists resolved: %d ProcessEffectList call sites + %d jumps, re-evaluation point %s", pel, jumps,
        reset ? "hooked" : "NOT hooked");

    // 403.
    g_spriteAddEffect = HookSlot("IEX_VtSlot_SpriteAddEffect", reinterpret_cast<const void*>(&HookSpriteAddEffect));
    Log("Opcode 403 (sprite AddEffect): %s", g_spriteAddEffect ? "on" : "off");
    DiceSetSavesInstalled(g_spriteAddEffect != 0);

    // SPLPROT rows on extended stats, haste level, damage dice / metamagic sites.
    const char* statReads = InstallEngineStatReads();
    Log("Extended stats in engine stat reads (CheckStat, SPLPROT, TOKENTXT...): %s",
        statReads ? statReads : "off (sites not in this build's engine description)");
    InstallHasteLevel();
    InstallMetamagicHooks();

    // Triggers.
    int baseTriggers = 0;
    g_spriteEvalTrigger = HookSlot("IEX_VtSlot_SpriteEvalTrigger", reinterpret_cast<const void*>(&HookSpriteEvalTrigger));
    g_baseEvalTrigger = HookSlotFamily("IEX_VtSlot_BaseEvalTrigger", reinterpret_cast<const void*>(&HookBaseEvalTrigger),
                                       baseTriggers);
    Log("EEex triggers: sprite %s, %d other script objects", g_spriteEvalTrigger ? "on" : "off", baseTriggers);

    // Actions.
    g_baseExecuteAction = engineTypes.Symbol(kBaseExecuteAction) ? base + engineTypes.Symbol(kBaseExecuteAction) : 0;
    const std::uint32_t execSite = engineTypes.Symbol("IEX_Site_SpriteExecBase");
    const bool spriteAction = g_baseExecuteAction && execSite &&
                              HookCallSite(base + execSite, g_baseExecuteAction,
                                           reinterpret_cast<const void*>(&HookBaseExecuteAction));
    int baseActions = 0;
    const Word family = HookSlotFamily("IEX_VtSlot_BaseExecuteAction",
                                       reinterpret_cast<const void*>(&HookBaseExecuteAction), baseActions);
    if (family && family != g_baseExecuteAction)
        Log("ExecuteAction slots hold 0x%llx, expected CGameAIBase::ExecuteAction",
            static_cast<unsigned long long>(family - base));
    Log("EEex actions: sprite %s, %d other script objects", spriteAction ? "on" : "off", baseActions);
}

std::uint64_t EffectPassCount() { return g_effectPasses; }

int ExtendedStatId(const char* name)
{
    if (!name)
        return 0;
    const auto it = g_statIds.find(Upper(name));
    return it != g_statIds.end() ? it->second : 0;
}

bool SpriteExtendedStat(std::uintptr_t sprite, int stat, std::int32_t& value)
{
    if (!sprite || !g_off.ok)
        return false;
    return ExtendedStat(ObjectId(sprite), stat, value);
}

} // namespace iex
