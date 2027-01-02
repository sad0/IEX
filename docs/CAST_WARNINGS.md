# Cast Warnings

IEX issue #13, requested by Endarire. Option, **off by default** (IEX does not change the game unless asked).

When a creature on screen starts casting, the combat log gets a line of that creature: `Casting Fireball...`. It
shows at the first tick of the cast, at the same moment as the casting glow and the spell's casting features, so the
player has the casting time to react (interrupt, dispel, move away).

## Options (tab "Feedback")

| Option | Baldur.lua [IEX] | Default | What |
|---|---|---|---|
| Cast Warnings | `Cast Warnings` | 0 | wizard and priest spells, plus innate abilities that carry the name of a wizard or priest spell |
| Cast Warnings: All Innates | `Cast Warnings All Innates` | 0 | every innate ability (kit and racial abilities, breath weapons...) |

Both apply at once. While Cast Warnings is off, nothing runs per cast.

## Rules

- SPL type 1 (wizard) and 2 (priest): always. Type 4 (innate): when its name (SPL 0x08, else 0x0c) is the name of a
  spell in SPWI101-SPWI999 or SPPR101-SPPR799 (mods' spells in those slots included), or with All Innates. Types 0
  and 3 (special, psionic: traps, cutscene and internal spells such as "just 10 damage"): never.
- The caster is in the area on screen and not invisible (STATE_INVISIBLE, STATE_IMPROVED_INVISIBILITY, script
  invisibility). The fog of war is not checked.
- A spell with a display-string effect (opcode 139) among its casting features already writes its own line (Tweaks
  Anthology "Explicit Cast Warnings" writes `Casting <name>...` that way; OlvynSpells too): IEX skips it.
- Spell data is read once per game session (GameStateDestroyed clears it).

## Engine side

Hook point `castStart(sprite, spellResRef, casterType)` (src/core/casting.cpp, listener). It fires from the
existing start-of-cast call sites of CGameSprite::Spell and CGameSprite::SpellPoint (`IEX_Site_CastStartSpell`,
`IEX_Site_CastStartSpellPoint` in both engine descriptions: the caster level query with wildSurge = 1, made once per
cast, right before CGameSprite::ApplyCastingEffect). No new
engine site: the same sites as the arcane / divine combo (docs/CASTER_LEVEL_SCHOOLS.md).

Not covered: CGameAIBase::ForceSpell / ForceSpellPoint (ForceSpell, ReallyForceSpell... from scripts and cutscenes)
and spells cast from items (UseItem): they have their own start-of-cast code with no IEX site yet.

## Tests

- Host: `tools/castwarn/test_castwarn.lua` (`ctest -R cast_warnings`).
