-- Metamagic helpers (requested by Endarire). IEX gives hooks and stats, the metamagic spells / feats are the mods'.
-- See docs/METAMAGIC_HOOKS.md (stats: docs/DAMAGE_DICE.md; haste: docs/HASTE_LEVEL.md).
--
-- IEX_Spell_CastOnSecondTarget(caster, target, resref [, casterLevel]) -> true when sent (Twin Spell)
--   The caster casts `resref` at `target` at once, without casting time, spell slot or casting animation: an
--   opcode 146 (Cast spell) effect applied to `target` with the caster as source. With `casterLevel`: parameter 2 =
--   2, the effect fires the spell itself at that caster level (CGameEffect::FireSpell picks the abilities that level
--   allows). Without it: parameter 2 = 1, the engine fires the spell through its CMessageFireSpell message (as the
--   game does for opcode 146 mode 1). Engine behaviour (CGameEffectCastSpell::ApplyEffect): the effect's source
--   casts on the creature the effect is on.
--   Call it from a spell's own Lua (opcode 402), a listener or an action; e.g. a Twin Spell feat whose 402 effect
--   re-casts the spell on the nearest other enemy.

function IEX_Spell_CastOnSecondTarget(caster, target, resref, casterLevel)
	if not caster or not target or type(resref) ~= 'string' or resref == '' then return false end
	local casterID = caster.m_id
	if not casterID then return false end
	IEX_ApplyEffect(target, {
		effectID = 146,
		res = resref:upper(),
		dwFlags = casterLevel and 2 or 1,
		effectAmount = casterLevel or 0,
		durationType = 1,
		sourceID = casterID,
		sourceTarget = target.m_id,
		noSave = true,
	})
	return true
end

-- Distant / Reach Spell: casting range stats for a while (an opcode 401 effect on the caster, timed, seconds,
-- default one round). The engine's range test (CGameSprite::CheckCastingRange) then answers "in range" further away.
--   IEX_Spell_SetRangeMultiplier(sprite, percent [, seconds]) -> true when sent   (IEX_SPELL_RANGE_PERCENT, > 100)
--   IEX_Spell_SetReach(sprite, range [, seconds]) -> true when sent               (IEX_SPELL_MIN_RANGE, range units
--     of the SPL ability: a touch spell then reaches `range`, a longer-range spell is not changed)
-- Lingering Spell: IEX_Projectile_SetLingering(projectile [, rounds]) (C, src/core/projectile_mutators.cpp), from an
-- opcode 408 projectileMutator.

local function iexTimedStat(sprite, name, value, seconds)
	if not sprite or type(value) ~= 'number' then return false end
	local id = IEX_ExtendedStatId and IEX_ExtendedStatId(name) or 0
	if id <= 0 then return false end
	IEX_ApplyEffect(sprite, {
		effectID = 401,
		effectAmount = math.floor(value),
		dwFlags = 1,           -- set
		special = id,
		durationType = 0,      -- timed
		duration = seconds or 6,
		sourceID = sprite.m_id,
		sourceTarget = sprite.m_id,
		noSave = true,
	})
	return true
end

function IEX_Spell_SetRangeMultiplier(sprite, percent, seconds)
	return iexTimedStat(sprite, 'IEX_SPELL_RANGE_PERCENT', percent, seconds)
end

function IEX_Spell_SetReach(sprite, range, seconds)
	return iexTimedStat(sprite, 'IEX_SPELL_MIN_RANGE', range, seconds)
end
