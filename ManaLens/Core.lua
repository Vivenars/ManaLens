local _, ns = ...
local schoolIndex = { Holy = 2, Fire = 3, Nature = 4, Frost = 5, Shadow = 6, Arcane = 7 }
local zh = GetLocale() == 'zhCN'
local labels = {
    { 'damage', zh and '每点法力 → 伤害（含暴击）' or 'Damage per mana (incl. crit)', 1, .64, .38 },
    { 'heal', zh and '每点法力 → 治疗（含暴击）' or 'Healing per mana (incl. crit)', .50, .92, .62 },
    { 'absorb', zh and '每点法力 → 吸收' or 'Absorption per mana', .52, .79, 1 },
}

local function public(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end
local function call(fn, ...)
    if type(fn) ~= 'function' then return nil end
    local ok, value = pcall(fn, ...)
    if ok then return public(value) end
end
local function finite(v)
    return type(v) == 'number' and v >= 0 and v < math.huge
end

-- A zero-priced mana row is meaningful. A missing row or a per-second
-- price does not give us the cost of a complete cast.
function ns.manaCost(id)
    local costs = call(C_Spell and C_Spell.GetSpellPowerCost, id)
    if type(costs) ~= 'table' then return nil end
    local total
    for _, row in ipairs(costs) do
        if type(public(row)) ~= 'table' then return nil end
        local resource = public(row.type)
        if resource == nil then return nil end
        if resource == 0 then
            local required = public(row.requiredAuraID)
            if not finite(required) then return nil end
            local active = required == 0 or public(row.hasRequiredAura)
            if type(active) ~= 'boolean' then return nil end
            if active then
                local cost, recurring = public(row.cost), public(row.costPerSec)
                if not finite(cost) or recurring ~= 0 then return nil end
                total = (total or 0) + cost
            end
        end
    end
    return total
end

local function playerKnows(id)
    return call(C_SpellBook and C_SpellBook.IsSpellKnown, id) or call(IsPlayerSpell, id) or false
end
local function hasAura(id)
    return call(C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID, id) ~= nil
end

local function modifierReader()
    -- The engine asks only for outside effects whose crit rules match this
    -- spell. Most spells never require an inventory or aura scan.
    local enchants
    return function(id)
        local buff = call(C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID, id)
        if buff then
            local points = {}
            local raw = public(buff.points)
            if type(raw) == 'table' then
                for i = 1, 3 do points[i] = public(raw[i]) end
            end
            return { kind = 'buff', stacks = public(buff.applications), points = points }
        end
        if playerKnows(id) then
            if call(C_Spell and C_Spell.IsSpellPassive, id) then
                return { kind = 'passive', stacks = 0 }
            end
            for _, sid in ipairs(ns.passiveModifierCandidates or {}) do
                if sid == id then return { kind = 'passive', stacks = 0 } end
            end
        end
        if next(ns.enchantModifiers or {}) == nil then return end
        if not enchants then
            enchants = {}
            for slot = 1, 19 do
                local link = call(GetInventoryItemLink, 'player', slot)
                local enchant = type(link) == 'string' and tonumber(link:match('item:%d+:(%d+)'))
                for _, sid in ipairs(ns.enchantModifiers[enchant] or {}) do
                    enchants[sid] = (enchants[sid] or 0) + 1
                end
            end
        end
        if enchants[id] then return { kind = 'enchant', stacks = enchants[id] } end
    end
end

local function makeEnv()
    local config = call(C_ClassTalents and C_ClassTalents.GetActiveConfigID)
    local ranks = {}
    local function nodeRank(nodeID)
        if not nodeID then return nil end
        if ranks[nodeID] ~= nil then return ranks[nodeID] end
        local node = config and call(C_Traits and C_Traits.GetNodeInfo, config, nodeID)
        ranks[nodeID] = (node and public(node.activeRank)) or 0
        return ranks[nodeID]
    end
    return {
        locale = call(GetLocale),
        talentRank = nodeRank, known = playerKnows, aura = hasAura,
        modifierSources = modifierReader(),
        crit = function(school)
            local index = schoolIndex[school]
            return index and call(GetSpellCritChance, index)
        end,
    }
end

local function fullAddonEnabled()
    local loaded = call(C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded, 'InfiniteSpellInsight')
    return loaded and (not InfiniteSpellInsightDB or InfiniteSpellInsightDB.enabled ~= false)
end

function ns.render(tooltip, id)
    if not finite(public(id)) or not ns.rows[id] or fullAddonEnabled() then return end
    local mana = ns.manaCost(id)
    if mana == nil then return end
    local text = call(C_Spell and C_Spell.GetSpellDescription, id)
    if type(text) ~= 'string' or text == '' then
        call(C_Spell and C_Spell.RequestLoadSpellData, id)
        return
    end
    local totals = ns.calculate(id, text, makeEnv())
    if not totals then return end
    for _, row in ipairs(labels) do
        local amount = totals[row[1]]
        if finite(amount) then
            if mana == 0 then
                tooltip:AddDoubleLine(zh and '法力消耗' or 'Mana cost', zh and '当前免费' or 'Free', .68, .82, 1, 1, 1, 1)
                return
            end
            tooltip:AddDoubleLine(row[2], string.format('%.3f', amount / mana),
                row[3], row[4], row[5], 1, 1, 1)
        end
    end
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Spell, function(tooltip, data)
        if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
        if tooltip.GetPrimaryTooltipData then
            local primary = call(tooltip.GetPrimaryTooltipData, tooltip)
            if primary and primary ~= data then return end
        end
        if type(public(data)) ~= 'table' then return end
        -- Combat restrictions may also protect nested fields. Leave Blizzard's
        -- tooltip alone whenever the client does not expose the required values.
        pcall(ns.render, tooltip, public(data.id))
    end)
end
