--[[
morpheus-tweaks #11 hook points of src/core/morpheus_fixpack.cpp: in-game probe (run_linux.sh / run_wine.sh). Not
shipped. Chapter 1 Start save, P1:
  moSummonPools       5 ordinary summons (opcode 67 OGRE01) fill the NORMAL limit; a deva (DEVAGOOD) is refused
                      while the point is off, summoned once it is on; another ogre is still refused
  moScribeSchool      P1 a mage without a school learns a wizard scroll (opcode 147): IEX.log shows the point
  moCoastFog          a listener sees CFog::Initialize calls (area, fog variable): the party travels to AR0700
                      (outdoors), then Weather(FOG)
Points the mod turned on (Windows copy with #11) stay on; others are turned on by the probe after the "off" checks.
--]]
FS = FS or {}
local S = FS
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes, S.fails = S.passes or 0, S.fails or 0
S.SAVE = 'Chapter 1 Start'

local function W(name, text) if IEX_WriteFile then pcall(IEX_WriteFile, name, text) end end
function S.status(s) if IEX_Log then pcall(IEX_Log, '[FS] ' .. tostring(s)) end W('fs_status.txt', tostring(s) .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s if IEX_Log then pcall(IEX_Log, '[FS] ' .. s) end W('fs_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function check(label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out((ok and 'PASS ' or 'FAIL ') .. label .. (detail ~= nil and (' (' .. tostring(detail) .. ')') or ''))
end
local function try(f, ...) local ok, v = pcall(f, ...) if ok then return v end return 'ERR ' .. tostring(v) end
local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function unpause() pcall(function() if worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end) end
local function tick() end

local POINTS = { 'moSummonPools', 'moScribeSchool', 'moCoastFog', 'moSeqRange', 'moSimulacrumBook', 'moBoltPath', 'moShieldDelivery', 'moShieldCheck', 'moBackstabDex', 'moNpcItemSlot', 'moTriggerScope', 'moSaveFeedback', 'moNpcLevel', 'moWeaponHand', 'moBlindDeath', 'moTimeStop' }
local function point(name) return (IEX_NativeHook_Points and IEX_NativeHook_Points() or {})[name] or {} end
local function pointText(name)
	local p = point(name)
	return ('%s: available=%s installed=%s active=%s sites=%s why=%s'):format(name, tostring(p.available),
		tostring(p.installed), tostring(p.active), tostring(p.sites), tostring(p.why))
end

S.fog = S.fog or { calls = 0, found = 0 }
local function fogListener(area, value)
	S.fog.calls = S.fog.calls + 1
	if value ~= 0 then S.fog.found = S.fog.found + 1 end
	S.fog.last = tostring(try(function() return area.m_resref:get() end)) .. ' ' .. tostring(value)
	return nil
end

-- OGRE01 is no summon CRE: its copies get gender SUMMONED (6), which CInfGame::GetNumSummoned counts.
local function count(res, makeSummoned)
	local p1 = P(0)
	local n = 0
	for _, sp in ipairs(EEex_Sprite_GetAllOfTypeStringInRange(p1, '[ANYONE]', 2000, false) or {}) do
		local r = try(function() return sp.m_resref:get():upper() end)
		if r == res then
			n = n + 1
			if makeSummoned then
				for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do pcall(function() sp[f].m_Gender = 6 end) end
			end
		end
	end
	return n
end
local function summon(res)
	local p1 = P(0)
	S.nSummon = (S.nSummon or 0) + 1
	local x, y = p1.m_pos.x + 40 * (S.nSummon % 4), p1.m_pos.y + 40 * math.floor(S.nSummon / 4)
	local ok, err = pcall(function() p1:applyEffect{ effectID = 67, res = res, durationType = 1, dwFlags = 0,
		sourceID = p1.m_id, sourceTarget = p1.m_id, targetX = x, targetY = y } end)
	if not ok then out('summon ' .. res .. ' error: ' .. tostring(err)) end
end
local function enable(name)
	if point(name).active then return end
	local ok, why = IEX_NativeHook_Enable(name)
	out('probe turns on ' .. name .. ': ' .. tostring(ok) .. (why and (' ' .. tostring(why)) or ''))
end

local function setup()
	out('platform ' .. tostring(IEX_Platform))
	for _, n in ipairs(POINTS) do out(pointText(n)) end
	out(('mod flags: MO_SummonPoolsLoaded=%s MO_SimulacrumLevelsLoaded=%s MO_ScribeSchoolFixLoaded=%s'):format(
		tostring(MO_SummonPoolsLoaded), tostring(MO_SimulacrumLevelsLoaded), tostring(MO_ScribeSchoolFixLoaded)))
	S.sumOn = point('moSummonPools').active == true
	-- Jaheira's opening dialogue may start at a random moment and pause the world: give her no dialogue
	pcall(EEex_Action_QueueResponseStringOnAIBase, 'ActionOverride("Jaheira",SetDialogue(""))', P(0))
	for _ = 1, 5 do summon('OGRE01') end
end
local function deva1()
	S.ogres = count('OGRE01', true)
	out('ordinary summons: ' .. S.ogres .. ' OGRE01')
	summon('DEVAGOOD')
end
local function deva2()
	S.deva1 = count('DEVAGOOD')
	out('deva with moSummonPools ' .. (S.sumOn and 'on' or 'off') .. ': ' .. S.deva1 .. ' DEVAGOOD')
	if not S.sumOn then
		enable('moSummonPools')
		summon('DEVAGOOD')
	end
	summon('OGRE01')
end
local function deva3()
	S.deva2 = count('DEVAGOOD')
	S.ogres2 = count('OGRE01')
	out('after: ' .. S.deva2 .. ' DEVAGOOD, ' .. S.ogres2 .. ' OGRE01')
	check('5 ordinary summons fill the NORMAL limit', S.ogres == 5, S.ogres)
	if S.sumOn then
		check('point on (turned on by the mod): the deva is summoned past the NORMAL limit', S.deva1 == 1, S.deva1)
	else
		check('point off: the deva is refused by the NORMAL limit', S.deva1 == 0, S.deva1)
		check('point on: the deva is summoned past the NORMAL limit', S.deva2 == 1, S.deva2)
	end
	check('an ordinary summon is still refused', S.ogres2 == S.ogres, S.ogres2)
	S.status('SHOT 2-summons')
end

local function setClass(sp, cls, flags)
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do pcall(function() sp[f].m_Class = cls end) end
	sp.m_baseStats.m_flags = flags
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
end
local function scribe()
	local p1 = P(0)
	enable('moScribeSchool')
	setClass(p1, 1, try(function() return p1.m_baseStats.m_flags end) or 0)
	p1.m_baseStats.m_mageSpecialization = 0
	p1.m_baseStats.m_level1 = 10
	out('P1 mage, specialization ' .. tostring(try(function() return p1.m_baseStats.m_mageSpecialization end)))
	local ok, err = pcall(function() p1:applyEffect{ effectID = 147, res = 'SPWI112', durationType = 1,
		sourceID = p1.m_id, sourceTarget = p1.m_id } end)
	out('opcode 147 SPWI112: ' .. (ok and 'applied' or tostring(err)))
end
-- moSeqRange sits on CGameAIBase::FireSpell's range test, which every cast goes through: a cast at an enemy in
-- range must still land (the hook redoes the engine's test). Magic Missile from P1 at P2 (Imoen, next to P1).
local function hp(sp) local ok, v = pcall(function() return sp.m_baseStats.m_hitPoints end) return ok and v or nil end
local function spawnEnemy()
	if IEX_Platform == 'linux64' then enable('moSeqRange') end
end
local function castAtEnemy()
	S.enemyHp = hp(P(1))
	out('P2 hp ' .. tostring(S.enemyHp))
	pcall(EEex_Action_QueueResponseStringOnAIBase, 'ReallyForceSpellRES("SPWI112",Player2)', P(0))
end
local function castCheck()
	local now = hp(P(1))
	check('a cast in range lands (FireSpell range test hooked by moSeqRange)', S.enemyHp and now and now < S.enemyHp,
		tostring(S.enemyHp) .. ' -> ' .. tostring(now))
	check('moSeqRange installed', point('moSeqRange').installed == true, point('moSeqRange').why)
end
-- moBoltPath: Lightning Bolt (SPWI308) from P1 at a hostile ogre. IEX asks IEX_MoBoltPath_IsBolt once per
-- projectile type (counted here); the bolt must still land. IEX.log: "moBoltPath: bolt arrives along".
S.bolt = S.bolt or { calls = 0, yes = 0 }
local function boltSetup()
	-- Wine: the mod's request bound the router's listener, which calls the global by name
	if not S.boltWrapped and type(IEX_MoBoltPath_IsBolt) == 'function' then
		S.boltWrapped = true
		local orig = IEX_MoBoltPath_IsBolt
		IEX_MoBoltPath_IsBolt = function(t)
			local r = orig(t)
			S.bolt.calls = S.bolt.calls + 1
			if r then S.bolt.yes = S.bolt.yes + 1 S.bolt.type = t end
			return r
		end
		if IEX_Platform == 'linux64' then
			local ok, why = IEX_NativeHook_AddListener('moBoltPath', function(t) return IEX_MoBoltPath_IsBolt(t) end)
			out('probe listens on moBoltPath: ' .. tostring(ok) .. ' ' .. tostring(why))
		end
	end
	out('M_MOBOLT: MO_BoltPathLoaded=' .. tostring(MO_BoltPathLoaded) .. ', ' .. pointText('moBoltPath'))
	EEex_Action_QueueResponseStringOnAIBase('CreateCreatureObjectOffset("OGRE01",Myself,[260.0])', P(0))
end
local function enemy() local ok, e = pcall(function() return EEex_Object_ParseString('NearestEnemyOf(Player1)'):evalAsAIBase(P(0)) end) return ok and e or nil end
local function secondEnemy() local ok, e = pcall(function() return EEex_Object_ParseString('SecondNearestEnemyOf(Player1)'):evalAsAIBase(P(0)) end) return ok and e or nil end
local function boltCast()
	local e = enemy()
	S.boltId = e and e.m_id
	S.boltHp = e and hp(e)
	out('bolt target ' .. tostring(e and e:getName()) .. ' hp ' .. tostring(S.boltHp))
	pcall(EEex_Action_QueueResponseStringOnAIBase, 'ReallyForceSpellRES("SPWI308",NearestEnemyOf(Player1))', P(0))
end
local function boltCheck()
	local e = S.boltId and EEex_GameObject_Get(S.boltId)
	local now = e and hp(e)
	check('IEX asked about the bolt projectile type (moBoltPath listener true)', S.bolt.yes > 0,
		S.bolt.calls .. ' types asked, bolt type ' .. tostring(S.bolt.type))
	check('the Lightning Bolt still lands', S.boltHp and (now == nil or now < S.boltHp),
		tostring(S.boltHp) .. ' -> ' .. tostring(now))
end
-- Spell Shield (M_MOSSHD): P1 gets Stoneskin and Spell Shield (op 226 vs secondary type 4), then P2 casts Breach
-- (secondary type 4) at P1 twice. The ward stops the first Breach as one packet (MO_ShieldAlreadySpent false for its
-- effects); counted: delivery calls, check calls, checks answered true. Linux: the probe's own listeners (the mod
-- cannot install there).
S.sh = S.sh or { deliver = 0, check = 0, spent = 0 }
local function countEffects(sp, id)
	local n = 0
	pcall(EEex_Utility_IterateCPtrList, sp.m_timedEffectList, function(e) if e.m_effectId == id then n = n + 1 end end)
	return n
end
local function shieldSetup()
	local p1 = P(0)
	out('M_MOSSHD: MO_SpellShieldLoaded=' .. tostring(MO_SpellShieldLoaded) .. ', ' .. pointText('moShieldDelivery')
		.. '; ' .. pointText('moShieldCheck'))
	for _, f in ipairs({ 'MO_ShieldDelivery', 'MO_ShieldAlreadySpent' }) do
		local orig = rawget(_G, f)
		if type(orig) == 'function' and not S['w' .. f] then
			S['w' .. f] = true
			_G[f] = function(a, b)
				local r = orig(a, b)
				if f == 'MO_ShieldDelivery' then S.sh.deliver = S.sh.deliver + 1
				else S.sh.check = S.sh.check + 1 if r then S.sh.spent = S.sh.spent + 1 end end
				return r
			end
		end
	end
	if IEX_Platform == 'linux64' and not S.shListen then
		S.shListen = true
		IEX_NativeHook_AddListener('moShieldDelivery', function() S.sh.deliver = S.sh.deliver + 1 end)
		IEX_NativeHook_AddListener('moShieldCheck', function() S.sh.check = S.sh.check + 1 return false end)
	end
	for _, res in ipairs({ 'SPWI408', 'SPWI519' }) do
		pcall(function() p1:applyEffect{ effectID = 146, res = res, dwFlags = 1, durationType = 1,
			sourceID = p1.m_id, sourceTarget = p1.m_id } end)
	end
	-- the ogres left alive keep P2 busy (its Breaches would wait): kill them
	for _, n in ipairs({ 'Nearest', 'SecondNearest', 'ThirdNearest', 'FourthNearest' }) do
		local ok, e = pcall(function() return EEex_Object_ParseString(n .. 'EnemyOf(Player1)'):evalAsAIBase(p1) end)
		if ok and e and (hp(e) or 0) > 0 then
			pcall(function() e:applyEffect{ effectID = 13, dwFlags = 4, durationType = 1, sourceID = p1.m_id, sourceTarget = e.m_id } end)
		end
	end
end
local function breaches()
	local p1 = P(0)
	pcall(EEex_Action_ExecuteResponseStringOnAIBaseInstantly, 'ClearActions(Myself)', P(1))  -- P2 may be fighting
	for _ = 1, 2 do
		local ok, err = pcall(function() p1:applyEffect{ effectID = 146, res = 'SPWI513', dwFlags = 1, durationType = 1,
			sourceID = P(1).m_id, sourceTarget = p1.m_id } end)
		if not ok then out('Breach: ' .. tostring(err)) end
	end
end
local function shieldCast()
	S.skin0, S.ward0 = countEffects(P(0), 218), countEffects(P(0), 226)
	out(('P1 stoneskin effects %d, op226 effects %d'):format(S.skin0, S.ward0))
	out('P2 hp ' .. tostring(hp(P(1))) .. ', action ' .. tostring(try(function() return P(1).m_curAction.m_actionID end)))
	-- two Breaches at P1 in the same tick (opcode 146, cast at once: each one a projectile of its own)
	breaches()
end
local function shieldMid()
	out('t+3: P2 action ' .. tostring(try(function() return P(1).m_curAction.m_actionID end)) .. ', deliveries '
		.. S.sh.deliver .. ', checks ' .. S.sh.check)
	if S.sh.deliver == 0 then out('no Breach cast yet: once more') breaches() end
	S.status('SHOT 4-breach')
end
local function shieldCheck()
	local skin, ward = countEffects(P(0), 218), countEffects(P(0), 226)
	out(('after 2 Breaches: P1 stoneskin effects %d, op226 effects %d; deliveries %d, checks %d, spent %d'):format(
		skin, ward, S.sh.deliver, S.sh.check, S.sh.spent))
	check('Spell Shield and Stoneskin on P1 before the Breaches', S.skin0 > 0 and S.ward0 > 0, S.skin0 .. ' / ' .. S.ward0)
	check('moShieldDelivery called for the Breach on the warded P1', S.sh.deliver > 0, S.sh.deliver)
	check('moShieldCheck called (Breach effect on the ward list)', S.sh.check > 0, S.sh.check)
	if MO_SpellShieldLoaded then
		-- the mod's fix: the ward stops one packet; the second Breach goes through (Stoneskin removed), either
		-- because MO_ShieldAlreadySpent lets its effects pass (same window) or because the mod had the ward's
		-- cleanup run at the next update (the second projectile arrived later)
		check('M_MOSSHD: the second Breach is not stopped by the spent ward', skin == 0,
			S.sh.spent .. ' effects let through by the mod, stoneskin ' .. skin)
	else
		-- engine (probe listeners answer false): the ward stops both Breaches until its cleanup
		if skin > 0 then check('engine: the ward stops both Breaches (Stoneskin kept)', true, skin)
		else out('engine: Stoneskin removed: the second Breach landed after the ward cleanup (timing, not checked)') end
	end
end
-- Linux ports of the 3 byte patches (switches): turned on by the probe; moNpcItemSlot checked in game: CreateItem
-- on a non-party creature fills the highest empty slot of 15..34; the engine picks the magical-weapon slot (34)
-- when empty, the fix the one below it.
local function itemSlots(sp)
	local base, t = EEex_UDToPtr(sp) + EEex_OffsetOf('CGameSprite.m_equipment'), {}
	for i = 15, 34 do t[i] = EEex_ReadPtr(base + i * 8) end
	return t
end
local function portSetup()
	if IEX_Platform ~= 'linux64' then return end
	for _, n in ipairs({ 'moBackstabDex', 'moNpcItemSlot', 'moTriggerScope' }) do enable(n) end
	EEex_Action_QueueResponseStringOnAIBase('CreateCreatureObjectOffset("OGRE01",Myself,[300.0])', P(0))
end
local function portItem()
	if IEX_Platform ~= 'linux64' then return end
	local e = enemy()
	if e and (e.m_id == S.boltId or (hp(e) or 0) <= 0) then e = secondEnemy() end
	out('non-party CreateItem target ' .. tostring(e and e:getName()) .. ' hp ' .. tostring(e and hp(e)))
	S.npcId = e and e.m_id
	S.npcBefore = e and itemSlots(e)
	if e then
		local ok, err = pcall(EEex_Action_ExecuteResponseStringOnAIBaseInstantly, 'CreateItem("MISC01",0,0,0)', e)
		local n = 0
		for i, v in pairs(itemSlots(e)) do if v ~= 0 and S.npcBefore[i] == 0 then n = n + 1 S.npcSlot = i end end
		out('CreateItem now: ' .. tostring(ok) .. ' ' .. tostring(err) .. ', new items ' .. n .. ', slot ' .. tostring(S.npcSlot))
	end
end
local function portCheck()
	if IEX_Platform ~= 'linux64' then return end
	for _, n in ipairs({ 'moBackstabDex', 'moNpcItemSlot', 'moTriggerScope' }) do
		check(n .. ' installed (Linux port)', point(n).installed == true, point(n).why)
	end
	local e = S.npcId and EEex_GameObject_Get(S.npcId)
	local slot = S.npcSlot  -- read at creation (the ogre may lose it in the fight)
	if not slot and e and S.npcBefore then
		local now = itemSlots(e)
		for i = 15, 34 do if now[i] ~= 0 and S.npcBefore[i] == 0 then slot = i end end
		out('non-party CreateItem: slot 34 before ' .. tostring(S.npcBefore[34] ~= 0) .. ', new item in slot ' .. tostring(slot))
	end
	check('moNpcItemSlot: CreateItem on a non-party creature does not use the magical-weapon slot',
		slot ~= nil and slot ~= 34, slot)
end
-- moSaveFeedback (turned on by IEX when M_MOSVFB.lua is installed): P1 gets +20 to every save, then Horror
-- (SPWI205, save vs spell on 6 effects) is cast at P1. IEX.log: "moSaveFeedback: feedback for the final
-- successful save" once for the packet.
local function saveSetup()
	local p1 = P(0)
	out('M_MOSVFB: MO_SaveFeedbackLoaded=' .. tostring(MO_SaveFeedbackLoaded) .. ', ' .. pointText('moSaveFeedback'))
	for op = 33, 37 do
		pcall(function() p1:applyEffect{ effectID = op, effectAmount = 20, durationType = 1, sourceID = p1.m_id,
			sourceTarget = p1.m_id } end)
	end
end
local function saveCast()
	local p1 = P(0)
	S.horror0 = countEffects(p1, 24)
	-- panic (op 24), save vs spell, 1 s, from P1 itself (a longer panic blocks the travel step): P1 saves (save bonus +40); then the same with -40 (fails)
	local function panic(mod)
		local ok, err = pcall(function() p1:applyEffect{ effectID = 24, savingThrow = 1, saveMod = mod, durationType = 0,
			duration = 1, sourceID = p1.m_id, sourceTarget = p1.m_id } end)
		if not ok then out('panic: ' .. tostring(err)) end
	end
	panic(40)
	S.horrorSaved = countEffects(p1, 24)
	panic(-40)
	S.horrorFailed = countEffects(p1, 24)
end
local function saveCheck()
	local n = math.max(countEffects(P(0), 24), S.horrorFailed or 0)
	check('moSaveFeedback installed', point('moSaveFeedback').installed == true, point('moSaveFeedback').why)
	check('P1 saves against the first panic (+40), fails the second (-40)', S.horrorSaved == S.horror0 and n > S.horror0,
		S.horror0 .. ' / ' .. tostring(S.horrorSaved) .. ' / ' .. n)
end
local function npcLevel()
	local r = EEex_Resource_Fetch('OGRE01', 'CRE')
	local sig = r and try(function() local a = EEex_UDToPtr(r:Demand()) local t = '' for i = 0, 7 do t = t .. string.char(EEex_ReadU8(a + i)) end return t end)
	check('EEex_Resource_Fetch CRE: Demand() and nSize (M_MOCPIN, S&A retrain)', sig == 'CRE V1.0' and (r.nSize or 0) > 0x2d4,
		tostring(sig) .. ', ' .. tostring(r and r.nSize))
	if IEX_Platform ~= 'win64' then return end
	out('M_MOCPIN: MO_KeepNpcTemplate=' .. type(MO_KeepNpcTemplate) .. ', ' .. pointText('moNpcLevel'))
	check('moNpcLevel installed (3 sites)', point('moNpcLevel').installed == true and point('moNpcLevel').sites == 3, point('moNpcLevel').why)
	local p1 = P(0)
	local ok, keep = pcall(IEX_MoNpcLevel, 'keep', p1, p1.m_resref:get(), 0)
	check('moNpcLevel listener reaches MO_KeepNpcTemplate (same CRE -> keep)', ok and keep == true, tostring(keep))
end
local function weaponSetup()
	local p1 = P(0)
	pcall(EEex_Action_QueueResponseStringOnAIBase, 'CreateCreatureObjectOffset("OGRE01",Myself,[80.0])', p1)
	if IEX_Platform ~= 'win64' then return end
	out('M_MOWHND: ' .. pointText('moWeaponHand'))
	pcall(function() p1:applyEffect{ effectID = 178, effectAmount = 2, dwFlags = 2, durationType = 2, m_sourceType = 2,
		m_slotNum = 10, sourceID = p1.m_id, sourceTarget = p1.m_id } end)
end
local function weaponCheck()
	if IEX_Platform ~= 'win64' then return end
	check('moWeaponHand installed (6 sites)', point('moWeaponHand').installed == true and point('moWeaponHand').sites == 6, point('moWeaponHand').why)
	local base, tags = EEex_UDToPtr(P(0)), {}
	for _, list in ipairs({ 0x1518, 0x21c0 }) do
		local node = EEex_ReadPtr(base + list + 8)
		while node ~= 0 do
			local tag = EEex_ReadU32(EEex_ReadPtr(node + 0x10) + 0x1c)
			tags[#tags + 1] = string.format('%x', tag)
			node = EEex_ReadPtr(node)
		end
	end
	local all = table.concat(tags, ' ')
	check('op 178 from weapon slot 10: the to-hit entry is tagged main hand (and kept by the derived copy)', all:find('4d4f0001', 1, true) ~= nil, all)
	-- retag as off hand, then a main-hand attack must skip it (IEX.log: "moWeaponHand: main-hand attack skips")
	for _, list in ipairs({ 0x1518, 0x21c0 }) do
		local node = EEex_ReadPtr(base + list + 8)
		while node ~= 0 do
			local e = EEex_ReadPtr(node + 0x10)
			if EEex_ReadU32(e + 0x1c) == 0x4D4F0001 then EEex_WriteU32(e + 0x1c, 0x4D4F0002) end
			node = EEex_ReadPtr(node)
		end
	end
	pcall(EEex_Action_QueueResponseStringOnAIBase, 'Attack(NearestEnemyOf(Myself))', P(0))
end
-- moTimeStop (#12, Windows, M_MOTIME.lua copied by hand): a timed effect on the ogre next to P1, then P1 casts
-- Time Stop (found by name): the effect's absolute deadline moves later while the stop runs.
local function tsEffect(sp)
	local found
	pcall(EEex_Utility_IterateCPtrList, sp.m_timedEffectList, function(e) if e.m_effectId == 0 and e.m_effectAmount == 7 then found = e end end)
	return found
end
local function timeStop1()
	if IEX_Platform ~= 'win64' then return end
	out('M_MOTIME: MO_TimeStopTimersLoaded=' .. tostring(MO_TimeStopTimersLoaded) .. ', ' .. pointText('moTimeStop'))
	local p1 = P(0)
	S.tsId = p1.m_id
	pcall(EEex_Action_ExecuteResponseStringOnAIBaseInstantly, 'ClearActions(Myself)', p1)
	pcall(function() p1:applyEffect{ effectID = 0, effectAmount = 7, durationType = 0, duration = 300, sourceID = p1.m_id, sourceTarget = p1.m_id } end)
	for i = 901, 930 do
		local r = 'SPWI' .. i
		local name = try(function() return Infinity_FetchString(EEex_Resource_Demand(r, 'SPL').genericName) end)
		if name == 'Time Stop' then S.tsSpell = r break end
	end
	out('Time Stop spell: ' .. tostring(S.tsSpell))
end
local function timeStop2()
	if IEX_Platform ~= 'win64' then return end
	local e = S.tsId and EEex_GameObject_Get(S.tsId)
	local f = e and tsEffect(e)
	S.tsD0 = f and f.m_duration
	S.tsT0 = try(function() return EngineGlobals.g_pBaldurChitin.m_pObjectGame.m_worldTime.m_gameTime end)
	out('before Time Stop: P1 effect timing ' .. tostring(f and f.m_durationType) .. ', deadline ' .. tostring(S.tsD0) .. ', world ' .. tostring(S.tsT0))
	local p1 = P(0)
	pcall(function() p1:applyEffect{ effectID = 146, res = S.tsSpell or 'SPWI912', dwFlags = 1, durationType = 1, sourceID = p1.m_id, sourceTarget = p1.m_id } end)
end
local function timeStop3()
	if IEX_Platform ~= 'win64' then return end
	check('moTimeStop installed (6 sites)', point('moTimeStop').installed == true and point('moTimeStop').sites == 6, point('moTimeStop').why)
	local e = S.tsId and EEex_GameObject_Get(S.tsId)
	local f = e and tsEffect(e)
	local d1 = f and f.m_duration
	local t1 = try(function() return EngineGlobals.g_pBaldurChitin.m_pObjectGame.m_worldTime.m_gameTime end)
	out('during Time Stop: deadline ' .. tostring(d1) .. ', world ' .. tostring(t1) .. ', caster ' ..
		tostring(try(function() return EngineGlobals.g_pBaldurChitin.m_pObjectGame.m_nTimeStopCaster end)) .. ' (P1 ' .. tostring(P(0).m_id) .. ')')
	check('Time Stop: the effect deadline of P1 (in the stopped area) moved later (timers held)', S.tsD0 and d1 and d1 > S.tsD0, tostring(S.tsD0) .. ' -> ' .. tostring(d1))
end
local function blindDeath()
	if IEX_Platform == 'linux64' then enable('moBlindDeath') end
	out('M_MOBLND: MO_BlindDeathFixLoaded=' .. tostring(MO_BlindDeathFixLoaded) .. ', ' .. pointText('moBlindDeath'))
	check('moBlindDeath installed (2 sites)', point('moBlindDeath').installed == true and point('moBlindDeath').sites == 2, point('moBlindDeath').why)
	local e = enemy()
	S.deadId = e and e.m_id
	for _ = 1, 2 do
		if e then pcall(function() e:applyEffect{ effectID = 13, dwFlags = 4, durationType = 1, sourceID = P(0).m_id, sourceTarget = e.m_id } end) end
	end
end
local function blindDeath2()
	local e = S.deadId and EEex_GameObject_Get(S.deadId)
	if e then pcall(function() e:applyEffect{ effectID = 13, dwFlags = 4, durationType = 1, sourceID = P(0).m_id, sourceTarget = e.m_id } end) end
	out('death target: hp ' .. tostring(e and hp(e)))
end
local function travel()
	S.fogBefore = S.fog.calls
	pcall(EEex_Action_QueueResponseStringOnAIBase, 'LeaveAreaLUAPanic("AR0700","",[1500.1500],0)', P(0))
end
local function weather()
	out('after travel: area ' .. tostring(try(function() return P(0).m_pArea.m_resref:get() end)) .. ', fog calls ' ..
		S.fog.calls)
	pcall(EEex_Action_QueueResponseStringOnAIBase, 'Weather(3)', P(0))
end
local function fogCheck()
	check('fog listener called (CFog::Initialize)', S.fog.calls > 0,
		S.fog.calls .. ' calls, ' .. S.fog.found .. ' with a fog variable, last ' .. tostring(S.fog.last))
	S.status('SHOT 3-outdoors')
end
local function finish()
	out(('fog listener: %d calls, %d with a fog variable, last %s'):format(S.fog.calls, S.fog.found, tostring(S.fog.last)))
	for _, n in ipairs(POINTS) do out(pointText(n)) end
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	S.state = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end
local STEPS = { { 1, setup }, { 3, deva1 }, { 5, deva2 }, { 7, deva3 }, { 8, scribe }, { 9, spawnEnemy },
	{ 11, castAtEnemy }, { 16, castCheck }, { 17, boltSetup }, { 19, boltCast }, { 25, boltCheck }, { 26, shieldSetup },
	{ 30, shieldCast }, { 33, shieldMid }, { 40, shieldCheck }, { 41, portSetup }, { 43, portItem }, { 46, portCheck }, { 47, saveSetup }, { 48, saveCast }, { 52, saveCheck }, { 53, travel },
	{ 61, weather }, { 67, fogCheck }, { 68, npcLevel }, { 69, weaponSetup }, { 72, weaponCheck }, { 73, timeStop1 }, { 74, timeStop2 }, { 79, timeStop3 }, { 80, blindDeath }, { 82, blindDeath2 }, { 84, finish } }

pcall(EEex_Menu_AddMainFileLoadedListener, function()
	if S.fogAdded then return end
	S.fogAdded = true
	local ok, why = IEX_NativeHook_AddListener('moCoastFog', fogListener)
	S.status('fog listener: ' .. tostring(ok) .. ' ' .. tostring(why))
end)

local function tickWorld()
	local tk = Infinity_GetClockTicks()
	S.t0 = S.t0 or tk
	local elapsed = (tk - S.t0) / 1000
	S.done = S.done or {}
	S.ticks = (S.ticks or 0) + 1
	if S.ticks % 30 == 0 then unpause() end
	if S.ticks % 5 == 0 then pcall(tick) end
	for i, st in ipairs(STEPS) do
		if not S.done[i] and elapsed >= st[1] then
			S.done[i] = true
			local ok, err = pcall(st[2])
			if not ok then out('step ' .. st[1] .. ' error: ' .. tostring(err)) end
		end
	end
end

function FS_Tick()
	if S.state == 'world' then
		local ok, err = pcall(tickWorld)
		if not ok then S.status('tick error ' .. tostring(err)) end
	end
	return false
end

-- Boot (as tools/damagetest) ------------------------------------------------------------------------------------
local function tickStart()
	if S.state ~= 'boot' then return end
	S.startFrames = (S.startFrames or 0) + 1
	if S.startFrames == 30 then S.status('start screen ready') end
end
local function tickLoad()
	if S.state ~= 'loadscreen' then return end
	S.loadFrames = (S.loadFrames or 0) + 1
	if S.loadFrames == 10 then S.status('load screen ready') end
end
local function keyStart()
	local late = S.mainAt and Infinity_GetClockTicks() - S.mainAt > 5000
	if S.state ~= 'boot' or ((S.startFrames or 0) < 30 and not late) then return end
	S.state = 'loadscreen'
	S.loadAt = Infinity_GetClockTicks()
	S.status('opening load screen')
	pcall(function() startEngine:OnLoadGameButtonClick() end)
end
local function keyLoad()
	local late = S.loadAt and Infinity_GetClockTicks() - S.loadAt > 3000
	if S.state ~= 'loadscreen' or ((S.loadFrames or 0) < 10 and not late) then return end
	for _, f in ipairs(gameSaves and gameSaves.files or {}) do
		local label = tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')
		if label:find(S.SAVE, 1, true) or label:find('FSTEST', 1, true) then
			S.state = 'loading'
			S.status('loading ' .. tostring(f.fileName))
			local ok, err = pcall(function() loadScreen:LoadGame(f.fileName) end)
			if not ok then S.status('load error ' .. tostring(err)) end
			return
		end
	end
	S.state = 'failed'
	S.status('save not found')
end
local function enterWorld(via)
	if S.state ~= 'loading' then return end
	S.state = 'world'
	S.status('world (' .. via .. ')')
	if not Infinity_IsMenuOnStack('FS_TICK') then Infinity_PushMenu('FS_TICK') end
end

pcall(EEex_Key_AddPressedListener, function(key)
	pcall(function()
		if key ~= EEex_Key_GetFromName('F11') then return end
		if S.state == 'boot' then keyStart()
		elseif S.state == 'loadscreen' then keyLoad()
		elseif S.state == 'loading' and EEex_Area_GetVisible() ~= nil then enterWorld('key') end
	end)
end)

local function wrapGlobal(gname, tick)
	local orig = _G[gname]
	if type(orig) ~= 'function' or S['g_' .. gname] then return end
	S['g_' .. gname] = true
	_G[gname] = function(...) pcall(tick) return orig(...) end
end

pcall(EEex_Menu_AddMainFileLoadedListener, function() pcall(function()
	pcall(EEex_Menu_LoadFile, 'FSPROBE')
	wrapGlobal('getTitle', tickStart)
	wrapGlobal('getLoadMenuTitle', tickLoad)
	S.mainAt = Infinity_GetClockTicks()
	S.status('main file loaded')
end) end)

pcall(EEex_GameState_AddInitializedListener, function() pcall(enterWorld, 'initialized') end)

S.status('probe loaded')
