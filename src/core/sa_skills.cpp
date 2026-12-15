// Hook points for the thief skills that morpheus562's Skills and Abilities gives to classes the engine keeps away from
// them (docs/SA_SKILLS.md). Under EEex the mod patches the engine in Windows machine code; IEX gives the same
// behaviour from C++, on Windows and Linux, through two class-test sites of the multiclass module
// (multiclass_sites.cpp: site.luSkills, site.bardNoThief), so these points need the multiclass call sites (on by
// default; Baldur.lua IEX / Multiclass = 0 turns them off):
//
//   saBardSkillPoints  (switch) CScreenCreateChar::ResetLevelUpPanel, bard branch: the level-up's thief skill points
//                      are THIEFSKL LEVEL_POINTS x bard levels gained (the engine computes START_POINTS - old level x
//                      LEVEL_POINTS, which goes negative from the second level-up) and the Pick Pockets points the
//                      player invested are kept (the engine resets them to SKILLBRD.2DA). Components #11 / #12 "Assign
//                      Skills to Bards" (M_MOTHI9.lua + EEex_scripts/extra_pattern_dbs/MO_BardSkillPoints.db under
//                      EEex): IEX turns the point on when M_MOTHI9.lua is installed (lua/IEX_HookRequests.lua,
//                      IEX_ModFilePoints).
//   fullThieving       (listener, anyTrue) CInfButtonArray::OnLButtonPressed, Thieving button of a bard: (sprite) ->
//                      true = the thief's cursor (open locks, disarm traps, pick pockets) instead of the bard's pick
//                      pocket cursor. EEex calls the global EEex_Actionbar_Hook_HasFullThieving(sprite) there, which
//                      mods redefine (Skills and Abilities M_MOTHI1.lua, Aura); IEX binds it when a mod defined it
//                      (lua/IEX_HookRequests.lua).
//
// Engine evidence (CInfButtonArray5.cpp:538-556; class-test sites
// IEX.mc.site.luSkills / IEX.mc.site.bardNoThief of both engine descriptions; GetThiefSkillsStart has one call in
// ResetLevelUpPanel on each build: linux 0x34b5fe, win rva 0x2c0c6d, after GetThiefSkillsLevelUp 0x34b5dd / 0x2c0c4b).
#include "engine_types.h"
#include "hook_points.h"
#include "lua_api.h"
#include "lua_objects.h"
#include "multiclass_internal.h"
#include "native_hooks_internal.h"

#include <cstdint>
#include <string>

namespace iex::multiclass {

bool FullThievingFor(Word sprite)
{
    return sprite && hp::FireBool(hp::kFullThieving, [&](lua_State* L) {
               PushObject(L, sprite, engineTypes.Get("CGameSprite"));
               return 1;
           });
}

} // namespace iex::multiclass

namespace iex {

namespace {

bool HasSite(const char* kind)
{
    std::uint64_t rva = 0;
    return engineTypes.Const(std::string("IEX.mc.site.") + kind + ".0", rva);
}

// The class-test sites are written by the multiclass module at startup (all or none).
bool NeedMulticlass(std::string& why)
{
    if (hp::Installed(hp::kMulticlass))
        return true;
    why = "needs the multiclass call sites (Baldur.lua IEX / Multiclass = 0, or multiclass not installed)";
    return false;
}

bool InstBardSkillPoints(std::string& why, nh::Word, nh::Word) { return NeedMulticlass(why); }
bool InstFullThieving(std::string& why, nh::Word, nh::Word) { return NeedMulticlass(why); }
bool AvBardSkillPoints() { return HasSite("luSkills"); }
bool AvFullThieving() { return HasSite("bardNoThief"); }

} // namespace

void RegisterSaSkillsPoints()
{
    hp::SetInstaller(hp::kSaBardSkillPoints, &InstBardSkillPoints, &AvBardSkillPoints);
    hp::SetInstaller(hp::kFullThieving, &InstFullThieving, &AvFullThieving);
}

} // namespace iex
