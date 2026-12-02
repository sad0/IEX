-- "Damage dealt" listener (requested by Endarire). See docs/DAMAGE_LISTENER.md.
--
-- IEX_Sprite_AddDamageListener(fn): fn(context) runs after an opcode 12 (Damage) effect has been applied to a
-- creature: weapon hits, spells, items, scripts, periodic damage. context fields:
--   target, targetID      the creature the effect was applied to (CGameSprite) and its object id
--   source, sourceID      the effect's source object (nil / -1 when there is none or it is gone)
--   effect                the CGameEffect (m_effectAmount now holds the final amount the engine computed)
--   damage                effect.m_effectAmount (modes 2 and 3: the percentage; hpLost has the hit points)
--   damageType            effect.m_dWFlags & 0xFFFF0000 (0 crushing, 0x10000 acid, 0x20000 cold... DMGTYPE.IDS)
--   mode                  effect.m_dWFlags & 0xFFFF (0 normal, 1 set to value, 2 set to %, 3 lose %)
--   hpBefore, hpAfter     the target's current hit points before and after the effect
--   hpLost                hpBefore - hpAfter (0 when resisted or immune; negative if the effect raised them)
-- Return values are ignored. The listener runs inside the engine's effect processing: changing the effect lists of
-- the target from it (adding or removing effects) should go through a queued action or the next tick.

local available = nil  -- unknown until the first listener asks

function IEX_Sprite_AddDamageListener(fn)
	IEX_AddListener('DamageDealt', fn)
	if IEX_SetDamageListening then
		available = IEX_SetDamageListening(true)
		if not available then
			IEX_Log('IEX_Sprite_AddDamageListener: damage listeners are not available on this build')
		end
	end
end

-- true when the engine side can run damage listeners (nil: not asked yet).
function IEX_DamageListenerAvailable()
	if available == nil and IEX_SetDamageListening then
		local list = IEX_Listeners and IEX_Listeners['DamageDealt']
		available = IEX_SetDamageListening(list ~= nil and #list > 0)
	end
	return available
end

local function objectOf(id)
	if not id or id == -1 or not EEex_GameObject_Get then return nil end
	local ok, object = pcall(EEex_GameObject_Get, id)
	return ok and object or nil
end

-- Called by the engine side (src/core/damage_listener.cpp) after the effect is applied.
function IEX_DamageDealt(effect, target, hpBefore, hpAfter)
	local list = IEX_Listeners and IEX_Listeners['DamageDealt']
	if not list or #list == 0 then return end
	local flags = effect.m_dWFlags or 0
	local sourceID = effect.m_sourceId or -1
	local context = {
		target = target,
		targetID = target.m_id or -1,
		source = objectOf(sourceID),
		sourceID = sourceID,
		effect = effect,
		damage = effect.m_effectAmount or 0,
		damageType = flags - flags % 0x10000,
		mode = flags % 0x10000,
		hpBefore = hpBefore,
		hpAfter = hpAfter,
		hpLost = hpBefore - hpAfter,
	}
	IEX_Dispatch('DamageDealt', context)
end
