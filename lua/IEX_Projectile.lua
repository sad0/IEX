-- Projectile mutators: opcode 408 (Projectile Mutator) and EEex_Projectile_RegisterGlobalMutator, plus
-- EEex_Projectile_GetType / EEex_Projectile_IsOfType. C++ side: src/core/projectile_mutators.cpp,
-- docs/PROJECTILE_MUTATORS.md. Behaviour: the public EEex documentation of the Projectile functions.
--
-- A mutator table is a Lua global with up to three functions, each called with one context table:
--   typeMutator(context)       -> new projectile type, or nil   context: decodeSource, originatingEffect,
--                                                                originatingSprite, projectileType
--   projectileMutator(context)                                  context: decodeSource, originatingEffect,
--                                                                originatingSprite, projectile
--   effectMutator(context)                                      context: addEffectSource, effect,
--                                                                originatingEffect, originatingSprite, projectile
-- Global tables (registered by name) run for every decode with no originating effect (and no originating sprite
-- when no creature decodes); then the tables named by the resource of each opcode 408 effect of the creature that
-- decodes the projectile, with that effect as originatingEffect.

EEex_Projectile_Private_GlobalMutators = EEex_Projectile_Private_GlobalMutators or {}

function EEex_Projectile_RegisterGlobalMutator(mutatorTableName)
	if type(mutatorTableName) ~= 'string' then error('EEex_Projectile_RegisterGlobalMutator: table name expected', 2) end
	for _, name in ipairs(EEex_Projectile_Private_GlobalMutators) do
		if name == mutatorTableName then return end
	end
	table.insert(EEex_Projectile_Private_GlobalMutators, mutatorTableName)
	if IEX_SetGlobalProjectileMutators then IEX_SetGlobalProjectileMutators(true) end
end

-- The table a name stands for: the global of that name, or of that name in upper case (an effect's resource is
-- stored in upper case).
local function mutatorTable(name)
	local t = rawget(_G, name)
	if type(t) ~= 'table' then t = rawget(_G, string.upper(name)) end
	if type(t) == 'table' then return t end
end

-- { table, effect or nil } for the global tables, then for the 408 effects of the creature, in list order.
local function mutators(sprite)
	local found = {}
	for _, name in ipairs(EEex_Projectile_Private_GlobalMutators) do
		local t = mutatorTable(name)
		if t then found[#found + 1] = { t } end
	end
	if sprite then
		for _, list in ipairs({ sprite.m_timedEffectList, sprite.m_equipedEffectList }) do
			IEX_IterateList(list, function(e)
				if e.m_effectId == 408 then
					local t = mutatorTable(e.m_res:get())
					if t then found[#found + 1] = { t, e } end
				end
			end)
		end
	end
	return found
end

local function call(what, fn, context)
	local ok, result = pcall(fn, context)
	if not ok then
		IEX_Log('Error in a projectile ' .. what .. ': ' .. tostring(result))
		return nil
	end
	return result
end

-- A projectile of type projectileType is about to be decoded: the type to decode.
function IEX_Projectile_MutateType(decodeSource, sprite, projectileType)
	for _, m in ipairs(mutators(sprite)) do
		local fn = m[1].typeMutator
		if type(fn) == 'function' then
			local result = call('typeMutator', fn, {
				decodeSource = decodeSource, originatingEffect = m[2], originatingSprite = sprite,
				projectileType = projectileType,
			})
			if type(result) == 'number' then projectileType = math.floor(result) end
		end
	end
	return projectileType
end

-- The projectile was decoded and is about to be returned.
function IEX_Projectile_Mutate(decodeSource, sprite, projectile)
	for _, m in ipairs(mutators(sprite)) do
		local fn = m[1].projectileMutator
		if type(fn) == 'function' then
			call('projectileMutator', fn, {
				decodeSource = decodeSource, originatingEffect = m[2], originatingSprite = sprite, projectile = projectile,
			})
		end
	end
end

-- An effect is about to be added to the projectile.
function IEX_Projectile_MutateEffect(addEffectSource, sprite, projectile, effect)
	for _, m in ipairs(mutators(sprite)) do
		local fn = m[1].effectMutator
		if type(fn) == 'function' then
			call('effectMutator', fn, {
				addEffectSource = addEffectSource, effect = effect, originatingEffect = m[2], originatingSprite = sprite,
				projectile = projectile,
			})
		end
	end
end

-- Projectile classes: the parent of each engine class, and the EEex_Projectile_Type name a class without its own
-- entry reports (its nearest listed ancestor).
local projectileParent = {
	CProjectileInstant = 'CProjectile', CProjectileBAM = 'CProjectile', CProjectileSkyStrike = 'CProjectile',
	CProjectileSpellHit = 'CProjectile', CProjectileTravelDoor = 'CProjectile', CProjectileCastingGlow = 'CProjectile',
	CProjectileAmbiant = 'CProjectileSpellHit',
	CProjectileInvisibleTravelling = 'CProjectileBAM', CProjectileMushroom = 'CProjectileBAM',
	CProjectileSegment = 'CProjectileBAM', CProjectileColorSpray = 'CProjectileBAM',
	CProjectileFireHands = 'CProjectileBAM', CProjectileFall = 'CProjectileBAM',
	CProjectileSkyStrikeBAM = 'CProjectileBAM', CProjectileMulti = 'CProjectileBAM',
	CProjectileChain = 'CProjectileBAM', CProjectileLightningBolt = 'CProjectileBAM',
	CProjectileLightningBounce = 'CProjectileBAM', CProjectileLightningBoltGround = 'CProjectileBAM',
	CProjectileArea = 'CProjectileBAM', CProjectileScorcher = 'CProjectileBAM',
	CProjectileNewScorcher = 'CProjectileBAM', CProjectileConeOfCold = 'CProjectileBAM',
	CProjectileMagicMissileMulti = 'CProjectileMulti', CProjectileLightningStorm = 'CProjectileChain',
}

local function projectileClass(projectile)
	if projectile == nil or not IEX_ProjectileClass then return nil end
	return IEX_ProjectileClass(projectile)
end

-- The EEex_Projectile_Type value of the projectile (Unknown when its vtable is not one of the known classes).
function EEex_Projectile_GetType(projectile)
	local class = projectileClass(projectile)
	while class do
		local t = EEex_Projectile_Type[class]
		if t then return t end
		class = projectileParent[class]
	end
	return EEex_Projectile_Type.Unknown
end

-- True if the projectile is of class checkType (an EEex_Projectile_Type value) or derives from it.
function EEex_Projectile_IsOfType(projectile, checkType)
	local class = projectileClass(projectile)
	if class == nil then return checkType == EEex_Projectile_Type.Unknown end
	while class do
		if EEex_Projectile_Type[class] == checkType then return true end
		class = projectileParent[class]
	end
	return false
end

if type(CProjectile) == 'table' then
	rawset(CProjectile, 'getType', EEex_Projectile_GetType)
	rawset(CProjectile, 'isOfType', EEex_Projectile_IsOfType)
end
