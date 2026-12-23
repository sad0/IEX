-- Host test (IEX issue #4): EEex_MatchObject / EEex_MatchObjectEx Lua side (lua/EEex_Opcode.lua) and the object 116
-- resolver (lua/EEex_TA.lua is not loaded: its resolver is copied by behaviour below). The candidate search is C++
-- (IEX_MatchObjectCandidates) and is stubbed here; the expected behaviour is the one observed on EEex 1.3.1.
local failures = 0
local function check(cond, what)
	if cond then print('PASS ' .. what) else failures = failures + 1 print('FAIL ' .. what) end
end

-- --- stubs ---
local logs = {}
function IEX_Log(msg) logs[#logs + 1] = msg end
function IEX_AddListener() end
function IEX_ApplyEffect() end
IEX_UDAux = {}
local objects = {}
local function newObject(id) local o = { m_id = id, address = 1000 + id } objects[id] = o return o end
function IEX_Address(o) return o.address end
function EEex_GetUDAux(o)
	local aux = IEX_UDAux[o.address]
	if not aux then aux = {} IEX_UDAux[o.address] = aux end
	return aux
end
function EEex_GameObject_Get(id) return objects[id] end
local candidates = { front = {}, back = {}, backDead = {} }
local lastCall
function IEX_MatchObjectCandidates(caller, range, flags)
	lastCall = { caller = caller, range = range, flags = flags }
	return candidates.front, candidates.back, candidates.backDead
end

dofile('lua/EEex_Opcode.lua')

local F = EEex_MatchObjectFlags
check(F.IGNORE_LOS == 1 and F.MATCH_NON_SPRITES == 2 and F.IGNORE_INVISIBLE == 4 and F.MATCH_INVISIBLE == 8 and
	F.MATCH_SLEEPING == 16 and F.MATCH_DEAD == 32 and F.MATCH_BACKLIST == 64 and F.PRIORITIZE_BACKLIST == 128 and
	F.MATCH_ONLY_BACKLIST == 256 and F.FARTHEST == 512, 'flag values as read in game on EEex 1.3.1')

-- --- selection ---
local S = IEX_MatchObject_Select
check(S({ 5, 6, 7 }, {}, 0, 0) == 5, 'nth 0 = nearest')
check(S({ 5, 6, 7 }, {}, 2, 0) == 7, 'nth 2 = third nearest')
check(S({ 5, 6, 7 }, {}, 3, 0) == nil, 'nth past the matches = none')
check(S({ 5, 6, 7 }, {}, 0, F.FARTHEST) == 7, 'FARTHEST nth 0 = farthest')
check(S({ 5, 6, 7 }, {}, 1, F.FARTHEST) == 6, 'FARTHEST nth 1 = second farthest')
check(S({}, { 9 }, 0, 0) == nil, 'back list ignored without a backlist flag')
check(S({}, { 9 }, 0, F.MATCH_BACKLIST) == 9, 'MATCH_BACKLIST: back list when the front list has no match')
check(S({ 5 }, { 9 }, 0, F.MATCH_BACKLIST) == 5, 'MATCH_BACKLIST: front list first')
check(S({ 5 }, { 9 }, 0, F.PRIORITIZE_BACKLIST) == 9, 'PRIORITIZE_BACKLIST: back list first')
check(S({ 5 }, {}, 0, F.PRIORITIZE_BACKLIST) == 5, 'PRIORITIZE_BACKLIST: front list when the back list has none')
check(S({ 5 }, { 9 }, 0, F.MATCH_ONLY_BACKLIST) == 9, 'MATCH_ONLY_BACKLIST: back list only')
check(S({ 5 }, {}, 0, F.MATCH_ONLY_BACKLIST) == nil, 'MATCH_ONLY_BACKLIST: never the front list')

-- --- the trigger / action entry point ---
local caller = newObject(1)
for id = 2, 6 do newObject(id) end
candidates.front = { 2, 3, 4, 5 }  -- nearest first
candidates.back = { 6 }
EEex_LuaTrigger_Object = nil
local seen = {}
_G.seen = seen
ok = IEX_Opcode_MatchObject("(function() seen[#seen + 1] = EEex_MatchObject.m_id; " ..
	"assert(EEex_LuaTrigger_Object == nil); return EEex_MatchObject.m_id % 2 == 1 end)()", caller, 0, 0, 0)
check(ok == true, 'expression chunk: a match makes the trigger true')
check(#seen == 4, 'the chunk runs for every front candidate')
check(IEX_UDAux[caller.address].EEex_MatchObject == 3, 'nearest match stored for the caller (object 116)')
check(rawget(_G, 'EEex_MatchObject') == nil, 'EEex_MatchObject global restored after the search')
check(lastCall.range == 0 and lastCall.flags == 0, 'plain form: range 0 and flags 0 reach the candidate search')

ok = IEX_Opcode_MatchObject('return EEex_MatchObject.m_id >= 2', caller, 2, 300, F.IGNORE_LOS)
check(ok and IEX_UDAux[caller.address].EEex_MatchObject == 4, 'statement chunk, Nth 2')
check(lastCall.range == 300 and lastCall.flags == F.IGNORE_LOS, 'range and flags passed on')

ok = IEX_Opcode_MatchObject('EEex_MatchObject.m_id == 99', caller, 0, 0, 0)
check(ok == false, 'no match: trigger false')
check(IEX_UDAux[caller.address].EEex_MatchObject == 4, 'no match: the stored object stays')

ok = IEX_Opcode_MatchObject('EEex_MatchObject.m_id == 6', caller, 0, -1, F.MATCH_BACKLIST)
check(ok and IEX_UDAux[caller.address].EEex_MatchObject == 6, 'MATCH_BACKLIST reaches the back list')

newObject(8)
candidates.back = { 6, 8 }
candidates.backDead = { 8 }
ok = IEX_Opcode_MatchObject('EEex_MatchObject.m_id >= 6', caller, 0, 0, F.MATCH_DEAD)
check(ok and IEX_UDAux[caller.address].EEex_MatchObject == 8, 'MATCH_DEAD alone: corpse of the back list found')
ok = IEX_Opcode_MatchObject('EEex_MatchObject.m_id == 6', caller, 0, 0, F.MATCH_DEAD)
check(ok == false, 'MATCH_DEAD alone: living back list entries stay out')
ok = IEX_Opcode_MatchObject('EEex_MatchObject.m_id >= 6', caller, 0, 0, 0)
check(ok == false, 'no flag: the back list corpse stays out')
ok = IEX_Opcode_MatchObject('EEex_MatchObject.m_id >= 3', caller, 0, 0, F.MATCH_DEAD)
check(ok and IEX_UDAux[caller.address].EEex_MatchObject == 3, 'MATCH_DEAD: front list matches first')
candidates.back = { 6 }
candidates.backDead = {}

local other = newObject(7)
IEX_Opcode_MatchObject('EEex_MatchObject.m_id == 5', caller, 0, 0, 0)
ok = IEX_Opcode_MatchObject('true', other, 1, 0, 0)
check(ok and IEX_UDAux[other.address].EEex_MatchObject == 3 and IEX_UDAux[caller.address].EEex_MatchObject == 5,
	'per caller storage')

local before = #logs
ok = IEX_Opcode_MatchObject('this is not lua (', caller, 0, 0, 0)
check(ok == false and #logs > before, 'a broken chunk is logged and matches nothing')
ok = IEX_Opcode_MatchObject('error("boom")', caller, 0, 0, 0)
check(ok == false, 'a chunk error matches nothing')

if failures > 0 then print(failures .. ' failure(s)') os.exit(1) end
print('all passed')
