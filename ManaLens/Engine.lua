local _,ns=...
local unpack=unpack or table.unpack

local function clean(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|T.-|t",""):gsub("|A.-|a",""))
end

-- Number positions come from each spell rank's localized description. Amounts
-- are the live client values (already adjusted for rank, level and stats).
local commaDecimal={deDE=true,frFR=true,esES=true,esMX=true,ptBR=true,ruRU=true}
local function numbers(text,locale)
    local out={}
    if commaDecimal[locale] then
        text=text:gsub("(%d)\194\160(%d)","%1%2"):gsub("(%d)\226\128\175(%d)","%1%2")
    end
    for raw in text:gmatch("%d[%d,%.]*") do
        raw=raw:gsub("[,%.]+$","")
        if commaDecimal[locale] then raw=raw:gsub("%.",""):gsub(",",".") else raw=raw:gsub(",","") end
        local n=tonumber(raw)
        if not n then return nil end
        out[#out+1]=n
    end
    return out
end

local function duration(text)
    local token=text:match("持续%s*([%d%.]+)%s*秒") or text:match("([%d%.]+)%s*秒内")
    if not token then
        text=text:lower()
        token=text:match("for%s+([%d%.]+)%s*sec") or text:match("over%s+([%d%.]+)%s*sec")
            or text:match("lasts%s+([%d%.]+)%s*sec")
    end
    return tonumber(token)
end

local function resolveSlot(v,env)
    while type(v)=="table" do
        local t,id,index=v[1],v[2]
        if t=="r" then
            local node=ns.spellTalentNodes[id]
            index=node and env.talentRank and env.talentRank(node)
        elseif t=="s" then
            local active=env.known and env.known(id)
            if active~=nil then index=active and 1 or 0 end
        else
            local active=env.aura and env.aura(id)
            if active~=nil then index=active and 1 or 0 end
        end
        if index==nil then return nil,false end
        v=v[3+index]
    end
    return v,true
end

local function critFactor(school,rules,env)
    local crit=env.crit and env.crit(school)
    if type(crit)~="number" then return nil end
    local add,scale,bonus=0,1,1
    for _,r in ipairs(rules or {}) do
        local id,op,values,node,passive,index,fixed=unpack(r,1,7)
        local v
        if node then
            local rank=env.talentRank and env.talentRank(node)
            if rank and rank>0 and (passive or (env.aura and env.aura(id))) then v=values[rank] end
        else
            local source=env.modifierSources
            local state
            if type(source)=="function" then state=source(id)
            elseif type(source)=="table" then state=source[id] end
            if state then
                v=state.points and state.points[index]
                if type(v)~="number" then
                    if not fixed or (state.kind=="buff" and state.stacks==nil) or (state.stacks or 0)>1 then
                        return nil
                    end
                    v=values[1]
                end
            end
        end
        if v then
            if op==1 then add=add+v
            elseif op==2 then scale=scale*(1+v/100)
            elseif op==3 then bonus=bonus+v/100 end
        end
    end
    local chance=math.max(0,math.min(1,(crit+add)*scale/100))
    return 1+chance*.5*bonus
end

local function shield(text)
    local matched
    for _,unit in ipairs({"点伤害","点火焰伤害","点冰霜伤害"}) do
        for amount in text:gmatch("吸收%s*(%d[%d,%.]*)%s*"..unit) do
            if matched then return nil end
            matched=tonumber((amount:gsub(",","")))
        end
    end
    return matched and {absorb=matched} or nil
end

-- A result is for a full cast on a single target. Alternative damage/healing
-- effects (e.g. Penance) deliberately have separate totals. Most periodic
-- descriptions already state the full duration total: multiply only when the
-- spell data explicitly identify a per-tick or fixed number-of-hits amount.
function ns.calculate(id,text,env)
    local row=ns.rows[id]
    if not row or type(text)~="string" or type(env)~="table" then return nil end
    local locale=env.locale
    local loc=ns.localizedSlots[locale]
    if not loc and locale~="enUS" and locale~="enGB" then return nil end
    text=clean(text)
    if locale=="zhCN" and ns.semanticAbsorb[id] then return shield(text) end
    local slots=loc and loc[id]
    if slots==false then return nil end
    local nums=numbers(text,locale)
    if not nums or #nums~=(slots and slots[1] or row[1]) then return nil end
    local out={}
    for i=2,#row do
        local part=row[i]
        local english,known=resolveSlot(part[2],env)
        if not known then return nil end
        if english then
            local slot=slots and slots[i] or english
            local low,high=nums[slot],nums[slot+(part[4] or 1)-1]
            if not low or not high or high<low then return nil end
            local count=part[5] or 1
            if part[6] then
                local seconds=duration(text)
                if not seconds or seconds<=0 then return nil end
                local every,readable=resolveSlot(part[6],env)
                if not readable or not every or every<=0 then return nil end
                count=seconds/every
                if count~=math.floor(count) then return nil end
            end
            local factor=1
            if part[1]~="absorb" then
                factor=critFactor(part[3],part[7] and part[7][english],env)
                if not factor then return nil end
            end
            out[part[1]]=(out[part[1]] or 0)+(low+high)*.5*count*factor
        end
    end
    return next(out) and out or nil
end
