--[[
Skills and Abilities 3.5 Edition feats (#600) under IEX: the pieces the router (lua/IEX_HookRequests.lua) does not
cover by a plain binding. docs/SA_FEATS.md.

- EEex_Sprite_Hook_ShouldIgnoreMeleeingWithRangedPenalty(sprite, item, ability): EEex's hook for the -8 to-hit of a
  ranged attack within the minimum range. The default keeps the engine's penalty (false); a mod may replace the
  global (Point Blank Shot does). IEX asks it at the native point rangedMeleePenalty (src/core/sa_feats.cpp); item and
  ability are nil there (the engine does not keep them at that place).
- Cleave / Great Cleave: the router binds the mod's three observers (meleeWeaponDamage, damageApplyBefore /
  damageApplyAfter with the mod's effect marker as guard); the mod's patched install calls IEX_Sprite_WeaponStrike
  for the extra strike, EEex.IsImmuneToWeapon (below) and sends the effect with CMessageAddEffect (EEex_TA.lua).
- Empower Spell bridge: the mod hooks CGameEffectDamage::ApplyEffect right after the dice loop and calls
  SAF_EmpowerRoll(effect, roll) for effects whose source resource starts with SAFP. IEX's effectDice point (opcode 12)
  is that moment; the effect comes from IEX_EffectDice_Effect().
--]]

-- EEex.IsImmuneToWeapon(attacker, target, slot, item, abilityIndex) -> true when the target's weapon immunities
-- (opcode 120) stop the item in that slot, as CGameSprite::Swing checks before the damage (src/core/sa_feats.cpp).
-- Cleave asks it before its extra strike.
EEex = EEex or {}
if rawget(EEex, 'IsImmuneToWeapon') == nil and IEX_Sprite_WeaponImmune then
	function EEex.IsImmuneToWeapon(attacker, target, slot, item, abilityIndex)
		return IEX_Sprite_WeaponImmune(attacker, target, slot, item) == true
	end
end

-- EEex.CanAttackWithLeftHand(sprite) -> true when the creature makes an off-hand attack with its current gear, as
-- CGameSprite::Swing decides it. EEex.GetWeaponHitChance(attacker, target, item, abilityIndex, left) -> the percentage
-- of d20 faces with which CGameSprite::Hit hits (5..95 in steps of 5; 100 for an auto-hit ability, a helpless or
-- time-stopped target), without a roll or side effects; nil when this engine lacks the data. Both native
-- (src/core/sa_feats.cpp). The mod's enemy Power Attack / Rapid Shot choice (SAF_EnemyModes.lua) asks them.
if rawget(EEex, 'CanAttackWithLeftHand') == nil and IEX_Sprite_CanAttackWithLeftHand then
	function EEex.CanAttackWithLeftHand(sprite)
		return IEX_Sprite_CanAttackWithLeftHand(sprite) == true
	end
end
if rawget(EEex, 'GetWeaponHitChance') == nil and IEX_Sprite_WeaponHitChance then
	function EEex.GetWeaponHitChance(attacker, target, item, abilityIndex, left)
		return IEX_Sprite_WeaponHitChance(attacker, target, item, abilityIndex or 0, left and true or false)
	end
end

if rawget(_G, 'EEex_Sprite_Hook_ShouldIgnoreMeleeingWithRangedPenalty') == nil then
	function EEex_Sprite_Hook_ShouldIgnoreMeleeingWithRangedPenalty(sprite, item, ability)
		return false
	end
end

do
	local errors = 0
	local ok, why = IEX_NativeHook_AddListener('rangedMeleePenalty', function(sprite)
		local f = rawget(_G, 'EEex_Sprite_Hook_ShouldIgnoreMeleeingWithRangedPenalty')
		if type(f) ~= 'function' then return nil end
		local okCall, r = pcall(f, sprite, nil, nil)
		if not okCall then
			errors = errors + 1
			if errors <= 20 then IEX_Log('[hooks] Lua error in EEex_Sprite_Hook_ShouldIgnoreMeleeingWithRangedPenalty: ' .. tostring(r)) end
			return nil
		end
		return r and true or nil
	end)
	if not ok then IEX_Log('[hooks] rangedMeleePenalty not available: ' .. tostring(why)) end
end

IEX_HookBridges = IEX_HookBridges or {}

local empowerBound = {}
IEX_HookBridges['Skills and Abilities Empower'] = function(fn)
	fn = fn or 'SAF_EmpowerRoll'
	if empowerBound[fn] then return true end
	if not IEX_EffectDice_Effect then return false end
	local errors = 0
	local ok, why = IEX_NativeHook_AddListener('effectDice', function(source, target, opcode, count, sides, roll)
		if opcode ~= 12 then return nil end
		local effect = IEX_EffectDice_Effect()
		if not effect then return nil end
		local okRes, res = pcall(function() return effect.m_sourceRes:get() end)
		local head = okRes and type(res) == 'string' and res:sub(1, 4) or ''
		if head ~= 'SAFP' and head ~= 'safp' then return nil end
		local f = rawget(_G, fn)
		if type(f) == 'function' then
			local okCall, err = pcall(f, effect, roll)
			if not okCall then
				errors = errors + 1
				if errors <= 20 then IEX_Log('[hooks] Lua error in ' .. fn .. ' (effectDice): ' .. tostring(err)) end
			end
		end
		return nil  -- the roll stays; the mod changes the effect's amount
	end)
	if ok then empowerBound[fn] = true end
	return ok, why
end

--[[
Skills and Abilities' thief skills for classes without them (docs/SA_SKILLS.md, src/core/sa_skills.cpp):
- EEex_Actionbar_Hook_HasFullThieving(sprite): EEex asks it when a bard presses the Thieving button; true gives the
  thief's cursor (open locks, disarm traps) instead of the bard's pick pocket cursor. IEX gives no default (the engine
  answer stays); when a mod defined the global (Skills and Abilities M_MOTHI1.lua, Aura), IEX's point fullThieving
  asks it. Bound once the game's Lua files (M_*.lua) have run.
- Bard skill points (M_MOTHI9.lua): the point saBardSkillPoints, turned on by IEX_ModFilePoints
  (lua/IEX_HookRequests.lua).
--]]
local fullThievingBound = false
local function bindFullThieving()
	if fullThievingBound or type(rawget(_G, 'EEex_Actionbar_Hook_HasFullThieving')) ~= 'function' then return end
	local errors = 0
	local ok, why = IEX_NativeHook_AddListener('fullThieving', function(sprite)
		local f = rawget(_G, 'EEex_Actionbar_Hook_HasFullThieving')
		if type(f) ~= 'function' then return nil end
		local okCall, r = pcall(f, sprite)
		if not okCall then
			errors = errors + 1
			if errors <= 20 then IEX_Log('[hooks] Lua error in EEex_Actionbar_Hook_HasFullThieving: ' .. tostring(r)) end
			return nil
		end
		return r and true or nil
	end)
	fullThievingBound = ok and true or false
	IEX_Log('[hooks] EEex_Actionbar_Hook_HasFullThieving defined by a mod -> fullThieving' ..
		(ok and '' or (', NOT AVAILABLE: ' .. tostring(why))))
end
if EEex_GameState_AddInitializedListener then
	EEex_GameState_AddInitializedListener(function() pcall(bindFullThieving) end)
end
