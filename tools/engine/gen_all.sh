#!/bin/sh
# Regenerates every engine/*.iexd from the game-derived tables in E:/Dev/IEX-data (not in the repo).
# Hand-verified symbols (E:/Dev/IEX-data/engine/win/verified_*.json, with their evidence) override the
# automatically transferred Windows table; a few data globals and constants are given with --symbol / --const.
set -e
cd "$(dirname "$0")/../.."
DATA=E:/Dev/IEX-data
VERIFIED="--verified $DATA/engine/win/verified_t1a.json --verified $DATA/engine/win/verified_t1b.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_t1d_effects.json --verified $DATA/engine/win/verified_t1e_camera.json --verified $DATA/engine/win/verified_t1f_actions.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_fps.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_bar.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_opc.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_ta.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_ui.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_bgbot.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_instant.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_spell.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_vision.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_hooks.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_intro.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_values.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_modules.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_native.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_marshal.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_sado2.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_stick.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_path.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_prof.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_spelllist.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_hd.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_fixes.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_kitlimit.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_fixes2.json"
VERIFIED="$VERIFIED --verified $DATA/engine/win/verified_uuid.json"
# Pathfinding Redux: CGameSprite search paint flags (m_bAddedToSearch-like at painted, "was painted" at repaint),
# creature category (counter choice), CGameAnimationType::GetPersonalSpace vtable offset, CSearchBitmap private
# snapshot pointer, CGameArea damage counter (CanSaveGame combat check, next to m_nBattleSongCounter).
PATHW="--const IEX.path.painted=0x5250 --const IEX.path.repaint=0x5254 --const IEX.path.category=0x492c --const IEX.path.vtPersonalSpace=0xc0 --const IEX.path.snapshot=0x128 --const IEX.path.damageCounter=0xfa8"
PATHL="--const IEX.path.painted=0x5238 --const IEX.path.repaint=0x523c --const IEX.path.category=0x4914 --const IEX.path.vtPersonalSpace=0xc8 --const IEX.path.snapshot=0x128 --const IEX.path.damageCounter=0xfa8"
# Party vision: CGameArea -> CVisibilityMap, CGameObject "seen" countdown, first 8 bytes of the replaced functions.
VIS="--const IEX.vis.areaMap=0xbb0 --const IEX.vis.objectActive=0x4c"
# Object ids (src/core/object_ids.cpp): CGameObjectArray statics on Windows (Linux has them in .symtab) and the
# CChitin multiplayer byte that CGameObjectArray::Add tests.
OBJW="--symbol _ZN16CGameObjectArray8m_nArrayE=0x68f8f0 --symbol _ZN16CGameObjectArray15m_maxArrayIndexE=0x68f8f4 --symbol _ZN16CGameObjectArray14m_nextObjectIdE=0x68f8f8 --symbol _ZN16CGameObjectArray17m_deletedListHeadE=0x68f8fc --symbol _ZN16CGameObjectArray16m_temporalNextIdE=0x68f900 --symbol _ZN16CGameObjectArray8m_pArrayE=0x68f910 --const IEX.objid.mpFlag=0x2c9"
OBJL="--const IEX.objid.mpFlag=0x2d1"
# spellLists (src/core/spell_lists.cpp): MageSchoolSpellsAvailable GetMageSpell call, GetNumPriestSpells-bounded priest calls.
SPLW="--const IEX.spellLists.schoolSite=0x2b718e --const IEX.spellLists.countedPriest.0=0x2a9280 --const IEX.spellLists.countedPriest.1=0x2b7810 --const IEX.spellLists.countedPriest.2=0x348bf0 --const IEX.spellLists.countedPriest.3=0x348e10"
SPLL="--const IEX.spellLists.schoolSite=0x34e445 --const IEX.spellLists.countedPriest.0=0x331c63 --const IEX.spellLists.countedPriest.1=0x331fb4 --const IEX.spellLists.countedPriest.2=0x35f624 --const IEX.spellLists.countedPriest.3=0x35f874 --const IEX.spellLists.countedPriest.4=0x49ecba --const IEX.spellLists.countedPriest.5=0x49f091"
# Engine fixes (src/core/engine_fixes.cpp, docs/ENGINE_FIXES.md): Swing speed-factor max() call and its registers
# (sprite | item << 8 | ability << 16, RegIndex), CGameEffect::CheckAdd immunity-string store, AddXPObject FeedBack call,
# CGameEffectXP vtable ApplyEffect slot. Each site is byte-checked at install.
FIXW="--const IEX.fix.swingMaxSite=0x3b8975 --const IEX.fix.swingRegs=0x0c0401 --const IEX.fix.checkAddSite=0x1cd011 --const IEX.fix.xpFeedbackSite=0x15fd47 --const IEX.fix.slot.xpApply=0x593cf0"
FIXL="--const IEX.fix.swingMaxSite=0x44dcd5 --const IEX.fix.swingRegs=0x0e0c0d --const IEX.fix.checkAddSite=0x1ef098 --const IEX.fix.xpFeedbackSite=0x171ec3 --const IEX.fix.slot.xpApply=0xcbfbc0"
# Engine fixes 2 (IEX 0.4.1): op182 / op183 ApplyEffect slots, AddPartyXP division, op248 flag order, party level sums
# (Windows: clear / add / use per function; CheckRestEncounter: clear / add + its stack byte's accesses), C2DArray::Load row lines. Windows symbols: verified_fixes2.json.
FIXW="$FIXW --const IEX.fix.slot.equipItemApply=0x595558 --const IEX.fix.slot.equipTypeApply=0x5955b0 --const IEX.fix.partyXPDivSite=0x26dc87 --const IEX.fix.op248FlagSite=0x1b9f02 --const IEX.fix.levelSum.spawn.0=0x1f0693 --const IEX.fix.levelSum.spawn.1=0x1f092f --const IEX.fix.levelSum.spawn.2=0x1f0a3a --const IEX.fix.levelSum.loadArea.0=0x27ec54 --const IEX.fix.levelSum.loadArea.1=0x27ede1 --const IEX.fix.levelSum.loadArea.2=0x27ee15 --const IEX.fix.levelSum.average.0=0x275870 --const IEX.fix.levelSum.average.1=0x27591c --const IEX.fix.levelSum.average.2=0x27595b --const IEX.fix.levelSum.rest.0=0x17c0f0 --const IEX.fix.levelSum.rest.1=0x17c191 --const IEX.fix.levelSum.restSpill.0=0x17c0f3 --const IEX.fix.levelSum.restSpill.1=0x17c1b0 --const IEX.fix.levelSum.restSpill.2=0x17c4ec --const IEX.fix.levelSum.restSpill.3=0x17d157 --const IEX.fix.c2da.countFirst=0x1156f4 --const IEX.fix.c2da.countSpan=0x11571b --const IEX.fix.c2da.countNext=0x115731 --const IEX.fix.c2da.fillFirst=0x11583b --const IEX.fix.c2da.fillNext=0x115933"
FIXL="$FIXL --const IEX.fix.slot.equipItemApply=0xcc1fa0 --const IEX.fix.slot.equipTypeApply=0xcc2010 --const IEX.fix.partyXPDivSite=0x3062a0 --const IEX.fix.op248FlagSite=0x1e6a9c --const IEX.fix.levelSum.spawn.0=0x227812 --const IEX.fix.levelSum.loadArea.0=0x2fe3c0 --const IEX.fix.levelSum.average.0=0x2f50a0 --const IEX.fix.levelSum.rest.0=0x180a3d --const IEX.fix.levelSum.rest.1=0x180a7c --const IEX.fix.levelSum.rest.2=0x180dd8 --const IEX.fix.c2da.countFirst=0x50de2d --const IEX.fix.c2da.countSpan=0x50de4b --const IEX.fix.c2da.countNext=0x50de61 --const IEX.fix.c2da.fillFirst=0x50dfdd --const IEX.fix.c2da.fillNext=0x50e0cf"
# Rest heal loops (innateHealLoop, sad0/IEX#14): every instruction of the byte loop counters of the spell-list loops of
# CGameSprite::CalculateHealingPotential and CGameSprite::PartyHeal. Windows symbols: the pdata functions that hold these
# loops (PartyHeal: 4 calls with 4 arguments; CalculateHealingPotential: 1 call, as on Linux).
FIXW="$FIXW --symbol _ZN11CGameSprite25CalculateHealingPotentialEi=0x34af30 --symbol _ZN11CGameSprite9PartyHealEiii=0x3645a0 --const IEX.fix.healLoop.potential.0=0x34afc4 --const IEX.fix.healLoop.potential.1=0x34afd0 --const IEX.fix.healLoop.potential.2=0x34afe8 --const IEX.fix.healLoop.potential.3=0x34b26a --const IEX.fix.healLoop.potential.4=0x34b290 --const IEX.fix.healLoop.potential.5=0x34b2a8 --const IEX.fix.healLoop.potential.6=0x34b500 --const IEX.fix.healLoop.potential.7=0x34b510 --const IEX.fix.healLoop.potential.8=0x34b52a --const IEX.fix.healLoop.potential.9=0x34b52d --const IEX.fix.healLoop.potential.10=0x34b6fb --const IEX.fix.healLoop.potential.11=0x34b7ac --const IEX.fix.healLoop.potential.12=0x34b7d0 --const IEX.fix.healLoop.potential.13=0x34b7e8 --const IEX.fix.healLoop.potential.14=0x34ba26 --const IEX.fix.healLoop.potential.15=0x34ba30 --const IEX.fix.healLoop.potential.16=0x34ba4a --const IEX.fix.healLoop.potential.17=0x34ba4d --const IEX.fix.healLoop.potential.18=0x34bc0e --const IEX.fix.healLoop.partyHeal.0=0x364684 --const IEX.fix.healLoop.partyHeal.1=0x364699 --const IEX.fix.healLoop.partyHeal.2=0x3646ae --const IEX.fix.healLoop.partyHeal.3=0x364a3f --const IEX.fix.healLoop.partyHeal.4=0x364a78 --const IEX.fix.healLoop.partyHeal.5=0x364a8d --const IEX.fix.healLoop.partyHeal.6=0x364d8c --const IEX.fix.healLoop.partyHeal.7=0x364da8 --const IEX.fix.healLoop.partyHeal.8=0x364dbd --const IEX.fix.healLoop.partyHeal.9=0x3651cf --const IEX.fix.healLoop.partyHeal.10=0x3651f9 --const IEX.fix.healLoop.partyHeal.11=0x36520e --const IEX.fix.healLoop.partyHeal.12=0x3654dc --const IEX.fix.healLoop.partyHeal.13=0x3654f8 --const IEX.fix.healLoop.partyHeal.14=0x36550d"
FIXL="$FIXL --const IEX.fix.healLoop.potential.0=0x48c73c --const IEX.fix.healLoop.potential.1=0x48c749 --const IEX.fix.healLoop.potential.2=0x48c9a8 --const IEX.fix.healLoop.potential.3=0x48c9ab --const IEX.fix.healLoop.potential.4=0x48caab --const IEX.fix.healLoop.potential.5=0x48cb4c --const IEX.fix.healLoop.potential.6=0x48cb59 --const IEX.fix.healLoop.potential.7=0x48cef8 --const IEX.fix.healLoop.potential.8=0x48cefb --const IEX.fix.healLoop.potential.9=0x48cffb --const IEX.fix.healLoop.potential.10=0x48d09c --const IEX.fix.healLoop.potential.11=0x48d0a9 --const IEX.fix.healLoop.partyHeal.0=0x494a7d --const IEX.fix.healLoop.partyHeal.1=0x494a85 --const IEX.fix.healLoop.partyHeal.2=0x494ddd --const IEX.fix.healLoop.partyHeal.3=0x494de0 --const IEX.fix.healLoop.partyHeal.4=0x494f06 --const IEX.fix.healLoop.partyHeal.5=0x494f4c --const IEX.fix.healLoop.partyHeal.6=0x4950b8 --const IEX.fix.healLoop.partyHeal.7=0x4955bd --const IEX.fix.healLoop.partyHeal.8=0x4955c0 --const IEX.fix.healLoop.partyHeal.9=0x4956e3 --const IEX.fix.healLoop.partyHeal.10=0x49584e --const IEX.fix.healLoop.partyHeal.11=0x495860"
# Rest heal guard (partyHealNullEffect, SadoEE #43): per spell loop of PartyHeal / CalculateHealingPotential, the
# GetCasterLevel call that starts its ability search, where pAbility lives (LocatePointer: 1 register, 3 [rsp+n])
# and its GetAbilityEffect call. Windows symbol: PDB ?GetAbilityEffect@CSpell (0001:0x24de30).
FIXW="$FIXW --symbol _ZNK6CSpell16GetAbilityEffectEiiP11CGameObject=0x24ee30"
FIXW="$FIXW --const IEX.fix.healGuard.level.0=0x3647bb --const IEX.fix.healGuard.level.1=0x364c4a --const IEX.fix.healGuard.level.2=0x364f0a --const IEX.fix.healGuard.level.3=0x36539e --const IEX.fix.healGuard.level.4=0x365657 --const IEX.fix.healGuard.level.5=0x34b0fb --const IEX.fix.healGuard.level.6=0x34b3b5 --const IEX.fix.healGuard.level.7=0x34b631 --const IEX.fix.healGuard.level.8=0x34b8e7 --const IEX.fix.healGuard.level.9=0x34bb46 --const IEX.fix.healGuard.ability.0=0x30040 --const IEX.fix.healGuard.ability.1=0x30040 --const IEX.fix.healGuard.ability.2=0x30040 --const IEX.fix.healGuard.ability.3=0x30040 --const IEX.fix.healGuard.ability.4=0x30040 --const IEX.fix.healGuard.ability.5=0x1000c --const IEX.fix.healGuard.ability.6=0x1000c --const IEX.fix.healGuard.ability.7=0x1000c --const IEX.fix.healGuard.ability.8=0x1000c --const IEX.fix.healGuard.ability.9=0x1000c --const IEX.fix.healGuard.effect.0=0x36483f --const IEX.fix.healGuard.effect.1=0x364ccd --const IEX.fix.healGuard.effect.2=0x364f9e --const IEX.fix.healGuard.effect.3=0x365420 --const IEX.fix.healGuard.effect.4=0x3656dd --const IEX.fix.healGuard.effect.5=0x34b17f --const IEX.fix.healGuard.effect.6=0x34b42e --const IEX.fix.healGuard.effect.7=0x34b6ae --const IEX.fix.healGuard.effect.8=0x34b95d --const IEX.fix.healGuard.effect.9=0x34bbbd"
FIXL="$FIXL --const IEX.fix.healGuard.level.0=0x494b95 --const IEX.fix.healGuard.level.1=0x495115 --const IEX.fix.healGuard.level.2=0x495326 --const IEX.fix.healGuard.level.3=0x4958dd --const IEX.fix.healGuard.level.4=0x495a5b --const IEX.fix.healGuard.level.5=0x48c81d --const IEX.fix.healGuard.level.6=0x48cc3d --const IEX.fix.healGuard.level.7=0x48cd6d --const IEX.fix.healGuard.level.8=0x48d18d --const IEX.fix.healGuard.level.9=0x48d29d --const IEX.fix.healGuard.ability.0=0x1000e --const IEX.fix.healGuard.ability.1=0x1000e --const IEX.fix.healGuard.ability.2=0x1000e --const IEX.fix.healGuard.ability.3=0x1000e --const IEX.fix.healGuard.ability.4=0x1000e --const IEX.fix.healGuard.ability.5=0x10006 --const IEX.fix.healGuard.ability.6=0x10006 --const IEX.fix.healGuard.ability.7=0x10006 --const IEX.fix.healGuard.ability.8=0x10006 --const IEX.fix.healGuard.ability.9=0x10006 --const IEX.fix.healGuard.effect.0=0x494c27 --const IEX.fix.healGuard.effect.1=0x495188 --const IEX.fix.healGuard.effect.2=0x4953c7 --const IEX.fix.healGuard.effect.3=0x49596c --const IEX.fix.healGuard.effect.4=0x495aff --const IEX.fix.healGuard.effect.5=0x48c888 --const IEX.fix.healGuard.effect.6=0x48cca8 --const IEX.fix.healGuard.effect.7=0x48cdd8 --const IEX.fix.healGuard.effect.8=0x48d21b --const IEX.fix.healGuard.effect.9=0x48d32b"
# Unlimited Summons (src/core/summon_limit.cpp): every direct call of
# CRuleTables::GetSummonLimit (6 per build, in op67 / op127 ApplyEffect). Windows symbol: body reads this+0x3660
# (m_tSUMMLIMT) column "LIMIT" (0x59e378), atoi, destroys its CString argument; callers load "CELESTIAL" / "NORMAL".
SUMW="--symbol _ZNK11CRuleTables14GetSummonLimitE7CString=0x249010 --const IEX.summon.site.0=0x1bdd91 --const IEX.summon.site.1=0x1bde79 --const IEX.summon.site.2=0x1be730 --const IEX.summon.site.3=0x1be80a --const IEX.summon.site.4=0x1c85d7 --const IEX.summon.site.5=0x1c86c0"
SUML="--const IEX.summon.site.0=0x1ddbb9 --const IEX.summon.site.1=0x1ddc0b --const IEX.summon.site.2=0x1de8de --const IEX.summon.site.3=0x1de937 --const IEX.summon.site.4=0x1dffc6 --const IEX.summon.site.5=0x1e0035"
# Protagonist Death (src/core/game_over.cpp): the protagonist's direct calls of
# CInfGame::ReadyCharacterTerminationSequence (op13, op134, op211 ApplyEffect, CScreenWorld::EngineActivated; the whole
# party and the scripted calls are left out), and the GetShare call of the whole-party check (CheckPartyValidity,
# inlined in AsynchronousUpdate on Windows). Windows symbol: same body as Linux (+0x7cb8 test, visible area flag 0x10,
# input mode 0x1016e, +0x7cc8 = 0x2d, +0x95b8 = 0x5a).
OVERW="--symbol _ZN8CInfGame33ReadyCharacterTerminationSequenceEv=0x285b60 --const IEX.gameover.site.0=0x1aeb72 --const IEX.gameover.site.1=0x1bb0f2 --const IEX.gameover.site.2=0x1b7041 --const IEX.gameover.site.3=0x2f0443 --const IEX.gameover.partySite=0x2eddd4"
OVERL="--const IEX.gameover.site.0=0x1f07d8 --const IEX.gameover.site.1=0x1ca0ce --const IEX.gameover.site.2=0x1cadd0 --const IEX.gameover.site.3=0x395cb6 --const IEX.gameover.partySite=0x39bb99"
python -I tools/engine/build_desc.py "$DATA/engine/types/win64-bg2ee-2.7.3.types.json" engine/win64-bg2ee-2.7.3.iexd \
  --binary "$DATA/win-2.7.3/bg2ee/Baldur.exe" --symbols "$DATA/engine/win64-bg2ee-2.7.3.symbols.json" \
  --hooks engine/hook_targets.txt --methods engine/methods.txt $VERIFIED \
  --symbol g_pBaldurChitin=0x667548 --symbol g_lua=0x667910 \
  --symbol menuSrc=0x717a50 --symbol g_backgroundMenu=0x717a38 --symbol g_overlayMenu=0x717a40 \
  --symbol g_tooltipSnd=0x717a20 \
  --symbol SDL_PollEvent=0x451e30 --symbol SDL_GetKeyFromName=0x449f80 \
  --symbol SDL_GetKeyboardState=0x44a250 --symbol SDL_GetScancodeFromKey=0x44a280 \
  --symbol SDL_malloc=0x3db720 --symbol SDL_free=0x3d6020 \
  --symbol _ZTV11CGameEffect=0x58f020 --const CGameEffect.vtable.header=0 --const CGameEffect.vtable.slots=11 \
  --const CChitin.Update.delaySite=0x41ccf6 --const CChitin.inSyncFlag=0xfb0 --const CChitin.framesPerSecond=0x1c8 --const CChitin.ticksPerSecond=0x1bc \
  --const CGameEffect.vtable.apply=0x10 --const IEX.vt.EffectDelete=0x0 --const IEX.vt.AddEffect=0xe8 \
  --const CGameEffect.vtable.copy=0x8 --const CGameEffect.vtable.onRemove=0x50 --const CGameAIBase.vtable.setScript=0x120 $VIS $PATHW $OBJW $SPLW $FIXW $SUMW $OVERW   --const IEX.vis.prologue.AddCharacter=0x74894818245c8948 --const IEX.vis.prologue.RemoveCharacter=0x74894808245c8948   --const IEX.vis.prologue.UpDate=0x74894808245c8948 --const IEX.vis.prologue.IsCharacterIdOnMap=0x3942c0bf0f4cc033   --const IEX.native.reprocessFlag=0x4ba4 --const IEX.native.stealthHidden=0x4e50 --const IEX.vis.prologue.PrivateAddCharacter=0x57565518245c8948 --const IEX.vis.removeFromAreaIsOnMapSite=0x36a4d0 --const CScreenStart.TimerAsynchronousUpdate.size=0x733
python -I tools/engine/build_desc.py "$DATA/engine/types/linux64-bg2ee-2.7.3.types.json" engine/linux64-bg2ee-2.7.3.iexd \
  --binary "$DATA/linux-2.7.3/bg2ee/BaldursGateII" --symbols "$DATA/engine/linux64-bg2ee-2.7.3.symbols.json" \
  --hooks engine/hook_targets.txt --methods engine/methods.txt $VERIFIED \
  --symbol _ZTV11CGameEffect=0xcbccc0 --const CGameEffect.vtable.header=2 --const CGameEffect.vtable.slots=12 \
  --const CChitin.Update.delaySite=0x5933a4 --const CChitin.inSyncFlag=0x1000 --const CChitin.framesPerSecond=0x1c8 --const CChitin.ticksPerSecond=0x1bc \
  --const CGameEffect.vtable.apply=0x18 --const IEX.vt.EffectDelete=0x8 --const IEX.vt.AddEffect=0xe8 \
  --const CGameEffect.vtable.copy=0x10 --const CGameEffect.vtable.onRemove=0x58 --const CGameAIBase.vtable.setScript=0x128 $VIS $PATHL $OBJL $SPLL $FIXL $SUML $OVERL   --const IEX.vis.prologue.AddCharacter=0x0f455641fa1e0ff3 --const IEX.vis.prologue.RemoveCharacter=0x0f455741fa1e0ff3   --const IEX.vis.prologue.UpDate=0x0f455741fa1e0ff3 --const IEX.vis.prologue.IsCharacterIdOnMap=0x7420773bfa1e0ff3   --const IEX.native.reprocessFlag=0x4b8c --const IEX.native.stealthHidden=0x4e38 --const IEX.vis.prologue.PrivateAddCharacter=0x0f455741fa1e0ff3 --const IEX.vis.checkIfVisibleJmp.0=0x4b7ed8 \n  --const IEX.vis.removeFromAreaIsOnMapSite=0x4a9044 --const CScreenStart.TimerAsynchronousUpdate.size=0x511
