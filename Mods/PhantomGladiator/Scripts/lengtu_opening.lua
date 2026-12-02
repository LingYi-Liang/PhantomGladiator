-- Leng Tu enters P1 while untargetable. Her native opening asks her AI to enter
-- combat; the opposing fighter must still wait for a targetable stage summon.
local U=require('ue_observe')
local M={path='/PBZCombatAsset/ActorData/Mobs/077_LengTu/BP_Monster_LengTu.BP_Monster_LengTu_C'}
local prefix='CharacterState.AbilityState.LengTu.'
local function call(o,m,...)
    if not U.valid(o) then return nil end
    local args={...}
    local ok,v=pcall(function()return o[m](o,table.unpack(args))end)
    if ok then return U.unwrap(v) end
end
local function same(a,b)local k=U.key(a);return k~=nil and k==U.key(b)end
function M.new(o)
    local lines,reported=0,{}
    return function(actor,enemy,current)
        local world=o.world()
        local function valid()
            return current() and not o.paused() and same(o.world(),world) and U.inWorld(actor,world)
                and U.inWorld(enemy,world) and not same(actor,enemy) and not same(enemy,o.player())
                and not same(actor,o.player()) and o.hostile(actor,enemy)==true
        end
        if not valid() or U.npcPath(actor)~=M.path then return false end
        local ai,asc=o.ai(actor),U.field(actor,'AbilitySystemComponent')
        local pc=U.field(actor,'Controller')
        if not same(U.field(pc,'Pawn'),actor) or not same(U.field(ai,'Pawn'),actor)
            or U.field(ai,'bAIStarted')~=true or call(U.field(pc,'BrainComponent'),'IsPaused')~=false then return false end
        local function waitFor(reason)
            local k=tostring(U.key(actor))..'|'..reason
            if lines<16 and not reported[k] then
                reported[k]=true;lines=lines+1
                o.log('[LengTuOpening] 暂缓首波进战 本体='..tostring(call(actor,'GetFullName'))..' 原因='..reason)
            end
            return false
        end
        local function count(t)return call(asc,'GetGameplayTagCount',{TagName=o.fname(t)})end
        local function state()return o.text(U.struct(U.field(ai,'CurrentStateTag'),'TagName')) end
        local function confirmed()
            local s=state()
            return type(s)=='string' and (s=='AI.State.Combat' or s:match('^AI%.State%.Combat%.'))
                and o.hasTarget(actor,enemy)==true
        end
        if (count(prefix..'Phase.P1') or 0)<=0 then return false end
        if confirmed() then return true end -- delayed native transition, do not issue it again
        local s=state()
        if s~='AI.State.Idle' and s~='AI.State.Search' then return waitFor('AI='..tostring(s)..'；当前敌人未确认') end
        for _,t in ipairs({'OffCombat','FirstTimeSummon','IsInvulnerable'}) do
            if (count(prefix..t) or 0)<=0 then return waitFor('未确认开场标记 '..t) end
        end
        for _,t in ipairs({'Phase.P2','Phase.P3','Phase.P4','Phase.P5','Phase.Final','EnableMetaAI'})do
            if count(prefix..t)~=0 then return false end
        end
        for _,t in ipairs({'Ability.Action','Ability.Executed','AI.DisableCombatAI'})do
            if count(t)~=0 then return waitFor('动作／封锁 '..t) end
        end
        local anim=call(U.field(actor,'Mesh'),'GetAnimInstance')
        if call(anim,'IsAnyMontagePlaying')~=false then return waitFor('蒙太奇占用或状态不可读') end
        if not valid() then return false end
        o.engage(actor,enemy)
        local ok=current(true) and same(o.world(),world) and same(o.ai(actor),ai) and confirmed()==true
        if lines<16 then
            lines=lines+1
            o.log('[LengTuOpening] P1原版进战 本体='..tostring(call(actor,'GetFullName'))..' 敌方='..tostring(call(enemy,'GetFullName'))
                ..' AI='..tostring(state())..' 同敌进战读回='..tostring(ok)..'；首波出生另行观察')
        end
        return ok
    end
end
return M
