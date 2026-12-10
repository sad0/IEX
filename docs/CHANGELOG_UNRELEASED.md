# Unreleased (for the next CHANGELOG entry)

Copy into IEX-data/public-docs/CHANGELOG.md at release time.

New:

- **Skills and Abilities 3.5 Edition feats (#600)** (Windows + Linux): the feat system installs and runs under IEX
  with `tools/morpheus/0006-sa-feats-iex.patch`. Point Blank Shot, Empower Spell, Hamstring, Lingering Song, the
  level-up feat picker and Epic abilities run on native points (`pointBlankDefender`, `rangedMeleePenalty`,
  `backstabMultiplied`, `tickEffectAdd`, `effectDice`). New `EEex_DoFile`, `IEX_CreateChar_CompleteHLA`,
  `IEX_EffectDice_Effect`, and the level-up / HLA picker fields of `CScreenCharacter` / `CScreenCreateChar`.
  Cleave / Great Cleave stay off (no native version yet). See docs/SA_FEATS.md.
- **Kits for the game's own multiclasses** (multiclass component): Fighter/Mage, Mage/Thief and the 8 others now get
  one kit per class on the IEX Race & Class screen, as the IEX classes do, and stay the game's class (scripts and NPCs
  still see a Fighter/Mage). Each class's kit gives its abilities, item limits and record screen line. Reported by
  Crack Baby.
- **Mods' multiclass kits in 3-class combos**: a kit a mod gives one of the game's multiclasses (Artisan's Arcane
  Trickster for Mage/Thief) can be taken by any IEX class holding those classes, with a normal kit for the third
  (Druid/Mage/Thief: Shapeshifter + Arcane Trickster). Suggested by Crack Baby.

Fixed:

- Multiclass creation: a class with a Mage or Sorcerer part but no wizard kit no longer gets one extra wizard spell
  per level from another part's kit (the engine adds one for any kit kept in the creature): that kit now goes in
  LOCALS like the others.

- **Multiclass creation with lefreut's Enhanced UI (LeUI)**: with LeUI installed (BG2EE, BG1EE or SoD skin), the IEX
  Race & Class screen (multiclass component) uses LeUI's own look (its creation popup, list rows and button order
  option) instead of the game's screen. Mod class choices (`IEX_RaceClass_AddChoice`) show there too.
- **Damage dice advantage / disadvantage / reroll** (Windows + Linux): extended stats set with opcode 401.
  `IEX_WEAPON_DICE_ADVANTAGE` / `_DISADVANTAGE` (0..4) roll a creature's weapon damage dice again and keep the best /
  worst full roll; `IEX_DICE_REROLL_BELOW` rerolls weapon dice showing N or less once (Great Weapon Fighting).
  `IEX_SPELL_DICE_ADVANTAGE` / `_DISADVANTAGE` / `IEX_SPELL_DICE_REROLL_BELOW` do the same for the opcode 12 (Damage)
  and 17 (Heal) dice of the creature's spells. Luck is kept as the engine applies it. New Lua value point
  `effectDice(source, target, opcode, numDice, diceSize, roll)`: return a number to replace a spell's dice total
  (Maximize / Empower). All 0 by default: no rule changes. Requested by Endarire. See docs/DAMAGE_DICE.md.
- **Metamagic hooks** (Windows + Linux): `IEX_SPELL_PENETRATION` (Penetrating Spell: targets' magic resistance N
  points lower against the caster's spells), `IEX_DAMAGE_TYPE_SUBST` (Elemental Substitution: fire / cold /
  electricity / acid damage of the caster's spells becomes the chosen element), `IEX_IGNORE_SILENCE` (Silent Spell:
  the creature's own casts skip the silence test; scripts and `STATE_CHECK` still see it silenced),
  `IEX_IGNORE_SPELL_FAILURE` (Still Spell, dead magic still fails), `IEX_SPELL_RANGE_PERCENT` (Distant Spell: casting
  range N %), `IEX_SPELL_MIN_RANGE` (Reach Spell: touch spells reach N). Lua helpers
  `IEX_Spell_CastOnSecondTarget(caster, target, resref)` (Twin Spell), `IEX_Spell_SetRangeMultiplier(sprite, percent)`,
  `IEX_Spell_SetReach(sprite, range)`, `IEX_Projectile_SetLingering(projectile, rounds)` (Lingering Spell, from an
  opcode 408 projectile mutator: the area goes off again one round later), `IEX_ExtendedStatId(name)`. Requested by
  Endarire. See docs/METAMAGIC_HOOKS.md.
- **IEX_HASTE_LEVEL**: computed extended stat, 0 not hasted (movement-only haste alone counts as 0), 1 haste,
  2 improved haste. Counts opcode 16 and the spells listed in the new `IEXHASTE.2DA` (Spell Revisions' Haste /
  Improved Haste, Offensive Spin), which haste without opcode 16. Lua `IEX_Sprite_GetHasteLevel(sprite)`. Requested by
  Endarire. See docs/HASTE_LEVEL.md.
- **SPLPROT.2DA reads extended stats**: SPLPROT rows (opcodes 318 / 324 / 326...) can test X-STATS.2DA stats such as
  `IEX_HASTE_LEVEL`; the engine alone always read 0 for them.
- Compatibility patch for morpheus562's Skills and Abilities (Swiftblade haste bonuses on `IEX_HASTE_LEVEL` when IEX is
  installed: Spell Revisions' Haste and Offensive Spin count, movement-only haste does not):
  IEX-data/morpheus-compat/0004-swiftblade-iex-haste-level.patch (against S&A b50d88b), to send to morpheus562.
  Tested on a full S&A + Spell Revisions install with IEX (tools/hastetest/run_installed.sh, `HST_ONLY=swiftblade`).
- **Race & Class choices for mod classes** (Windows + Linux, multiclasses on): `IEX_RaceClass_AddChoice{key, base,
  name, desc, kits, allows, title, onConfirm, onCancel}` adds a row under a base class on IEX's Race & Class screen
  (game UI and Infinity UI++), alone or as a part of a game or IEX multiclass; `onConfirm` on Done, `onCancel` on Back
  or when Race & Class is opened again. Detect with `IEX_RaceClass_API >= 1`. Skills and Abilities' Favored Soul uses
  it with a small patch. Requested by morpheus562. See docs/MODDERS.md, "Race & Class choices".
- **Career rules** (Windows + Linux, multiclass layer on): `IEX_Career_Set(sprite, slot, {xp, thac0, attacks,
  symbol})` gives one career of one character its own XPLEVEL, THAC0, warrior attack (CLSWPBON) and HLA
  (LUABBR / LUNUMAB) rows, for a class built on an existing slot (Skills and Abilities' Warlock: Mage XP, Cleric
  THAC0, no warrior attacks; its Fighter partner keeps its own). Level-ups, creation, record screen and dual-class
  follow; saved with the creature (LOCALS). `IEX_Career_Get` / `IEX_Career_Clear`, detect with `IEX_Career_API`.
  `IEX_Sprite_GetExperience(sprite)` gives the record screen's experience text and table. Off unless a mod sets
  rules. Requested by morpheus562. See docs/MODDERS.md, "Career rules".
- **High-level abilities picked**: `IEX_Sprite_GetSelectedHLAs(sprite)` and the EEex field
  `sprite.m_lstSelectedLevelUpAbilities` (read-only). Requested by morpheus562.
- EEex names Skills and Abilities needed: `m_pEngineCreateChar.m_nGameSprite` (now the character being made, was nil),
  `m_nCurrentStep`, `m_nExtraSpells`, `m_nExtraSkillPoints`, `m_nCurrentSpellLevelChoice(Max)`,
  `m_nSelectedSpecialistSpells`; `sprite:getCasterLevelForSpell`, `CInfGame:SelectToolbar` (Windows too); embedded
  lists' `RemoveHead()` / `AddTail(object)`; `m_derivedStats.m_nProficiency<Weapon>` (BastardSword ... Club);
  `m_knownSpellsInnate` is now a one-entry array as under EEex (`:getReference(0)`).

Changed:

- **Cumulative Caster Level (op191) is now off by default**: stacking op191 bonuses changes a game rule, and IEX keeps
  the game rules unless an option is turned on (it was on since 0.4.3). Turn it on in the IEX options, Engine Fixes
  tab, or with Baldur.lua `SetPrivateProfileString('IEX','Cumulative Caster Level','1')`. See docs/CASTER_LEVEL.md.

Fixed:

- **IEX multiclasses got high level abilities from their first class only** (a Fighter/Sorcerer: 11 fighter picks
  from the fighter list, where the game's Fighter/Mage gets 18 from the fighter and mage lists). An IEX multiclass
  now gets them like the game's own multiclasses: the picks of every class (LUNUMAB.2DA; a class the game never
  multiclasses, such as sorcerer, monk, shaman or paladin, by the rule of the game's own rows), and one list made of
  every class's abilities (kits included), with the spell abilities offered once that class casts its top spell
  level. Mods that add abilities to a class's table add them to the IEX multiclasses too.
- **IEX multiclasses stopped at 983,333 XP per class** (2,950,000 in all, 1,475,000 per class for two classes), so
  they never reached high level abilities, even in Throne of Bhaal. XPCAP.2DA has no row for an IEX class and the
  engine read its default (2,950,000 in BG2EE and EET, 89,000 in BGEE) instead of the 8,000,000 of every class row.
  An IEX class now has the cap of its parts' rows (the same as the game's own multiclasses: 8,000,000 in all with
  ToB, so 2,666,666 per class for three classes), at most the campaign cap; a mod's XPCAP row for the class still
  wins. Reported on Discord by Crack Baby.
