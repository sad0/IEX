#include "spell_levels.h"
#include "spell_levels_logic.h"

#include "callsite_hook.h"
#include "engine_types.h"
#include "hook_points.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "lua_methods.h"
#include "lua_objects.h"
#include "lua_resources.h"
#include "reg_hook.h"
#include "spell_lists.h"

#include <algorithm>
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <cctype>
#include <map>
#include <set>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>

// Source: the 2.7.3 binaries and the private decompilation (ee-decomp docs/limits/spells.md sections 1, 4). The
// engine's sprite holds 7 priest, 9 wizard and 1 innate known / memorization / memorized lists (fixed arrays, offsets
// read by Lua mods: never moved). CGameSprite::Unmarshal(BYTE* cre, int size, WORD facing) indexes them with the CRE
// record's level and no bound check; CGameSprite::Marshal writes them back, priest, wizard then innate.
//
// IEX keeps every record past those arrays (priest level 8+, wizard 10+, innate 2+) in a side block per creature:
//   - the one direct call of Unmarshal (in the CRE constructor CGameSprite::CGameSprite(BYTE*, int, ...): Linux
//     0x4b4f49, Windows 0x343114; engine description consts IEX.spelllevels.unmarshal.site.N) gets a private copy of
//     the CRE without those records (spell_levels_logic.h Split); the records go to the side block. This also stops
//     the out-of-bounds writes of such records (stock: MERLIN.CRE's innate SPCL922 at level 6), with a log line;
//   - after CGameSprite::Marshal(BYTE**, int*, WORD*, BYTE) (marshal.cpp's hook: save, area store, export, Copy,
//     multiplayer) the CRE gets the side block's records appended after the engine's 17 (Append), only when the
//     creature has some, so a creature without extra levels is saved byte for byte as without IEX;
//   - the complete destructor ~CGameSprite (Linux 0x4a7130, its 8 direct callers, the deleting destructor among them;
//     Windows 0x343cc0, called by the deleting destructor 0x1a4630 at 0x1a463f; consts IEX.spelllevels.dtor.site.N)
//     frees the block. CGameSprite::Copy (simulacrum, projected image) marshals and constructs: the clone gets a copy.
// Off (default): none of these hooks is installed.

namespace iex {

namespace {

using Word = std::uintptr_t;
namespace sl = spelllevels;

using UnmarshalFn = void (*)(Word sprite, Word cre, Word size, Word facing);
using RestFn = short (*)(Word sprite, int restoreSpells, int autoSave);
using DtorFn = void (*)(Word sprite);

constexpr const char* kUnmarshal = "_ZN11CGameSprite9UnmarshalEPhit";
constexpr const char* kDtor = "_ZN11CGameSpriteD1Ev";
constexpr const char* kRest = "_ZN11CGameSprite4RestEii";
constexpr std::uint32_t kTypeAI = 0x30, kTypeClass = 0xb;  // CGameAIBase::m_typeAI, CAIObjectType::m_Class
constexpr std::uint8_t kClassSorcerer = 19, kClassShaman = 21;
constexpr const char* kGetProfileInt = "_Z22BGGetPrivateProfileIntPKcS0_i";
constexpr int kMaxSites = 16;

UnmarshalFn g_unmarshal = nullptr;
DtorFn g_dtor = nullptr;
RestFn g_restNext = nullptr;  // the engine's Rest, or the IEX hook already on its call sites (multiclass)
int g_restSites = 0, g_rested = 0;
bool g_wanted = false, g_installed = false;
int g_unmarshalSites = 0, g_dtorSites = 0;
std::string g_why;

std::mutex g_mutex;
std::unordered_map<Word, sl::Extras> g_blocks;
// counters (IEX_SpellLevels())
int g_loaded = 0, g_saved = 0, g_guarded = 0, g_freed = 0, g_appendRefused = 0;

Word Sym(const char* name)
{
    const std::uint32_t rva = engineTypes.Symbol(name);
    return rva ? EngineImageBase() + rva : 0;
}

std::string ResOf(const std::uint8_t* raw)
{
    std::size_t n = 0;
    while (n < 8 && raw[n])
        ++n;
    return std::string(reinterpret_cast<const char*>(raw), n);
}

void HookUnmarshal(Word sprite, Word cre, Word size, Word facing)
{
    const std::int32_t bytes = static_cast<std::int32_t>(size);
    {
        std::lock_guard<std::mutex> lock(g_mutex);
        g_blocks.erase(sprite);  // a reused address never inherits an old block
    }
    std::vector<std::uint8_t> trimmed;
    sl::Extras extras;
    sl::SplitStats st;
    if (cre && bytes > 0 &&
        sl::Split(reinterpret_cast<const std::uint8_t*>(cre), static_cast<std::size_t>(bytes), trimmed, extras, &st)) {
        // extras past the configured levels are kept all the same: a later save gives them back
        int innate = 0;
        for (const sl::Known& k : extras.known)
            innate += k.Type() == sl::kInnate ? 1 : 0;
        const char* name = reinterpret_cast<const char*>(cre) + sl::kHeaderSize - 0x54;  // script name (+0x280)
        Log("Extra spell levels: creature '%.32s': %d known, %d level records, %d memorized past the engine's arrays "
            "moved to IEX storage%s%s",
            name, st.known, st.levels, st.memorized, innate ? " (innate records past level 1: kept, unused)" : "",
            st.badLevelSpells ? " (memorized records outside the file dropped)" : "");
        ++g_loaded;
        if (innate)
            ++g_guarded;
        {
            std::lock_guard<std::mutex> lock(g_mutex);
            g_blocks[sprite] = std::move(extras);
        }
        g_unmarshal(sprite, reinterpret_cast<Word>(trimmed.data()), size, facing);
        return;
    }
    g_unmarshal(sprite, cre, size, facing);
}

void HookDtor(Word sprite)
{
    {
        std::lock_guard<std::mutex> lock(g_mutex);
        g_freed += static_cast<int>(g_blocks.erase(sprite));
    }
    g_dtor(sprite);
}

std::uint32_t FieldOff(const char* type, const char* field);

// Opcode 42 / 62 effects active on a creature (equipped list, then timed list: the engine's order), read from the
// sprite each time the stored slot counts are used: the engine rebuilds its own counts from the same lists on each
// effect pass, so the extra levels follow the same effects without a hook (sl::ApplySlotEffects).
struct EffectOffsets {
    std::uint32_t equipped = 0, timed = 0, head = 0, next = 0, data = 0, id = 0, amount = 0, flags = 0, res = 0;
    bool ok = false;
} g_eo;
unsigned long long g_slotEffects = 0;  // opcode 42 / 62 effects seen on an extra level (status)

void LoadEffectOffsets()
{
    g_eo.equipped = FieldOff("CGameSprite", "m_equipedEffectList");
    g_eo.timed = FieldOff("CGameSprite", "m_timedEffectList");
    g_eo.head = FieldOff("CPtrList", "m_pNodeHead");
    g_eo.id = FieldOff("CGameEffect", "m_effectId");
    g_eo.amount = FieldOff("CGameEffect", "m_effectAmount");
    g_eo.flags = FieldOff("CGameEffect", "m_dWFlags");
    g_eo.res = FieldOff("CGameEffect", "m_res");
    g_eo.next = 0;  // CPtrList::CNode {next, prev, data}
    g_eo.data = 2 * sizeof(Word);
    g_eo.ok = g_eo.equipped && g_eo.timed && g_eo.head && g_eo.id && g_eo.amount && g_eo.flags;
}

std::vector<sl::SlotEffect> SlotEffectsOf(Word sprite)
{
    std::vector<sl::SlotEffect> out;
    if (!g_eo.ok || !sprite)
        return out;
    for (const std::uint32_t list : {g_eo.equipped, g_eo.timed}) {
        Word node = *reinterpret_cast<const Word*>(sprite + list + g_eo.head);
        for (int guard = 0; node && guard < 100000; ++guard) {
            const Word effect = *reinterpret_cast<const Word*>(node + g_eo.data);
            if (effect) {
                const auto id = *reinterpret_cast<const std::uint32_t*>(effect + g_eo.id);
                if (id == 42 || id == 62) {
                    sl::SlotEffect e;
                    e.type = id == 42 ? sl::kWizard : sl::kPriest;
                    e.amount = *reinterpret_cast<const std::int32_t*>(effect + g_eo.amount);
                    e.flags = *reinterpret_cast<const std::uint32_t*>(effect + g_eo.flags);
                    out.push_back(e);
                }
            }
            node = *reinterpret_cast<const Word*>(node + g_eo.next);
        }
    }
    return out;
}

// Times the HLA <res> was picked: the engine's permanent HLA markers (opcode 313, resource = the ability's resref) in the
// timed effects, added by CompleteCharacterHighLevelAbilities for every pick and saved with
// the creature; the HLA screen counts NUM_ALLOWED from the same markers.
int HlaMarkerCount(Word sprite, const std::string& res)
{
    if (!g_eo.ok || !g_eo.res || !sprite || res.empty())
        return 0;
    int n = 0;
    Word node = *reinterpret_cast<const Word*>(sprite + g_eo.timed + g_eo.head);
    for (int guard = 0; node && guard < 100000; ++guard) {
        const Word effect = *reinterpret_cast<const Word*>(node + g_eo.data);
        if (effect && *reinterpret_cast<const std::uint32_t*>(effect + g_eo.id) == 313 &&
            sl::ResUpper(reinterpret_cast<const std::uint8_t*>(effect + g_eo.res)) == res)
            ++n;
        node = *reinterpret_cast<const Word*>(node + g_eo.next);
    }
    return n;
}

// The slot counts of a stored level with the creature's opcode 42 / 62 effects applied.
void EffectiveSlots(const sl::Level& lv, const std::vector<sl::SlotEffect>& effects, int& base, int& count)
{
    base = lv.BaseCount();
    count = lv.Count();
    if (effects.empty())
        return;
    const int before = count;
    sl::ApplySlotEffects(lv.Type(), lv.LevelIndex(), effects, base, count);
    if (count != before)
        ++g_slotEffects;
}

// Rest with spells restored: the engine re-arms its own lists (CGameSprite::Rest); the stored
// levels get the same rules: the first <count> memorized copies are castable again; sorcerer (wizard book) / shaman
// (priest book): the copies are rebuilt, <count> per known spell, all castable.
void RestStored(Word sprite)
{
    const std::uint8_t cls = *reinterpret_cast<const std::uint8_t*>(sprite + kTypeAI + kTypeClass);
    const std::vector<sl::SlotEffect> effects = SlotEffectsOf(sprite);
    std::lock_guard<std::mutex> lock(g_mutex);
    const auto it = g_blocks.find(sprite);
    if (it == g_blocks.end())
        return;
    sl::Extras& ex = it->second;
    for (sl::Level& lv : ex.levels) {
        int slotsBase = 0, slots = 0;
        EffectiveSlots(lv, effects, slotsBase, slots);
        const bool rebuild = (lv.Type() == sl::kWizard && cls == kClassSorcerer) || (lv.Type() == sl::kPriest && cls == kClassShaman);
        if (rebuild) {
            lv.spells.clear();
            for (const sl::Known& k : ex.known)
                if (k.Type() == lv.Type() && k.Level() == lv.LevelIndex())
                    for (int n = 0; n < slots; ++n)
                        lv.spells.push_back(sl::MakeMemorized(ResOf(k.raw).c_str(), 1));
            continue;
        }
        int armed = 0;
        for (sl::Memorized& m : lv.spells) {
            if (armed >= slots)
                break;
            sl::Wr16(m.raw, 8, static_cast<std::uint16_t>(m.Flags() | 1));
            ++armed;
        }
    }
    ++g_rested;
}

void RefreshSlots(Word sprite);

short HookRest(Word sprite, int restoreSpells, int autoSave)
{
    const short r = g_restNext(sprite, restoreSpells, autoSave);
    if (sprite && restoreSpells) {
        RefreshSlots(sprite);
        RestStored(sprite);
    }
    return r;
}

// An IEX call-site thunk (jmp qword ptr [rip+0]; <address>) -> the address it jumps to; anything else unchanged.
Word ThroughThunk(Word target)
{
    const auto* b = reinterpret_cast<const std::uint8_t*>(target);
    static const std::uint8_t kJmp[6] = {0xFF, 0x25, 0, 0, 0, 0};
    if (target && std::memcmp(b, kJmp, 6) == 0) {
        Word to;
        std::memcpy(&to, b + 6, sizeof(to));
        return to;
    }
    return target;
}

// Every call site of `fn` gets `hook`; each site still calls the engine function or one IEX hook (the same for all,
// e.g. multiclass on Rest, metamagic on Spell): that is `next`, which the hook calls.
int HookAllSites(const char* fn, Word& next, const void* hook, std::string& why)
{
    if (!Sym(fn)) {
        why = std::string(fn) + " missing in the engine description";
        return 0;
    }
    Word to = 0;
    std::vector<std::pair<Word, Word>> sites;  // site, current target
    for (std::uint32_t rva : engineTypes.CallSitesOf(fn)) {
        const Word site = EngineImageBase() + rva;
        const Word cur = CallTarget(site);
        const Word final = ThroughThunk(cur);
        if (!cur || (to && final != to)) {
            why = std::string(fn) + " call sites call different functions (another patch)";
            return 0;
        }
        to = final;
        sites.emplace_back(site, cur);
    }
    if (sites.empty()) {
        why = std::string("no ") + fn + " call site in the engine description";
        return 0;
    }
    next = to;
    int n = 0;
    for (const auto& s : sites)
        n += HookCallSite(s.first, s.second, hook) ? 1 : 0;
    if (to != Sym(fn))
        Log("Extra spell levels: %s call sites already hooked by IEX: chained", fn);
    return n;
}

// ---- Spell level protections (item 3, 2026-12-10: real protections for levels 10+) ----------------------------
//
// CGameEffect::CheckAdd (the gate of CGameSprite::AddEffect) checks the effect's spell level against the level
// protections only for levels 0..9 (level reflection op199, Spell Turning op200, Spell Deflection op201, Spell Trap
// op259, level immunity op102), and those opcodes only fill levels 0..9. For an effect
// of level 10..99 IEX reads the target's protections of that very level from its effects (sl::ProtectionsAt), shows
// them to CheckAdd in the level 9 entries of the active stat block, runs CheckAdd with the effect's level set to 9, then
// puts back the level 9 entries and the level, and gives the copies CheckAdd made (turned, reflected, trapped: new
// entries and effects of the target's bounce list) their real level, so a turning or trap uses up that many levels
// and a reflected spell keeps its level for the caster's protections. Level 9 protections no longer stop level 10+.
using CheckAddFn = int (*)(Word effect, Word sprite, Word r0, Word r1, Word r2, Word r3, Word r4, Word r5, Word r6);
Word g_checkAddNext = 0;
int g_checkAddSites = 0;
unsigned long long g_protClamped = 0;  // effects of level 10+ checked (status "protectionClamped")
unsigned long long g_protStopped = 0;  // of those, stopped by a protection of their level (status "protectionStopped")
std::uint32_t g_effLevel = 0;          // CGameEffect.m_spellLevel (u32)
struct ProtOffsets {
    std::uint32_t derived = 0, temp = 0, allow = 0, bounce = 0, count = 0, tail = 0, timing = 0, projEffects = 0;
    std::uint32_t immune = 0, reflect = 0, turn = 0, deflect = 0, trap = 0;
    bool ok = false;
} g_po;
constexpr const char* kCheckAdd = "_ZN11CGameEffect8CheckAddEP11CGameSpriteRhS2_S2_S2_S2_S2_S2_";

std::vector<sl::ProtEffect> ProtEffectsOf(Word sprite)
{
    std::vector<sl::ProtEffect> out;
    if (!g_eo.ok || !sprite)
        return out;
    for (const std::uint32_t list : {g_eo.equipped, g_eo.timed}) {
        Word node = *reinterpret_cast<const Word*>(sprite + list + g_eo.head);
        for (int guard = 0; node && guard < 100000; ++guard) {
            const Word effect = *reinterpret_cast<const Word*>(node + g_eo.data);
            if (effect) {
                const auto id = *reinterpret_cast<const std::uint32_t*>(effect + g_eo.id);
                if (id == 102 || id == 199 || id == 200 || id == 201 || id == 259) {
                    sl::ProtEffect e;
                    e.id = id;
                    e.amount = *reinterpret_cast<const std::int32_t*>(effect + g_eo.amount);
                    e.flags = *reinterpret_cast<const std::uint32_t*>(effect + g_eo.flags);
                    e.timing = *reinterpret_cast<const std::uint32_t*>(effect + g_po.timing);
                    out.push_back(e);
                }
            }
            node = *reinterpret_cast<const Word*>(node + g_eo.next);
        }
    }
    return out;
}

// The effects and records of the target's bounce list (CPtrList of CBounceEntry {level, opcode, projectile, ...}; the
// projectile's m_effectList holds the stopped copies).
void BounceState(Word sprite, std::vector<Word>& entries, std::vector<Word>& effects)
{
    const Word list = sprite + g_po.bounce;
    for (Word node = *reinterpret_cast<const Word*>(list + g_eo.head); node; node = *reinterpret_cast<const Word*>(node + g_eo.next)) {
        const Word entry = *reinterpret_cast<const Word*>(node + g_eo.data);
        if (!entry)
            continue;
        entries.push_back(entry);
        const Word projectile = *reinterpret_cast<const Word*>(entry + 8);
        if (!projectile)
            continue;
        for (Word en = *reinterpret_cast<const Word*>(projectile + g_po.projEffects + g_eo.head); en;
             en = *reinterpret_cast<const Word*>(en + g_eo.next))
            if (const Word e = *reinterpret_cast<const Word*>(en + g_eo.data))
                effects.push_back(e);
    }
}

int HookCheckAdd(Word effect, Word sprite, Word r0, Word r1, Word r2, Word r3, Word r4, Word r5, Word r6)
{
    const auto next = reinterpret_cast<CheckAddFn>(g_checkAddNext);
    std::uint32_t* level = effect ? reinterpret_cast<std::uint32_t*>(effect + g_effLevel) : nullptr;
    const std::uint32_t was = level ? *level : 0;
    if (!sl::ProtectionLevelClamped(was) || !sprite || !g_po.ok)
        return next(effect, sprite, r0, r1, r2, r3, r4, r5, r6);
    ++g_protClamped;
    const sl::LevelProtections p = sl::ProtectionsAt(ProtEffectsOf(sprite), was);
    const Word stats = sprite + (*reinterpret_cast<const std::int32_t*>(sprite + g_po.allow) ? g_po.derived : g_po.temp);
    auto i32 = [&](std::uint32_t off) { return reinterpret_cast<std::int32_t*>(stats + off); };
    // level 9 entries: immunity int, reflection int, then {active, count} for turning / deflection / trap
    std::int32_t* cells[] = {i32(g_po.immune + 9 * 4), i32(g_po.reflect + 9 * 4), i32(g_po.turn + 9 * 8), i32(g_po.turn + 9 * 8 + 4),
                             i32(g_po.deflect + 9 * 8), i32(g_po.deflect + 9 * 8 + 4), i32(g_po.trap + 9 * 8), i32(g_po.trap + 9 * 8 + 4)};
    const std::int32_t shown[] = {p.immune, p.reflect, p.turn, p.turnCount, p.deflect, p.deflectCount, p.trap, p.trapCount};
    std::int32_t saved[8];
    for (int i = 0; i < 8; ++i)
        saved[i] = *cells[i], *cells[i] = shown[i];
    std::vector<Word> entriesBefore, effectsBefore;
    if (p.Any())
        BounceState(sprite, entriesBefore, effectsBefore);
    *level = sl::kProtectionMaxLevel;
    const int r = next(effect, sprite, r0, r1, r2, r3, r4, r5, r6);
    *level = was;
    for (int i = 0; i < 8; ++i)
        *cells[i] = saved[i];
    if (p.Any()) {
        std::vector<Word> entriesAfter, effectsAfter;
        BounceState(sprite, entriesAfter, effectsAfter);
        for (const Word entry : entriesAfter)
            if (std::find(entriesBefore.begin(), entriesBefore.end(), entry) == entriesBefore.end()) {
                auto* entryLevel = reinterpret_cast<std::int32_t*>(entry);
                if (*entryLevel == static_cast<std::int32_t>(sl::kProtectionMaxLevel))
                    *entryLevel = static_cast<std::int32_t>(was);
            }
        for (const Word e : effectsAfter)
            if (std::find(effectsBefore.begin(), effectsBefore.end(), e) == effectsBefore.end()) {
                auto* copyLevel = reinterpret_cast<std::uint32_t*>(e + g_effLevel);
                if (*copyLevel == sl::kProtectionMaxLevel)
                    *copyLevel = was;
            }
        if (!r)
            ++g_protStopped;
    }
    return r;
}

bool HookProtectionSites(std::string& why)
{
    g_effLevel = FieldOff("CGameEffect", "m_spellLevel");
    g_po.timing = FieldOff("CGameEffect", "m_durationType");
    g_po.derived = FieldOff("CGameSprite", "m_derivedStats");
    g_po.temp = FieldOff("CGameSprite", "m_tempStats");
    g_po.allow = FieldOff("CGameSprite", "m_bAllowEffectListCall");
    g_po.bounce = FieldOff("CGameSprite", "m_bounceList");
    g_po.projEffects = FieldOff("CProjectile", "m_effectList");
    g_po.immune = FieldOff("CDerivedStats", "m_spellLevelImmunity");
    g_po.reflect = FieldOff("CDerivedStats", "m_bounceLevel");
    g_po.turn = FieldOff("CDerivedStats", "m_bounceLevelDecrement");
    g_po.deflect = FieldOff("CDerivedStats", "m_immunityLevelDecrement");
    g_po.trap = FieldOff("CDerivedStats", "m_trapLevel");
    g_po.ok = g_effLevel && g_po.timing && g_po.derived && g_po.temp && g_po.allow && g_po.bounce && g_po.projEffects &&
              g_po.immune && g_po.reflect && g_po.turn && g_po.deflect && g_po.trap && g_eo.ok;
    if (!g_po.ok) {
        why = "level protection fields missing in the engine description (CGameSprite / CDerivedStats / CProjectile)";
        return false;
    }
    Word next = 0;
    g_checkAddSites = HookAllSites(kCheckAdd, next, reinterpret_cast<const void*>(&HookCheckAdd), why);
    g_checkAddNext = next;
    return g_checkAddSites > 0;
}

// ---- Spell numbers past the engine's levels (item 4, 2026-12-10) -------------------------------------------------
//
// CGameAIBase::EncodeSpell(resref, SPL level) / DecodeSpell(number, resref) at every call
// (Linux 10 / 15, Windows 10 / 14 sites, `callsite` lines): SPPR / SPWI spells of level 10+ get IEX numbers
// (sl::ExtraSpellNumber: 1xxxx priest, 2xxxx wizard), and those numbers decode back to the resref. So SPELL.IDS lines,
// Spell() / HaveSpell() / SpellCast() by number and wild surge 65 work for them. Other spells: the engine's rules.
using EncodeFn = int (*)(Word self, Word str, int level);
using DecodeFn = void (*)(Word self, int id, Word str);
using AssignFn = void* (*)(Word str, const char* text);
EncodeFn g_encodeNext = nullptr;
DecodeFn g_decodeNext = nullptr;
AssignFn g_stringAssign = nullptr;
int g_numberSites = 0;
unsigned long long g_numbersEncoded = 0, g_numbersDecoded = 0;
int g_lastNumber = 0;
constexpr const char* kEncodeSpell = "_ZN11CGameAIBase11EncodeSpellER7CStringi";
constexpr const char* kDecodeSpell = "_ZN11CGameAIBase11DecodeSpellEiR7CString";
constexpr const char* kCStringAssign = "_ZN7CStringaSEPKc";

int HookEncodeSpell(Word self, Word str, int level)
{
    if (str && level >= 10) {
        const char* text = *reinterpret_cast<const char* const*>(str);
        if (const int n = sl::ExtraSpellNumber(text, level)) {
            ++g_numbersEncoded;
            g_lastNumber = n;
            return n;
        }
    }
    return g_encodeNext(self, str, level);
}

void HookDecodeSpell(Word self, int id, Word str)
{
    const std::string res = sl::ExtraSpellResref(id);
    if (res.empty() || !str) {
        g_decodeNext(self, id, str);
        return;
    }
    ++g_numbersDecoded;
    g_stringAssign(str, res.c_str());
}

bool HookNumberSites(std::string& why)
{
    g_stringAssign = reinterpret_cast<AssignFn>(Sym(kCStringAssign));
    if (!g_stringAssign) {
        why = "CString::operator=(const char*) missing in the engine description";
        return false;
    }
    Word next = 0;
    const int enc = HookAllSites(kEncodeSpell, next, reinterpret_cast<const void*>(&HookEncodeSpell), why);
    g_encodeNext = reinterpret_cast<EncodeFn>(next);
    if (!enc)
        return false;
    next = 0;
    const int dec = HookAllSites(kDecodeSpell, next, reinterpret_cast<const void*>(&HookDecodeSpell), why);
    g_decodeNext = reinterpret_cast<DecodeFn>(next);
    g_numberSites = enc + dec;
    return dec > 0;
}

bool HookRestSites(std::string& why)
{
    Word next = 0;
    g_restSites = HookAllSites(kRest, next, reinterpret_cast<const void*>(&HookRest), why);
    g_restNext = reinterpret_cast<RestFn>(next);
    return g_restSites > 0;
}

// ---- Casting ---------------------------------------------------------------------------------------------------
//
// The engine casts from its own lists only. GetQuickButtons (the action bar's spell list and quick spell choices,
// CGameSprite20.cpp), Spell / SpellPoint (the cast actions: DecrementMemorized looks the copy up in the list of the
// SPL's level clamped to 7 / 9 / 08b.cpp) and HaveSpell (the HaveSpell triggers) see, for the
// length of one call, the creature's castable stored copies appended to its top priest / wizard list (own nodes,
// linked and unlinked by IEX; nothing in these calls frees a node of these lists). Their flags after the call go back
// to the storage (ResolveCast for sorcerers / shamans). Nested calls for the same creature see them once.
struct Node {
    Node* next;
    Node* prev;
    void* data;
};
struct Shown {
    Word sprite = 0;
    std::vector<sl::CastCopy> copies;
    std::vector<std::uint8_t*> recs;  // per copy: the record the engine sees
    std::vector<std::size_t> levelIdx, spellIdx;  // shown copies: where in the storage
    std::vector<std::unique_ptr<Node>> nodes;
    std::vector<std::unique_ptr<std::uint8_t[]>> owned;
    std::vector<Word> lists;  // per shown node: its list
};
struct CastOffsets {
    std::uint32_t priest = 0, mage = 0, listSize = 0, head = 0, tail = 0, count = 0, action = 0, string1 = 0, specific = 0;
    bool ok = false;
} g_co;
std::vector<Word> g_active;  // creatures whose stored copies are shown now (main thread)
using QuickButtonsFn = Word (*)(Word sprite, Word type, Word one);
using SpellFn = Word (*)(Word sprite, Word target);
using SpellPointFn = Word (*)(Word sprite);
using HaveSpellFn = Word (*)(Word sprite, Word name);
Word g_quickNext = 0, g_spellNext = 0, g_pointNext = 0, g_haveNext = 0;
int g_castSites = 0;
unsigned long long g_shownCalls = 0, g_castUsed = 0;
constexpr const char* kQuickButtons = "_ZN11CGameSprite15GetQuickButtonsEth";
constexpr const char* kSpell = "_ZN11CGameSprite5SpellEP11CGameAIBase";
constexpr const char* kSpellPoint = "_ZN11CGameSprite10SpellPointEv";
constexpr const char* kHaveSpell = "_ZN11CGameSprite9HaveSpellERK7CString";

std::uint32_t FieldOff(const char* type, const char* field)
{
    const TypeDesc* t = engineTypes.Get(type);
    std::uint32_t offset = 0;
    return t && t->Find(field, offset) ? offset : 0;
}

bool LoadCastOffsets()
{
    g_co.priest = FieldOff("CGameSprite", "m_memorizedSpellsPriest");
    g_co.mage = FieldOff("CGameSprite", "m_memorizedSpellsMage");
    const TypeDesc* list = engineTypes.Get("CPtrList");
    g_co.listSize = list ? list->size : 0;
    g_co.head = FieldOff("CPtrList", "m_pNodeHead");
    g_co.tail = FieldOff("CPtrList", "m_pNodeTail");
    g_co.count = FieldOff("CPtrList", "m_nCount");
    g_co.action = FieldOff("CGameSprite", "m_curAction");
    g_co.string1 = FieldOff("CAIAction", "m_string1");
    g_co.specific = FieldOff("CAIAction", "m_specificID");
    g_co.ok = g_co.priest && g_co.mage && g_co.listSize && g_co.head && g_co.tail && g_co.count && g_co.action &&
              g_co.string1 && g_co.specific;
    return g_co.ok;
}

Word TopList(Word sprite, std::uint16_t type)
{
    return type == sl::kPriest ? sprite + g_co.priest + 6 * g_co.listSize : sprite + g_co.mage + 8 * g_co.listSize;
}

template <typename T>
T& At(Word address)
{
    return *reinterpret_cast<T*>(address);
}

// The spell of the creature's running action: string 1, else its SPELL.IDS number (CGameSprite07b.cpp ActionSpellName).
std::string ActionSpell(Word sprite)
{
    const Word action = sprite + g_co.action;
    const char* s = At<const char*>(action + g_co.string1);
    if (s && *s)
        return sl::ResUpper(reinterpret_cast<const std::uint8_t*>(s));
    return sl::DecodeSpellId(At<std::int32_t>(action + g_co.specific));
}

bool Active(Word sprite)
{
    for (Word w : g_active)
        if (w == sprite)
            return true;
    return false;
}

// Appends the creature's castable stored copies to its top lists. `real`: also records the engine's own copies of
// those lists (Spell / SpellPoint). False when there is nothing to show.
bool Show(Word sprite, bool real, Shown& out)
{
    if (!sprite || !g_co.ok || Active(sprite))
        return false;
    {
        std::lock_guard<std::mutex> lock(g_mutex);
        const auto it = g_blocks.find(sprite);
        if (it == g_blocks.end())
            return false;
        const sl::Extras& ex = it->second;
        for (std::size_t li = 0; li < ex.levels.size(); ++li) {
            const sl::Level& lv = ex.levels[li];
            if ((lv.Type() != sl::kPriest && lv.Type() != sl::kWizard) || !sl::IsExtra(lv.Type(), lv.LevelIndex()))
                continue;
            for (std::size_t si = 0; si < lv.spells.size(); ++si) {
                const sl::Memorized& m = lv.spells[si];
                if (!(m.Flags() & 1))
                    continue;
                auto rec = std::make_unique<std::uint8_t[]>(16);
                std::memset(rec.get(), 0, 16);
                std::memcpy(rec.get(), m.raw, sl::kMemorizedSize);
                sl::CastCopy c;
                c.res = sl::ResUpper(m.raw);
                c.type = lv.Type();
                c.level = lv.LevelIndex();
                c.before = m.Flags();
                c.shown = true;
                out.copies.push_back(c);
                out.recs.push_back(rec.get());
                out.levelIdx.push_back(li);
                out.spellIdx.push_back(si);
                out.lists.push_back(TopList(sprite, lv.Type()));
                out.owned.push_back(std::move(rec));
            }
        }
    }
    if (out.copies.empty())
        return false;
    const std::size_t shown = out.copies.size();
    if (real) {
        for (std::uint16_t t : {sl::kPriest, sl::kWizard}) {
            for (Node* n = At<Node*>(TopList(sprite, t) + g_co.head); n; n = n->next) {
                auto* rec = static_cast<std::uint8_t*>(n->data);
                if (!rec)
                    continue;
                sl::CastCopy c;
                c.res = sl::ResUpper(rec);
                c.type = t;
                c.before = sl::Rd16(rec, 8);
                out.copies.push_back(c);
                out.recs.push_back(rec);
            }
        }
    }
    for (std::size_t i = 0; i < shown; ++i) {
        const Word list = out.lists[i];
        auto node = std::make_unique<Node>();
        node->next = nullptr;
        node->prev = At<Node*>(list + g_co.tail);
        node->data = out.recs[i];
        if (node->prev)
            node->prev->next = node.get();
        else
            At<Node*>(list + g_co.head) = node.get();
        At<Node*>(list + g_co.tail) = node.get();
        ++At<std::int32_t>(list + g_co.count);
        out.nodes.push_back(std::move(node));
    }
    out.sprite = sprite;
    g_active.push_back(sprite);
    ++g_shownCalls;
    return true;
}

// Unlinks the shown copies and writes the flags that stay (castRes: the spell the call cast, Spell / SpellPoint).
void Hide(Shown& s, const std::string* castRes)
{
    for (std::size_t i = 0; i < s.nodes.size(); ++i) {
        Node* n = s.nodes[i].get();
        const Word list = s.lists[i];
        if (n->prev)
            n->prev->next = n->next;
        else
            At<Node*>(list + g_co.head) = n->next;
        if (n->next)
            n->next->prev = n->prev;
        else
            At<Node*>(list + g_co.tail) = n->prev;
        --At<std::int32_t>(list + g_co.count);
    }
    for (Word& w : g_active)
        if (w == s.sprite) {
            w = g_active.back();
            g_active.pop_back();
            break;
        }
    if (!castRes)
        return;  // the call reads the lists only
    bool any = false;
    for (std::size_t i = 0; i < s.copies.size(); ++i) {
        s.copies[i].after = sl::Rd16(s.recs[i], 8);
        any = any || s.copies[i].Changed();
    }
    if (!any)
        return;
    const std::uint8_t cls = At<std::uint8_t>(s.sprite + kTypeAI + kTypeClass);
    const bool spontaneous[3] = {cls == kClassShaman, cls == kClassSorcerer, false};
    const std::vector<bool> keep = sl::ResolveCast(*castRes, spontaneous, s.copies);
    std::lock_guard<std::mutex> lock(g_mutex);
    const auto it = g_blocks.find(s.sprite);
    for (std::size_t i = 0; i < s.copies.size(); ++i) {
        const sl::CastCopy& c = s.copies[i];
        if (!c.Changed())
            continue;
        if (!c.shown) {
            if (!keep[i])
                sl::Wr16(s.recs[i], 8, c.before);
            continue;
        }
        if (!keep[i] || it == g_blocks.end())
            continue;
        sl::Extras& ex = it->second;
        if (s.levelIdx[i] >= ex.levels.size() || s.spellIdx[i] >= ex.levels[s.levelIdx[i]].spells.size())
            continue;
        sl::Memorized& m = ex.levels[s.levelIdx[i]].spells[s.spellIdx[i]];
        if (sl::ResUpper(m.raw) != c.res)
            continue;  // the storage changed during the call (a Lua listener)
        sl::Wr16(m.raw, 8, c.after);
        if (!(c.after & 1))
            ++g_castUsed;
    }
}

Word HookQuickButtons(Word sprite, Word type, Word one)
{
    Shown s;
    const bool shown = Show(sprite, false, s);
    const Word r = reinterpret_cast<QuickButtonsFn>(g_quickNext)(sprite, type, one);
    if (shown)
        Hide(s, nullptr);
    return r;
}

// sprite:GetQuickButtons(type, 0) called from Lua (Bubb's Spell Menu, IEX's EEex keybinds and spell helpers): a
// method call, no call site, so lua_methods sends it here (SetNativeMethodOverride). Same as HookQuickButtons with
// the engine function itself. The list the engine returns holds copies (CButtonData): nothing points into IEX nodes.
Word g_quickDirect = 0;
unsigned long long g_luaQuickCalls = 0;
Word LuaQuickButtons(Word sprite, Word type, Word one, Word, Word, Word)
{
    Shown s;
    const bool shown = Show(sprite, false, s);
    if (shown)
        ++g_luaQuickCalls;
    const Word r = reinterpret_cast<QuickButtonsFn>(g_quickDirect)(sprite, type, one);
    if (shown)
        Hide(s, nullptr);
    return r;
}

Word HookHaveSpell(Word sprite, Word name)
{
    Shown s;
    const bool shown = Show(sprite, false, s);
    const Word r = reinterpret_cast<HaveSpellFn>(g_haveNext)(sprite, name);
    if (shown)
        Hide(s, nullptr);
    return r;
}

Word HookSpell(Word sprite, Word target)
{
    Shown s;
    const bool shown = Show(sprite, true, s);
    const std::string res = shown ? ActionSpell(sprite) : std::string();
    const Word r = reinterpret_cast<SpellFn>(g_spellNext)(sprite, target);
    if (shown)
        Hide(s, &res);
    return r;
}

Word HookSpellPoint(Word sprite)
{
    Shown s;
    const bool shown = Show(sprite, true, s);
    const std::string res = shown ? ActionSpell(sprite) : std::string();
    const Word r = reinterpret_cast<SpellPointFn>(g_pointNext)(sprite);
    if (shown)
        Hide(s, &res);
    return r;
}

// All four or none: a list without the cast (or a cast without the list) would be worse than neither.
bool HookCastSites(std::string& why)
{
    if (!LoadCastOffsets()) {
        why = "sprite list / action fields missing in the engine description";
        return false;
    }
    struct Want {
        const char* fn;
        Word* next;
        const void* hook;
    };
    const Want wants[] = {{kQuickButtons, &g_quickNext, reinterpret_cast<const void*>(&HookQuickButtons)},
                          {kSpell, &g_spellNext, reinterpret_cast<const void*>(&HookSpell)},
                          {kSpellPoint, &g_pointNext, reinterpret_cast<const void*>(&HookSpellPoint)},
                          {kHaveSpell, &g_haveNext, reinterpret_cast<const void*>(&HookHaveSpell)}};
    for (const Want& w : wants) {
        if (!Sym(w.fn) || engineTypes.CallSitesOf(w.fn).empty()) {
            why = std::string(w.fn) + ": no call site in the engine description";
            return false;
        }
    }
    for (const Want& w : wants) {
        const int n = HookAllSites(w.fn, *w.next, w.hook, why);
        if (n <= 0)
            return false;  // (the ones before stay: each still calls through to the engine)
        g_castSites += n;
    }
    g_quickDirect = Sym(kQuickButtons);
    SetNativeMethodOverride(g_quickDirect, reinterpret_cast<Word>(&LuaQuickButtons));
    return true;
}

// ---- Install choices and levels: IEXHLA.2DA, IEXSPLVL.2DA ---------------------------------------------------------
//
// IEXHLA.2DA (the WeiDU component "HLA spells", docs/SPELL_LEVELS.md): rows MODE (0 = as the base game, 1 = HLA spells
// on a level of their own, wizard 10 / priest 8) and SLOTS (0 = slots from the class tables' new columns, 1 = one slot
// per HLA spell picked), column VALUE. MODE 1 needs this storage: it turns the option on. IEXSPLVL.2DA (mods):
// columns MAX_PRIEST / MAX_MAGE, the highest value wins (same file the books read).
struct Config {
    int hlaMode = 0, hlaSlots = 0;
    std::string epicMage, epicPriest;  // IEXHLA.2DA EPIC_MAGE / EPIC_PRIEST: the "Epic Spell Slot" HLA (choice 1c)
    bool progression = false;  // IEXSPLVL.2DA row IEX_PROGRESSION (install component "Spell slot progression")
    int maxPriest = 7, maxMage = 9;  // spell levels (1-based)
} g_cfg;
int g_hlaSites = 0, g_hlaPicked = 0, g_hlaEpic = 0, g_slotRefreshes = 0;

std::string Text2da(const char* res)
{
    const std::uint8_t* data = nullptr;
    std::uint32_t size = 0;
    if (!ResourceBytes(res, 0x3F4, data, size) || size < 2 || (data[0] == 0xFF && data[1] == 0xFF))
        return std::string();
    return std::string(reinterpret_cast<const char*>(data), size);
}

void ReadConfig()
{
    const sl::Table2da hla = sl::Parse2da(Text2da("IEXHLA"));
    g_cfg.hlaMode = sl::CellInt(hla.At("MODE", "VALUE"));
    g_cfg.hlaSlots = sl::CellInt(hla.At("SLOTS", "VALUE"));
    const std::string* em = hla.At("EPIC_MAGE", "VALUE");
    const std::string* ep = hla.At("EPIC_PRIEST", "VALUE");
    g_cfg.epicMage = em && *em != "*" ? *em : std::string();
    g_cfg.epicPriest = ep && *ep != "*" ? *ep : std::string();
    const sl::Table2da lv = sl::Parse2da(Text2da("IEXSPLVL"));
    for (const auto& r : lv.rows) {
        if (r.first == "IEX_PROGRESSION")
            g_cfg.progression = true;
        g_cfg.maxPriest = std::max(g_cfg.maxPriest, sl::CellInt(lv.At(r.first, "MAX_PRIEST")));
        g_cfg.maxMage = std::max(g_cfg.maxMage, sl::CellInt(lv.At(r.first, "MAX_MAGE")));
    }
    if (g_cfg.hlaMode == 1) {
        g_cfg.maxPriest = std::max(g_cfg.maxPriest, 8);
        g_cfg.maxMage = std::max(g_cfg.maxMage, 10);
    }
    g_cfg.maxPriest = std::min(g_cfg.maxPriest, 99);
    g_cfg.maxMage = std::min(g_cfg.maxMage, 99);
}

// ---- Slots ---------------------------------------------------------------------------------------------------
//
// The engine's slot rules are generic in the spell level: CRuleTables::GetMaxMemorizedSpellsMage(type, stats, kit,
// level) / GetMaxMemorizedSpellsPriest(type, stats, level, &wisBonus) read the column
// named after the level in MXSPLWIZ / MXSPLSRC / MXSPLDD / MXSPLBRD / MXSPLPRS / MXSPLDRU / MXSPLSHM / MXSPLPAL /
// MXSPLRAN (+ MXSPLWIS); a missing column gives the tables' default, 0. Only the callers stop at 9 / 7. For each
// extra level up to the configured maximum, the creature's stored slot count follows the tables (base = count =
// slots + wisdom bonus) when they give it a slot or it already has a record of that level; HLA level with SLOTS 1
// (one slot per pick) excluded. Refreshed at rest (before the copies are re-armed), when an HLA is picked and when
// a book opens (IEX_SpellLevels_RefreshSlots).
using MageSlotsFn = int (*)(Word rules, Word type, Word stats, std::uint32_t kit, int level);
using PriestSlotsFn = int (*)(Word rules, Word type, Word stats, int level, int* wisBonus);
constexpr const char* kMageSlots = "_ZNK11CRuleTables25GetMaxMemorizedSpellsMageERK13CAIObjectTypeR13CDerivedStatsji";
constexpr const char* kPriestSlots = "_ZNK11CRuleTables27GetMaxMemorizedSpellsPriestERK13CAIObjectTypeR13CDerivedStatsiRi";
struct SlotOffsets {
    std::uint32_t chitinGame = 0, startType = 0, derived = 0, base = 0, kitHigh = 0, kitLow = 0;
    Word chitin = 0;
    MageSlotsFn mage = nullptr;
    PriestSlotsFn priest = nullptr;
    bool ok = false;
} g_so;

bool LoadSlotOffsets()
{
    g_so.chitin = Sym("g_pBaldurChitin");
    g_so.chitinGame = FieldOff("CBaldurChitin", "m_pObjectGame");
    g_so.startType = FieldOff("CGameSprite", "m_startTypeAI");
    g_so.derived = FieldOff("CGameSprite", "m_derivedStats");
    g_so.base = FieldOff("CGameSprite", "m_baseStats");
    g_so.kitHigh = FieldOff("CCreatureFileHeader", "m_mageSpecUpperWord");
    g_so.kitLow = FieldOff("CCreatureFileHeader", "m_mageSpecialization");
    g_so.mage = reinterpret_cast<MageSlotsFn>(Sym(kMageSlots));
    g_so.priest = reinterpret_cast<PriestSlotsFn>(Sym(kPriestSlots));
    g_so.ok = g_so.chitin && g_so.chitinGame && g_so.startType && g_so.derived && g_so.base && g_so.kitHigh &&
              g_so.kitLow && g_so.mage && g_so.priest;
    return g_so.ok;
}

Word Rules()
{
    const Word chitin = g_so.chitin ? At<Word>(g_so.chitin) : 0;
    return chitin ? At<Word>(chitin + g_so.chitinGame) : 0;  // CInfGame derives from CRuleTables (offset 0)
}

void SetLevelSlots(sl::Extras& ex, std::uint16_t type, std::uint16_t levelIndex, int slots, bool create)
{
    sl::Level* lv = sl::FindLevel(ex, type, levelIndex);
    if (!lv) {
        if (!create)
            return;
        ex.levels.push_back(sl::MakeLevel(type, levelIndex, 0, 0));
        lv = &ex.levels.back();
    }
    const auto v = static_cast<std::uint16_t>(std::clamp(slots, 0, 0xffff));
    sl::Wr16(lv->raw, 2, v);
    sl::Wr16(lv->raw, 4, v);
}

void RefreshSlots(Word sprite)
{
    if (!sprite || !g_so.ok || (g_cfg.maxMage <= 9 && g_cfg.maxPriest <= 7))
        return;
    const Word rules = Rules();
    if (!rules)
        return;
    const Word type = sprite + g_so.startType, stats = sprite + g_so.derived;
    const std::uint32_t kit = (static_cast<std::uint32_t>(At<std::uint16_t>(sprite + g_so.base + g_so.kitHigh)) << 16) |
                              At<std::uint16_t>(sprite + g_so.base + g_so.kitLow);
    std::vector<std::pair<std::uint16_t, std::pair<std::uint16_t, int>>> todo;  // type, (level index, slots)
    // choice 1c (SLOTS 2): wizard 10 / priest 8 = the table's slots (spell slot progression component) + one per
    // "Epic Spell Slot" pick
    const bool epic = g_cfg.hlaMode == 1 && g_cfg.hlaSlots == 2;
    for (int level = 10; level <= g_cfg.maxMage; ++level) {
        if (g_cfg.hlaMode == 1 && g_cfg.hlaSlots == 1 && level == 10)
            continue;
        int slots = g_so.mage(rules, type, stats, kit, level);
        if (epic && level == 10)
            slots = (slots > 0 ? slots : 0) + HlaMarkerCount(sprite, g_cfg.epicMage);
        todo.push_back({sl::kWizard, {static_cast<std::uint16_t>(level - 1), slots}});
    }
    for (int level = 8; level <= g_cfg.maxPriest; ++level) {
        if (g_cfg.hlaMode == 1 && g_cfg.hlaSlots == 1 && level == 8)
            continue;
        int wis = 0;
        const int table = g_so.priest(rules, type, stats, level, &wis);
        int slots = table > 0 ? table + wis : 0;
        if (epic && level == 8)
            slots += HlaMarkerCount(sprite, g_cfg.epicPriest);
        todo.push_back({sl::kPriest, {static_cast<std::uint16_t>(level - 1), slots}});
    }
    std::lock_guard<std::mutex> lock(g_mutex);
    auto it = g_blocks.find(sprite);
    for (const auto& t : todo) {
        const int slots = t.second.second;
        if (it == g_blocks.end()) {
            if (slots <= 0)
                continue;
            it = g_blocks.emplace(sprite, sl::Extras{}).first;
        }
        SetLevelSlots(it->second, t.first, t.second.first, slots, slots > 0);
    }
    ++g_slotRefreshes;
}

// ---- HLA spells (install option 1) -------------------------------------------------------------------------------
//
// CScreenCreateChar::CompleteCharacterHighLevelAbilities (CScreenCreateChar4.cpp:212; level up and high-level
// chargen) grants each picked "GA_" ability through CGameSprite::AddSpecialAbility(res, 0), its only call there
// (Linux 0x338d1e, Windows 0x2b350e; consts IEX.spelllevels.hla.site.N): a wizard spell becomes a known spell of its
// SPL level (9), a priest spell of 7. With IEXHLA.2DA MODE 1 those go to the IEX storage at wizard 10 / priest 8
// instead (SLOTS 1: one more slot there per pick; SLOTS 0: slots from the tables); anything else goes to the engine.
using AddAbilityFn = void (*)(Word sprite, Word res, int feedback);
constexpr const char* kAddSpecialAbility = "_ZN11CGameSprite17AddSpecialAbilityERK7CResRefi";
AddAbilityFn g_addAbility = nullptr;

void HookHlaAdd(Word sprite, Word resRef, int feedback)
{
    const std::string res = resRef ? sl::ResUpper(reinterpret_cast<const std::uint8_t*>(resRef)) : std::string();
    // choice 1c: the "Epic Spell Slot" HLA (repeatable) = one more stored slot on wizard 10 / priest 8, no ability
    if (sprite && g_cfg.hlaMode == 1 && !res.empty() && (res == g_cfg.epicMage || res == g_cfg.epicPriest)) {
        const std::uint16_t type = res == g_cfg.epicMage ? sl::kWizard : sl::kPriest;
        const std::uint16_t levelIndex = type == sl::kWizard ? 9 : 7;
        // the table's slots + the earlier picks (their markers), then this pick (its marker comes after this call)
        RefreshSlots(sprite);
        int now = 0;
        {
            std::lock_guard<std::mutex> lock(g_mutex);
            sl::Extras& ex = g_blocks[sprite];
            sl::Level* lv = sl::FindLevel(ex, type, levelIndex);
            now = (lv ? lv->BaseCount() : 0) + 1;
            SetLevelSlots(ex, type, levelIndex, now, true);
            ++g_hlaEpic;
        }
        Log("Extra spell levels: HLA %s picked: %s level %d now has %d slot(s)", res.c_str(), type == sl::kWizard ? "wizard" : "priest",
            levelIndex + 1, now);
        return;
    }
    const std::uint8_t* spl = nullptr;
    std::uint32_t size = 0;
    std::uint16_t type = 0, levelIndex = 0;
    if (!sprite || res.empty() || !ResourceBytes(res.c_str(), 0x3EE, spl, size) || !sl::HlaTarget(spl, size, type, levelIndex)) {
        g_addAbility(sprite, resRef, feedback);
        return;
    }
    {
        std::lock_guard<std::mutex> lock(g_mutex);
        sl::Extras& ex = g_blocks[sprite];
        bool known = false;
        for (const sl::Known& k : ex.known)
            known = known || (k.Type() == type && k.Level() == levelIndex && ResOf(k.raw) == res);
        if (!known)
            ex.known.push_back(sl::MakeKnown(res.c_str(), type, levelIndex));
        if (g_cfg.hlaSlots == 1) {
            sl::Level* lv = sl::FindLevel(ex, type, levelIndex);
            const int now = lv ? lv->BaseCount() : 0;
            SetLevelSlots(ex, type, levelIndex, now + 1, true);
        }
        ++g_hlaPicked;
    }
    Log("Extra spell levels: HLA %s picked: %s level %d (IEX storage)", res.c_str(), type == sl::kWizard ? "wizard" : "priest",
        levelIndex + 1);
    if (g_cfg.hlaSlots != 1 && g_cfg.hlaSlots != 2)
        RefreshSlots(sprite);
}

bool Sites(const char* prefix, Word fn, std::vector<Word>& out, std::string& why);

bool HookHlaSites(std::string& why)
{
    const Word fn = Sym(kAddSpecialAbility);
    if (!fn) {
        why = "CGameSprite::AddSpecialAbility missing in the engine description";
        return false;
    }
    std::vector<Word> sites;
    if (!Sites("IEX.spelllevels.hla.site.", fn, sites, why))
        return false;
    g_addAbility = reinterpret_cast<AddAbilityFn>(fn);
    for (Word site : sites)
        g_hlaSites += HookCallSite(site, fn, reinterpret_cast<const void*>(&HookHlaAdd)) ? 1 : 0;
    return g_hlaSites > 0;
}

// ---- Learning (opcode 147, AddSpecialAbility, cheats) ------------------------------------------------------------
//
// Every known spell the engine adds goes through CGameSprite::AddKnownSpell(res, level, list, type) (CGameSprite20.cpp
// :1209), directly or through AddKnownSpellPriest / AddKnownSpellMage (&m_knownSpells*[level] computed without a bound
// check). Opcode 147 and AddSpecialAbility pass the SPL's level - 1. A level past the engine's lists goes to the IEX
// storage instead (LearnTarget): the engine never gets it. Call sites: consts IEX.spelllevels.learn.site.N (generic,
// both builds; Unmarshal excluded: the load path strips extra records itself), .learnpriest.site.N /
// .learnmage.site.N (Linux: the wrappers tail-jump to AddKnownSpell, so their callers are hooked; Windows: the
// wrappers call it, the generic sites cover them).
using AddKnownFn = Word (*)(Word sprite, Word res, Word level, Word list, Word type);
using AddKnownBookFn = Word (*)(Word sprite, Word res, Word level);
constexpr const char* kAddKnown = "_ZN11CGameSprite13AddKnownSpellERK7CResRefiP13CTypedPtrListI8CPtrListP23CCreatureFileKnownSpellEh";
constexpr const char* kAddKnownPriest = "_ZN11CGameSprite19AddKnownSpellPriestERK7CResRefi";
constexpr const char* kAddKnownMage = "_ZN11CGameSprite17AddKnownSpellMageERK7CResRefi";
AddKnownFn g_addKnown = nullptr;
AddKnownBookFn g_addKnownPriest = nullptr, g_addKnownMage = nullptr;
int g_learnSites = 0, g_learned = 0, g_learnRefused = 0;

// 1 = learned, 0 = already known / missing / refused (the engine's BOOL)
Word LearnStored(Word sprite, Word resRef, std::uint16_t type, int levelIndex, sl::Learn what)
{
    const std::string res = resRef ? sl::ResUpper(reinterpret_cast<const std::uint8_t*>(resRef)) : std::string();
    const std::uint8_t* spl = nullptr;
    std::uint32_t size = 0;
    if (what == sl::Learn::Refuse || !sprite || res.empty() || !ResourceBytes(res.c_str(), 0x3EE, spl, size)) {
        std::lock_guard<std::mutex> lock(g_mutex);
        ++g_learnRefused;
        Log("Extra spell levels: %s not learned at %s level %d (past the configured maximum or missing)", res.c_str(),
            type == sl::kWizard ? "wizard" : "priest", levelIndex + 1);
        return 0;
    }
    {
        std::lock_guard<std::mutex> lock(g_mutex);
        sl::Extras& ex = g_blocks[sprite];
        for (const sl::Known& k : ex.known)
            if (k.Type() == type && k.Level() == levelIndex && ResOf(k.raw) == res)
                return 0;
        ex.known.push_back(sl::MakeKnown(res.c_str(), type, static_cast<std::uint16_t>(levelIndex)));
        ++g_learned;
    }
    Log("Extra spell levels: %s learned at %s level %d (IEX storage)", res.c_str(), type == sl::kWizard ? "wizard" : "priest",
        levelIndex + 1);
    RefreshSlots(sprite);
    return 1;
}

int MaxLevel(std::uint16_t type) { return type == sl::kWizard ? g_cfg.maxMage : g_cfg.maxPriest; }

Word HookAddKnown(Word sprite, Word res, Word level, Word list, Word type)
{
    const auto t = static_cast<std::uint16_t>(type & 0xff);
    const int lv = static_cast<int>(static_cast<std::int32_t>(level));
    const sl::Learn what = sl::LearnTarget(t, lv, MaxLevel(t));
    if (what == sl::Learn::Engine)
        return g_addKnown(sprite, res, level, list, type);
    return LearnStored(sprite, res, t, lv, what);
}
Word HookAddKnownPriest(Word sprite, Word res, Word level)
{
    const int lv = static_cast<int>(static_cast<std::int32_t>(level));
    const sl::Learn what = sl::LearnTarget(sl::kPriest, lv, g_cfg.maxPriest);
    return what == sl::Learn::Engine ? g_addKnownPriest(sprite, res, level) : LearnStored(sprite, res, sl::kPriest, lv, what);
}
Word HookAddKnownMage(Word sprite, Word res, Word level)
{
    const int lv = static_cast<int>(static_cast<std::int32_t>(level));
    const sl::Learn what = sl::LearnTarget(sl::kWizard, lv, g_cfg.maxMage);
    return what == sl::Learn::Engine ? g_addKnownMage(sprite, res, level) : LearnStored(sprite, res, sl::kWizard, lv, what);
}

bool HookLearnSites(std::string& why)
{
    const Word gen = Sym(kAddKnown);
    if (!gen) {
        why = "CGameSprite::AddKnownSpell missing in the engine description";
        return false;
    }
    std::vector<Word> sites;
    if (!Sites("IEX.spelllevels.learn.site.", gen, sites, why))
        return false;
    g_addKnown = reinterpret_cast<AddKnownFn>(gen);
    int want = static_cast<int>(sites.size());
    for (Word site : sites)
        g_learnSites += HookCallSite(site, gen, reinterpret_cast<const void*>(&HookAddKnown)) ? 1 : 0;
    const std::pair<const char*, const char*> books[] = {{kAddKnownPriest, "IEX.spelllevels.learnpriest.site."},
                                                         {kAddKnownMage, "IEX.spelllevels.learnmage.site."}};
    for (const auto& b : books) {
        std::uint64_t first = 0;
        if (!engineTypes.Const((std::string(b.second) + "0").c_str(), first))
            continue;  // Windows: none
        const Word fn = Sym(b.first);
        std::vector<Word> bs;
        std::string w;
        if (!fn || !Sites(b.second, fn, bs, w)) {
            why = fn ? w : std::string(b.first) + " missing in the engine description";
            return false;
        }
        (b.first == kAddKnownPriest ? g_addKnownPriest : g_addKnownMage) = reinterpret_cast<AddKnownBookFn>(fn);
        const void* hook = b.first == kAddKnownPriest ? reinterpret_cast<const void*>(&HookAddKnownPriest)
                                                      : reinterpret_cast<const void*>(&HookAddKnownMage);
        want += static_cast<int>(bs.size());
        for (Word site : bs)
            g_learnSites += HookCallSite(site, fn, hook) ? 1 : 0;
    }
    if (g_learnSites != want)
        Log("Extra spell levels: %d of %d learning call sites hooked", g_learnSites, want);
    return g_learnSites > 0;
}

// ---- Class spells past the engine's levels (item 2) -----------------------------------------------------------
//
// IEX adds no spells: a mod adds them. The class list of an extra level (wizard 10+, priest 8+) is, like the engine's
// SPWI<level><nn> lists, every SPL named SPWI<level><nn> / SPPR<level><nn> (nn 01-99) plus the IEX list of that type
// and level (IEXSPLST.2DA rows, IEX_SpellList_Add; spell_lists.cpp), kept when the file exists, its header type and
// level match, and HIDESPL.2DA does not hide it. Used by:
//   - the priests' automatic spells: after CGameSprite::AddNewSpellsPriest (level up, dual-class, chargen; call sites
//     IEX.spelllevels.autopriest.site.N), a cleric / druid / ranger / paladin with slots at an extra priest level
//     learns that level's spells it can use (the engine's rules);
//   - the sorcerer / shaman level-up picks: CScreenCreateChar::ShowNextSpellScreen (sites .nextspell.site.N) opens
//     the engine's pick screen (CHARGEN_CHOOSE_SPELLS) for an extra level when SPLSRCKN / SPLSHMKN grew there, the
//     picks capped to the spells that exist and the character can still learn: no spell, no screen. The chosen
//     spells go through AddChosenSpellsToKnown -> AddKnownSpellMage / Priest -> the learning hook above.
//   - CScreenCreateChar::CancelMemorizeSpells (sites .cancelspell.site.N) indexes a 10-byte sprite array with the
//     panel's spell level: on an extra level it runs as if on level 9 with nothing pending.
// The spell list getters never see an extra level (spell_lists.cpp Original(): "SPWI10nn" does not fit their
// buffer); the spellLists switch is turned on before a pick screen opens, so that the specialist check of the
// Done button (MageSchoolSpellsAvailable, inlined on Windows) gets an empty list instead.
using SpriteFn = void (*)(Word sprite);
using ScreenSpriteFn = void (*)(Word screen, Word sprite);
using ScreenFn = void (*)(Word screen);
using UiPushFn = void (*)(const char* name);
constexpr const char* kAddNewSpellsPriest = "_ZN11CGameSprite18AddNewSpellsPriestEv";
constexpr const char* kShowNextSpellScreen = "_ZN17CScreenCreateChar19ShowNextSpellScreenEP11CGameSprite";
constexpr const char* kCancelMemorize = "_ZN17CScreenCreateChar20CancelMemorizeSpellsEv";
constexpr const char* kUiPush = "_Z6uiPushPKc";
// CScreenCreateChar fields (same offsets on both builds, checked in ShowNextSpellScreen / CancelMemorizeSpells)
constexpr std::uint32_t kCcStep = 0x768, kCcPicks = 0x77c, kCcPending = 0x8cc, kCcSpellLevel = 0x8e4,
                        kCcLastSpellLevel = 0x8e5, kCcSchoolPicks = 0x8f6, kCcPrevLevel = 0x9d8;
constexpr int kPanelChooseSpells = 11;
SpriteFn g_addNewPriest = nullptr;
ScreenSpriteFn g_nextSpell = nullptr;
ScreenFn g_cancelMemorize = nullptr;
UiPushFn g_uiPush = nullptr;
std::uint32_t g_offClass = 0, g_offAlign = 0, g_offLevel1 = 0;
int g_classSites = 0, g_autoLearned = 0, g_picksOpened = 0;

std::set<std::string> HiddenSpells()
{
    std::set<std::string> out;
    const sl::Table2da t = sl::Parse2da(Text2da("HIDESPL"));
    for (const auto& r : t.rows) {
        std::string name = r.first;
        for (char& c : name)
            c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
        if (sl::CellInt(t.At(r.first, "IS_HIDDEN")) != 0)
            out.insert(name);
    }
    return out;
}

struct ClassSpell {
    std::string res;
    sl::SplInfo info;
};

// The class list of an extra level (see above), in order: numbered names, then the IEX list.
std::vector<ClassSpell> ClassSpells(std::uint16_t type, int level)
{
    std::vector<ClassSpell> out;
    std::vector<std::string> names = sl::NumberedNames(type, level);
    for (std::string& r : SpellListEntries(type == sl::kPriest ? 1 : 2, level))
        names.push_back(r);
    const std::set<std::string> hidden = HiddenSpells();
    std::set<std::string> seen;
    for (const std::string& res : names) {
        if (!seen.insert(res).second || hidden.count(res))
            continue;
        const std::uint8_t* spl = nullptr;
        std::uint32_t size = 0;
        ClassSpell c{res, {}};
        if (!ResourceBytes(res.c_str(), 0x3EE, spl, size) || !sl::ParseSpl(spl, size, c.info))
            continue;
        if (c.info.type != sl::SplTypeOf(type) || c.info.level != static_cast<std::uint32_t>(level))
            continue;
        out.push_back(c);
    }
    return out;
}

bool StoredKnown(Word sprite, std::uint16_t type, int levelIndex, const std::string& res)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    auto it = g_blocks.find(sprite);
    if (it == g_blocks.end())
        return false;
    for (const sl::Known& k : it->second.known)
        if (k.Type() == type && k.Level() == levelIndex && ResOf(k.raw) == res)
            return true;
    return false;
}

int StoredSlots(Word sprite, std::uint16_t type, int levelIndex)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    auto it = g_blocks.find(sprite);
    if (it == g_blocks.end())
        return 0;
    const sl::Level* lv = sl::FindLevel(it->second, type, static_cast<std::uint16_t>(levelIndex));
    return lv ? lv->BaseCount() : 0;
}

void AutoLearnPriest(Word sprite)
{
    if (!sprite || g_cfg.maxPriest <= 7 || !g_so.ok || !g_offClass)
        return;
    RefreshSlots(sprite);
    const std::uint8_t cls = At<std::uint8_t>(sprite + g_so.startType + g_offClass);
    const std::uint8_t al = At<std::uint8_t>(sprite + g_so.startType + g_offAlign);
    if (!sl::ClericClass(cls) && !sl::DruidClass(cls))
        return;
    int learned = 0;
    for (int level = 8; level <= g_cfg.maxPriest; ++level) {
        if (StoredSlots(sprite, sl::kPriest, level - 1) <= 0)
            continue;
        for (const ClassSpell& c : ClassSpells(sl::kPriest, level)) {
            if (!sl::PriestAutoUsable(c.info, cls, al) || StoredKnown(sprite, sl::kPriest, level - 1, c.res))
                continue;
            std::lock_guard<std::mutex> lock(g_mutex);
            g_blocks[sprite].known.push_back(sl::MakeKnown(c.res.c_str(), sl::kPriest, static_cast<std::uint16_t>(level - 1)));
            ++learned;
        }
    }
    if (learned) {
        g_autoLearned += learned;
        Log("Extra spell levels: %d priest spell(s) of level 8+ learned automatically", learned);
    }
}

void HookAddNewPriest(Word sprite)
{
    g_addNewPriest(sprite);
    AutoLearnPriest(sprite);
}

// Opens the pick screen of an extra level; false when nothing can be picked there.
bool OpenPicks(Word screen, Word sprite, bool shaman, int level, int picks)
{
    const std::uint16_t type = shaman ? sl::kPriest : sl::kWizard;
    const std::uint8_t al = At<std::uint8_t>(sprite + g_so.startType + g_offAlign);
    std::vector<ClassSpell> list;
    int unknown = 0;
    for (ClassSpell& c : ClassSpells(type, level)) {
        if (!sl::PickUsable(c.info, shaman, al))
            continue;
        if (!StoredKnown(sprite, type, level - 1, c.res))
            ++unknown;
        list.push_back(c);
    }
    const int n = std::min(picks, unknown);
    if (n <= 0) {
        Log("Extra spell levels: %s level %d: %d new pick(s), no spell to learn: no screen", shaman ? "shaman" : "sorcerer",
            level, picks);
        return false;
    }
    std::string why;
    if (!hp::Installed(hp::kSpellLists) && !hp::Install(hp::kSpellLists, 0, 0, why)) {
        Log("Extra spell levels: spellLists switch unavailable (%s): no pick screen past the engine's levels", why.c_str());
        return false;
    }
    lua_State* L = hp::State();
    if (!L || !g_uiPush)
        return false;
    const int top = lua.gettop(L);
    lua.getglobal(L, "IEXSL_OpenPicks");
    if (lua.type(L, -1) != LUA_TFUNCTION) {
        lua.settop(L, top);
        return false;
    }
    lua.pushinteger(L, level);
    lua.pushboolean(L, shaman ? 1 : 0);
    lua.pushinteger(L, n);
    lua.createtable(L, static_cast<int>(list.size()), 0);
    int i = 0;
    for (const ClassSpell& c : list) {
        lua.createtable(L, 0, 5);
        lua.pushstring(L, c.res.c_str());
        lua.setfield(L, -2, "resref");
        lua.pushinteger(L, static_cast<lua_Integer>(c.info.name));
        lua.setfield(L, -2, "name");
        lua.pushinteger(L, static_cast<lua_Integer>(c.info.desc));
        lua.setfield(L, -2, "desc");
        lua.pushstring(L, c.info.icon.c_str());
        lua.setfield(L, -2, "icon");
        lua.pushboolean(L, StoredKnown(sprite, type, level - 1, c.res) ? 1 : 0);
        lua.setfield(L, -2, "known");
        lua.rawseti(L, -2, ++i);
    }
    const bool ok = lua.pcallk(L, 4, 1, 0, 0, nullptr) == 0 && lua.toboolean(L, -1);
    if (!ok) {
        const char* err = lua.type(L, -1) == LUA_TSTRING ? lua.tolstring(L, -1, nullptr) : "false";
        Log("Extra spell levels: IEXSL_OpenPicks failed: %s", err ? err : "?");
    }
    lua.settop(L, top);
    if (!ok)
        return false;
    At<std::uint8_t>(screen + kCcSpellLevel) = static_cast<std::uint8_t>(level);
    At<std::uint8_t>(screen + kCcLastSpellLevel) = static_cast<std::uint8_t>(level);
    At<std::int32_t>(screen + kCcPicks) = n;
    At<std::uint16_t>(screen + kCcSchoolPicks) = 0;
    At<std::int32_t>(screen + kCcStep) = kPanelChooseSpells;
    g_uiPush("CHARGEN_CHOOSE_SPELLS");
    ++g_picksOpened;
    Log("Extra spell levels: %s level %d: %d pick(s) of %d spell(s)", shaman ? "shaman" : "sorcerer", level, n,
        static_cast<int>(list.size()));
    return true;
}

void HookNextSpell(Word screen, Word sprite)
{
    if (!screen || !sprite || !g_so.ok || !g_offClass) {
        g_nextSpell(screen, sprite);
        return;
    }
    const std::uint8_t cls = At<std::uint8_t>(sprite + g_so.startType + g_offClass);
    const bool shaman = cls == 21;
    const int engineMax = shaman ? 7 : 9, cfgMax = shaman ? g_cfg.maxPriest : g_cfg.maxMage;
    if ((cls != 19 && !shaman) || cfgMax <= engineMax) {
        g_nextSpell(screen, sprite);
        return;
    }
    const sl::Table2da known = sl::Parse2da(Text2da(shaman ? "SPLSHMKN" : "SPLSRCKN"));
    const int now = At<std::uint16_t>(sprite + g_so.derived + g_offLevel1);
    const int before = At<std::int32_t>(screen + kCcPrevLevel);
    const int from = At<std::uint8_t>(screen + kCcSpellLevel);
    // the engine's own levels first: it finds them itself
    for (int level = std::max(from, 1); level <= engineMax; ++level)
        if (sl::NewPicks(known, level, now, before) > 0) {
            g_nextSpell(screen, sprite);
            return;
        }
    for (int level = std::max(from, engineMax + 1); level <= cfgMax; ++level) {
        const int picks = sl::NewPicks(known, level, now, before);
        if (picks > 0 && OpenPicks(screen, sprite, shaman, level, picks))
            return;
    }
    g_nextSpell(screen, sprite);  // nothing left: the engine ends the sequence
}

void HookCancelMemorize(Word screen)
{
    if (screen && At<std::uint8_t>(screen + kCcSpellLevel) > 9) {
        At<std::uint8_t>(screen + kCcSpellLevel) = 9;
        At<std::int32_t>(screen + kCcPending) = 0;
    }
    g_cancelMemorize(screen);
}

bool HookClassSites(std::string& why)
{
    g_offClass = FieldOff("CAIObjectType", "m_Class");
    g_offAlign = FieldOff("CAIObjectType", "m_Alignment");
    g_offLevel1 = FieldOff("CDerivedStats", "m_nLevel1");
    g_uiPush = reinterpret_cast<UiPushFn>(Sym(kUiPush));
    if (!g_offClass || !g_offAlign || !g_offLevel1 || !g_uiPush || !g_so.ok) {
        why = "class / level fields, uiPush or slot rules missing in the engine description";
        return false;
    }
    struct One {
        const char* fn;
        const char* prefix;
        const void* hook;
        Word* original;
    };
    Word a = 0, b = 0, c = 0;
    const One all[] = {{kAddNewSpellsPriest, "IEX.spelllevels.autopriest.site.", reinterpret_cast<const void*>(&HookAddNewPriest), &a},
                       {kShowNextSpellScreen, "IEX.spelllevels.nextspell.site.", reinterpret_cast<const void*>(&HookNextSpell), &b},
                       {kCancelMemorize, "IEX.spelllevels.cancelspell.site.", reinterpret_cast<const void*>(&HookCancelMemorize), &c}};
    std::vector<std::pair<Word, const One*>> todo;
    for (const One& o : all) {
        const Word fn = Sym(o.fn);
        std::vector<Word> sites;
        if (!fn || !Sites(o.prefix, fn, sites, why)) {
            if (!fn)
                why = std::string(o.fn) + " missing in the engine description";
            return false;
        }
        *o.original = fn;
        for (Word s : sites)
            todo.push_back({s, &o});
    }
    // all checked: patch (the cancel guard first, the screens last)
    g_addNewPriest = reinterpret_cast<SpriteFn>(a);
    g_nextSpell = reinterpret_cast<ScreenSpriteFn>(b);
    g_cancelMemorize = reinterpret_cast<ScreenFn>(c);
    for (auto it = todo.rbegin(); it != todo.rend(); ++it)
        g_classSites += HookCallSite(it->first, *it->second->original, it->second->hook) ? 1 : 0;
    return g_classSites == static_cast<int>(todo.size());
}

// One option: environment variable first, else Baldur.lua [IEX] (default 0).
bool Wanted(std::string& reason)
{
    if (const char* v = std::getenv("IEX_EXTRA_SPELL_LEVELS"); v && *v) {
        reason = std::string("IEX_EXTRA_SPELL_LEVELS=") + v;
        return std::strcmp(v, "0") != 0;
    }
    using GetIntFn = int (*)(const char*, const char*, int);
    const auto getInt = reinterpret_cast<GetIntFn>(Sym(kGetProfileInt));
    const bool on = getInt ? getInt("IEX", "Extra Spell Levels", 0) != 0 : false;
    reason = std::string("Baldur.lua 'Extra Spell Levels' = ") + (on ? "1" : "0 (default)");
    return on;
}

bool Sites(const char* prefix, Word fn, std::vector<Word>& out, std::string& why)
{
    for (int i = 0; i < kMaxSites; ++i) {
        std::uint64_t rva = 0;
        if (!engineTypes.Const((std::string(prefix) + std::to_string(i)).c_str(), rva) || !rva)
            break;
        const Word site = EngineImageBase() + static_cast<Word>(rva);
        if (CallTarget(site) != fn) {
            why = std::string(prefix) + std::to_string(i) + " does not call the expected function (other build or another patch)";
            return false;
        }
        out.push_back(site);
    }
    if (out.empty()) {
        why = std::string("no ") + prefix + "N in the engine description";
        return false;
    }
    return true;
}

bool Install(std::string& why)
{
    const Word un = Sym(kUnmarshal), dt = Sym(kDtor);
    if (!un || !dt) {
        why = "CGameSprite::Unmarshal or ~CGameSprite missing in the engine description";
        return false;
    }
    std::vector<Word> unSites, dtSites;
    if (!Sites("IEX.spelllevels.unmarshal.site.", un, unSites, why) || !Sites("IEX.spelllevels.dtor.site.", dt, dtSites, why))
        return false;
    g_unmarshal = reinterpret_cast<UnmarshalFn>(un);
    g_dtor = reinterpret_cast<DtorFn>(dt);
    // destructor first: a block is never created without its cleanup
    for (Word s : dtSites)
        g_dtorSites += HookCallSite(s, dt, reinterpret_cast<const void*>(&HookDtor)) ? 1 : 0;
    if (g_dtorSites != static_cast<int>(dtSites.size())) {
        why = "code write failed at a ~CGameSprite call site";
        return false;
    }
    for (Word s : unSites)
        g_unmarshalSites += HookCallSite(s, un, reinterpret_cast<const void*>(&HookUnmarshal)) ? 1 : 0;
    if (g_unmarshalSites == 0) {
        why = "code write failed at the Unmarshal call site";
        return false;
    }
    std::string restWhy, castWhy;
    if (!HookRestSites(restWhy))
        Log("Extra spell levels: rest does not re-arm the stored levels: %s", restWhy.c_str());
    if (!HookCastSites(castWhy))
        Log("Extra spell levels: stored spells cannot be cast: %s", castWhy.c_str());
    LoadEffectOffsets();
    if (!g_eo.ok)
        Log("Extra spell levels: effect lists missing in the engine description: no opcode 42 / 62 on the extra levels");
    std::string numberWhy;
    if (!HookNumberSites(numberWhy))
        Log("Extra spell levels: spell numbers of levels 10+ stay the engine's: %s", numberWhy.c_str());
    std::string protWhy;
    if (!HookProtectionSites(protWhy))
        Log("Extra spell levels: level 10+ spells go through level protections: %s", protWhy.c_str());
    if (!LoadSlotOffsets())
        Log("Extra spell levels: slot rules missing in the engine description: no slots from the class tables");
    std::string classWhy;
    if (!HookClassSites(classWhy))
        Log("Extra spell levels: no automatic priest spells / sorcerer and shaman picks past the engine's levels: %s",
            classWhy.c_str());
    std::string learnWhy;
    if (!HookLearnSites(learnWhy))
        Log("Extra spell levels: opcode 147 / AddSpecialAbility keep the engine's levels: %s", learnWhy.c_str());
    if (g_cfg.hlaMode == 1) {
        std::string hlaWhy;
        if (!HookHlaSites(hlaWhy))
            Log("Extra spell levels: HLA spells stay on the engine's levels: %s", hlaWhy.c_str());
    }
    return true;
}

void StartNow()
{
    std::string reason;
    ReadConfig();
    g_wanted = Wanted(reason);
    if (!g_wanted && g_cfg.hlaMode == 1) {
        g_wanted = true;
        reason += "; on for IEXHLA.2DA MODE 1 (HLA spells on their own level, install choice)";
    }
    if (!g_wanted && g_cfg.progression && !std::getenv("IEX_EXTRA_SPELL_LEVELS")) {
        g_wanted = true;
        reason += "; on for IEXSPLVL.2DA IEX_PROGRESSION (spell slot progression, install choice)";
    }
    if (!g_wanted) {
        g_why = "off (" + reason + ")";
        Log("Extra spell levels: off (%s): the engine's 7 priest / 9 wizard levels only", reason.c_str());
        hp::MarkInstalled(hp::kExtraSpellLevels, false, 0, g_why.c_str());
        return;
    }
    std::string why;
    g_installed = Install(why);
    g_why = g_installed ? reason : why;
    if (g_installed)
        Log("Extra spell levels: on (%s): CRE records past priest level 7 / wizard level 9 kept by IEX (%d Unmarshal, "
            "%d destructor, %d Rest, %d casting call sites). Levels: wizard %d, priest %d; HLA spells: %s (%d sites). Once a save "
            "uses them, avoid going back (option off, IEX removed).",
            reason.c_str(), g_unmarshalSites, g_dtorSites, g_restSites, g_castSites, g_cfg.maxMage, g_cfg.maxPriest,
            g_cfg.hlaMode != 1 ? "as the base game" : g_cfg.hlaSlots == 1 ? "wizard 10 / priest 8, one slot per pick"
                                     : g_cfg.hlaSlots == 2 ? "wizard 10 / priest 8, slots from the Epic Spell Slot HLA"
                                                                         : "wizard 10 / priest 8, slots from the class tables",
            g_hlaSites);
    else
        Log("Extra spell levels: not installed: %s", why.c_str());
    hp::MarkInstalled(hp::kExtraSpellLevels, g_installed, g_unmarshalSites + g_dtorSites, g_installed ? nullptr : g_why.c_str());
}

// ---- Lua ---------------------------------------------------------------------------------------------------------

// book name or CRE type -> type, or -1
int TypeArg(lua_State* L, int index)
{
    if (lua.type(L, index) == LUA_TNUMBER) {
        const lua_Integer t = lua.tointegerx(L, index, nullptr);
        return t >= 0 && t <= 2 ? static_cast<int>(t) : -1;
    }
    const char* s = lua.tolstring(L, index, nullptr);
    if (!s)
        return -1;
    if (!std::strcmp(s, "priest"))
        return sl::kPriest;
    if (!std::strcmp(s, "mage") || !std::strcmp(s, "wizard"))
        return sl::kWizard;
    if (!std::strcmp(s, "innate"))
        return sl::kInnate;
    return -1;
}

// (sprite, book, level [1-based, past the engine's]) -> sprite address, type, 0-based level; raises a Lua error
struct Target {
    Word sprite;
    std::uint16_t type, level;
};
Target Args(lua_State* L, const char* fn)
{
    if (!g_installed)
        LuaError(L, "%s: Extra Spell Levels is off (Baldur.lua [IEX] 'Extra Spell Levels')", fn);
    const Word sprite = ToObjectAddress(L, 1);
    if (!sprite)
        LuaError(L, "%s: creature expected", fn);
    const int type = TypeArg(L, 2);
    if (type < 0)
        LuaError(L, "%s: book 'priest', 'mage' or 'innate' expected", fn);
    const lua_Integer level = lua.tointegerx(L, 3, nullptr);
    if (level <= sl::EngineLevels(static_cast<std::uint16_t>(type)) || level > 0xffff)
        LuaError(L, "%s: level %d is not past the engine's %d levels of this book", fn, static_cast<int>(level),
                 sl::EngineLevels(static_cast<std::uint16_t>(type)));
    return {sprite, static_cast<std::uint16_t>(type), static_cast<std::uint16_t>(level - 1)};
}

std::string ResArg(lua_State* L, int index, const char* fn)
{
    const char* s = lua.tolstring(L, index, nullptr);
    if (!s || !*s || std::strlen(s) > 8)
        LuaError(L, "%s: spell resref (1-8 characters) expected", fn);
    std::string r(s);
    for (char& c : r)
        c = static_cast<char>(c >= 'a' && c <= 'z' ? c - 'a' + 'A' : c);
    return r;
}

// IEX_SpellLevels() -> {installed, wanted, why, creatures, loaded, saved, guarded, freed, sites}
int LuaStatus(lua_State* L)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    lua.createtable(L, 0, 12);
    lua.pushboolean(L, g_installed);
    lua.setfield(L, -2, "installed");
    lua.pushboolean(L, g_wanted);
    lua.setfield(L, -2, "wanted");
    lua.pushstring(L, g_why.c_str());
    lua.setfield(L, -2, "why");
    const std::pair<const char*, int> nums[] = {{"creatures", static_cast<int>(g_blocks.size())}, {"loaded", g_loaded},
                                                {"saved", g_saved}, {"guarded", g_guarded}, {"freed", g_freed},
                                                {"appendRefused", g_appendRefused}, {"rested", g_rested},
                                                {"restSites", g_restSites}, {"castSites", g_castSites},
                                                {"shownCalls", static_cast<int>(g_shownCalls)},
                                                {"luaQuickCalls", static_cast<int>(g_luaQuickCalls)},
                                                {"castUsed", static_cast<int>(g_castUsed)},
                                                {"hlaMode", g_cfg.hlaMode}, {"hlaSlots", g_cfg.hlaSlots},
                                                {"hlaSites", g_hlaSites}, {"hlaPicked", g_hlaPicked}, {"hlaEpic", g_hlaEpic},
                                                {"maxPriest", g_cfg.maxPriest}, {"maxMage", g_cfg.maxMage},
                                                {"slotRefreshes", g_slotRefreshes},
                                                {"learnSites", g_learnSites}, {"learned", g_learned},
                                                {"learnRefused", g_learnRefused},
                                                {"classSites", g_classSites}, {"autoLearned", g_autoLearned},
                                                {"picksOpened", g_picksOpened},
                                                {"slotEffects", static_cast<int>(g_slotEffects)},
                                                {"effectLists", g_eo.ok ? 1 : 0},
                                                {"protectionSites", g_checkAddSites},
                                                {"protectionClamped", static_cast<int>(g_protClamped)},
                                                {"protectionStopped", static_cast<int>(g_protStopped)},
                                                {"numberSites", g_numberSites},
                                                {"numbersEncoded", static_cast<int>(g_numbersEncoded)},
                                                {"numbersDecoded", static_cast<int>(g_numbersDecoded)},
                                                {"lastNumber", g_lastNumber},
                                                {"sites", g_unmarshalSites + g_dtorSites}};
    for (const auto& n : nums) {
        lua.pushinteger(L, n.second);
        lua.setfield(L, -2, n.first);
    }
    return 1;
}

const char* BookName(std::uint16_t t) { return t == sl::kPriest ? "priest" : t == sl::kWizard ? "mage" : "innate"; }

// IEX_SpellLevels_Get(sprite) -> { priest = { [8] = { known = {res...}, base, count, memorized = {{resref, flags}...} } },
//   mage = { [10] = ... }, innate = ... } (1-based levels; base / count only with a memorization record), or nil when
//   the creature has no extra level
int LuaGet(lua_State* L)
{
    struct Page {
        std::vector<std::string> known;
        const sl::Level* level = nullptr;
    };
    const Word sprite = ToObjectAddress(L, 1);
    const std::vector<sl::SlotEffect> effects = SlotEffectsOf(sprite);
    std::lock_guard<std::mutex> lock(g_mutex);
    const auto it = sprite ? g_blocks.find(sprite) : g_blocks.end();
    if (it == g_blocks.end() || it->second.Empty()) {
        lua.pushnil(L);
        return 1;
    }
    std::map<std::pair<int, int>, Page> pages;  // (type, 0-based level)
    for (const sl::Known& k : it->second.known)
        pages[{k.Type(), k.Level()}].known.push_back(ResOf(k.raw));
    for (const sl::Level& lv : it->second.levels)
        pages[{lv.Type(), lv.LevelIndex()}].level = &lv;
    lua.createtable(L, 0, 3);
    for (int type = 0; type <= 2; ++type) {
        bool any = false;
        for (const auto& p : pages) {
            if (p.first.first != type)
                continue;
            if (!any) {
                lua.createtable(L, 0, 2);
                any = true;
            }
            lua.createtable(L, 0, 4);
            lua.createtable(L, static_cast<int>(p.second.known.size()), 0);
            for (std::size_t i = 0; i < p.second.known.size(); ++i) {
                lua.pushstring(L, p.second.known[i].c_str());
                lua.rawseti(L, -2, static_cast<int>(i + 1));
            }
            lua.setfield(L, -2, "known");
            const sl::Level* lv = p.second.level;
            lua.createtable(L, lv ? static_cast<int>(lv->spells.size()) : 0, 0);
            if (lv) {
                for (std::size_t i = 0; i < lv->spells.size(); ++i) {
                    lua.createtable(L, 0, 2);
                    lua.pushstring(L, ResOf(lv->spells[i].raw).c_str());
                    lua.setfield(L, -2, "resref");
                    lua.pushinteger(L, lv->spells[i].Flags());
                    lua.setfield(L, -2, "flags");
                    lua.rawseti(L, -2, static_cast<int>(i + 1));
                }
            }
            lua.setfield(L, -2, "memorized");
            if (lv) {
                // base / count: with the creature's opcode 42 / 62 effects; storedBase / storedCount: the record
                int base = 0, count = 0;
                EffectiveSlots(*lv, effects, base, count);
                lua.pushinteger(L, base);
                lua.setfield(L, -2, "base");
                lua.pushinteger(L, count);
                lua.setfield(L, -2, "count");
                lua.pushinteger(L, lv->BaseCount());
                lua.setfield(L, -2, "storedBase");
                lua.pushinteger(L, lv->Count());
                lua.setfield(L, -2, "storedCount");
            }
            lua.rawseti(L, -2, p.first.second + 1);
        }
        if (any)
            lua.setfield(L, -2, BookName(static_cast<std::uint16_t>(type)));
    }
    return 1;
}

// IEX_SpellLevels_AddKnown(sprite, book, level, resref) -> true if added (false: already known)
int LuaAddKnown(lua_State* L)
{
    const Target t = Args(L, "IEX_SpellLevels_AddKnown");
    const std::string res = ResArg(L, 4, "IEX_SpellLevels_AddKnown");
    std::lock_guard<std::mutex> lock(g_mutex);
    sl::Extras& ex = g_blocks[t.sprite];
    for (const sl::Known& k : ex.known)
        if (k.Type() == t.type && k.Level() == t.level && ResOf(k.raw) == res) {
            lua.pushboolean(L, 0);
            return 1;
        }
    ex.known.push_back(sl::MakeKnown(res.c_str(), t.type, t.level));
    lua.pushboolean(L, 1);
    return 1;
}

// IEX_SpellLevels_RemoveKnown(sprite, book, level, resref) -> true if removed
int LuaRemoveKnown(lua_State* L)
{
    const Target t = Args(L, "IEX_SpellLevels_RemoveKnown");
    const std::string res = ResArg(L, 4, "IEX_SpellLevels_RemoveKnown");
    std::lock_guard<std::mutex> lock(g_mutex);
    bool done = false;
    if (auto it = g_blocks.find(t.sprite); it != g_blocks.end()) {
        auto& v = it->second.known;
        for (auto k = v.begin(); k != v.end(); ++k)
            if (k->Type() == t.type && k->Level() == t.level && ResOf(k->raw) == res) {
                v.erase(k);
                done = true;
                break;
            }
    }
    lua.pushboolean(L, done);
    return 1;
}

// IEX_SpellLevels_SetSlots(sprite, book, level, base [, count = base]): the level's memorization record
int LuaSetSlots(lua_State* L)
{
    const Target t = Args(L, "IEX_SpellLevels_SetSlots");
    const lua_Integer base = lua.tointegerx(L, 4, nullptr);
    const lua_Integer count = lua.type(L, 5) == LUA_TNUMBER ? lua.tointegerx(L, 5, nullptr) : base;
    if (base < 0 || base > 0xffff || count < 0 || count > 0xffff)
        LuaError(L, "IEX_SpellLevels_SetSlots: slot counts 0-65535 expected");
    std::lock_guard<std::mutex> lock(g_mutex);
    sl::Extras& ex = g_blocks[t.sprite];
    sl::Level* lv = sl::FindLevel(ex, t.type, t.level);
    if (!lv) {
        ex.levels.push_back(sl::MakeLevel(t.type, t.level, 0, 0));
        lv = &ex.levels.back();
    }
    sl::Wr16(lv->raw, 2, static_cast<std::uint16_t>(base));
    sl::Wr16(lv->raw, 4, static_cast<std::uint16_t>(count));
    lua.pushboolean(L, 1);
    return 1;
}

// IEX_SpellLevels_Memorize(sprite, book, level, resref [, flags = 1]): appends a memorized copy (no slot check yet)
int LuaMemorize(lua_State* L)
{
    const Target t = Args(L, "IEX_SpellLevels_Memorize");
    const std::string res = ResArg(L, 4, "IEX_SpellLevels_Memorize");
    const lua_Integer flags = lua.type(L, 5) == LUA_TNUMBER ? lua.tointegerx(L, 5, nullptr) : 1;
    std::lock_guard<std::mutex> lock(g_mutex);
    sl::Extras& ex = g_blocks[t.sprite];
    sl::Level* lv = sl::FindLevel(ex, t.type, t.level);
    if (!lv) {
        ex.levels.push_back(sl::MakeLevel(t.type, t.level, 0, 0));
        lv = &ex.levels.back();
    }
    lv->spells.push_back(sl::MakeMemorized(res.c_str(), static_cast<std::uint16_t>(flags)));
    lua.pushboolean(L, 1);
    return 1;
}

// IEX_SpellLevels_Unmemorize(sprite, book, level, resref) -> true if a copy was removed (the last one)
int LuaUnmemorize(lua_State* L)
{
    const Target t = Args(L, "IEX_SpellLevels_Unmemorize");
    const std::string res = ResArg(L, 4, "IEX_SpellLevels_Unmemorize");
    std::lock_guard<std::mutex> lock(g_mutex);
    bool done = false;
    if (auto it = g_blocks.find(t.sprite); it != g_blocks.end())
        if (sl::Level* lv = sl::FindLevel(it->second, t.type, t.level))
            for (auto m = lv->spells.end(); m != lv->spells.begin();) {
                --m;
                if (ResOf(m->raw) == res) {
                    lv->spells.erase(m);
                    done = true;
                    break;
                }
            }
    lua.pushboolean(L, done);
    return 1;
}

// IEX_SpellLevels_RefreshSlots(sprite): slot counts of the extra levels from the class tables (see "Slots")
int LuaRefreshSlots(lua_State* L)
{
    const Word sprite = ToObjectAddress(L, 1);
    if (!g_installed)
        LuaError(L, "IEX_SpellLevels_RefreshSlots: Extra Spell Levels is off");
    RefreshSlots(sprite);
    lua.pushboolean(L, 1);
    return 1;
}

// IEX_SpellLevels_Clear(sprite): drops the creature's extra levels
int LuaClear(lua_State* L)
{
    const Word sprite = ToObjectAddress(L, 1);
    std::lock_guard<std::mutex> lock(g_mutex);
    lua.pushboolean(L, sprite && g_blocks.erase(sprite) > 0);
    return 1;
}

} // namespace

void SpellLevelsAfterMarshal(Word sprite, Word out, Word size)
{
    if (!g_installed || !sprite || !out || !size)
        return;
    sl::Extras extras;
    {
        std::lock_guard<std::mutex> lock(g_mutex);
        const auto it = g_blocks.find(sprite);
        if (it == g_blocks.end() || it->second.Empty())
            return;
        extras = it->second;
    }
    auto** slot = reinterpret_cast<std::uint8_t**>(out);
    auto* bytes = reinterpret_cast<std::int32_t*>(size);
    if (!*slot || *bytes <= 0)
        return;
    std::vector<std::uint8_t> rebuilt;
    if (!sl::Append(*slot, static_cast<std::size_t>(*bytes), extras, rebuilt)) {
        ++g_appendRefused;
        Log("Extra spell levels: creature's CRE not laid out as expected: its extra levels are not saved");
        return;
    }
    // the caller frees the CRE with the engine's delete[]: same allocator as marshal.cpp's effect buffer
    using AllocFn = void* (*)(std::size_t);
    using FreeFn = void (*)(void*);
    const auto alloc = reinterpret_cast<AllocFn>(Sym("SDL_malloc"));
    const auto release = reinterpret_cast<FreeFn>(Sym("SDL_free"));
    if (!alloc || !release)
        return;
    auto* buffer = static_cast<std::uint8_t*>(alloc(rebuilt.size()));
    if (!buffer)
        return;
    std::memcpy(buffer, rebuilt.data(), rebuilt.size());
    release(*slot);
    *slot = buffer;
    *bytes = static_cast<std::int32_t>(rebuilt.size());
    ++g_saved;
}

// Baldur.lua is read once the engine's Lua state is ready, before any creature is loaded.
// IEX_SpellLevels_ClassSpells(book, level) -> { resref, ... }: the class list of an extra level ("Class spells":
// SPWI<level><nn> / SPPR<level><nn> files and the IEX list, header type / level checked, HIDESPL.2DA applied).
int LuaClassSpells(lua_State* L)
{
    const int t = TypeArg(L, 1);
    const int level = lua.type(L, 2) == LUA_TNUMBER ? static_cast<int>(lua.tointegerx(L, 2, nullptr)) : 0;
    if ((t != sl::kPriest && t != sl::kWizard) || level < 1 || level > 99)
        LuaError(L, "IEX_SpellLevels_ClassSpells: book 'priest' / 'mage' and a level 1-99 expected");
    const std::vector<ClassSpell> list = ClassSpells(static_cast<std::uint16_t>(t), level);
    lua.createtable(L, static_cast<int>(list.size()), 0);
    int i = 0;
    for (const ClassSpell& c : list) {
        lua.pushstring(L, c.res.c_str());
        lua.rawseti(L, -2, ++i);
    }
    return 1;
}

// IEX_SpellLevels_SpellNumber(resref, level) -> number: the spell number scripts use for it (IEX numbers for SPPR /
// SPWI spells of level 10+, else the engine's formula). IEX_SpellLevels_SpellResref(number) -> resref or nil for a
// number that is not an IEX one.
int LuaSpellNumber(lua_State* L)
{
    const char* res = lua.type(L, 1) == LUA_TSTRING ? lua.tolstring(L, 1, nullptr) : nullptr;
    const int level = lua.type(L, 2) == LUA_TNUMBER ? static_cast<int>(lua.tointegerx(L, 2, nullptr)) : -1;
    if (!res || level < 0)
        LuaError(L, "IEX_SpellLevels_SpellNumber: resref and SPL level expected");
    int n = sl::ExtraSpellNumber(res, level);
    if (!n) {
        // the engine's formula (CGameAIBase::EncodeSpell)
        std::string up(res);
        for (char& c : up)
            c = static_cast<char>(c >= 'a' && c <= 'z' ? c - 'a' + 'A' : c);
        int type = 4000;
        if (up.size() >= 4 && up.compare(0, 2, "SP") == 0)
            type = up.compare(2, 2, "PR") == 0 ? 1000 : up.compare(2, 2, "WI") == 0 ? 2000 : up.compare(2, 2, "IN") == 0 ? 3000 : 4000;
        int nn = 0;
        std::sscanf(up.size() >= 2 ? up.c_str() + up.size() - 2 : up.c_str(), "%d", &nn);
        n = type + level * 100 + nn;
    }
    lua.pushinteger(L, n);
    return 1;
}

int LuaSpellResref(lua_State* L)
{
    const int id = lua.type(L, 1) == LUA_TNUMBER ? static_cast<int>(lua.tointegerx(L, 1, nullptr)) : 0;
    const std::string res = sl::ExtraSpellResref(id);
    if (res.empty())
        lua.pushnil(L);
    else
        lua.pushstring(L, res.c_str());
    return 1;
}

void OpenLuaSpellLevels(lua_State* L)
{
    static bool done = false;
    if (!done) {
        done = true;
        StartNow();
    }
    lua.getglobal(L, "IEX_Features");
    if (lua.type(L, -1) != LUA_TTABLE) {
        lua.settop(L, -2);
        lua.createtable(L, 0, 4);
        lua.pushvalue(L, -1);
        lua.setglobal(L, "IEX_Features");
    }
    lua.pushboolean(L, g_installed ? 1 : 0);
    lua.setfield(L, -2, "extraSpellLevels");
    lua.settop(L, -2);
    const std::pair<const char*, lua_CFunction> fns[] = {
        {"IEX_SpellLevels", LuaStatus},
        {"IEX_SpellLevels_Get", LuaGet},
        {"IEX_SpellLevels_AddKnown", LuaAddKnown},
        {"IEX_SpellLevels_RemoveKnown", LuaRemoveKnown},
        {"IEX_SpellLevels_SetSlots", LuaSetSlots},
        {"IEX_SpellLevels_Memorize", LuaMemorize},
        {"IEX_SpellLevels_Unmemorize", LuaUnmemorize},
        {"IEX_SpellLevels_Clear", LuaClear},
        {"IEX_SpellLevels_RefreshSlots", LuaRefreshSlots},
        {"IEX_SpellLevels_ClassSpells", LuaClassSpells},
        {"IEX_SpellLevels_SpellNumber", LuaSpellNumber},
        {"IEX_SpellLevels_SpellResref", LuaSpellResref},
    };
    for (const auto& f : fns) {
        lua.pushcclosure(L, f.second, 0);
        lua.setglobal(L, f.first);
    }
}

} // namespace iex
