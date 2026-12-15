# EEex opcode parity (EEex 1.3.1)

Clean room: built from the public prose description of EEex 1.3.1's changes and from our own ee-decomp; no EEex
code was read. Every change below only acts when a mod sets the field value it names, so unmodded games are
unchanged. Lua counters for tests: `IEX_EeexOpcodeInfo()`.

| Element | State | Notes |
|---|---|---|
| 400 Set temporary AI script | present | src/core/opcodes.cpp |
| 401 Set extended stat | present | |
| 402 Invoke Lua | present | |
| 403 Screen effects | present | |
| 404 Override button type | **added** | Lua, docs/OP404_405.md |
| 405 Override button index | **added** | Lua, docs/OP404_405.md |
| 406 Render as flying | present | docs/OP406_407.md |
| 407 Cast spell on removal | present | docs/OP406_407.md |
| 408 Projectile mutator | present | src/core/projectile_mutators.cpp |
| 409 Enable action listener | present | lua/EEex_Listeners.lua, `listener(sprite, action, op409)` |
| 146 special bit 0, parameter 2 = 0 → SpellNoDec | **added** | the queued ForceSpell becomes SpellNoDec. SpellNoDec casts at the creature's own level (parameter 1 unused). Multiplayer messages are not rewritten. |
| 148 special bit 0, parameter 2 = 0 → SpellPointNoDec | **added** | same, ForceSpellPoint → SpellPointNoDec |
| 214 parameter 2 = 3 → Lua function | present | src/core/op214_lua.cpp, docs/OP214_LUA.md |
| 219 parameter 3 replaces the bonus 2 | **added** | the protection list entry the effect adds gets parameter 3 |
| 248 / 249 special bit 0 → the EFF bypasses opcode 120 | **added** | when the target's opcode 120 stops the hit (no damage, "weapon ineffective"), the EFF of each such 248 (melee) / 249 (ranged) effect of the attacker still reaches the target, as a copy sent like the engine's on-hit effects. Ranged: sent at the moment of the shot, not when the missile lands. The 248 fist-only flag (parameter 2 bit 2) is kept. |
| 280 parameter 1 forces the surge number | **added** | the WILDMAG roll gives parameter 1 (max 127) for every wild surge while active |
| 280 special ≠ 0 hides the surge text and visuals | **added** | no surge feedback line, no SPFLESHS, no random opcode 215 visual |
| 319 power 2 / 3 (SPLPROT usability) | **added** | power 2 = not usable by (SPLPROT), power 3 = usable by (SPLPROT); parameter 1 = value, parameter 2 = SPLPROT.2DA row. In the item description, a power 3 line (special = strref) is listed under "Usable by", as power 1. Before, powers 2 / 3 meant "not usable by"; mods setting them by mistake change behaviour (same as EEex). |
| 326 special bit 0 swaps source and target for SPLPROT | **added** | the caster is tested as the target; no caster creature → nothing is cast |
| 333 parameter 3 bit 0 → one save | **added** | only the first hit rolls the save, later hits skip it |
| 342 parameter 2 = 5 → combat round BMP | **added** | while active, combat_round_<parameter 1> (0-4) of the creature's animation reads the BMP `resource`. The animation itself is never changed: the bitmap's resource is swapped for each attack frame read of CGameSprite::Swing only, so nothing needs restoring after removal, an animation rebuild, saving or loading. Not applied to SwingOnce (attack without a target). |
| Saving throw bit 23 bypasses opcode 101 | **added** | the opcode 101 check passes such an effect |

Hooks (both builds, addresses in engine/*.iexd, `IEX.eeex.*` and call sites): 146 / 148 / 219 / 248 / 249 / 326 /
333 / 342 wrap the effect class's ApplyEffect slot (hooked by the first effect of that opcode); 319 at the
CheckUsability and CItem::GetUsabilityText call sites; bit 23 at the opcode 101 check; 280 at the WildSpell call
sites, the surge feedback and the SPFLESHS load; 248 / 249 at the CImmunitiesWeapon::OnList calls of
CGameSprite::Swing; 342 at Swing's attack frame read (native_stick.cpp).

Tests: tools/op406test `OPT_CASES=eeex` (cases L to W, Linux + Wine), tools/actionbar/test_override.lua (ctest).
