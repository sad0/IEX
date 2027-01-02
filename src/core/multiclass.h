#pragma once

// IEX multiclasses (feature "multiclass", docs/MULTICLASS.md). Requested by Endarire.
//
// The engine knows 12 multiclasses (CLASS.IDS 7-18), each spelled out in dozens of switches. IEX adds classes
// 22..254 described by IEXMULTI.2DA (row label = class name, CLASS = ID, SUB1..SUB3 = base classes in level-slot
// order). The engine functions that map a class to its sub-classes and levels are redirected at their call sites:
// for an ID in the table IEX answers from the table, for every other ID the engine's own function runs unchanged.
// Without IEXMULTI.2DA (or with the feature off) the game behaves exactly as without IEX.
//
// Phase 1 (this file): sub-classes, usable sub-classes, class names (so every class-keyed 2DA finds its row),
// class levels, XP split, group levels (warrior / wizard / rogue / priest) and casting levels.
// Later phases: spontaneous casting per spell book, bard song, monk, paladin / ranger, rules tables (saves, THAC0,
// HP...), items, action bar, character creation. Linux first: the Windows build needs the call sites from
// Baldur.exe (engine/hook_targets.txt) and stays off until then.
//
// On by default. Baldur.lua: SetPrivateProfileString('IEX','Multiclass','0') (read at start) stops offering the IEX
// classes at character creation; the rules stay in, so characters that already have an IEX class keep working (without
// them the engine crashes on their level-up). Environment (takes precedence): IEX_MULTICLASS=0 installs nothing, 1 = on.
// Lua: IEX_Features.multiclass = patched call sites (0 when not installed); IEX_Features.multiclassCreation = offered
// at character creation; IEX_Multiclass() -> {installed, sites, classes,
// refused, why}; IEX_Multiclass_SubClasses(id) -> {sub1, sub2[, sub3]} or nil.

#include <cstdint>

struct lua_State;

namespace iex {

void OpenLuaMulticlass(lua_State* L);

// A module that redirected a call site of an engine function multiclass also hooks (installed before multiclass)
// declares it here: `next` is the pointer its hook calls the engine through. Multiclass then leaves that site as it
// is and points `next` at its own hook, which calls the engine: both hooks run.
// CGameSprite::Hide lets a Shadowdancer hide while an enemy sees it, testing the CRE kit only. True when the creature's Shadowdancer kit is the kit of another part (LOCALS
// IEXMCKIT2 / IEXMCKIT3 of an IEX class or of a game multiclass), so the hide hook gives the engine's "nobody sees
// you" answer as it would for the CRE kit.
bool MulticlassHidesInSight(int spriteId);

bool MulticlassInstalled();

// Opcode 326 whose SPLPROT row tests one of the game's classes, on a creature of an IEX class: whether the class list
// the effect belongs to gives its spell by the parts of the class (multiclass_splprot.cpp). `engine(row, creature,
// other, value)` is the engine's SPLPROT test. False for every other creature or row.
bool MulticlassClassListGives(std::uintptr_t effect, std::uintptr_t creature,
                              bool (*engine)(int row, std::uintptr_t creature, std::uintptr_t other, int value),
                              std::uintptr_t other);

void MulticlassShareSite(unsigned long long site, unsigned long long* next);

} // namespace iex
