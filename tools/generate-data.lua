-- Offline regeneration: lua tools/generate-data.lua <InfiniteSpellInsight addon directory> > ManaLens/Data.lua
-- Only run against trusted sources. Never run by the WoW client.
local src=assert(arg[1], "expected the source addon directory").."/"
local D={Game={localSpellName=function(_,name) return name end}}
local function loadSource(name) assert(loadfile(src..name..".lua"))("InfiniteSpellInsight",D) end
local locale="enUS"
function GetLocale() return locale end
for _,name in ipairs({"SpellParts","Schools","Database","Talents"}) do loadSource(name) end

-- Serialize these simple data tables deterministically, including holes in
-- conditional talent branches. Reuse identical tables across spell ranks.
local function keys(t)
    local k={}; for i in pairs(t) do k[#k+1]=i end; table.sort(k); return k
end
local pool,defs={},{}
local function ref(v)
    if type(v)=="string" then return string.format("%q",v) end
    if type(v)~="table" then return tostring(v) end
    local s,nextIndex={},1
    for _,k in ipairs(keys(v)) do
        local prefix=""
        if k==nextIndex then nextIndex=nextIndex+1 else prefix="["..ref(k).."]=" end
        s[#s+1]=prefix..ref(v[k])
    end
    local literal="{"..table.concat(s,",").."}"
    if not pool[literal] then
        local i=#defs+1
        pool[literal]="t["..i.."]"
        defs[i]=pool[literal].."="..literal
    end
    return pool[literal]
end

-- These spellmods are absent from the character's school-wide crit panel.
-- Pre-match their masks to both parent and triggered effect IDs offline.
local changes={}
local function collectRules(input,observed)
    for _,id in ipairs(keys(input)) do
        local r=input[id]
        if r.scope~="wand" and (not observed or not D.talentRules[id]) then
            for _,e in ipairs(r.effects) do
                local op=(e.op==7 and (e.aura==107 and 1 or e.aura==108 and 2))
                    or (e.op==15 and e.aura==108 and 3)
                if op then
                    local data={id,op,e.values}
                    if observed then
                        data[6],data[7]=e.index,e.fixed
                    else
                        data[4],data[5]=r.node,r.passive
                    end
                    changes[#changes+1]={effect=e,data=data,observed=observed}
                end
            end
        end
    end
end
collectRules(D.talentRules,false)
collectRules(D.observedRules,true)

local function intersects(a,b)
    for i=1,4 do
        local x,y=a[i] or 0,b[i] or 0
        -- Masks are 32-bit values, including the unsigned sign bit.
        for bit=1,32 do
            if x==0 or y==0 then break end
            if x%2==1 and y%2==1 then return true end
            x,y=math.floor(x/2),math.floor(y/2)
        end
    end
    return false
end
local matched={}
local function matches(sid,change,index)
    if not matched[sid] then matched[sid]={} end
    if matched[sid][index]==nil then
        local family=D.spellFamilies[sid]
        matched[sid][index]=family and family.family==change.effect.family
            and intersects(family.mask,change.effect.mask) or false
    end
    return matched[sid][index]
end
local observed={}
local function effectRules(id,slot)
    local extra=D.baseValues[id] and D.baseValues[id][slot]
    local out={}
    for i,change in ipairs(changes) do
        local use=matches(id,change,i)
        if not use then
            for _,child in ipairs(extra and extra.spellIDs or {}) do
                if matches(child,change,i) then use=true; break end
            end
        end
        if use then
            out[#out+1]=change.data
            if change.observed then observed[change.data[1]]=true end
        end
    end
    return #out>0 and out or nil
end
local function slotValues(v,out)
    if type(v)=="table" then
        for k,branch in pairs(v) do if k>=3 then slotValues(branch,out) end end
    elseif type(v)=="number" then out[v]=true end
end

local rows={}
for _,id in ipairs(keys(D.spellParts)) do
    local entry=D.spellParts[id]
    local profile=D.Talents.profiles[id]
    if profile and profile.staticAbsorb and #entry==2 then
        entry={entry[1],entry[2],{"absorb",slot=1,sp=0}}
    end
    local row,valid={entry[2]},#entry>2
    for i=3,#entry do
        local p=entry[i]
        local school=p.school or D.spellSchool(nil,id)
        if (p[1]~="damage" and p[1]~="heal" and p[1]~="absorb") or p.pct or p.hidden
            or p.label or not (p.sp or p.heal) or not p.slot or (not school and p[1]~="absorb") then
            valid=false; break
        end
        -- Every eligible amount already includes spell power in the live
        -- description. Fail this rebuild if that upstream assumption changes.
        assert(not p.add, "needs explicit spell power addition on "..id)
        local modifiers,slots={},{}
        slotValues(p.slot,slots)
        if p[1]~="absorb" then
            for _,slot in ipairs(keys(slots)) do modifiers[slot]=effectRules(id,slot) end
        end
        row[#row+1]={p[1],p.slot,school,p.n,p.hits,p.perTick and p.every or nil,next(modifiers) and modifiers or nil}
    end
    if valid then rows[id]=row end
end
local top={}
local function assign(name,data)
    top[#top+1]="ns."..name.."="..ref(data)
end
assign("rows",rows)
assign("spellTalentNodes",D.spellTalentNodes)
assign("observedRules",observed)
local passives,enchants={},{}
for _,id in ipairs(D.passiveModifierCandidates) do
    if observed[id] then passives[#passives+1]=id end
end
for enchant,list in pairs(D.enchantModifiers) do
    local picked={}
    for _,id in ipairs(list) do if observed[id] then picked[#picked+1]=id end end
    if #picked>0 then enchants[enchant]=picked end
end
assign("passiveModifierCandidates",passives)
assign("enchantModifiers",enchants)
local semantic={[17]=true}
for id,p in pairs(D.Talents.profiles) do if p.semanticAbsorb then semantic[id]=true end end
assign("semanticAbsorb",semantic)
-- Each translation uses its own slot ordering. Keep explicit unsupported
-- entries (false), so a changed description never falls back to slot one.
local locales={}
for _,code in ipairs({"deDE","frFR","esES","esMX","ptBR","koKR","zhCN","zhTW","ruRU"}) do
    locale=code
    loadSource("SpellParts")
    local slots={}
    for id,value in pairs(D.spellSlots) do if rows[id] then slots[id]=value end end
    locales[code]=slots
end
assign("localizedSlots",locales)
io.write("-- Generated from InfiniteSpellInsight 1.0.1 (Forever client tables 1.60.1.70938).\n",
    "-- Spell description slots and schools adapted from PrettyTooltip; see LICENSE-PrettyTooltip.\n",
    "-- Regenerate with tools/generate-data.lua. Shared tables are read-only.\n",
    "local _,ns=...\nlocal t={}\n",table.concat(defs,"\n"),"\n",table.concat(top,"\n"),"\n")
