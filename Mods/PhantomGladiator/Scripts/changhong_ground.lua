-- A hit montage can outlast Chang Hong's fall-safety freeze in the arena. Let the
-- original script give gravity back when his own capsule has a nearby walkable floor.
local U=require('ue_observe')
local Ground={actorPath='/PBZCombatAsset/ActorData/Mobs/053_ChangHong_P2/BP_Monster_ChangHong_P2.BP_Monster_ChangHong_P2_C'}
local SCRIPT='/SGameAI/Core/AIScript/AIScript_GroundCheck.AIScript_GroundCheck_C'
local EFFECT='/SGameAI/GameplayEffect/GE_GroundCheckFailed.GE_GroundCheckFailed_C'
local LIB='/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary'
local BLOCK='AI.DisableCombatAI'
local PROTECTED={'AI.DisableGroundCheck','Ability.Action','CharacterState.AbilityState.ChangHong.P2.Synergy'}
local function call(o,method,...)
    if not U.valid(o) then return nil end
    local args={...}
    local ok,value=pcall(function()return o[method](o,table.unpack(args))end)
    if ok then return U.unwrap(value) end
end
local function classPath(o)
    local name=call(call(o,'GetClass'),'GetFullName')
    return type(name)=='string' and name:match('^%S+ (/.+)$') or nil
end
local function same(a,b)
    local key=U.key(a)
    return key~=nil and key==U.key(b)
end
local function state(ai)
    local t=U.struct(U.field(ai,'CurrentStateTag'),'TagName')
    if type(t)=='string' then return t end
    local ok,label=pcall(function()return t:ToString()end)
    if ok then return label end
end
local function effectActive(asc,id)
    local list=U.array(call(asc,'GetActiveEffects',{}))
    if not list then return nil end
    for _,handle in ipairs(list)do
        local value=U.struct(handle,'Handle')
        if type(value)~='number' then return nil end
        if value==id then return true end
    end
    return false
end
local function still(cmc)
    local v=U.field(cmc,'Velocity')
    local ok,x,y,z=pcall(function()return v.X,v.Y,v.Z end)
    return ok and type(x)=='number' and type(y)=='number' and type(z)=='number' and x*x+y*y+z*z<=1
end
local function ownedScript(ai,actor,asc,cmc)
    for _,s in ipairs(U.array(U.field(ai,'SpawnedAIScripts')) or {})do
        if classPath(s)==SCRIPT and same(U.field(s,'Pawn'),actor) and same(U.field(s,'AIComponent'),ai)
            and same(U.field(s,'AbilitySystemComponent'),asc) and same(U.field(s,'CMC'),cmc) then return s end
    end
end
local function flag(v)return v==true or v==1 end
local function nearFloor(cmc,at)
    if not at then return nil end
    local floor={}
    local ok=pcall(function()cmc:K2_FindFloor({X=at.X,Y=at.Y,Z=at.Z},floor)end)
    if not ok or not flag(U.struct(floor,'bBlockingHit')) or not flag(U.struct(floor,'bWalkableFloor')) then return nil end
    local measure=flag(U.struct(floor,'bLineTrace')) and 'LineDist' or 'FloorDist'
    local distance=U.struct(floor,measure)
    if type(distance)=='number' and distance>=0 and distance<=40 then return distance end
end
function Ground.new(options)
    local self={}
    local lines=0
    local function count(asc,tag)return call(asc,'GetGameplayTagCount',{TagName=options.name(tag)})end
    local function frozen(ai,asc,cmc)
        if U.field(cmc,'MovementMode')~=5 or not still(cmc) or count(asc,BLOCK)~=1 then return false end
        local s=state(ai)
        if s~='AI.State.Idle' and s~='AI.State.Search' then return false end
        for _,tag in ipairs(PROTECTED)do if count(asc,tag)~=0 then return false end end
        return true
    end
    function self:resume(actor,path,current)
        if path~=Ground.actorPath then return false end
        local cmc=U.field(actor,'CharacterMovement')
        -- No candidate and no engine query. Let the arena keep its ordinary ground-maintenance cost.
        if U.field(cmc,'MovementMode')~=5 then return nil end
        local ai,asc,world=options.aiOf(actor),U.field(actor,'AbilitySystemComponent'),options.world()
        if not same(U.field(ai,'Pawn'),actor) or not frozen(ai,asc,cmc) or classPath(actor)~=path or not U.inWorld(actor,world) then return false end
        local script=ownedScript(ai,actor,asc,cmc)
        local handle=U.field(script,'GroundCheckFailedHandle')
        local id=U.struct(handle,'Handle')
        if type(id)~='number' or id<0 or id%1~=0 or effectActive(asc,id)~=true then return false end
        local lib=options.find(LIB)
        if classPath(call(lib,'GetGameplayEffectFromActiveEffectHandle',handle))~=EFFECT then return false end
        local distance=nearFloor(cmc,options.location(actor))
        if not distance or not current() or not same(world,options.world()) or not U.inWorld(actor,world)
            or not same(cmc,U.field(actor,'CharacterMovement')) or not same(ai,options.aiOf(actor))
            or not same(asc,U.field(actor,'AbilitySystemComponent')) or not frozen(ai,asc,cmc)
            or not same(script,ownedScript(ai,actor,asc,cmc))
            or U.struct(U.field(script,'GroundCheckFailedHandle'),'Handle')~=id or effectActive(asc,id)~=true then return false end
        -- The native method removes only GroundCheckFailedHandle, stops its timer and resumes falling.
        -- Its return is void. Report the movement and effect readback separately from subsequent combat.
        call(script,'StopGroundCheckAndResumeFalling')
        local mode,blocked=U.field(cmc,'MovementMode'),count(asc,BLOCK)
        local resolved=(mode==3 or mode==1 or mode==2) and blocked==0 and effectActive(asc,id)==false
            and U.struct(U.field(script,'GroundCheckFailedHandle'),'Handle')==-1
        if lines<20 then
            lines=lines+1
            options.log(('[OnGround] 长鸿原版地面检查 actor=%s 句柄=%d 脚下距离=%.1f 模式=%s 封锁=%s 解冻读回=%s AI=%s')
                :format(tostring(call(actor,'GetFullName')),id,distance,tostring(mode),tostring(blocked),tostring(resolved),tostring(state(ai))))
        end
        return resolved,true
    end
    return self
end
return Ground
