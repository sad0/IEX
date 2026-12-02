-- Host test of lua/IEX_Damage.lua (no game): the engine side and game objects are stand-ins.
--   lua tools/damagetest/test_damage.lua        (from the repository root, any Lua 5.1-5.4)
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

IEX_Listeners = {}
function IEX_AddListener(event, fn)
	IEX_Listeners[event] = IEX_Listeners[event] or {}
	table.insert(IEX_Listeners[event], fn)
end
function IEX_Dispatch(event, ...)
	for _, fn in ipairs(IEX_Listeners[event] or {}) do
		local ok, err = pcall(fn, ...)
		if not ok then error(err) end
	end
end
local logs = {}
function IEX_Log(s) logs[#logs + 1] = s end

local listening, nativeAvailable = nil, true
function IEX_SetDamageListening(on)
	listening = on
	return nativeAvailable
end

local objects = {}
function EEex_GameObject_Get(id) return objects[id] end

dofile('lua/IEX_Damage.lua')

-- --- Tests ---

-- No listener: nothing runs, no error.
IEX_DamageDealt({ m_dWFlags = 0, m_effectAmount = 5, m_sourceId = -1 }, { m_id = 1 }, 10, 5)
check('no listener: native not told', listening, nil)

local seen = {}
IEX_Sprite_AddDamageListener(function(c) seen[#seen + 1] = c end)
check('listener turns native listening on', listening, true)
check('available', IEX_DamageListenerAvailable(), true)

local attacker, victim = { m_id = 7 }, { m_id = 9 }
objects[7] = attacker

-- Fire damage (0x80000), normal mode, from creature 7.
local fire = { m_dWFlags = 0x80000, m_effectAmount = 12, m_sourceId = 7 }
IEX_DamageDealt(fire, victim, 30, 18)
local c = seen[1]
check('dispatched once', #seen, 1)
check('target', c.target, victim)
check('targetID', c.targetID, 9)
check('source', c.source, attacker)
check('sourceID', c.sourceID, 7)
check('effect', c.effect, fire)
check('damage', c.damage, 12)
check('damageType', c.damageType, 0x80000)
check('mode', c.mode, 0)
check('hpBefore', c.hpBefore, 30)
check('hpAfter', c.hpAfter, 18)
check('hpLost', c.hpLost, 12)

-- Resisted cold damage, mode 3 (lose %), source gone.
IEX_DamageDealt({ m_dWFlags = 0x20003, m_effectAmount = 0, m_sourceId = 42 }, victim, 18, 18)
c = seen[2]
check('resisted: source gone', c.source, nil)
check('resisted: type', c.damageType, 0x20000)
check('resisted: mode', c.mode, 3)
check('resisted: hpLost', c.hpLost, 0)

-- No source.
IEX_DamageDealt({ m_dWFlags = 0, m_effectAmount = 3, m_sourceId = -1 }, victim, 18, 15)
check('no source', seen[3].source, nil)

-- Two listeners both run.
local second = 0
IEX_Sprite_AddDamageListener(function() second = second + 1 end)
IEX_DamageDealt(fire, victim, 15, 3)
check('first listener again', #seen, 4)
check('second listener', second, 1)

-- Build without the native hook: a message is logged.
nativeAvailable = false
IEX_Sprite_AddDamageListener(function() end)
check('unavailable logged', #logs, 1)

print(('test_damage: %d passed, %d failed'):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
