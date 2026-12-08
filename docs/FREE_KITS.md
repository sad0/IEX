# Free kits, free dual-class and free rules

Two options of the multiclass module, **off by default** (IEX does not change the game's rules unless asked).
Options screen, tab *Multiclasses*, or Baldur.lua section `[IEX]`. Code: `src/core/free_kits.cpp`,
`lua/IEX_FreeKits.lua`; kit list of the IEX multiclass screen: `lua/IEX_MulticlassUI.lua` (`kitsOf`).

## Free Kits (`Free Kits` = 1)

Every race may take every kit of its class, single classes and IEX multiclasses alike.

How the engine limits kits by race (BG2EE 2.7.3 Linux, files read from the BIFFs on 2026-12-04; the 2.7.3 binaries):

| Where | What | Example |
|---|---|---|
| `KITTABLE.2DA` | names the `K_<class>_<race>` file listing the kits shown for (race, class) | `K_M_G` (gnome mage) lists only row 26, ILLUSIONIST; `K_M_H` lists 0 and rows 22-30 |
| `CLSRCREQ.2DA` | kit rows: the races allowed each kit | GNOME 1 only for ILLUSIONIST; DWARVEN_DEFENDER 1 only for DWARF; paladin kits HUMAN only |
| `MGSRCREQ.2DA` | mage schools per race; row 0 (generalist) not 1 makes a no-kit mage the first allowed school | GNOME: only ILLUSIONIST is 1, so a gnome mage always becomes an Illusionist |
| `UpdateKitPanel` | the kit panel opens only when more than one kit is listed | gnome mage: 1 kit, no panel |

With the option:

- `UpdateKitPanel` (4 call sites) runs as usual, then `IEX_FreeKits_Rebuild` builds `chargen.kit` again from the union
  of the K_ files of every race column of the class (the race's own file first, no kit first when any file lists it)
  and IEX gives the engine the new count. On the alignment step `ALIGNMNT.2DA` still filters kits, as in the engine.
- `CLSRCREQ` cells of kit rows (a KITLIST ROWNAME) answer 1; class rows are unchanged (multiclass `Free Races` option).
- `MGSRCREQ` cells read by name answer 1; `GetClassStringLower` (7 call sites), which reads `MGSRCREQ` by index, reads
  the HUMAN column for a no-kit creature, so a gnome generalist stays a generalist; `GetClassStringMixed` (7 call
  sites, same index reads) too, so its `<MAGESCHOOL>` token (kit list no-kit entry, character sheet) reads Mage.
- The IEX multiclass screen lists the same union for each part.

`OnKitSelectButtonClick` writes the chosen KITLIST row without testing the race, so nothing else is needed.

## Free Dual Class (`Free Dual Class` = 1)

`DUALCLAS.2DA` answers 1 for every class or kit (row) whose class may join the column's class in
`CScreenCreateChar::MakeDualClass`, rows the table lacks included. That
function is a switch on the old class: only the pairs of the engine's multiclasses work (mage -> fighter, cleric,
thief; fighter -> cleric, mage, thief, druid; cleric -> fighter, mage, thief, ranger; thief -> fighter, cleric,
mage; druid -> fighter; ranger -> cleric). Unchanged: humans only (`CLSRCREQ` DUALCLASS), the ability minimums
(`ABDCSCRQ`, `ABDCDSRQ`), the six target classes of the dual-class screen, the new class without kit.

Vanilla 2.7.3 already allows every such pair for the base classes and most kits; the option adds the kits it
refuses: Dwarven Defender (0 everywhere), Barbarian and Wild Mage (rows missing), and kits mods add without a
DUALCLAS row.

### Not done yet (step 2)

New target classes (paladin, bard, monk, sorcerer, shaman), old classes the engine cannot flag (CRE flags have
"original class" bits for fighter, mage, cleric, thief, druid, ranger only) and a kit for the new class need IEX's own
dual-class code: IEX class IDs for the new pairs (docs/MULTICLASS.md), a replacement for `MakeDualClass`, the
inactive-class rules for those IDs and the second kit in LOCALS (`IEXMCKIT2`, `src/core/multiclass_kits.cpp`).

## Free rules (2026-12-07)

Options of the same tab, all **off by default**. They only lift restrictions: no value is invented (John). Engine
tables are answered in `FreeRulesCell` (`src/core/free_kits.cpp`, hook of `C2DArray::GetAt`); the 2DA files IEX's
own Lua reads (`EEex_Resource_Load2DA`) get the same answers (`lua/IEX_FreeRules.lua`, `Array2DA:getAtLabels`).

| Baldur.lua [IEX] key | On |
|---|---|
| `Multiclass Races` (Free Races) | every CLSRCREQ.2DA cell is 1: every race takes every class, vanilla multiclass (humans too: `UpdateClassPanel`) and kit the game lists, and may dual-class (row `DUALCLASS`, `IsDualClassButtonClickable`) |
| `No Ability Minimums` | ABRACERQ / ABCLASRQ `MIN_` cells are 3, the lowest 3d6 roll (`RollAbility`; 0 would let the minus button wrap the BYTE minimum); ABDCSCRQ / ABDCDSRQ `MIN_` cells are 0. Race maximums stay |
| `No Alignment Limits` | every ALIGNMNT.2DA cell is 1 (`IsValidAlignment`) |
| `No Reputation Fall` | every FALLEN.2DA cell is 0: `CGameSprite::CheckReputation` only makes a paladin or ranger fall when `CanFall` (its only reader) reads 1. Story falls (`RemovePaladinHood` / `RemoveRangerHood`, ACTION.IDS 281 / 282, in AR2901-AR2905, DORN.BCS and dialogs; BALDUR.BCS has none) are unchanged |
| `Fighter Multiclass Weapons` | a multiclass (not a dual-class) with a fighter part reaches the single-class fighter's WEAPPROF maximum (BG2EE 2.7.3: FIGHTER 5, fighter multiclasses 2 in weapons). Fighting styles are unchanged: no class goes above 2 stars in two-handed, sword and shield or single weapon in the game, and STYLBONU.2DA has no 3-star row for them |

Game files read on 2026-12-07 (BG2EE 2.7.3 Linux BIFFs, nothing in override): WEAPPROF, PROFSMAX, STYLBONU, ACTION.IDS,
every BCS and DLG for the fall actions.

Extended dual-class (a two-class creature dual-classes into a third class): `docs/FREE_DUAL_EXT.md`.

## Platforms

Linux and Windows 2.7.3: call sites in `engine/linux64-bg2ee-2.7.3.iexd` and `engine/win64-bg2ee-2.7.3.iexd`
(Windows section "Free kits / free dual class", found with `tools/multiclass/win_callsites.py`). The `CScreenCreateChar`
offsets are the same on both. In-game test under Wine: `tools/freekits/run_wine.sh <mode> <0|1>` on a virtual
display (Xvfb), same probe and modes as `run_linux.sh`. Not tested on a real Windows PC yet.
