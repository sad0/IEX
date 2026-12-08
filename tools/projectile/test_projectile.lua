-- Host test of lua/IEX_Projectile.lua (no game): engine objects are plain tables.
--   lua tools/projectile/test_projectile.lua        (from the repository root, any Lua 5.1-5.4)
local failed, passed = 0, 0
local function check(what, got, want)
	if got == want then
		passed = passed + 1
	else
		failed = failed + 1
		print(('FAIL %s: got %s, want %s'):format(what, tostring(got), tostring(want)))
	end
end

-- --- Stand-ins for the IEX runtime ---
local logs = {}
function IEX_Log(s) logs[#logs + 1] = s end
function IEX_IterateList(list, fn) for _, e in ipairs(list) do fn(e) end end
local globalsOn
function IEX_SetGlobalProjectileMutators(on) globalsOn = on end
local classes = {}
function IEX_ProjectileClass(p) return classes[p] end
-- EEex_Projectile_Type as lua/EEex_Opcode.lua defines it (the file needs the engine, so only that table is read).
do
	local src = io.open('lua/EEex_Opcode.lua'):read('*a')
	local body = src:match('(EEex_Projectile_Type = %b{})')
	assert(body, 'EEex_Projectile_Type not found in lua/EEex_Opcode.lua')
	assert((loadstring or load)(body))()
end

local function effect(op, res)
	return { m_effectId = op, m_res = { get = function() return res end } }
end

dofile('lua/IEX_Projectile.lua')

-- --- Opcode 408: the creature's effects name the tables ---
local seen = {}
MUTA = {
	typeMutator = function(c) seen.type = c; return c.projectileType + 10 end,
	projectileMutator = function(c) seen.proj = c end,
	effectMutator = function(c) seen.eff = c end,
}
local op408 = effect(408, 'muta')  -- lower case on purpose: the upper-case global is found
local sprite = { m_timedEffectList = { effect(12, 'X'), op408 }, m_equipedEffectList = {} }
check('type mutated', IEX_Projectile_MutateType(13, sprite, 5), 15)
check('type context source', seen.type.decodeSource, 13)
check('type context effect', seen.type.originatingEffect, op408)
check('type context sprite', seen.type.originatingSprite, sprite)
local proj = {}
IEX_Projectile_Mutate(13, sprite, proj)
check('projectile context', seen.proj.projectile, proj)
check('projectile context source', seen.proj.decodeSource, 13)
local eff = {}
IEX_Projectile_MutateEffect(10, sprite, proj, eff)
check('effect context effect', seen.eff.effect, eff)
check('effect context source', seen.eff.addEffectSource, 10)
check('effect context originating', seen.eff.originatingEffect, op408)

-- No 408 effect: nothing runs, the type is kept.
seen = {}
local plain = { m_timedEffectList = { effect(12, 'MUTA') }, m_equipedEffectList = {} }
check('no 408: type kept', IEX_Projectile_MutateType(4, plain, 7), 7)
check('no 408: nothing called', seen.type, nil)

-- --- Global mutators ---
local calls = 0
GLOB = { typeMutator = function(c) calls = calls + 1; check('global: no originating effect', c.originatingEffect, nil) end }
EEex_Projectile_RegisterGlobalMutator('GLOB')
EEex_Projectile_RegisterGlobalMutator('GLOB')  -- once only
check('global flag sent', globalsOn, true)
check('global: nil type result keeps the type', IEX_Projectile_MutateType(23, nil, 9), 9)
check('global called once per decode', calls, 1)

-- A mutator that fails is logged, the others still run.
BAD = { projectileMutator = function() error('boom') end }
EEex_Projectile_RegisterGlobalMutator('BAD')
seen = {}
IEX_Projectile_Mutate(13, sprite, proj)
check('error logged', #logs > 0 and logs[#logs]:find('boom') ~= nil, true)
check('408 mutator still ran', seen.proj ~= nil, true)

-- --- Projectile classes ---
local area, mm, unknown = {}, {}, {}
classes[area] = 'CProjectileArea'
classes[mm] = 'CProjectileMagicMissileMulti'
local T = EEex_Projectile_Type
check('area type', EEex_Projectile_GetType(area), T.CProjectileArea)
check('area is BAM', EEex_Projectile_IsOfType(area, T.CProjectileBAM), true)
check('area is CProjectile', EEex_Projectile_IsOfType(area, T.CProjectile), true)
check('area not Multi', EEex_Projectile_IsOfType(area, T.CProjectileMulti), false)
check('magic missile reports Multi', EEex_Projectile_GetType(mm), T.CProjectileMulti)
check('magic missile is Multi', EEex_Projectile_IsOfType(mm, T.CProjectileMulti), true)
check('unknown type', EEex_Projectile_GetType(unknown), T.Unknown)
check('unknown is Unknown', EEex_Projectile_IsOfType(unknown, T.Unknown), true)
check('unknown not CProjectile', EEex_Projectile_IsOfType(unknown, T.CProjectile), false)

print(('%d passed, %d failed'):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
