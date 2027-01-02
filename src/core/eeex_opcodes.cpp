// EEex 1.3.1 changes to existing opcodes (eeex_opcodes.h, docs/EEEX_OPCODE_PARITY.md). Written from the prose list of
// changes and our own decompilation (ee-decomp); no EEex code (docs/CLEAN_ROOM.md).
//
// Engine facts used (ee-decomp, 2.7.3):
//   - 146 / 148 with parameter 2 = 0 build a ForceSpell (113) / ForceSpellPoint (114) CAIAction and send it to the
//     caster in a CMessageInsertAction (CMessage: vtable, target, source; the action at +0x10, its id first) through
//     CMessageHandler::AddMessage; in a single player game it lands at the tail of the handler's m_lMessages.
//   - 219 adds a CSelectiveBonus to m_derivedStats.m_cProtectionList with a fixed bonus of 2 (+0x18 of the entry).
//   - 280 sets FORCESURGE; CGameSprite::WildSpell rolls the surge and reads CWildSurge::m_curSurgeNum (a byte, the roll
//     is the byte / 2 when set); it shows the WILDMAG text (FeedBack 0xF000CA), a random visual (opcode 215 effect)
//     and the SPFLESHS visual (CVisualEffect::Load).
//   - 319: CGameEffectUsability::CheckUsability(effect, sprite) is the test (its 2 callers: CheckItemUsable,
//     SwapItemPersonal); power (m_spellLevel) 1 = usable by, other = not usable by.
//   - 326: CRuleTables::IsProtectedFromSpell(row = parameter 2, target, caster, value = parameter 1), then FireSpell.
//   - 333: each later hit is a copy of the effect; its save is rolled when the copy is added (CheckAdd / CheckSave).
//   - 101: CGameEffect::CheckAdd asks CImmunitiesEffect::OnList(effect) of the target's opcode immunities.
//   - 248 / 249: ApplyEffect loads the EFF (CGameEffectFile) and adds it to m_derivedStats.m_cApplyEffectList0 / 1
//     each pass (special |= 4 with parameter 2 bit 2: fists only). CGameSprite::Swing asks the target's
//     CImmunitiesWeapon::OnList (opcode 120) before Damage; when it is on the list nothing of the hit is sent, the list
//     copies included (melee: CMessageAddEffect to the target; ranged: through the missile).
//   - 342: the engine's switch has no mode 5. CGameAnimationType::GetAttackFrameType(attacks, speed, frame) reads
//     m_combatRoundsBmp[attacks - 1] (+0x50, 0x120 each: combat_round_0..4) with CVidBitmap::GetPixelValue, which
//     demands and reads m_pRes (+0x100).
//   - 319 text: CItem::GetUsabilityText lists each m_usabilityList (+0x70) effect with a description strref (special)
//     under "Usable by" when power = 1, else under "Not usable by".
#include "eeex_opcodes.h"

#include "callsite_hook.h"
#include "effects.h"
#include "engine_types.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "lua_objects.h"
#include "multiclass.h"
#include "native_stick.h"
#include "opcode_apply.h"
#include "platform_memory.h"

#include <cstring>
#include <functional>
#include <new>
#include <unordered_map>

namespace iex {

namespace {

using Word = std::uintptr_t;

constexpr std::size_t kEffOpcode = 0x10, kEffPower = 0x18, kEffParam1 = 0x1c, kEffParam2 = 0x20, kEffRes = 0x30,
                      kEffSave = 0x40, kEffSpecial = 0x48, kEffParam3 = 0x60, kEffCasterLevel = 0xc8,
                      kEffSourceId = 0x110, kEffDone = 0x114;
constexpr std::uint32_t kSaveTypeMask = 0x1f;
constexpr std::uint32_t kSaveBypassOp101 = 0x800000;  // saving throw bit 23
constexpr std::int16_t kForceSpell = 113, kForceSpellPoint = 114, kSpellNoDec = 191, kSpellPointNoDec = 192;
constexpr std::size_t kMessageAction = 0x10;
constexpr std::uint32_t kFeedBackWildSurge = 0xF000CA;
constexpr std::uint8_t kObjectTypeSprite = 0x31;

constexpr const char* kGetShare = "_ZN16CGameObjectArray8GetShareEiPP11CGameObjectb";
constexpr const char* kIsProtected = "_ZNK11CRuleTables20IsProtectedFromSpellEiP11CGameSpriteS1_i";
constexpr const char* kCheckUsability = "_ZN20CGameEffectUsability14CheckUsabilityEP11CGameSprite";
constexpr const char* kImmunityOnList = "_ZN17CImmunitiesEffect6OnListEP11CGameEffect";
constexpr const char* kWildSpell = "_ZN11CGameSprite9WildSpellEP6CSpellP11CGameAIBaseRK6CPointi";
constexpr const char* kFeedBack = "_ZN11CGameSprite8FeedBackEjiiijiRK7CString";
constexpr const char* kVefLoad = "_ZN13CVisualEffect4LoadE7CStringP9CGameAreaR6CPointiRKS3_iii";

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

Word Sym(const char* name)
{
    const std::uint32_t rva = engineTypes.Symbol(name);
    return rva ? EngineImageBase() + rva : 0;
}

Word ConstAddr(const char* name)
{
    std::uint64_t v = 0;
    return engineTypes.Const(name, v) && v ? EngineImageBase() + static_cast<Word>(v) : 0;
}

std::uint32_t FieldOffset(const char* type, const char* field)
{
    const TypeDesc* t = engineTypes.Get(type);
    std::uint32_t offset = 0;
    return t && t->Find(field, offset) ? offset : 0;
}

struct Offsets {
    std::uint32_t objectType = 0, chitinGame = 0, messageHandler = 0, listHead = 0, listTail = 0, nodeNext = 0,
                  nodeData = 0x10, derivedStats = 0, protectionList = 0, timedList = 0, equipedList = 0;
} g_off;

struct Counters {
    std::uint64_t noDec = 0, protection = 0, surgeForced = 0, surgeQuiet = 0, usability = 0, splprotSwap = 0,
                  staticCharge = 0, bypass101 = 0, meleeBypass = 0, rangedBypass = 0, roundReads = 0, roundLast = 0,
                  usabilityText = 0, afterSwing = 0, afterSwingBlocked = 0;
} g_n;

lua_State* g_L = nullptr;

Word Game()
{
    static const Word chitin = Sym("g_pBaldurChitin");
    const Word c = chitin ? Read<Word>(chitin) : 0;
    return c && g_off.chitinGame ? Read<Word>(c + g_off.chitinGame) : 0;
}

Word SpriteOfId(std::int32_t id)
{
    static const auto getShare = reinterpret_cast<std::uint8_t (*)(int, Word*, bool)>(Sym(kGetShare));
    Word object = 0;
    if (id == -1 || !getShare || getShare(id, &object, false) != 0 || !object)
        return 0;
    return Read<std::uint8_t>(object + g_off.objectType) == kObjectTypeSprite ? object : 0;
}

// CRuleTables::IsProtectedFromSpell(row, target, caster, value) of the game's rule tables (CInfGame +0).
bool SplprotMatches(int row, Word target, Word caster, int value)
{
    static const auto fn = reinterpret_cast<int (*)(Word, int, Word, Word, int)>(Sym(kIsProtected));
    const Word game = Game();
    return fn && game && fn(game, row, target, caster, value) != 0;
}

template <typename F>
void ForEachEffect(Word sprite, F f)
{
    for (std::uint32_t list : {g_off.timedList, g_off.equipedList}) {
        for (Word node = Read<Word>(sprite + list + g_off.listHead); node; node = Read<Word>(node + g_off.nodeNext)) {
            const Word e = Read<Word>(node + g_off.nodeData);
            if (e && !f(e))
                return;
        }
    }
}

// --- 146 / 148: special bit 0 with parameter 2 = 0 queues SpellNoDec / SpellPointNoDec ---

Word MessageTail()
{
    static const Word chitin = Sym("g_pBaldurChitin");
    const Word c = chitin ? Read<Word>(chitin) : 0;
    return c && g_off.messageHandler ? Read<Word>(c + g_off.messageHandler + g_off.listTail) : 0;
}

bool WantsNoDec(Word effect)
{
    return (Read<std::uint32_t>(effect + kEffSpecial) & 1) && Read<std::uint32_t>(effect + kEffParam2) == 0;
}

Word ApplyCastNoDec(Word effect, Word sprite, EffectApplyFn original)
{
    if (!WantsNoDec(effect))
        return original(effect, sprite);
    const Word before = MessageTail();
    const Word result = original(effect, sprite);
    const Word after = MessageTail();
    if (after && after != before) {
        const Word message = Read<Word>(after + g_off.nodeData);
        const Word idAt = message + kMessageAction;
        const auto id = message ? Read<std::int16_t>(idAt) : 0;
        if (id == kForceSpell || id == kForceSpellPoint) {
            Write<std::int16_t>(idAt, id == kForceSpell ? kSpellNoDec : kSpellPointNoDec);
            ++g_n.noDec;
        }
    }
    return result;
}

// --- 219: parameter 3 != 0 replaces the fixed bonus 2 ---

bool WantsProtection(Word effect) { return Read<std::int32_t>(effect + kEffParam3) != 0; }

Word ApplyProtection(Word effect, Word sprite, EffectApplyFn original)
{
    const std::int32_t bonus = Read<std::int32_t>(effect + kEffParam3);
    if (!bonus || !g_off.protectionList)
        return original(effect, sprite);
    const Word list = sprite + g_off.derivedStats + g_off.protectionList;
    const Word before = Read<Word>(list + g_off.listTail);
    const Word result = original(effect, sprite);
    const Word after = Read<Word>(list + g_off.listTail);
    if (after && after != before) {
        const Word entry = Read<Word>(after + g_off.nodeData);
        if (entry && Read<std::int32_t>(entry + 0x18) == 2) {
            Write<std::int32_t>(entry + 0x18, bonus);
            ++g_n.protection;
        }
    }
    return result;
}

// --- 326: special bit 0 swaps source and target for the SPLPROT test ---

bool WantsSwap(Word effect) { return (Read<std::uint32_t>(effect + kEffSpecial) & 1) != 0; }

// Casts `spell` on `target` at `level` from `sourceId` at once: an opcode 146 (parameter 2 = 2) effect, applied and
// deleted here (that path is the engine's FireSpell).
void FireSpellNow(Word target, const std::uint8_t res[8], std::int32_t level, std::int32_t sourceId)
{
    static std::uint64_t applySlot = 0, deleteSlot = 0;
    static const bool slots = engineTypes.Const("CGameEffect.vtable.apply", applySlot) &&
                              engineTypes.Const("IEX.vt.EffectDelete", deleteSlot);
    if (!slots)
        return;
    std::uint8_t item[0x30] = {};
    const std::uint16_t opcode = 146;
    std::memcpy(item + 0x0, &opcode, 2);
    item[0x2] = 1;
    std::memcpy(item + 0x4, &level, 4);
    const std::uint32_t mode = 2;
    std::memcpy(item + 0x8, &mode, 4);
    item[0xc] = 1;
    item[0xd] = 2;
    item[0x12] = 100;
    std::memcpy(item + 0x14, res, 8);
    const std::int32_t none[2] = {-1, -1};
    const Word effect = DecodeEffectAny(reinterpret_cast<Word>(item), reinterpret_cast<Word>(none),
                                        static_cast<Word>(static_cast<std::uint32_t>(sourceId)),
                                        reinterpret_cast<Word>(none), static_cast<Word>(static_cast<std::uint32_t>(-1)));
    // Source target -1: FireSpell takes the creature hit (a projectile's effects are sent to the source target).
    if (!effect)
        return;
    const Word vtable = Read<Word>(effect);
    reinterpret_cast<Word (*)(Word, Word)>(Read<Word>(vtable + applySlot))(effect, target);
    reinterpret_cast<void (*)(Word, Word)>(Read<Word>(vtable + deleteSlot))(effect, 1);
}

bool TestRow(int row, Word target, Word other, int value) { return SplprotMatches(row, target, other, value); }

// What the engine does when the effect's test passes: the resource spell cast on `sprite`, the effect done.
void CastResOf(Word effect, Word sprite)
{
    std::uint8_t res[8];
    std::memcpy(res, reinterpret_cast<const void*>(effect + kEffRes), 8);
    FireSpellNow(sprite, res, Read<std::int32_t>(effect + kEffCasterLevel), Read<std::int32_t>(effect + kEffSourceId));
    Write<std::int32_t>(effect + kEffDone, 1);
}

Word ApplySpellSwapped(Word effect, Word sprite, EffectApplyFn original)
{
    if (!Sym(kIsProtected))
        return original(effect, sprite);
    if (!WantsSwap(effect)) {
        // An IEX class is on none of the class lists mods write with this opcode: its parts are (multiclass.h). When
        // the engine's own test passes, the engine casts the spell as usual.
        const Word source = MulticlassInstalled() ? SpriteOfId(Read<std::int32_t>(effect + kEffSourceId)) : 0;
        if (!MulticlassInstalled() ||
            SplprotMatches(Read<std::int32_t>(effect + kEffParam2), sprite, source, Read<std::int32_t>(effect + kEffParam1)) ||
            !MulticlassClassListGives(effect, sprite, &TestRow, source))
            return original(effect, sprite);
        CastResOf(effect, sprite);
        return 1;
    }
    const std::int32_t sourceId = Read<std::int32_t>(effect + kEffSourceId);
    const Word caster = SpriteOfId(sourceId);
    // Swapped: the caster is tested as the target. No caster creature: nothing is cast (the engine's test would
    // pass on a missing target).
    const bool match = caster && (SplprotMatches(Read<std::int32_t>(effect + kEffParam2), caster, sprite,
                                                 Read<std::int32_t>(effect + kEffParam1)) ||
                                  MulticlassClassListGives(effect, caster, &TestRow, sprite));
    if (match)
        CastResOf(effect, sprite);
    ++g_n.splprotSwap;
    Write<std::int32_t>(effect + kEffDone, 1);
    return 1;
}

// --- 333: parameter 3 bit 0 rolls the save only for the first hit ---

bool WantsSingleSave(Word effect) { return (Read<std::int32_t>(effect + kEffParam3) & 1) != 0; }

Word ApplyStaticCharge(Word effect, Word sprite, EffectApplyFn original)
{
    if (WantsSingleSave(effect)) {
        // This hit already passed its save (CheckAdd): the copies made for the next hits carry no save type.
        const std::uint32_t save = Read<std::uint32_t>(effect + kEffSave);
        if (save & kSaveTypeMask) {
            Write<std::uint32_t>(effect + kEffSave, save & ~kSaveTypeMask);
            ++g_n.staticCharge;
        }
    }
    return original(effect, sprite);
}

// --- 319: power 2 = not usable by (SPLPROT), power 3 = usable by (SPLPROT) ---

Word g_checkUsability = 0;

Word HookCheckUsability(Word effect, Word sprite)
{
    const std::uint32_t power = effect ? Read<std::uint32_t>(effect + kEffPower) : 0;
    if ((power == 2 || power == 3) && sprite && Sym(kIsProtected)) {
        ++g_n.usability;
        const bool match = SplprotMatches(Read<std::int32_t>(effect + kEffParam2), sprite, 0,
                                          Read<std::int32_t>(effect + kEffParam1));
        return power == 3 ? (match ? 1 : 0) : (match ? 0 : 1);
    }
    return reinterpret_cast<Word (*)(Word, Word)>(g_checkUsability)(effect, sprite);
}

// --- Saving throw bit 23: opcode 101 does not stop the effect ---

Word g_immunityOnList = 0;

Word HookOp101OnList(Word immunities, Word effect)
{
    if (effect && (Read<std::uint32_t>(effect + kEffSave) & kSaveBypassOp101)) {
        ++g_n.bypass101;
        return 0;
    }
    return reinterpret_cast<Word (*)(Word, Word)>(g_immunityOnList)(immunities, effect);
}

// --- 280: parameter 1 forces the surge number, special != 0 hides the surge text and visuals ---

Word g_wildSpell = 0, g_feedBack = 0, g_vefLoad = 0, g_curSurgeNum = 0;
int g_quiet = 0;

Word HookWildSpell(Word sprite, Word spell, Word target, Word point, Word flags)
{
    std::int32_t forced = 0;
    bool quiet = false, found = false;
    if (sprite && g_curSurgeNum) {
        ForEachEffect(sprite, [&](Word e) {
            if (Read<std::uint32_t>(e + kEffOpcode) != 280)
                return true;
            const std::int32_t p1 = Read<std::int32_t>(e + kEffParam1);
            const std::uint32_t special = Read<std::uint32_t>(e + kEffSpecial);
            if (p1 == 0 && special == 0)
                return true;
            forced = p1;
            quiet = special != 0;
            found = true;
            return false;
        });
    }
    if (!found)
        return reinterpret_cast<Word (*)(Word, Word, Word, Word, Word)>(g_wildSpell)(sprite, spell, target, point, flags);
    const std::uint8_t saved = Read<std::uint8_t>(g_curSurgeNum);
    if (forced > 0) {
        const std::uint8_t number = static_cast<std::uint8_t>(forced > 127 ? 127 : forced);
        Write<std::uint8_t>(g_curSurgeNum, static_cast<std::uint8_t>(number * 2));
        ++g_n.surgeForced;
    }
    if (quiet) {
        ++g_quiet;
        ++g_n.surgeQuiet;
    }
    const Word result =
        reinterpret_cast<Word (*)(Word, Word, Word, Word, Word)>(g_wildSpell)(sprite, spell, target, point, flags);
    if (quiet)
        --g_quiet;
    if (forced > 0)
        Write<std::uint8_t>(g_curSurgeNum, saved);
    return result;
}

// CGameSprite::FeedBack(this, id, v1, v2, v3, strref, v4, const CString&) at the surge text call.
Word HookSurgeFeedBack(Word self, Word id, Word v1, Word v2, Word v3, Word strref, Word v4, Word text)
{
    if (g_quiet > 0 && static_cast<std::uint32_t>(id) == kFeedBackWildSurge)
        return 0;
    return reinterpret_cast<Word (*)(Word, Word, Word, Word, Word, Word, Word, Word)>(g_feedBack)(
        self, id, v1, v2, v3, strref, v4, text);
}

// CVisualEffect::Load(CString, area, point, targetId, targetPoint, height, attach, speed) at the SPFLESHS call.
Word HookSurgeVef(Word res, Word area, Word point, Word targetId, Word targetPoint, Word height, Word attach,
                  Word speed)
{
    if (g_quiet > 0)
        return 1;
    return reinterpret_cast<Word (*)(Word, Word, Word, Word, Word, Word, Word, Word)>(g_vefLoad)(
        res, area, point, targetId, targetPoint, height, attach, speed);
}

// --- 248 / 249: special bit 0, the EFF passes the target's opcode 120 ---

// Decoded EFF of each opcode 248 / 249 effect with special bit 0 (the entry its ApplyEffect adds to the creature's
// "apply on hit" list, copied once): key opcode, resource, fist-only bit.
struct HitEffKey {
    std::uint32_t opcode;
    std::uint64_t res;
    bool fist;
    bool operator==(const HitEffKey& o) const { return opcode == o.opcode && res == o.res && fist == o.fist; }
};
struct HitEffKeyHash {
    std::size_t operator()(const HitEffKey& k) const
    {
        return std::hash<std::uint64_t>()(k.res) ^ (k.opcode * 31u) ^ (k.fist ? 0x9e3779b9u : 0u);
    }
};
std::unordered_map<HitEffKey, Word, HitEffKeyHash> g_hitEffs;
std::uint64_t g_applyListOffset[2] = {0, 0};  // CDerivedStats: m_cApplyEffectList0 (melee), 1 (ranged)
std::uint64_t g_copySlot = 0;
std::uint32_t g_offSource = 0, g_offTarget = 0, g_offSourceTarget = 0, g_offPos = 0, g_offId = 0, g_offSelected = 0,
              g_offEquipment = 0;
constexpr std::uint8_t kSlotFist = 10;
constexpr std::uint32_t kApplyEffectFistOnly = 4;

bool WantsHitBypass(Word effect) { return (Read<std::uint32_t>(effect + kEffSpecial) & 1) != 0; }

HitEffKey KeyOf(Word effect)
{
    HitEffKey k{Read<std::uint32_t>(effect + kEffOpcode), Read<std::uint64_t>(effect + kEffRes), false};
    k.fist = k.opcode == 248 && (Read<std::uint32_t>(effect + kEffParam2) & 4) != 0;
    return k;
}

Word CopyEffect(Word effect)
{
    return reinterpret_cast<Word (*)(Word)>(Read<Word>(Read<Word>(effect) + g_copySlot))(effect);
}

Word ApplyHitEffectCapture(Word effect, Word sprite, EffectApplyFn original)
{
    if (!WantsHitBypass(effect) || !g_off.derivedStats)
        return original(effect, sprite);
    const int which = Read<std::uint32_t>(effect + kEffOpcode) == 248 ? 0 : 1;
    const Word list = sprite + g_off.derivedStats + static_cast<Word>(g_applyListOffset[which]);
    const Word before = Read<Word>(list + g_off.listTail);
    const Word r = original(effect, sprite);
    const Word after = Read<Word>(list + g_off.listTail);
    if (after && after != before) {
        const HitEffKey k = KeyOf(effect);
        if (g_hitEffs.find(k) == g_hitEffs.end()) {
            const Word entry = Read<Word>(after + g_off.nodeData);
            if (const Word copy = entry ? CopyEffect(entry) : 0)
                g_hitEffs.emplace(k, copy);
        }
    }
    return r;
}

void* NewMessage(std::size_t size)
{
#if defined(_WIN32)
    static const Word fn = Sym("IEX_OperatorNew");
    return fn ? reinterpret_cast<void* (*)(std::size_t)>(fn)(size) : nullptr;
#else
    return ::operator new(size, std::nothrow);
#endif
}

// CMessageAddEffect(effect, target, source) through CMessageHandler::AddMessage, as Swing sends on-hit effects.
bool SendAddEffect(Word effect, std::int32_t target, std::int32_t source)
{
    static const Word addMessage = Sym("IEX_Fn_MessageHandlerAddMessage");
    static const Word vtable = Sym("IEX_VT_CMessageAddEffect");
    static const Word chitin = Sym("g_pBaldurChitin");
    const Word c = chitin ? Read<Word>(chitin) : 0;
    if (!addMessage || !vtable || !c || !g_off.messageHandler)
        return false;
    auto* m = static_cast<std::uint8_t*>(NewMessage(0x20));
    if (!m)
        return false;
    std::memset(m, 0, 0x20);
    std::memcpy(m, &vtable, 8);
    std::memcpy(m + 0x8, &target, 4);
    std::memcpy(m + 0xc, &source, 4);
    std::memcpy(m + 0x10, &effect, 8);
    const std::uint16_t comm = 1;
    std::memcpy(m + 0x18, &comm, 2);
    reinterpret_cast<void (*)(Word, Word, int)>(addMessage)(c + g_off.messageHandler, reinterpret_cast<Word>(m), 0);
    return true;
}

// The swing was stopped by the target's opcode 120: the EFFs of the attacker's opcode `op` effects with special bit
// 0 still go to the target (copies, as the engine's own on-hit list would send them).
void SendBypassEffects(Word attacker, Word target, std::uint32_t op)
{
    if (!attacker || !target || g_hitEffs.empty())
        return;
    const std::uint8_t selected = Read<std::uint8_t>(attacker + g_offEquipment + g_offSelected);
    const std::int32_t attackerId = Read<std::int32_t>(attacker + g_offId), targetId = Read<std::int32_t>(target + g_offId);
    ForEachEffect(attacker, [&](Word e) {
        if (Read<std::uint32_t>(e + kEffOpcode) != op || !WantsHitBypass(e))
            return true;
        const auto it = g_hitEffs.find(KeyOf(e));
        if (it == g_hitEffs.end())
            return true;
        if ((Read<std::uint32_t>(it->second + kEffSpecial) & kApplyEffectFistOnly) && op == 248 && selected != kSlotFist)
            return true;
        const Word copy = CopyEffect(it->second);
        if (!copy)
            return true;
        std::memcpy(reinterpret_cast<void*>(copy + g_offSource), reinterpret_cast<const void*>(attacker + g_offPos), 8);
        Write<std::int32_t>(copy + g_offSourceTarget, targetId);
        Write<std::int32_t>(copy + kEffSourceId, attackerId);
        std::memcpy(reinterpret_cast<void*>(copy + g_offTarget), reinterpret_cast<const void*>(target + g_offPos), 8);
        if (SendAddEffect(copy, targetId, attackerId))
            ++(op == 248 ? g_n.meleeBypass : g_n.rangedBypass);
        return true;
    });
}

Word g_meleeOnList = 0, g_rangedOnList = 0, g_rangedOnList2 = 0;

// EEex_Opcode_Hook_OnAfterSwingCheckedOp248(sourceSprite, targetSprite, bBlocked): a Lua global that mods replace
// (StickLuaFunctions chains it for its "melee attack hit" listeners). Called once per melee blow that hit, after
// Swing has sent the damage and the on-hit effects (the opcode 248 list), or with bBlocked = true when the target's
// opcode 120 stopped the blow. The melee opcode 120 check is only reached on a hit, so it marks the moment; the call
// itself waits for the end of the Swing tick (AfterSwingTick, native_stick.cpp) so that it follows every message
// Swing sends, as the name says.
struct AfterSwing {
    Word attacker = 0, target = 0;
    bool blocked = false, pending = false;
};
thread_local AfterSwing g_afterSwing;
constexpr const char* kAfterSwingHook = "EEex_Opcode_Hook_OnAfterSwingCheckedOp248";

void CallAfterSwingHook(Word attacker, Word target, bool blocked)
{
    ++g_n.afterSwing;
    if (blocked)
        ++g_n.afterSwingBlocked;
    if (!g_L)
        return;
    lua_State* L = g_L;
    const int top = lua.gettop(L);
    lua.getglobal(L, kAfterSwingHook);
    if (lua.type(L, -1) != LUA_TFUNCTION) {
        lua.settop(L, top);
        return;
    }
    static const TypeDesc* sprite = engineTypes.Get("CGameSprite");
    PushObject(L, attacker, sprite);
    PushObject(L, target, sprite);
    lua.pushboolean(L, blocked ? 1 : 0);
    if (lua.pcallk(L, 3, 0, 0, 0, nullptr) != 0) {
        const char* err = lua.tolstring(L, -1, nullptr);
        Log("Lua error in %s: %s", kAfterSwingHook, err ? err : "(unknown)");
    }
    lua.settop(L, top);
}

void NoteMeleeBlow(Word attacker, Word target, bool blocked)
{
    if (!attacker || !target)  // no Swing context (native_stick's Swing hook is missing): no call
        return;
    g_afterSwing = {attacker, target, blocked, true};
}

Word HookMeleeImmune(Word immunities, Word weapon)
{
    const Word r = reinterpret_cast<Word (*)(Word, Word)>(g_meleeOnList)(immunities, weapon);
    const bool blocked = static_cast<std::uint32_t>(r) != 0;
    if (blocked)
        SendBypassEffects(CurrentSwingAttacker(), CurrentSwingTarget(), 248);
    NoteMeleeBlow(CurrentSwingAttacker(), CurrentSwingTarget(), blocked);
    return r;
}

Word HookRangedImmune(Word immunities, Word weapon)
{
    const Word r = reinterpret_cast<Word (*)(Word, Word)>(g_rangedOnList)(immunities, weapon);
    if (static_cast<std::uint32_t>(r) != 0)
        SendBypassEffects(CurrentSwingAttacker(), CurrentSwingTarget(), 249);
    return r;
}

Word HookRangedImmune2(Word immunities, Word weapon)
{
    const Word r = reinterpret_cast<Word (*)(Word, Word)>(g_rangedOnList2)(immunities, weapon);
    if (static_cast<std::uint32_t>(r) != 0)
        SendBypassEffects(CurrentSwingAttacker(), CurrentSwingTarget(), 249);
    return r;
}

// E8 target of a call site (an earlier IEX hook's thunk included): the function a chained hook calls.
Word CallTarget(Word site)
{
    if (!site || Read<std::uint8_t>(site) != 0xE8)
        return 0;
    return site + 5 + static_cast<Word>(static_cast<std::intptr_t>(Read<std::int32_t>(site + 1)));
}

bool ChainSite(const char* siteConst, Word& original, const void* replacement)
{
    const Word site = ConstAddr(siteConst);
    const Word target = CallTarget(site);
    if (!target)
        return false;
    original = target;
    return HookCallSite(site, target, replacement);
}

// --- 342: parameter 2 = 5, combat_round_<parameter 1> becomes the BMP `resource` while active ---

bool g_op342Seen = false;
std::unordered_map<std::uint64_t, Word> g_roundRes;  // resref -> CResBitmap (dimmGetResObject, kept)
std::uint32_t g_offAnimation = 0;
constexpr std::size_t kRoundBitmaps = 0x50, kVidBitmapSize = 0x120;
constexpr int kResTypeBmp = 1;

Word ApplyOverrideAnimation(Word effect, Word sprite, EffectApplyFn original)
{
    if (Read<std::int32_t>(effect + kEffParam2) == 5)
        g_op342Seen = true;  // the engine's switch has no mode 5: the round bitmap is swapped at each read
    return original(effect, sprite);
}

Word RoundResOf(std::uint64_t res)
{
    const auto it = g_roundRes.find(res);
    if (it != g_roundRes.end())
        return it->second;
    static const auto get = reinterpret_cast<Word (*)(const void*, int, bool)>(Sym("_Z16dimmGetResObjectRK7CResRefib"));
    char name[8];
    std::memcpy(name, &res, 8);
    for (char& ch : name)
        if (ch >= 'a' && ch <= 'z')
            ch = static_cast<char>(ch - 32);
    const Word r = get ? get(name, kResTypeBmp, false) : 0;
    g_roundRes.emplace(res, r);
    return r;
}

// --- 319: power 3 lines under "Usable by" in the item description ---

constexpr std::size_t kItemUsabilityList = 0x70;  // CItem::m_usabilityList (CPtrList), both builds
Word g_usabilityText = 0;

// CItem::GetUsabilityText() returns a CString: Linux (result, this), Windows (this, result).
Word HookUsabilityText(Word a, Word b)
{
#if defined(_WIN32)
    const Word item = a;
#else
    const Word item = b;
#endif
    Word flipped[16];
    int n = 0;
    if (item) {
        const Word list = item + kItemUsabilityList;
        for (Word node = Read<Word>(list + g_off.listHead); node && n < 16; node = Read<Word>(node + g_off.nodeNext)) {
            const Word e = Read<Word>(node + g_off.nodeData);
            if (e && Read<std::uint32_t>(e + kEffPower) == 3) {
                Write<std::uint32_t>(e + kEffPower, 1);  // the engine lists power 1 lines under "Usable by"
                flipped[n++] = e;
            }
        }
    }
    const Word r = reinterpret_cast<Word (*)(Word, Word)>(g_usabilityText)(a, b);
    for (int i = 0; i < n; ++i)
        Write<std::uint32_t>(flipped[i] + kEffPower, 3);
    if (n)
        ++g_n.usabilityText;
    return r;
}

int HookSites(const char* target, const void* replacement)
{
    const Word fn = Sym(target);
    int n = 0;
    if (!fn)
        return 0;
    for (std::uint32_t site : engineTypes.CallSitesOf(target))
        n += HookCallSite(EngineImageBase() + site, fn, replacement) ? 1 : 0;
    return n;
}

bool HookOneSite(const char* siteConst, const char* target, const void* replacement)
{
    const Word site = ConstAddr(siteConst), fn = Sym(target);
    return site && fn && HookCallSite(site, fn, replacement);
}

int LuaInfo(lua_State* L)
{
    lua.createtable(L, 0, 15);
    const std::pair<const char*, std::uint64_t> fields[] = {
        {"noDec", g_n.noDec},           {"protection", g_n.protection}, {"surgeForced", g_n.surgeForced},
        {"surgeQuiet", g_n.surgeQuiet}, {"usability", g_n.usability},   {"splprotSwap", g_n.splprotSwap},
        {"staticCharge", g_n.staticCharge}, {"bypass101", g_n.bypass101}, {"meleeBypass", g_n.meleeBypass},
        {"rangedBypass", g_n.rangedBypass}, {"roundReads", g_n.roundReads}, {"roundLast", g_n.roundLast},
        {"usabilityText", g_n.usabilityText}, {"afterSwing", g_n.afterSwing},
        {"afterSwingBlocked", g_n.afterSwingBlocked}};
    for (const auto& f : fields) {
        lua.pushinteger(L, static_cast<lua_Integer>(f.second));
        lua.setfield(L, -2, f.first);
    }
    return 1;
}

// IEX_TestItemUsable(sprite, resref) -> CInfGame::CheckItemUsable of the creature's item with that resref (the first
// in its slots), nil when it has none. Tests: drives the engine path that asks opcode 319.
int LuaTestItemUsable(lua_State* L)
{
    static const auto check = reinterpret_cast<int (*)(Word, Word, Word, std::uint32_t*, int)>(
        Sym("_ZN8CInfGame15CheckItemUsableEP11CGameSpriteP5CItemRji"));
    const Word sprite = ToObjectAddress(L, 1);
    const char* name = lua.tolstring(L, 2, nullptr);
    const std::uint32_t equipment = FieldOffset("CGameSprite", "m_equipment");
    const std::uint32_t itemRes = FieldOffset("CItem", "resref");
    const Word game = Game();
    if (!check || !sprite || !name || !equipment || !itemRes || !game) {
        lua.pushnil(L);
        return 1;
    }
    char want[8] = {};
    for (int i = 0; i < 8 && name[i]; ++i)
        want[i] = static_cast<char>(name[i] >= 'a' && name[i] <= 'z' ? name[i] - 32 : name[i]);
    for (int slot = 0; slot < 39; ++slot) {
        const Word item = Read<Word>(sprite + equipment + static_cast<Word>(slot) * sizeof(Word));
        if (!item || std::memcmp(reinterpret_cast<const void*>(item + itemRes), want, 8) != 0)
            continue;
        std::uint32_t error = 0;
        lua.pushboolean(L, check(game, sprite, item, &error, 1) != 0 ? 1 : 0);
        return 1;
    }
    lua.pushnil(L);
    return 1;
}

// IEX_TestUsabilityText(sprite, resref) -> the item description's usability paragraph (CItem::GetUsabilityText, through
// the opcode 319 hook) of the creature's item with that resref, nil when it has none. Tests.
int LuaTestUsabilityText(lua_State* L)
{
    static const auto dtor = reinterpret_cast<void (*)(void*)>(Sym("_ZN7CStringD1Ev"));
    const Word sprite = ToObjectAddress(L, 1);
    const char* name = lua.tolstring(L, 2, nullptr);
    const std::uint32_t equipment = FieldOffset("CGameSprite", "m_equipment");
    const std::uint32_t itemRes = FieldOffset("CItem", "resref");
    if (!g_usabilityText || !dtor || !sprite || !name || !equipment || !itemRes) {
        lua.pushnil(L);
        return 1;
    }
    char want[8] = {};
    for (int i = 0; i < 8 && name[i]; ++i)
        want[i] = static_cast<char>(name[i] >= 'a' && name[i] <= 'z' ? name[i] - 32 : name[i]);
    for (int slot = 0; slot < 39; ++slot) {
        const Word item = Read<Word>(sprite + equipment + static_cast<Word>(slot) * sizeof(Word));
        if (!item || std::memcmp(reinterpret_cast<const void*>(item + itemRes), want, 8) != 0)
            continue;
        alignas(8) Word text = 0;  // CString: one pointer to its characters
#if defined(_WIN32)
        HookUsabilityText(item, reinterpret_cast<Word>(&text));
#else
        HookUsabilityText(reinterpret_cast<Word>(&text), item);
#endif
        lua.pushstring(L, text ? reinterpret_cast<const char*>(text) : "");
        dtor(&text);
        return 1;
    }
    lua.pushnil(L);
    return 1;
}

} // namespace

bool QuietWildSurge() { return g_quiet > 0; }

std::uintptr_t Op342RoundRes(std::uintptr_t sprite, std::uintptr_t bitmap)
{
    if (!g_op342Seen || !sprite || !bitmap || !g_offAnimation)
        return 0;
    const Word type = Read<Word>(sprite + g_offAnimation);  // CGameAnimation::m_animation
    if (!type || bitmap < type + kRoundBitmaps || (bitmap - type - kRoundBitmaps) % kVidBitmapSize != 0)
        return 0;
    const auto index = static_cast<std::int32_t>((bitmap - type - kRoundBitmaps) / kVidBitmapSize);
    if (index > 4)
        return 0;
    std::uint64_t res = 0;
    ForEachEffect(sprite, [&](Word e) {
        if (Read<std::uint32_t>(e + kEffOpcode) == 342 && Read<std::int32_t>(e + kEffParam2) == 5 &&
            Read<std::int32_t>(e + kEffParam1) == index)
            res = Read<std::uint64_t>(e + kEffRes);  // the last one in the lists wins
        return true;
    });
    return res ? RoundResOf(res) : 0;
}

void Op342RoundRead(std::uint8_t frameType)
{
    ++g_n.roundReads;
    g_n.roundLast = frameType;
}

void InstallEeexOpcodes()
{
    static bool registered = false;
    if (!registered) {
        registered = true;
        g_off.objectType = FieldOffset("CGameObject", "m_objectType");
        g_off.chitinGame = FieldOffset("CBaldurChitin", "m_pObjectGame");
        g_off.messageHandler = FieldOffset("CBaldurChitin", "m_cMessageHandler");
        g_off.listHead = FieldOffset("CPtrList", "m_pNodeHead");
        g_off.listTail = FieldOffset("CPtrList", "m_pNodeTail");
        g_off.derivedStats = FieldOffset("CGameSprite", "m_derivedStats");
        g_off.protectionList = FieldOffset("CDerivedStats", "m_cProtectionList");
        g_off.timedList = FieldOffset("CGameSprite", "m_timedEffectList");
        g_off.equipedList = FieldOffset("CGameSprite", "m_equipedEffectList");
        if (const TypeDesc* node = engineTypes.Get("CPtrList::CNode")) {
            std::uint32_t o = 0;
            if (node->Find("data", o))
                g_off.nodeData = o;
            if (node->Find("pNext", o))
                g_off.nodeNext = o;
        }
        const bool lists = g_off.listTail && g_off.objectType && g_off.timedList && g_off.equipedList;
        if (lists && g_off.messageHandler && g_off.chitinGame) {
            RegisterOpcodeApply(146, &ApplyCastNoDec, nullptr, "146 (SpellNoDec)");
            RegisterOpcodeApply(148, &ApplyCastNoDec, nullptr, "148 (SpellPointNoDec)");
        }
        if (lists && g_off.derivedStats && g_off.protectionList)
            RegisterOpcodeApply(219, &ApplyProtection, nullptr, "219 (parameter 3 bonus)");
        if (lists && g_off.chitinGame)
            RegisterOpcodeApply(326, &ApplySpellSwapped, nullptr, "326 (special bit 0: swapped SPLPROT)");
        RegisterOpcodeApply(333, &ApplyStaticCharge, nullptr, "333 (parameter 3 bit 0: one save)");
        g_offSource = FieldOffset("CGameEffect", "m_source");
        g_offTarget = FieldOffset("CGameEffect", "m_target");
        g_offSourceTarget = FieldOffset("CGameEffect", "m_sourceTarget");
        g_offPos = FieldOffset("CGameObject", "m_pos");
        g_offId = FieldOffset("CGameObject", "m_id");
        g_offEquipment = FieldOffset("CGameSprite", "m_equipment");
        g_offSelected = FieldOffset("CGameSpriteEquipment", "m_selectedWeapon");
        const bool hitLists = engineTypes.Const("IEX.eeex.applyEffectList0", g_applyListOffset[0]) &&
                              engineTypes.Const("IEX.eeex.applyEffectList1", g_applyListOffset[1]) &&
                              engineTypes.Const("CGameEffect.vtable.copy", g_copySlot);
        if (lists && hitLists && g_off.derivedStats && g_offSource && g_offTarget && g_offSourceTarget && g_offPos &&
            g_offId && g_offEquipment && g_offSelected) {
            RegisterOpcodeApply(248, &ApplyHitEffectCapture, nullptr, "248 (special bit 0: EFF passes opcode 120)");
            RegisterOpcodeApply(249, &ApplyHitEffectCapture, nullptr, "249 (special bit 0: EFF passes opcode 120)");
        }
        g_offAnimation = FieldOffset("CGameSprite", "m_animation");  // CGameAnimation, its m_animation at +0
        if (lists && g_offAnimation)
            RegisterOpcodeApply(342, &ApplyOverrideAnimation, nullptr, "342 (parameter 2 = 5: combat round bitmap)");
        return;
    }
    // Call sites (second call, after InstallEffectHooks).
    g_checkUsability = Sym(kCheckUsability);
    const int usability = Sym(kIsProtected) && g_off.chitinGame
                              ? HookSites(kCheckUsability, reinterpret_cast<const void*>(&HookCheckUsability))
                              : 0;
    g_immunityOnList = Sym(kImmunityOnList);
    const bool op101 = HookOneSite("IEX.eeex.op101Site", kImmunityOnList, reinterpret_cast<const void*>(&HookOp101OnList));
    g_wildSpell = Sym(kWildSpell);
    g_feedBack = Sym(kFeedBack);
    g_vefLoad = Sym(kVefLoad);
    g_curSurgeNum = ConstAddr("IEX.eeex.curSurgeNum");
    int surge = 0;
    bool quietText = false, quietVef = false;
    if (g_curSurgeNum && g_off.timedList) {
        surge = HookSites(kWildSpell, reinterpret_cast<const void*>(&HookWildSpell));
        quietText = HookOneSite("IEX.eeex.surgeFeedBackSite", kFeedBack, reinterpret_cast<const void*>(&HookSurgeFeedBack));
        quietVef = HookOneSite("IEX.eeex.surgeVefSite", kVefLoad, reinterpret_cast<const void*>(&HookSurgeVef));
    }
    // 248 / 249: the opcode 120 checks of CGameSprite::Swing (melee; ranged, two copies on Linux).
    int hitSites = 0;
    if (!g_hitEffs.empty() || g_copySlot) {
        hitSites += ChainSite("IEX.eeex.swingMeleeImmunitySite", g_meleeOnList, reinterpret_cast<const void*>(&HookMeleeImmune));
        hitSites += ChainSite("IEX.eeex.swingRangedImmunitySite", g_rangedOnList, reinterpret_cast<const void*>(&HookRangedImmune));
        hitSites += ChainSite("IEX.eeex.swingRangedImmunitySite2", g_rangedOnList2, reinterpret_cast<const void*>(&HookRangedImmune2));
    }
    // 319: description lines of power 3 under "Usable by".
    g_usabilityText = Sym("_ZN5CItem16GetUsabilityTextEv");
    const int textSites = g_usabilityText && g_off.listHead
                              ? HookSites("_ZN5CItem16GetUsabilityTextEv", reinterpret_cast<const void*>(&HookUsabilityText))
                              : 0;
    Log("EEex 1.3.1 opcode changes: 146/148/219/248/249/326/333/342 wait for their first effect; 319 powers 2/3 %d/2 "
        "sites, description %d sites; save bit 23 vs op101 %s; 280 forced surge %d/4 sites (quiet text %s, SPFLESHS %s); "
        "248/249 opcode 120 sites %d",
        usability, textSites, op101 ? "on" : "off", surge, quietText ? "on" : "off", quietVef ? "on" : "off", hitSites);
}

void AfterSwingTick()
{
    if (!g_afterSwing.pending)
        return;
    const AfterSwing a = g_afterSwing;
    g_afterSwing = {};
    CallAfterSwingHook(a.attacker, a.target, a.blocked);
}

void OpenLuaEeexOpcodes(lua_State* L)
{
    g_L = L;
    lua.pushcclosure(L, LuaInfo, 0);
    lua.setglobal(L, "IEX_EeexOpcodeInfo");
    lua.pushcclosure(L, LuaTestItemUsable, 0);
    lua.setglobal(L, "IEX_TestItemUsable");
    lua.pushcclosure(L, LuaTestUsabilityText, 0);
    lua.setglobal(L, "IEX_TestUsabilityText");
}

} // namespace iex
