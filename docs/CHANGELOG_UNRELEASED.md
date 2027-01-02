# Unreleased (for the next CHANGELOG entry)

Copy into IEX-data/public-docs/CHANGELOG.md at release time.

New:

- **Protagonist Death option** (Linux + Windows; IEX issue #7, suggested by Endarire). Options, Engine Fixes tab:
  Default (the rules of your install, unchanged), Never Ends (the protagonist's death or petrification no longer
  ends the game; raise or cure them to keep them) or Always Ends (the game ends, even in areas flagged "Player1
  death does not end the game"). Changes in game, no restart. The game still ends when the whole party is dead (Never
  Ends: dead or turned to stone) or a script ends it; as in the game, a flagged area prevents the whole-party game
  over too. Baldur.lua [IEX] 'Protagonist Death' (0 / 1 / 2), default 0.

- **Cast Warnings** (option, off by default; IEX issue #13, requested by Endarire). Options screen, tab "Feedback":
  when a creature on screen starts casting a wizard or priest spell, the combat log shows "Casting <spell>..." at
  the start of the casting animation, so the player has time to react. Innate abilities that carry the name of a
  wizard or priest spell (a dragon's or a mod's innate Fireball) are included; "Cast Warnings: All Innates" adds
  every innate ability. Done at run time, so it covers every mod's spells; spells that already show such a line
  (Tweaks Anthology's Explicit Cast Warnings, OlvynSpells) are not shown twice. Not covered: spells cast from items,
  ForceSpell / ReallyForceSpell (scripts, cutscenes). Baldur.lua [IEX] 'Cast Warnings', 'Cast Warnings All
  Innates'. For Lua mods: new hook point `castStart(sprite, spellResRef, casterType)`.
- **EEex_MatchObject and EEex_MatchObjectEx work** (Linux + Windows; IEX issue #4, reported by Endarire). Before,
  IEX only added their lines to ACTION.IDS / TRIGGER.IDS / OBJECT.IDS: the trigger was always false and the
  `EEex_MatchObject` object named nobody. Now `EEex_MatchObject("chunk")` and
  `EEex_MatchObjectEx("chunk", nth, range, flags)` (trigger 0x4110 and action 473) run the Lua chunk once per
  creature of the area with the global `EEex_MatchObject` set to it, and keep the nth nearest match (from 0; the
  farthest first with FARTHEST); the caller's `EEex_MatchObject` object then names it, in later script rounds too.
  Range 0 = the caller's visual range, -1 = the whole area; distances as the game's own range searches measure them.
  Line of sight is needed unless IGNORE_LOS; invisible creatures only with IGNORE_INVISIBLE / MATCH_INVISIBLE or
  when the caller sees invisible; dead ones only with MATCH_DEAD (corpses too, which lie in the area's back list). IEX installs `X-MATOBJ.IDS` (the 10 flags) and the
  `EEex_MatchObjectEx` IDS lines; Lua `EEex_MatchObjectFlags`. Behaviour observed on EEex 1.3.1 in game (black box)
  and from Bubb's public description; tried in game on BG2EE 2.7.3 (Linux and the Windows build under Wine): 28/28
  steps as EEex. Not checked against EEex: MATCH_NON_SPRITES, the backlist flags, IGNORE_LOS behind a wall.
- **`EEex_Opcode_Hook_OnAfterSwingCheckedOp248(sourceSprite, targetSprite, bBlocked)`** (Linux + Windows; IEX issue
  #4): IEX calls it once per melee blow that hits, after the damage and the opcode 248 on-hit effects, or with
  bBlocked = true when the target's opcode 120 stopped the blow. The damage is sent but not yet applied when it runs
  (the target's hit points are still the ones before the blow). Mods replace or chain it: StickLuaFunctions' melee
  attack listeners now run under IEX.

- **The last three EEex modules: Scale, Hotkey and Invisibility** (IEX issue #4, reported by Endarire). IEX now
  has all eight modules of EEex 1.3.1. A module is on when the Modules tab of the options screen (EEex.ini) turns
  it on, or when its line in `override/EEex_Modules.lua` says true: IEX installs that file (all off) when there is
  none and reads it at start, so mods that patch it work as under EEex (Infinity UI++ and Bubb's IUI turn Scale on,
  High Power turns Invisibility on).
  - **Scale**: a custom UI size. Tab "Module: Scale": "Custom UI Scale" and "UI Size (%)", 0 = the game's scaled UI
    (768 pixels high), 100 = one UI pixel per screen pixel. For UI mods: `B3Scale_SetPercentage(0..1)`,
    `B3Scale_SetWidth(uiWidth)`, `B3Scale_Reset()`, `B3Scale_GetInfo()`. Infinity UI++'s UI zoom setting now
    reaches the game. Also `EEex_Menu_ScaleX/Y/XY` and `EEex_Menu_UnscaleX/Y/XY`.
  - **Hotkey**: spell and portrait hotkeys with key sequences and Ctrl / Shift / Alt, one line each in
    `override/B3Hotkey.lua` (IEX installs one with commented examples): `B3Hotkey_Cast(keys, spell [, secondSpell])`,
    `B3Hotkey_SelectPortrait(keys, portrait [, keepSelection])`, `B3Hotkey_Run(keys, fn)`. Mods get
    `EEex_Keybinds_Cast`, `EEex_Keybinds_CastTwoStep` and `EEex_Keybinds_SelectPortrait`. EEex's own B3Hotkey.lua
    format was not looked at (clean room): an EEex-era file may call names IEX lacks, which go to missing_api.txt.
  - **Invisibility**: while a selected party member sees invisible creatures (opcode 193), invisible creatures can
    be picked with the cursor and show their selection circle and health bar. They are still not drawn, and AI and
    attack rules do not change. Lua `B3Invis_CanSelectedSeeInvis()`, `IEX_InvisTargetsInfo()`.
  Windows + Linux builds, tried in game on BG2EE 2.7.3 (Linux native and the Windows build under Wine, not yet on a
  Windows PC; tools/modulestest/run_ingame.sh). The Windows addresses of the new hooks come from ee-decomp-private
  and are checked when the game starts: a hook whose site does not match is skipped and logged in IEX.log.
  Hotkeys name the key's character on the keyboard layout (on AZERTY the key left of 2 is '&'), and a key the game
  already uses still does its own action too (Alt+J also opens the journal).

- **Quick slots readable from Lua** (Windows + Linux): `sprite.m_quickWeapons`, `sprite.m_quickSpells`,
  `sprite.m_quickItems` (arrays of `CButtonData`, as with EEex), e.g. `sprite.m_quickSpells:get(0).m_abilityId.m_res:get()`.
  Mods that take spells away and give them back (5E Spellcasting) can now remember and restore what each quick
  spell button held. Reported by Endarire.
- **Skills and Abilities: thief skills for Bards** (Windows + Linux, reported by Endarire): the engine patches the
  mod gets from EEex are now native. "Assign Skills to Bards" (#11 / #12): a Bard's level-up gives THIEFSKL
  points like a thief's (15 per level with the mod's BARD 20 15; before, the pool went negative from the second
  level-up) and keeps the points put into Pick Pockets (the engine reset them to SKILLBRD.2DA). The Thieving button
  of a bard opens locks and disarms traps when a mod asks for it through EEex_Actionbar_Hook_HasFullThieving
  (S&A M_MOTHI1.lua, Aura). Native points `saBardSkillPoints` (turned on when M_MOTHI9.lua is installed) and
  `fullThieving`. Needs the multiclass call sites (on by default). See docs/SA_SKILLS.md.
- Added: opcodes 406 (render as flying) and 407 (cast spell on removal), used by OlvynSpells. Reported by Endarire.
  406 (parameter 2 = 0): while active, the creature is drawn above the other creatures and is not hidden by walls,
  like a flying creature (pathing, selection and saves unchanged). 407: when the effect ends (duration, dispel,
  removal by opcode or script, death), the creature casts the effect's resource on itself at the effect's caster
  level, with no casting animation; saving, loading and area changes do not trigger it. Windows + Linux; nothing is
  hooked until a mod applies one of them. Lua `IEX_Op406Info()`, `IEX_Op407Info()`. See docs/OP406_407.md.
- Added: opcodes 404 (override button type) and 405 (override button index). Reported by Endarire. While the
  selected creature has the effect, its action bar shows the overridden buttons: 404 turns every button of kind
  parameter 1 into kind parameter 2; 405 sets button parameter 1 (0-11) to kind parameter 2 on the button
  configuration `special` (-1 = any class bar, never a charmed / summoned creature's bar). Works with the
  customizable bar and IEX multiclasses; the bar comes back when the effect ends. Windows + Linux; nothing runs
  until a mod applies one. See docs/OP404_405.md.
- **EEex 1.3.1 opcode changes** (Windows + Linux; each only acts when a mod sets the field it names, nothing changes
  otherwise): 146 / 148 special bit 0 with parameter 2 = 0 cast with SpellNoDec / SpellPointNoDec; 219 parameter 3
  replaces the +2 bonus; 280 parameter 1 forces the wild surge number and special ≠ 0 hides the surge text and
  visuals; 319 power 2 = "not usable by" / power 3 = "usable by" a SPLPROT.2DA row (parameter 2, value parameter 1);
  326 special bit 0 tests the caster instead of the target; 333 parameter 3 bit 0 rolls the save only once; saving
  throw bit 23 passes opcode 101; 248 / 249 special bit 0: the EFF still reaches a target whose opcode 120 stops the
  hit; 342 parameter 2 = 5 replaces the animation's combat_round_<parameter 1> with the BMP resource while active;
  the item description lists a 319 power 3 line under "Usable by". Lua
  `IEX_EeexOpcodeInfo()`; `EEex_GameObject_ApplyEffect` takes `effectAmount2` (parameter 3). See
  docs/EEEX_OPCODE_PARITY.md.
- `EEex_Sprite_IterateSelectedIDs(fn)` and `EEex_GameObject_IterateSelectedIDs(fn)`: fn(id) for each selected
  creature, a truthy return stops (Skills and Abilities Barbarian: the level-15 rage choice).
- **Career rules: `aprLevel`** (Windows + Linux): `IEX_Career_Set(sprite, slot, {aprLevel = 1})` makes that part
  count with a lower level for the weapon attack bonus (WSPATCK.2DA column), `IEX_Career_API` is 2. Skills and
  Abilities 7.2's Warlock pacts (tools/morpheus/0009-warlock-sa72-iex.patch; 0009-warlock-sa-344dbb7-iex.patch for
  the mod's main 344dbb7) install and play under IEX.
- **Mod scan rules 6** (tools/compat/scan_mods.py, docs/MOD_SCAN_RULES.md; for mod managers): `iex_api.json` lists
  `routed_labels` (the InfinityLoader.db labels IEX routes to native hook points) and the EEex names registered
  from C++ (EEex_DoFile). Hook requests in files that name a routed label are no longer hard usage; component
  verdicts resolve copy sources, INCLUDE paths, the tp2 prelude and needed components. Skills and Abilities'
  Lua-free components are no longer "unknown".
- **Use Any Item: NPC Gear** (Windows + Linux, off by default): Baldur.lua [IEX] 'Use Any Item NPC Gear' /
  `IEX_USE_ANY_ITEM_NPC_GEAR`. A character with opcode 302 (Use Any Item) may also equip the items ITEM_USE.2DA
  reserves to one companion (flags 2 / 6, and 5 / 7 in the backpack: Keldorn's armor and sword, Valygar's katana...).
  Suggested by Endarire. See docs/USE_ANY_ITEM.md.
- **Use Any Item: Item Type Filter** (Windows + Linux, off by default, for mods): Baldur.lua [IEX]
  'Use Any Item Type Filter' / `IEX_USE_ANY_ITEM_TYPE_FILTER`. Opcode 302 with parameter 1 = an ITM item type
  (2 = armor, 20 = long sword...) lets the creature use items of that type only; parameter 1 = 0 is unchanged.
  Suggested by Sopa_Nova. See docs/USE_ANY_ITEM.md.
- **WeiDU component "Companions' bound items can be removed and moved"** (not installed by default): Boo, Edwin's
  amulet, Nalia's ring, M'Khiin's gear... (ITEM_USE.2DA flags 1 / 3 / 4) can be taken out, moved and given to
  others; their ITM files become droppable. Suggested by Endarire.
- `IEX_Eng_CheckItemUsable(game, portrait, CItem*)` -> usable, feedback strref (the engine's inventory check).
- **Skills and Abilities: Cleave / Great Cleave native** (Windows + Linux): the feats no longer turn themselves off
  under IEX (needs the small mod patch tools/morpheus/0008-sa-cleave-iex.patch). New hook points `meleeWeaponDamage`,
  `damageApplyBefore`, `damageApplyAfter`; `IEX_Sprite_WeaponStrike`, `IEX_Sprite_WeaponImmune`,
  `EEex.IsImmuneToWeapon`; Lua `CMessageAddEffect` messages reach the engine. See docs/SA_FEATS.md.
- **Skills and Abilities: enemy Power Attack / Rapid Shot** (Windows + Linux): `EEex.CanAttackWithLeftHand` and
  `EEex.GetWeaponHitChance` (native: Swing's off-hand rule; Hit's to-hit chance per d20 face, no roll, no side
  effect) fix the Lua error `MOF_EnemyModes.lua:161` when S&A enemies fight. `IEX_Sprite_WeaponStrike` gets an
  optional off-hand argument. See docs/SA_FEATS.md.
- **Extra Spell Levels** (Windows + Linux, off by default): Baldur.lua [IEX] 'Extra Spell Levels' /
  `IEX_EXTRA_SPELL_LEVELS`. Wizard levels 10+ and priest levels 8+, kept by IEX per creature and in saves (CRE
  records past the engine's arrays). IEX adds no spells: the levels are there for mods. The books show them and can
  memorize / unmemorize; rest re-arms them; their spells are cast from the action bar like the others (sorcerer /
  shaman rule kept). Slots come from the MXSPL* column named after the level (`10` in MXSPLWIZ, `8` in MXSPLPRS...);
  IEXSPLVL.2DA (`MAX_PRIEST` / `MAX_MAGE`) sets the highest level shown. Once a save uses them, avoid going back
  (option off, IEX removed). Idea from twicetested.444. See docs/SPELL_LEVELS.md.
- **Extra spell levels with LeUI and Infinity UI++**: LeUI's side page button goes on to wizard 10 / priest 8;
  Infinity UI++ keeps its own book (its < > go past 9 / 7, its Memorized pane gets rows for the extra levels, memorize
  / unmemorize from its lists; no IEX arrows over its portraits).
- **Spell Book Arrows** (option, off by default): the spell book's level tabs give way to a centered
  "Spell level X" label between left / right arrows, so a book can show any number of levels.
- **WeiDU group "HLA spells: level and slots"** (not installed by default = as the game): HLA spells picked at level
  up go to wizard level 10 / priest level 8. 1a: the slots continue the class tables (MXSPLWIZ / MXSPLSRC / MXSPLDD
  column 10, MXSPLPRS / MXSPLDRU / MXSPLSHM column 8, written by the installer); 1b: one slot per HLA spell picked;
  1c: a new repeatable HLA "Epic Spell Slot" (up to 5 picks, full casters and their multiclasses) gives one slot of
  wizard 10 / priest 8 per pick, on top of the class tables' own slots there (idea: twicetested.444). HLA spells picked before the install stay on 9 / 7.
- **Opcodes 42 / 62 on levels 10+ / 8+** (with Extra Spell Levels): the engine's rules carried on; bit 9 of
  parameter 2 = level 10, `0x80000200` = wizard level 10 alone (`0x200` alone already means "double one level").
- **Learning spells of level 10+ / 8+** (with Extra Spell Levels): opcode 147 (scrolls), `AddSpecialAbility` and
  WeiDU `ADD_KNOWN_SPELL` put a wizard SPL of level 10+ / priest SPL of level 8+ on its own level (before: written
  past the engine's lists). Past the IEXSPLVL.2DA maximum: refused.
- **HLA spells on their own level**: the install also writes level 10 (wizard) / 8 (priest) in the HLA spells' SPL
  header, so they are real spells of that level.
- **Spell slot progression** (new install component, not installed by default): full casters' slot tables (wizard,
  sorcerer, dragon disciple, cleric, druid, shaman) go on past wizard 9 / priest 7, each new level following the
  table's own pace; choose the table maximum, 10, 12, 15, 20 or type a level. Turns Extra Spell Levels on. WeiDU
  helper `IEX_EXTEND_SPELL_TABLE` for mods.
- **Class spells of levels 10+ / 8+** (with Extra Spell Levels): priests learn their extra-level class spells on their
  own; sorcerers / shamans pick them at level up from SPLSRCKN / SPLSHMKN columns 10+ / 8+, capped to the spells that
  exist (none: no pick screen). Lists: `SPWI10nn` / `SPPR8nn` files or IEXSPLST.2DA rows. Stock UI, LeUI, UI++.
- **Spell level protections and levels 10+** (with Extra Spell Levels): a spell of SPL level 10+ is stopped by the
  protections of its own level: op102 / op199 parameter 1, op200 / op201 / op259 parameter 2 = 10 or more (the engine
  ignored those); turning, deflection and trap use up that many levels. Protections of levels 1-9 let it through.
- **Spell numbers for levels 10+** (with Extra Spell Levels): SPWI / SPPR spells of level 10+ get numbers of their
  own (SPWI1001 = 21001, SPPR1203 = 11203) for SPELL.IDS, `Spell()`, `HaveSpell()` and the cast triggers.
- **Remove XP Cap** (Windows + Linux, off by default): option on the Engine Fixes tab (Baldur.lua [IEX]
  'Remove XP Cap', `IEX_REMOVE_XP_CAP`). On: no class has an experience cap, multiclasses included, as with Tweaks
  Anthology's "Remove XP cap", without rewriting any table. Levels still stop at XPLEVEL.2DA's last level (40)
  unless a mod extends it. Requested by John after Crack Baby's question. See docs/XP_CAP.md.
- **Customizable action bar** (option, off by default; Options > Multiclasses): Shift + right click on one of the
  six buttons after Talk puts the next button of that character's own set there (Stealth, Thieving, Turn Undead,
  quick weapons, quick spells...), Ctrl + right click the previous one (the set loops); Shift + right click on Talk
  restores the default. Kept per character in the save.
  Any class (the vanilla Cleric/Thief can put Thieving back on its bar). See docs/ACTIONBAR.md. Asked by Crack Baby.
- **Skills and Abilities 3.5 Edition feats (#600)** (Windows + Linux): the feat system installs and runs under IEX
  with `tools/morpheus/0006-sa-feats-iex.patch`. Point Blank Shot, Empower Spell, Hamstring, Lingering Song, the
  level-up feat picker and Epic abilities run on native points (`pointBlankDefender`, `rangedMeleePenalty`,
  `backstabMultiplied`, `tickEffectAdd`, `effectDice`). New `EEex_DoFile`, `IEX_CreateChar_CompleteHLA`,
  `IEX_EffectDice_Effect`, and the level-up / HLA picker fields of `CScreenCharacter` / `CScreenCreateChar`.
  Cleave / Great Cleave stay off (no native version yet). See docs/SA_FEATS.md.
- **Skills and Abilities Warlock (#491)** (Windows + Linux): the Warlock installs and runs under IEX with
  `tools/morpheus/0007-warlock-iex-career.patch` (S&A main, after 0005 and 0006): MAGE experience and the pact kit's
  attack rate through career rules (`IEX_Career_Set`), Warlock pairs and pacts on the IEX Race & Class screen, level-up,
  Epic (HLA) feats, dual-class both ways and saves. New: the game's rule tables `CInfGame.m_ruleTables` (PROFS,
  ABDCSCRQ, ABDCDSRQ, HPCLASS, DUALCLAS, LUABBR, LUNUMAB), `C2DArray` lookups and `CString:SetFromChars`
  (`IEX_CStringAssign`), which the mod reads and lends cells of.
- **Kits for the game's own multiclasses** (multiclass component): Fighter/Mage, Mage/Thief and the 8 others now get
  one kit per class on the IEX Race & Class screen, as the IEX classes do, and stay the game's class (scripts and NPCs
  still see a Fighter/Mage). Each class's kit gives its abilities, item limits and record screen line. Reported by
  Crack Baby.
- **Mods' multiclass kits in 3-class combos**: a kit a mod gives one of the game's multiclasses (Artisan's Arcane
  Trickster for Mage/Thief) can be taken by any IEX class holding those classes, with a normal kit for the third
  (Druid/Mage/Thief: Shapeshifter + Arcane Trickster). Suggested by Crack Baby.
- **Unlimited Summons** and **Unlimited Celestial Summons** (Windows + Linux, both off by default): two new options
  in the Engine Fixes tab. Unlimited Summons: party summons (op67 / op127 / op331: Animate Dead, Monster Summoning,
  Conjure Elemental...) are no longer stopped at the SUMMLIMT.2DA NORMAL limit (5 in the game, "You cannot summon
  any more creatures."). Unlimited Celestial Summons: more than one deva / planetar at a time (CELESTIAL row).
  Enemies were never limited. Baldur.lua `SetPrivateProfileString('IEX','Unlimited Summons','1')` /
  `SetPrivateProfileString('IEX','Unlimited Celestial Summons','1')`, or `IEX_UNLIMITED_SUMMONS=1` /
  `IEX_UNLIMITED_CELESTIAL_SUMMONS=1`; `IEX_Features.unlimitedSummons` / `.unlimitedCelestialSummons`,
  `IEX_SummonLimit()`. Requested on Discord. See docs/research/summon_limit.md.
- **Spell book page arrows** (prototype, off by default, Baldur.lua `[IEX] 'Spell Book Arrows'`): `<` `>` beside the
  level tabs of the wizard and priest books, groundwork for extra spell levels. docs/SPELL_PAGES.md

Fixed:

- **Extra spell levels: spells of wizard 10+ / priest 8+ could not be cast from Bubb's Spell Menu** (IEX issue #5,
  reported by twicetested.444). Bubb's Spell Menu (and IEX's own EEex keybinds) read the spell list through the Lua
  method `sprite:GetQuickButtons()`, which listed the engine's levels only. It now lists the stored levels too, as the
  action bar does, for prepared casters and sorcerers / shamans. The spell book no longer lets a sorcerer or a shaman
  "prepare" spells on the extra levels: they get one copy per known spell at rest, as on the engine's levels.

- **Cutscenes no longer break with SadoEE's big party (#40) on native Linux** (black screen at a new EET game,
  Gorion's scene skipped, game stuck; Candlekeep-releases #12, reported by An Open Heresy). The scripts #40 extends
  name Player7 to Player32; its engine patch is Windows only, and the Linux engine read those names as the creature
  running the script, which then repeated every member's orders. They now name nobody, like an empty party slot.
  Existing installs are fixed without reinstalling SadoEE. Parties of 7+ still need the Windows game. For mods:
  `EEex_Object_Hook_OnEvaluatingUnknown`, `CAIObjectType.NOONE` and `CAIObjectType:Set` now exist.
- **IEX multiclasses could not equip most weapons with The Artisan's Kitpack** (Fighter/Paladin with Dreadnought and
  Inquisitor, and any other IEX class): the Kitpack lists the classes that may use each weapon type, and an IEX class
  was on no list, so only weapons with a proficiency star could be equipped. IEX now looks up the classes it is made
  of. Works for any mod that lists classes this way (opcode 326). Reported by An Open Heresy.
- **Clubs, darts and the Mystic Fire item tweak of The Artisan's Kitpack work with IEX** (any character, IEX class or
  not): the installer gave IEX's 36 stats the STATS.IDS ids from 203, and the Kitpack, which only takes ids up to 255,
  ran out and put five of its stats on the same wrong id. IEX's stats now start at 1100. Only for new installs: an
  existing one needs IEX and every mod installed after it to be reinstalled.
- **Crash on Level Up with Enable Multiclasses off** and a character of an IEX class in the party. Off now only means
  that no new character gets an IEX class; existing ones keep working. The option is shown once (Multiclasses tab).

- **Resting no longer freezes with 256 or more memorized innate abilities** (Windows + Linux; IEX issue #14, reported
  by Endarire). With "Heal party on rest" on, or with the heal party button, the engine went through the caster's
  innates with a counter that wrapped back to 0 after 255 (every memorized copy counts): the game hung. New engine fix
  `innateHealLoop`, on by default (Engine Fixes tab; Baldur.lua `SetPrivateProfileString('IEX','Engine Fix
  innateHealLoop','0')` turns it off). The same counters for the wizard and priest spells of each level are fixed too.
- **Resting no longer crashes when a party member knows a spell with no usable ability** (Windows + Linux; SadoEE
  issue #43). The engine's rest heal read the ability of such a spell (for example an old innate whose only ability
  starts at a higher level) and crashed on every rest. New engine fix `partyHealNullEffect`, on by default (Engine
  Fixes tab, "Rest Heal Crash"; Baldur.lua `SetPrivateProfileString('IEX','Engine Fix partyHealNullEffect','0')`
  turns it off): the spell is skipped and the rest heals normally.
- **The Attack Info module shows the game's real chance to hit** (Windows + Linux; IEX issue #11, reported by
  yoshi). The popup only took the base THAC0 and the weapon's own bonus: an archer with THAC0 4 on the record screen
  showed 60% against AC 5 instead of 95%. It now asks the same native calculation as `EEex.GetWeaponHitChance`, which
  counts the d20 faces that hit with every term the engine's attack roll uses: launcher and ammo bonuses,
  proficiency, STR / DEX, melee / missile bonuses, fighting style and two-weapon penalties, racial and kit bonuses,
  THAC0 effects, luck, the AC modifier for the damage type, invisibility, range, hated race, attack of opportunity,
  creature-type bonuses and protections, critical hit / miss ranges. The off-hand column appears only when the
  creature really makes an off-hand attack (no more off-hand chance for a shield-less single weapon or a weapon the
  game ignores in the off hand), the reversed popup (the creature against the party) shows its off hand too, and a
  weapon the target is immune to shows "Immune". Host test `module_attack_info`.
- **OlvynSpells' spells show up for IEX multiclasses and free dual classes** (Windows + Linux, Lua only; IEX issue
  #12, reported by Cassius Jonus). With OlvynSpells, a Mage/Ranger, Mage/Monk or any class with a sorcerer part saw
  none of Olvyn's spells on the spell screens (creation, level up) and could not write their scrolls. Olvyn's
  ClassSpellTool lists the game's classes only (CLASS.IDS) for each spell. IEX now adds to each list every IEX class
  of the game that has a part in it (Mage/Ranger: wizard and ranger spells; Fighter/Sorcerer: what a sorcerer gets),
  and, on the free dual-class spell panel, the creature's class when the class picked has a part in it (ranger into
  mage, thief into druid, monk into shaman...). Covers every mod that ships a copy of the tool (they share
  M_MEEXSP.LUA: Morpheus562's Kitpack, Skills and Abilities, Tactics Remix...). The mods' files and the game's own
  classes are unchanged. docs/CLASS_SPELL_TOOL.md
- **Free Dual Class: the game's six dual-class sources now reach each other too** (Windows + Linux, Lua only; found
  while testing IEX issue #12). A ranger could dual-class only into cleric (the game's pair) and the five classes the
  game never offers: ranger -> mage, thief or druid, druid -> mage or thief, mage -> druid or ranger and the other
  pairs of fighter, cleric, mage, thief, druid and ranger without a game multiclass were missing, though their IEX
  class exists. Option off by default, as before.

- **Dialogues that test the protagonist's class no longer stop an IEX multiclass** (Windows + Linux; IEX issue #10,
  reported by twicetested). Gaelan Bayle's "Very well, I'll be back with the money" ended in "No valid replies or
  links" for an IEX Fighter/Sorcerer and chapter 2 never started: the state only lists the game's own classes. When
  no reply of a dialogue state is valid, IEX now tests the IEX class by its parts there (a Fighter/Sorcerer counts as
  FIGHTER, MAGE or FIGHTER_MAGE) and the engine picks among the matching replies as usual (of several text-less
  replies it keeps the last: Gaelan gives a Fighter/Sorcerer his MAGE line). Every dialogue of the game and of mods is
  covered; states with a valid reply and the game's own classes are unchanged. Twicetested's `gaelan_fix.d` is no
  longer needed. docs/MULTICLASS.md
- **Native Linux: `iex-launch.sh` starts the game from any IEX folder and from paths with spaces** (IEX-releases #6,
  reported by MajesticSloth, Bazzite, Steam). Run from `IEX/bin/linux64/` it looked for the game next to itself; it
  now finds `BaldursGateII` in its own folder or a folder above. In a path with spaces (Steam's
  `Baldur's Gate II Enhanced Edition`) the loader split `LD_PRELOAD` and libiex.so never loaded; the script now
  preloads it through a link in `~/.cache/IEX/` (or `/tmp`). It also works as a Steam launch option:
  `"/path/to/game/iex-launch.sh" %command%`.
- **Native Linux: IEX finds its files whatever their case** (case-sensitive btrfs / ext4): the `IEX/` folder and its
  `engine/` descriptions and Lua files, and `override/IEXHASTE.2DA`, `STATS.IDS`, `X-STATS.2DA`,
  `EEex_Modules.lua`, `M_BGREDX.lua`, `EEex.ini`, `InfinityLoader.ini`, in any case, as the game itself does.
  Override tables are read from the game folder, no longer from the working directory.
- **Native Linux: when IEX stays inactive it says so on the terminal**, with the game's build id (`[IEX] ... IEX
  stays inactive`), and prints `[IEX] <version> active` when it starts. Before, the only sign was in `IEX.log`
  while every EEex mod failed on `EEex_*` nil values.

- **Class abilities of a multiclass part kit past KITLIST row 256** (Windows + Linux): with many kit mods
  installed, a kit of a Fighter/Mage, Fighter/Sorcerer... part kept in LOCALS (IEXMCKIT2 / IEXMCKIT3, every kit but
  the wizard part's) whose KITLIST row is above 256 gave that part no class abilities from its CLAB at creation and
  level-up: the multiclass hook handed it to the engine after the Unlimited Kits redirect had already looked at the
  creature's other kit. It now gets the same IEX CLAB table as a single-class kit on that row. docs/KIT_LIMIT.md

- **Extended stats without an X-STATS.2DA row** (Windows + Linux): every STATS.IDS id from 203 on is now an
  extended stat (opcode 401, EEex_GetActorStat, CheckStat), with or without an X-STATS.2DA row; without one it has no
  bounds and starts at 0. OlvynSpells only appends STATS.IDS (ME_SPIRIT_OF_POWER 691 and 80 others), so its stats
  stayed at 0 under IEX and Spirit of Power's avatar never came. Reported by Endarire.

- **LuaJIT `bit` library always available** (Windows + Linux): mods written for EEex's LuaJIT call `bit.band`,
  `bit.bor`... and some end up installed with those calls under IEX (Olvyn's shared M__MEFUN.LUA in OlvynSpells,
  High Power, Better HoF: Spirit of Power's avatar failed with "attempt to index global 'bit'"). IEX now opens `bit`
  (tobit, bnot, band, bor, bxor, lshift, rshift, arshift, rol, ror, bswap, tohex) whenever no `bit` exists, with
  LuaJIT's signed 32-bit results and rounding; before, only with LuaPatchMode=EXTERNAL. Lua 5.2's `bit32` is
  unchanged. Reported by Endarire.

- **Mod scan (`iex_api.json`, rules_version 7): fewer false "unsupported" verdicts.** Raw engine memory,
  `EEex_Label` and code protection are provided by IEX and no longer count as hard usage (reported apart); legacy
  32-bit EEex assembly files (OlvynSpells' `EEex_Pro.lua`, never loaded on the x64 games) are not scanned; EEex names
  that EEex itself does not define (legacy v0.x API) are not reported as missing in IEX (new `eeex_own_names`).
  OlvynSpells' Metamagic, Chain Lightning, Delayed Blast Fireball and Bless components are no longer flagged.
  Reported by twicetested. Details: docs/MOD_SCAN_RULES.md.

- **Attack Info and Effect Menu popups in the top left corner** (Windows + Linux, IEX issue #3, reported by
  Summer201D): they now open beside the cursor and stay on screen (they flip to the other side of the cursor near an
  edge). The cursor was read with Infinity_GetMousePosition, which the engine gives relative to the menu on top of
  the stack; it is now read from the engine's own pointer (EEex_Menu_GetMousePos). Same fix for
  EEex_Menu_IsCursorWithinRect / EEex_Menu_IsCursorWithin (the Effect Menu stays open while the cursor is over it;
  mods that test the cursor against a screen rect get the right answer).
- **Options kept after a restart** (Windows + Linux, GitHub issue #2, reported by Summer201D): the options saved in
  Baldur.lua were read before the game could read Baldur.lua, so after a restart the options screen showed the
  defaults (Allied Pass-Through, Show FPS, FPS Limit...) and options run in Lua lost their value (Attack Info "Open
  With Attack Cursor", font sizes, key bindings of the modules, Timer and Effect Menu options). Every option saved in
  Baldur.lua, IEX's and mods' (EEex_Options_Register), now gets its saved value once the game has started.
- **Windows: crash when a save is loaded** (seen under Wine, `Access violation at game+0x3ff7d0`, about 7 loads in
  8, IEX alone): `IEX_MenuLoadFile` adds menus while menus are open, and the engine sorts its menu array again, so the
  open menus' entries pointed at other menus (one became the loot panel `WORLD_CONTAINER`, drawn with no container
  open). The open, background and overlay menus are now found again by name after each menu file load.
- **Quick spells chosen from Bubb's Spell Menu** (Windows + Linux): the slot stayed empty. The engine's tolua
  registration replaced the global `CInfButtonArray` table, so `EEex_CInfButtonArray.SetQuickSlot` failed; IEX's
  static engine functions are now put back after it (`IEX_RestoreMethodTables`). Reported by twicetested.444.
- **Mods' action bar buttons for multiclasses** (Windows + Linux): kit buttons that mods add through EEex action bar
  listeners (Shadow Magic's Hide / Move Silently for Shadow Adept and Shadow Disciple, Artisan's Kitpack, Tactics
  Remix) now show on IEX classes and on a multiclass part whose kit is kept by IEX (each part's bar and kit are shown
  to the mods' listeners). See docs/ACTIONBAR.md. Reported by twicetested.444.
- **Extended stats (opcode 401) in script and dialogue checks**: `CheckStat`, `CheckStatGT` and `CheckStatLT` read 0
  for every X-STATS.2DA stat under IEX (EEex patches the engine's stat read, IEX only did it for SPLPROT.2DA rows), so
  any mod checking such a stat in a dialogue or script failed, whatever the class: Shadow Magic's
  `IS_SHADOW_ADEPT` (Kryn Darkflame's shop) is the reported case. IEX now hooks the engine's stat read itself
  (`CDerivedStats::GetAtOffset`, ids past 202), so every engine path sees extended stats: script and dialogue
  triggers, TOKENTXT.2DA tokens, SPLPROT.2DA rows (opcodes 318 / 324 / 326), `IEX_GetStat`. Reported by
  twicetested.444 and Crack Baby.
- **Engine userdata in EEex calls** (IEX issue #1, reported by Summer201D): `EEex_UDToPtr` / `EEex_PtrToUD` /
  `EEex_UDEqual` gave 0 for the engine's own Lua objects (`createCharScreen`, `worldScreen`, `storeScreen`...), so
  SadoEE's Faceless and respec did nothing ("EEex_Read: null address (0x770)"). Their address is now read like under
  EEex, they can be passed to every IEX function taking an engine object, and their fields read / write through the
  IEX class description (`createCharScreen.m_nGameSprite`...).
- **missing_api.txt no longer lists SadoEE's asm calls**: `EEex_JITNear` / `EEex_HookIntegrityWatchdog_*` read by
  SadoEE (and PartyStash) files are noted in IEX.log only: IEX replaces those engine patches with its native hook
  points (SadoEE bridge), so they are not missing for it. Other mods' uses are still listed. Names EEex does not define
  either (SadoEE's guarded `EEex_ReadS16`) read nil as before and are no longer listed (IEX.log only).
- **Engine fields SadoEE reads**: fields SadoEE reads that IEX did not describe are added (Faceless, rest camp): `m_lstGlobalCreatures` and
  `m_cWorldMap` on the game (`CInfGame`), the world map classes (`CWorldMap`, `CWorldMapHeader`, `CWorldMapData`,
  `CWorldMapArea`, with their `.sizeof`), and area statics (`CGameStatic` with `m_header`, `CAreaFileStaticObject`);
  `EEex_GameObject_CastUserType` now gives a `CGameStatic` for static objects. Offsets from the official 2.7.3 debug
  symbols (Linux layout rebuilt from them: `CGameStatic` differs between Windows and Linux).
- **Multiclass kits the engine tests by itself** (one kit per class part): a Wild Mage part of a multiclass kept its
  random caster level and wild surges only with the default item rule; with the option "Multiclass Item Usability"
  (usable if one part can) it lost both, since that option also erased the Wild Mage bit of the kit mask. The option
  now only changes item checks. A Shadowdancer kit on another class part than the one stored in the creature now
  lets the character hide while seen, and each part's kit now gives its own backstab multiplier, sneak attack dice and
  crippling strike (an Assassin part's better backstab, a Shadowdancer part's slower one). Reported by Crack Baby.
- **High level abilities of a kit in a game multiclass** (Mage/Thief, Fighter/Thief, Fighter/Mage/Thief... with one
  kit per class part): a Shadowdancer thief part got the plain thief's traps instead of Shadow Twin, Shadow Maze and
  Shadow Form, since the game reads the multiclass's own list (LUMT0...) whatever the kits. A part whose kit has a list
  of its own now swaps the class's rows for the kit's (Shadowdancer, Swashbuckler, a mod's kit). IEX multiclasses
  (Cleric/Mage/Thief...) already read each part's kit list. Reported by Crack Baby.
- **IEX multiclass action bar**: classes with more class buttons than slots (Cleric/Mage/Thief, Thief/Bard,
  Paladin/Thief... 26 classes) no longer lose one: Stealth was missing on the Cleric/Mage/Thief bar. As on the vanilla
  Cleric/Thief bar, Thieving gives way and goes to quick item slot 3. Reported by Crack Baby.
- **A specialist mage with a Shadowdancer, Dwarven Defender, Dragon Disciple, Dark Moon, Sun Soul, cleric of Tyr or
  cleric of Tempus kit in another class** (IEX classes and the game's multiclasses with one kit per class, e.g. a gnome
  Cleric/Mage/Thief): character creation stuck on Memorize Mage Spells (Done greyed even with the school's spells
  memorized). Those kits mark the creature "true class" (KITLIST UNUSABLE 0x4000), which turned the school off for the
  spell lists while the game still asked for a school spell. The combined kit mask drops that bit when a wizard school
  is in it.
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

### Fixed (IEX #15, reported by Endarire)
- `EEex_GameObject_ApplyEffect` now writes every documented field: `m_casterLevel`, `m_minLevel`, `m_maxLevel`,
  `m_effectAmount3` to `m_effectAmount5`, `m_sourceFlags`, `m_res2`, `m_res3`, `m_scriptName`, `effectList`,
  `immediateResolve` (they were ignored).
- `EEex_Sprite_GetAllOfTypeInRange` leaves the creature itself out; line of sight is off for `0` (and `false`).
- `EEex_Area_GetAllOfTypeInRange` checks line of sight by default (engine's default visible terrain table, or a
  16-entry terrain table passed as a Lua array); `0` / `false` turn it off.
- `EEex_Sprite_GetCastTimerPercentage` answers 0 to 1, (counter + 1) / 100, as EEex.
- `EEex_Resource_Demand(resref, "STO")` points at the store header fields, not at the file signature.
- 2DA row iterators (`EEex_Resource_Get2DARowColumnsIterator`, `...ByLabelIterator`, `Get2DARowValuesIterator`,
  `Get2DARowTableIterator` and the array methods) read their first argument as EEex 1.3.1 does, not as a start
  row: for the column iterators, the position of the row label among the returned values (nil = no label); for the
  values / table iterators, include the row label first. All of them walk every row.
- Line of sight with no terrain table: the engine's default visible terrain table (16 bytes, the same on Linux and
  Windows 2.7.3).

### Added
- `EEex_Area_ForAllOfTypeInRange`, `EEex_Area_ForAllOfTypeStringInRange`, `EEex_Area_CountAllOfTypeInRange`,
  `EEex_Area_CountAllOfTypeStringInRange` (OlvynSpells, NWN in BG2).
- `EEex_Sprite_GetModalTimerPercentage`, `EEex_Sprite_GetContingencyTimer`,
  `EEex_Sprite_GetContingencyTimerPercentage` (answers checked against EEex 1.3.1 in game).
