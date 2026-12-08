--[[
morpheus-tweaks #11 (engine fixpack, test copy installed against IEX's EEex alias): byte-patch probe. Not shipped.
At the main menu: are the labels given, did the mod's M_MOBSDX / M_MONPIT / M_MOTRIG patch the code (their flags and the
bytes now at the label), did M_MOREFL register its projectile mutator. Output: IEX/fs_out.txt, status IEX/fs_status.txt.
--]]
FS = FS or {}
local S = FS
S.lines = S.lines or {}
S.passes, S.fails = S.passes or 0, S.fails or 0
local function W(name, text) if IEX_WriteFile then pcall(IEX_WriteFile, name, text) end end
function S.status(s) if IEX_Log then pcall(IEX_Log, '[FP] ' .. tostring(s)) end W('fs_status.txt', tostring(s) .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s if IEX_Log then pcall(IEX_Log, '[FP] ' .. s) end W('fs_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function check(label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out((ok and 'PASS ' or 'FAIL ') .. label .. (detail ~= nil and (' (' .. tostring(detail) .. ')') or ''))
end
local function bytes(a, off, n)
	local t = {}
	for i = 0, n - 1 do
		local ok, b = pcall(EEex_ReadU8, a + off + i)
		t[#t + 1] = ok and ('%02X'):format(b) or '??'
	end
	return table.concat(t)
end

local SITES = {
	{ 'MO-BackstabDexThreshold', 'MO_BackstabDexFixed', 0, 12, '0FBF454085C07904660145 48' },
	{ 'MO-NonPartyItemSearch', 'MO_NpcItemSlotFixed', 0, 12, 'BA12000000488D83C8100000' },
	{ 'MO-TriggerOverrideScope', 'MO_TriggerScopeFixed', 7, 8, '4533E44885ED742A' },
}

local function run()
	out('platform ' .. tostring(IEX_Platform) .. ', EEex_TryLabel ' .. type(EEex_TryLabel))
	for _, s in ipairs(SITES) do
		local name, flag, off, n, want = s[1], s[2], s[3], s[4], s[5]:gsub(' ', '')
		local a = EEex_TryLabel and EEex_TryLabel(name)
		if IEX_Platform == 'linux64' then
			check(name .. ': no address on Linux, the mod skips its patch', a == nil and _G[flag] == nil,
				tostring(a) .. ', ' .. flag .. ' ' .. tostring(_G[flag]))
		else
			check(name .. ': label given', a ~= nil, tostring(a))
			if a then
				check(name .. ': mod flag ' .. flag, _G[flag] == true, tostring(_G[flag]))
				local got = bytes(a, off, n)
				check(name .. ': patched bytes', got == want, got)
			end
		end
	end
	check('M_MOREFL registered its projectile mutator', type(MO_ReflectedSubspells) == 'table', type(MO_ReflectedSubspells))
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

pcall(EEex_Menu_AddMainFileLoadedListener, function()
	if S.ran then return end
	S.ran = true
	local ok, err = pcall(run)
	if not ok then out('probe error: ' .. tostring(err)) S.status('DONE error') end
end)
S.status('probe up')
