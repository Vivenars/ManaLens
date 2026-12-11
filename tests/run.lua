-- Run at the repository root: lua tests/run.lua
-- Synthetic inputs only. Load the shipping files in the client's TOC order.
local addon, ns = "ManaLens", {}
local crit, loaded, config = 20, false, 1
local ranks, handlers = {}, {}
local secret = {}
local texts = {
    [1042] = "治疗目标，恢复420到480点生命值。",
    [139] = "在15秒内恢复总计400点生命值。",
    [145] = "造成60到80点火焰伤害，并在6秒内额外造成10点伤害。",
    [5143] = "对目标造成每秒20点奥术伤害，持续5秒。",
    [8936] = "瞬间恢复300到350点生命值，并在21秒内再恢复350点生命值。",
    [402174] = "向目标发射圣光，对敌人造成20点神圣伤害，或为盟友恢复40点生命；持续2秒，每1秒引导一次。",
    [17] = "为目标施加护盾，吸收81点伤害。持续30秒。15秒内无法再次受到护盾保护。",
    [7812] = "牺牲虚空行者，吸收180点伤害，持续30秒。",
    [19443] = "牺牲虚空行者，吸收1,250点伤害，持续30秒。",
    [837] = "对目标造成90到110点冰霜伤害，并使其速度降低40%，持续5秒。",
    [20467] = "从圣印发动一次审判。",
    [21084] = "持续1分钟，每次挥击分别造成2或3点伤害，审判造成4到5点伤害。",
}
local function mana(cost, required, active, perSecond)
    return { type = 0, cost = cost, requiredAuraID = required or 0,
             hasRequiredAura = active or false, costPerSec = perSecond or 0 }
end
local costs = { mana(50) }
local requested
function GetLocale() return "zhCN" end
function issecretvalue(x) return rawequal(x, secret) end
function UnitLevel() return 40 end
function GetSpellCritChance(index) assert(index >= 2 and index <= 7); return crit end
function GetSpellBonusHealing() return 900 end
function GetSpellBonusDamage() return 900 end
function GetInventoryItemLink() return nil end
function IsPlayerSpell() return false end
C_UnitAuras = { GetBuffDataByIndex = function() end, GetPlayerAuraBySpellID = function() end }
C_SpellBook = { IsSpellKnown = IsPlayerSpell }
C_AddOns = { IsAddOnLoaded = function(name)
    return name == "InfiniteSpellInsight" and loaded
end }
C_ClassTalents = { GetActiveConfigID = function() return config end }
C_Traits = {
    GetConfigInfo = function() return {treeIDs={1}} end,
    GetTreeNodes = function()
        local ids = {}; for node in pairs(ranks) do ids[#ids+1] = node end; return ids
    end,
    GetNodeInfo = function(_, node) return {activeRank=ranks[node] or 0} end,
}
C_Spell = {
    GetSpellDescription = function(id) return texts[id] end,
    RequestLoadSpellData = function(id) requested=id end,
    GetSpellPowerCost = function() return costs end,
    GetSpellInfo = function(id) return {name=tostring(id)} end,
}
Enum = { TooltipDataType={Spell=1}, PowerType={Mana=0} }
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn)
    assert(kind == Enum.TooltipDataType.Spell); handlers[#handlers+1] = fn
end }
local function tooltip()
    return {
        lines={},
        AddLine=function(t, s) t.lines[#t.lines+1] = s end,
        AddDoubleLine=function(t, l, r) t.lines[#t.lines+1] = l .. " " .. r end,
    }
end
GameTooltip, ItemRefTooltip = tooltip(), tooltip()
local function boot()
    for line in io.lines(addon .. "/" .. addon .. ".toc") do
        local file = line:match("^%s*([%w_./-]+%.lua)%s*$")
        if file then assert(loadfile(addon .. "/" .. file))(addon, ns) end
    end
end
boot()
local n = 0
local function eq(actual, expected, label)
    assert(actual == expected, label .. " (expected " .. tostring(expected) .. ", got " .. tostring(actual) .. ")")
    n = n + 1
end
local function near(actual, expected, label)
    assert(type(actual) == "number" and math.abs(actual-expected) < 0.000001,
        label .. " (expected " .. tostring(expected) .. ", got " .. tostring(actual) .. ")")
    n = n + 1
end
local env = {
    locale="zhCN", crit=function() return crit end, talentRank=function(node) return ranks[node] or 0 end,
    known=IsPlayerSpell, aura=function() return false end, modifierSources={},
}
local function calc(id, text)
    return ns.calculate(id, text or texts[id], env)
end
local function hover(id, frame)
    local t = frame or GameTooltip
    t.lines = {"原始描述"}
    for _, fn in ipairs(handlers) do fn(t, {type=Enum.TooltipDataType.Spell,id=id}) end
    assert(t.lines[1] == "原始描述", "native tooltip was changed")
    return table.concat(t.lines, "\n")
end
local function has(line, literal) return line:find(literal, 1, true) ~= nil end
eq(#handlers,1,"single spell tooltip callback")
near(calc(1042).heal,495,"current heal range already includes spell power")
near(calc(139).heal,440,"HoT printed total counted once")
near(calc(145).damage,88,"fireball direct and periodic components")
near(calc(5143).damage,110,"channel per-second amount times duration")
near(calc(8936).heal,742.5,"direct plus HoT")
near(calc(402174).heal,132,"Penance heal is three bolts")
near(calc(402174).damage,66,"Penance damage is three bolts")
near(calc(17).absorb,81,"shield cannot crit")
crit=nil
near(calc(17).absorb,81,"shield without school crit")
near(calc(7812).absorb,180,"schoolless Sacrifice rank 1")
near(calc(19443).absorb,1250,"schoolless Sacrifice rank 6 with thousands separator")
eq(calc(1042),nil,"unavailable crit suppresses heal estimate")
crit=100
near(calc(1042).heal,675,"guaranteed crit")
crit=0
near(calc(1042).heal,450,"zero crit")
crit=20
near(calc(837).damage,110,"frost crit without talents")
ranks[105777]=5
near(calc(837).damage,120,"Ice Shards at full rank")
ranks[105777]=nil
eq(calc(145,texts[145].."新增属性5%。"),nil,"unknown description layout")
eq(calc(5143,"每段20点伤害，附近有5个目标。"),nil,"unknown channel duration")
eq(calc(17,"持续30秒，15秒内无法再次获得。"),nil,"shield text missing amount")
eq(calc(17,texts[17].."再吸收5点伤害。"),nil,"ambiguous shield amount")
eq(calc(20467),nil,"hidden proc has no complete amount")
eq(calc(21084),nil,"situational seal cannot be totaled")
eq(calc(987654,"100点伤害"),nil,"unknown rank skipped")
eq(ns.manaCost(1042),50,"normal single cost")
costs={mana(40),mana(30,10,false),mana(7,11,true),{type=3,cost=100,costPerSec=0,requiredAuraID=0}}
eq(ns.manaCost(1042),47,"conditional costs and non-mana resources")
costs={{type=3,cost=100,costPerSec=0,requiredAuraID=0}}
eq(ns.manaCost(1042),nil,"pure energy spell")
costs={}
eq(ns.manaCost(1042),nil,"no mana record")
costs={mana(50,0,false,4)}
eq(ns.manaCost(1042),nil,"per-second cost")
eq(hover(1042),"原始描述","no line for per-second cost")
costs={mana(40),mana(7,11,secret)}
eq(ns.manaCost(1042),nil,"protected aura gate on a second cost")
costs={mana(secret)}
eq(ns.manaCost(1042),nil,"protected mana amount")
eq(hover(1042),"原始描述","no line for protected mana amount")
costs={mana(0)}
eq(ns.manaCost(1042),0,"free cast distinguished from missing data")
eq(has(hover(1042),"免费"),true,"free cast indicator")
costs={mana(50)}
local body=hover(1042)
eq(has(body,"9.900"),true,"rendered heal divided by current cost")
eq(has(body,"治疗"),true,"healing identified")
eq(#GameTooltip.lines,2,"one compact row for a heal")
local dual=hover(402174,ItemRefTooltip)
eq(has(dual,"2.640") and has(dual,"1.320"),true,"alternative heal and damage kept separate")
eq(#ItemRefTooltip.lines,3,"two rows for Penance")
eq(has(hover(17),"1.620"),true,"shield efficiency")
eq(has(hover(17),"含暴击"),false,"shield not labelled as receiving crit")
eq(hover(1042,tooltip()),"原始描述","non-player tooltip left alone")
GameTooltip.GetPrimaryTooltipData=function() return {id=100,type=99} end
eq(hover(1042),"原始描述","embedded spell inside item tooltip left alone")
GameTooltip.GetPrimaryTooltipData=nil
local previousText=texts[1042]; texts[1042]=nil
eq(hover(1042),"原始描述","unavailable text leaves base tooltip intact")
eq(requested,1042,"missing spell data queued for loading")
texts[1042]=previousText
eq(has(hover(1042),"9.900"),true,"late spell data usable on next hover")
ranks[105777]=5
eq(has(hover(837),"2.400"),true,"live trait rank used for frost crit")
ranks[105777]=nil
eq(has(hover(837),"2.200"),true,"changed talents take effect on next hover")
local getAura=C_UnitAuras.GetPlayerAuraBySpellID
C_UnitAuras.GetPlayerAuraBySpellID=function(id)
    -- The spell API exposes the live magnitude in points, one per effect.
    if id==468512 then return {applications=1,points={10,40}} end
end
eq(has(hover(837),"2.420"),true,"buff with live crit chance and crit bonus")
C_UnitAuras.GetPlayerAuraBySpellID=function(id)
    if id==18550 then return {applications=1,points={5}} end
end
local buffed=hover(402174)
eq(has(buffed,"1.350") and has(buffed,"2.640"),true,"Penance buff targets only damage bolts")
C_UnitAuras.GetPlayerAuraBySpellID=getAura
local getItem=GetInventoryItemLink
function GetInventoryItemLink(unit,slot)
    if unit=="player" and slot==16 then return "|Hitem:1:6921:0:0:0:0|h[Test]|h" end
end
eq(has(hover(837),"2.300"),true,"equipped enchant changes crit bonus")
GetInventoryItemLink=getItem
eq(hover(secret),"原始描述","protected spell ID left alone")
eq(hover(123456),"原始描述","unsupported tooltip left alone")
loaded=true; InfiniteSpellInsightDB={enabled=true}
eq(hover(1042),"原始描述","full addon owns its tooltip when enabled")
InfiniteSpellInsightDB.enabled=false
eq(has(hover(1042),"9.900"),true,"standalone resumes when full addon disabled")
io.write(string.format("PASS %d assertions\n",n))
