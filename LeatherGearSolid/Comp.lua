local _, ns = ...

-- A team's makeup and the raid it becomes: role counts, the buffs it brings, inviting it and sorting
-- the raid into its groups of five.
local Comp = {}
ns.Comp = Comp

-- Tanks, healers and damage among a team's players in places first to last, damage split into melee
-- and ranged where the spec tells it
function Comp.Count(rows, first, last)
	local n = { tank = 0, heal = 0, dps = 0, melee = 0, ranged = 0 }
	for i = first or 1, last or #rows do
		local row = rows[i]
		if row and row.p then
			if row.r == "Tank" or row.r == "Off-tank" then
				n.tank = n.tank + 1
			elseif row.r == "Healer" then
				n.heal = n.heal + 1
			else
				n.dps = n.dps + 1
				local reach = ns.Store.Reach(ns.Store.ClassOf(row.p) or row.pc, ns.Store.RowSpec(row))
				if reach then n[reach] = n[reach] + 1 end
			end
		end
	end
	return n
end

-- Buffs
-- kind: raid (everyone has it when one brings it), party (the caster's group of five) or debuff (on the
-- boss). by: who brings it, a class or a class in a spec.
-- From Raid-Helper's and wowtbc.gg's Forever data (December 2026): in Forever Battle Shout, the Air and Earth
-- totems, Trueshot Aura, Leader of the Pack and the resistance auras reach the whole raid, and both
-- factions have paladins and shamans. Salvation and the mage and priest debuffs are from vanilla.
Comp.BUFFS = {
	{ key = "fort", name = "Power Word: Fortitude", kind = "raid", icon = "Spell_Holy_PrayerOfFortitude", by = { { class = "Priest" } } },
	{ key = "motw", name = "Mark of the Wild", kind = "raid", icon = "Spell_Nature_Regeneration", by = { { class = "Druid" } } },
	{ key = "ai", name = "Arcane Intellect", kind = "raid", icon = "Spell_Holy_ArcaneIntellect", by = { { class = "Mage" } } },
	{ key = "spirit", name = "Divine Spirit", kind = "raid", icon = "Spell_Holy_PrayerOfSpirit", by = { { class = "Priest" } } },
	{ key = "kings", name = "Blessing of Kings", kind = "raid", icon = "Spell_Magic_GreaterBlessingofKings", by = { { class = "Paladin" } } },
	{ key = "might", name = "Blessing of Might", kind = "raid", icon = "Spell_Holy_GreaterBlessingofKings", by = { { class = "Paladin" } } },
	{ key = "wisdom", name = "Blessing of Wisdom", kind = "raid", icon = "Spell_Holy_GreaterBlessingofWisdom", by = { { class = "Paladin" } } },
	{ key = "salv", name = "Blessing of Salvation", kind = "raid", icon = "Spell_Holy_GreaterBlessingofSalvation", by = { { class = "Paladin" } } },
	{ key = "crit", name = "Leader of the Pack or Moonkin Aura", kind = "raid", icon = "Spell_Nature_UnyeildingStamina",
		by = { { class = "Druid", spec = "Feral" }, { class = "Druid", spec = "Feral Tank" }, { class = "Druid", spec = "Balance" } } },
	{ key = "shout", name = "Battle Shout", kind = "raid", icon = "Ability_Warrior_BattleShout", by = { { class = "Warrior" } } },
	{ key = "trueshot", name = "Trueshot Aura", kind = "raid", icon = "Ability_TrueShot", by = { { class = "Hunter", spec = "Marksmanship" } } },
	{ key = "wf", name = "Windfury Totem", kind = "raid", icon = "Spell_Nature_Windfury", by = { { class = "Shaman" } } },
	{ key = "goa", name = "Grace of Air Totem", kind = "raid", icon = "Spell_Nature_InvisibilityTotem", by = { { class = "Shaman" } } },
	{ key = "soe", name = "Strength of Earth Totem", kind = "raid", icon = "Spell_Nature_EarthBindTotem", by = { { class = "Shaman" } } },
	{ key = "shadowres", name = "Shadow Protection", kind = "raid", icon = "Spell_Holy_PrayerofShadowProtection", by = { { class = "Priest" }, { class = "Paladin" } } },
	{ key = "fireres", name = "Fire Resistance", kind = "raid", icon = "Spell_Fire_SealOfFire", by = { { class = "Paladin" }, { class = "Shaman" } } },
	{ key = "frostres", name = "Frost Resistance", kind = "raid", icon = "Spell_Frost_WizardMark", by = { { class = "Paladin" }, { class = "Shaman" } } },
	{ key = "natureres", name = "Nature Resistance", kind = "raid", icon = "Spell_Nature_ProtectionformNature", by = { { class = "Hunter" }, { class = "Shaman" } } },

	{ key = "devo", name = "Devotion Aura", kind = "party", icon = "Spell_Holy_DevotionAura", by = { { class = "Paladin" } } },
	{ key = "conc", name = "Concentration Aura", kind = "party", icon = "Spell_Holy_MindSooth", by = { { class = "Paladin" } } },
	{ key = "manaspring", name = "Mana Spring Totem", kind = "party", icon = "Spell_Nature_ManaRegenTotem", by = { { class = "Shaman" } } },
	{ key = "hst", name = "Healing Stream Totem", kind = "party", icon = "INV_Spear_04", by = { { class = "Shaman" } } },
	{ key = "stoneskin", name = "Stoneskin Totem", kind = "party", icon = "Spell_Nature_StoneSkinTotem", by = { { class = "Shaman" } } },
	{ key = "tremor", name = "Tremor Totem", kind = "party", icon = "Spell_Nature_TremorTotem", by = { { class = "Shaman" } } },
	{ key = "manatide", name = "Mana Tide Totem", kind = "party", icon = "Spell_Frost_SummonWaterElemental", by = { { class = "Shaman", spec = "Restoration" } } },
	{ key = "bloodpact", name = "Blood Pact", kind = "party", icon = "Spell_Shadow_BloodBoil", by = { { class = "Warlock" } } },
	{ key = "ve", name = "Vampiric Embrace", kind = "party", icon = "Spell_Shadow_UnsummonBuilding", by = { { class = "Priest", spec = "Shadow" } } },
	{ key = "darkinsp", name = "Dark Inspiration", kind = "party", icon = "Spell_Warlock_DemonSoul", by = { { class = "Priest", spec = "Shadow" } } },

	{ key = "sunder", name = "Sunder Armor", kind = "debuff", icon = "Ability_Warrior_Sunder", by = { { class = "Warrior" } } },
	{ key = "expose", name = "Expose Armor", kind = "debuff", icon = "Ability_Warrior_Riposte", by = { { class = "Rogue" } } },
	{ key = "ff", name = "Faerie Fire", kind = "debuff", icon = "Spell_Nature_FaerieFire", by = { { class = "Druid" } } },
	{ key = "cor", name = "Curse of Recklessness", kind = "debuff", icon = "Spell_Shadow_UnholyStrength", by = { { class = "Warlock" } } },
	{ key = "coe", name = "Curse of the Elements", kind = "debuff", icon = "Warlock_Curse_Shadow", by = { { class = "Warlock" } } },
	{ key = "demo", name = "Demoralizing Shout", kind = "debuff", icon = "Ability_Warrior_WarCry",
		by = { { class = "Warrior" }, { class = "Druid", spec = "Feral" }, { class = "Druid", spec = "Feral Tank" }, { class = "Paladin", spec = "Retribution" } } },
	{ key = "tclap", name = "Thunder Clap", kind = "debuff", icon = "Spell_Nature_ThunderClap", by = { { class = "Warrior" } } },
	{ key = "hitred", name = "Scorpid Sting or Insect Swarm", kind = "debuff", icon = "Ability_Hunter_CriticalShot", by = { { class = "Hunter" }, { class = "Druid", spec = "Balance" } } },
	{ key = "jow", name = "Judgement of Wisdom", kind = "debuff", icon = "Spell_Holy_RighteousnessAura", by = { { class = "Paladin" } } },
	{ key = "jol", name = "Judgement of Light", kind = "debuff", icon = "Spell_Holy_HealingAura", by = { { class = "Paladin" } } },
	{ key = "jotc", name = "Judgement of the Crusader", kind = "debuff", icon = "Spell_Holy_HolySmite", by = { { class = "Paladin" } } },
	{ key = "weaving", name = "Shadow Weaving", kind = "debuff", icon = "Spell_Shadow_BlackPlague", by = { { class = "Priest", spec = "Shadow" } } },
	{ key = "scorch", name = "Fire Vulnerability", kind = "debuff", icon = "Spell_Fire_SoulBurn", by = { { class = "Mage", spec = "Fire" } } },
	{ key = "wchill", name = "Winter's Chill", kind = "debuff", icon = "Spell_Frost_ChillingBlast", by = { { class = "Mage", spec = "Frost" } } },
}

local function Brings(entry, class, spec)
	for _, by in ipairs(entry.by) do
		if by.class == class and (not by.spec or by.spec == spec) then return true end
	end
	return false
end

-- Who brings each buff among the players in places first to last: { [key] = { names } }
function Comp.Buffs(rows, first, last, kind)
	local out = {}
	for i = first or 1, last or #rows do
		local row = rows[i]
		if row and row.p then
			local class, spec = ns.Store.ClassOf(row.p) or row.pc, ns.Store.RowSpec(row)
			for _, entry in ipairs(Comp.BUFFS) do
				if (not kind or entry.kind == kind or (kind == "raid" and entry.kind == "debuff")) and Brings(entry, class, spec) then
					out[entry.key] = out[entry.key] or {}
					table.insert(out[entry.key], row.p)
				end
			end
		end
	end
	return out
end

function Comp.Entry(key)
	for _, entry in ipairs(Comp.BUFFS) do
		if entry.key == key then return entry end
	end
end

-- Who can bring it, for a buff nobody in the team does
function Comp.Providers(entry)
	local parts = {}
	for _, by in ipairs(entry.by) do parts[#parts + 1] = by.spec and (by.spec .. " " .. by.class:lower()) or by.class end
	return table.concat(parts, ", ")
end

-- The raid as the game has it: full names, the group each is in and the raid index
local function Full(unit)
	local first, surname = UnitName(unit)
	if type(first) ~= "string" or first == "" or ns.IsSecret(first) then return nil end
	return (type(surname) == "string" and surname ~= "" and not ns.IsSecret(surname)) and (first .. " " .. surname) or first
end

local function Raid()
	local list = {}
	for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
		local name = Full("raid" .. i)
		local _, _, group = GetRaidRosterInfo(i)
		if name and type(group) == "number" then list[#list + 1] = { name = name, index = i, group = group } end
	end
	return list
end

-- Leader or assistant: only they may invite into a group or move people in it
local function MayLead()
	if not (IsInGroup and IsInGroup()) then return true end
	if UnitIsGroupLeader and UnitIsGroupLeader("player") then return true end
	return IsInRaid and IsInRaid() and UnitIsGroupAssistant and UnitIsGroupAssistant("player") or false
end

local function Convert()
	local convert = (C_PartyInfo and C_PartyInfo.ConvertToRaid) or ConvertToRaid
	if convert then pcall(convert) end
end

-- Invites
-- A party holds five, so four go out first; the rest once someone has come and the party is a raid.
-- A new Invite replaces one still going.

local run = 0
local inviteTicker
local function StopInvites()
	if inviteTicker then inviteTicker:Cancel() inviteTicker = nil end
end

-- Invites the team's players who are online and not in the group yet. Returns how many will be invited
-- and how many are offline, or nil and why not.
function Comp.Invite(rows)
	if not MayLead() then return nil, "Only the raid leader or an assistant can invite." end
	local here = ns.Group()
	local me, list, offline = ns.Me(), {}, 0
	for _, row in ipairs(rows or {}) do
		local name = row.p
		if name and name ~= me and not here[name] then
			local m = ns.roster[name]
			-- Someone outside the guild may be online: the game alone knows
			if m and not m.online then offline = offline + 1 else list[#list + 1] = name end
		end
	end
	if #list == 0 then return 0, offline end
	local count = #list
	run = run + 1
	local mine, firstOut = run, false
	StopInvites()
	local function Tick()
		if mine ~= run then return end
		if #list == 0 then return StopInvites() end
		local inGroup, inRaid = IsInGroup and IsInGroup(), IsInRaid and IsInRaid()
		if inRaid then
			while #list > 0 do ns.UI.Invite(table.remove(list, 1)) end
			return StopInvites()
		end
		local size = GetNumGroupMembers and GetNumGroupMembers() or 0
		if inGroup and not firstOut and size + #list <= 5 then
			while #list > 0 do ns.UI.Invite(table.remove(list, 1)) end
			return StopInvites()
		end
		if inGroup then
			-- A party: the leader makes it a raid first, as a sixth could not come in
			if UnitIsGroupLeader and UnitIsGroupLeader("player") then Convert() end
			return
		end
		if not firstOut then
			firstOut = true
			for _ = 1, math.min(4, #list) do ns.UI.Invite(table.remove(list, 1)) end
		end
	end
	Tick()
	if #list > 0 and C_Timer and C_Timer.NewTicker then
		inviteTicker = C_Timer.NewTicker(1, Tick)
		-- Whoever has not been sent an invite within two minutes is left; a newer Invite keeps its own
		C_Timer.After(120, function() if mine == run then StopInvites() end end)
	end
	return count, offline
end

-- Sorting
-- Places 1-5 are group 1, 6-10 group 2 and so on. One move at a time, as the game sends each to the
-- server and tells the raid afterwards.

local sortTicker
-- The next move: someone into the group they belong in, or a swap with someone there who does not.
-- Returns false when nothing is left to move.
function Comp.NextMove(raid, want)
	local count = {}
	for _, m in ipairs(raid) do count[m.group] = (count[m.group] or 0) + 1 end
	for _, m in ipairs(raid) do
		local to = want[m.name]
		if to and m.group ~= to then
			if (count[to] or 0) < 5 then return { set = m.index, group = to, name = m.name, to = to } end
			for _, x in ipairs(raid) do
				if x.group == to and want[x.name] ~= to then return { swap = m.index, with = x.index, name = m.name, to = to } end
			end
		end
	end
	return false
end

-- Moves the raid's members into the groups their places say. Returns true, or nil and why not.
function Comp.Sort(rows, onDone)
	if not (IsInRaid and IsInRaid()) then return nil, "You are not in a raid." end
	if not MayLead() then return nil, "Only the raid leader or an assistant can move players between groups." end
	if InCombatLockdown and InCombatLockdown() then return nil, "Groups cannot be changed in combat." end
	local want = {}
	for i, row in ipairs(rows or {}) do
		if row.p then want[row.p] = math.ceil(i / 5) end
	end
	if sortTicker then sortTicker:Cancel() end
	local steps, tries, pending = 0, {}, nil
	local function Finish(stopped)
		if sortTicker then sortTicker:Cancel() sortTicker = nil end
		local stuck = 0
		for _, m in ipairs(Raid()) do if want[m.name] and want[m.name] ~= m.group then stuck = stuck + 1 end end
		if onDone then
			onDone(stuck == 0 and not stopped, stopped or (stuck > 0 and (stuck == 1 and "1 player could not be moved." or (stuck .. " players could not be moved."))) or nil)
		end
	end
	local function Step()
		steps = steps + 1
		if InCombatLockdown and InCombatLockdown() then return Finish("Stopped: you are in combat.") end
		local raid = Raid()
		-- The game moves a player only once the server has: wait for the last move to show, for two
		-- seconds at most, so it is never sent twice and undone
		if pending then
			local moved = false
			for _, m in ipairs(raid) do if m.name == pending.name and m.group == pending.to then moved = true end end
			if not moved and steps - pending.at < 5 then return end
			pending = nil
		end
		local move = Comp.NextMove(raid, want)
		if not move or steps > 200 then return Finish() end
		-- A move the game did not make is tried a few times, then left
		local key = (move.set or move.swap) .. ":" .. (move.group or move.with)
		tries[key] = (tries[key] or 0) + 1
		if tries[key] > 3 then return Finish() end
		pending = { name = move.name, to = move.to, at = steps }
		if move.set then pcall(SetRaidSubgroup, move.set, move.group) else pcall(SwapRaidSubgroup, move.swap, move.with) end
	end
	sortTicker = C_Timer.NewTicker(0.4, Step)
	Step()
	return true
end
