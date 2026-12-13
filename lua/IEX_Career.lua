-- Career rules (docs/MODDERS.md "Career rules", src/core/career.cpp): one career of one creature reads other rows of
-- the class tables than its engine class slot. For a mod class that lives on an existing slot (a Warlock on the thief
-- slot of a Fighter/Thief, say): Mage experience, Cleric THAC0, no warrior attack rate, its own HLA table.
--
--   IEX_Career_Set(sprite, slot, rules)   rules = { xp = <XPLEVEL row>, thac0 = <THAC0 row>,
--                                                   attacks = 'class' | 'none' | <CLSWPBON row>, symbol = <name>,
--                                                   aprLevel = <1..50> }
--   IEX_Career_Get(sprite, slot)          the rules of that career, nil when it has none
--   IEX_Career_Clear(sprite[, slot])      back to the slot's own rows (every slot when slot is nil)
--   IEX_Career_API                        1 when the engine side is installed (nil: the rules are stored, not used),
--                                         2 when aprLevel is used too
--
-- aprLevel: the level this part counts with for the weapon attack bonus (WSPATCK.2DA column in GetClassAPRBonus),
-- its real level when lower. 1 = the first column: the attacks of weapon training without warrior levels.
--
-- sprite: a CGameSprite or its object ID. slot: the base class ID (CLASS.IDS 1..21) of the part, e.g. 4 for the thief
-- part of a Fighter/Thief (2 and 4 for its two parts), 4 for a single-class thief. Row names are at most 31
-- characters. A missing key keeps the slot's own row for it. The rules live in the creature's LOCALS (IEXCAR,
-- IEXCAR<X|T|A|S><slot>) and are saved with it; set them at character creation (before the player confirms) or any
-- time later. The engine only ever raises a level from experience: rules set on a creature that already has levels
-- apply from its next level-up. The character being created is the exception: after its class is chosen (Race &
-- Class onConfirm), Set / Clear work out its starting levels and base THAC0 again (IEX_Career_Relevel).

local MASK = 'IEXCAR'
local KEYS = { xp = 'X', thac0 = 'T', attacks = 'A', symbol = 'S', aprLevel = 'L' }

local function spriteOf(sprite, fn)
	if type(sprite) == 'number' then sprite = EEex_GameObject_Get(sprite) end
	if sprite == nil then error(fn .. ': creature expected', 3) end
	return sprite
end

local function slotOf(slot, fn)
	if type(slot) ~= 'number' or slot < 1 or slot > 30 or slot % 1 ~= 0 then
		error(fn .. ': slot must be a class ID 1..30', 3)
	end
	return slot
end

local function hasBit(mask, slot) return math.floor(mask / 2 ^ slot) % 2 == 1 end

-- The character on the creation screen, once it has a class: its starting levels follow the new rules.
local function relevelCreation(sprite)
	if not IEX_Career_Relevel then return end
	-- a new character only: the creation screen also holds the character of a level-up or a dual-class
	local okE, creating = pcall(function() return e:GetActiveEngine() == createCharScreen and not chargen.levelingUp end)
	if not (okE and creating) then return end
	for i = 0, 5 do
		local p = EEex_Sprite_GetInPortrait and EEex_Sprite_GetInPortrait(i)
		if p and p.m_id == sprite.m_id then return end   -- a party member (level-up, dual-class)
	end
	local c = IEX_Multiclass_Creation and IEX_Multiclass_Creation()
	if not (c and c.sprite and c.sprite == sprite.m_id) then return end
	local ok, cls = pcall(function() return sprite.m_startTypeAI.m_Class end)
	if ok and cls and cls ~= 0 then IEX_Career_Relevel(sprite) end
end

function IEX_Career_Set(sprite, slot, rules)
	sprite = spriteOf(sprite, 'IEX_Career_Set')
	slot = slotOf(slot, 'IEX_Career_Set')
	if type(rules) ~= 'table' then error('IEX_Career_Set: rules table expected', 2) end
	local values = {}
	for key, letter in pairs(KEYS) do
		local v = rules[key]
		if v ~= nil and key == 'aprLevel' then
			v = tonumber(v)
			if not v or v < 1 or v > 50 or v % 1 ~= 0 then
				error('IEX_Career_Set: aprLevel must be a level 1..50', 2)
			end
			v = tostring(v)
		elseif v ~= nil then
			if type(v) ~= 'string' or v == '' or #v > 31 then
				error('IEX_Career_Set: ' .. key .. ' must be a row name of 1..31 characters', 2)
			end
			v = v:upper()
			if key == 'attacks' then
				if v == 'CLASS' then v = '' elseif v == 'NONE' then v = '*' end
			end
		end
		values[letter] = v or ''
	end
	for letter, v in pairs(values) do EEex_Sprite_SetLocalString(sprite, MASK .. letter .. slot, v) end
	local mask = EEex_Sprite_GetLocalInt(sprite, MASK)
	if not hasBit(mask, slot) then EEex_Sprite_SetLocalInt(sprite, MASK, mask + 2 ^ slot) end
	relevelCreation(sprite)
end

function IEX_Career_Get(sprite, slot)
	sprite = spriteOf(sprite, 'IEX_Career_Get')
	slot = slotOf(slot, 'IEX_Career_Get')
	if not hasBit(EEex_Sprite_GetLocalInt(sprite, MASK), slot) then return nil end
	local out = {}
	for key, letter in pairs(KEYS) do
		local v = EEex_Sprite_GetLocalString(sprite, MASK .. letter .. slot)
		if key == 'attacks' then
			out[key] = (v == '' and 'class') or (v == '*' and 'none') or v
		elseif key == 'aprLevel' then
			out[key] = tonumber(v)
		elseif v ~= '' then
			out[key] = v
		end
	end
	return out
end

function IEX_Career_Clear(sprite, slot)
	sprite = spriteOf(sprite, 'IEX_Career_Clear')
	local mask = EEex_Sprite_GetLocalInt(sprite, MASK)
	local first, last = 1, 30
	if slot ~= nil then first = slotOf(slot, 'IEX_Career_Clear') last = first end
	for s = first, last do
		if hasBit(mask, s) then
			mask = mask - 2 ^ s
			for _, letter in pairs(KEYS) do EEex_Sprite_SetLocalString(sprite, MASK .. letter .. s, '') end
		end
	end
	EEex_Sprite_SetLocalInt(sprite, MASK, mask)
	relevelCreation(sprite)
end
