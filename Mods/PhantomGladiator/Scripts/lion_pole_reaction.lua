-- Replay the NPC's own confirmed hit using the standing-on-pole timelines.
-- The player ability reads input and manipulates the shared pole area, so it is not granted to the NPC.
local U=require('ue_observe')
local Reaction={}
local DIR='/HuaShira/Characters/EliteBoss/LionDancer_P2/Hun_Anim/B/Hun_LionHead_B_'
local function clip(part)return DIR..part..'.Hun_LionHead_B_'..part end
local HIT_L={kind='hit',clip=clip('Hit_02'),finish=2.635851,idle=clip('Battle_Idle_R'),attack=clip('Attack_R')}
local HIT_R={kind='hit',clip=clip('Hit_01'),finish=3.346816,idle=clip('Battle_Idle_L'),attack=clip('Attack_L')}
local OFF={kind='break',clip=clip('JumpOut_R'),finish=2.533333}
local LEFT={[clip('Battle_Idle_L')]=true,[clip('Battle_Walk_Fwd_R')]=true,[clip('Dodge_F_R')]=true,
    [clip('Attack_L')]=true,[HIT_R.clip]=true}
local STRENGTH={['break']=true,counter=true,knockdown=true,launchback=true,normal=true}
-- Confirmed in AIScript_HitCounter_PBZ. Standing, get-up, execution and the generic
-- looping state are not new impacts.
local HARD_STATE={['characterstate.hitreact.state.normal.heavy']=true,
    ['characterstate.hitreact.state.normal.knockback']=true}
local LIB='/Script/SGameAI.Default__SGameAIFunctionLibrary'
local function call(o,method,...)
    if not U.valid(o)then return end
    local ok,value=pcall(function(...)return o[method](o,...)end,...)
    if ok then return U.unwrap(value) end
end
local function tagText(tag)
    local value=U.struct(tag,'TagName')
    if type(value)=='string' then return value end
    local ok,text=pcall(function()return value:ToString()end)
    if ok then return text end
end
local function same(a,b)local k=U.key(a);return k~=nil and k==U.key(b) end
local function position(pose)
    if pose then
        local ok,t=pcall(pose.position,pose)
        if ok and type(t)=='number' and t>=0 and t<math.huge then return t end
    end
end
-- The existing damage observer has already verified the pole projectile resource,
-- the same module and its owner across synchronous damage dispatch. Do not play
-- a pose in the callback, especially during a jump. Consume once on stable ground.
function Reaction.impact(seat,owner,target,before,after,now)
    if not seat.confirmed or not seat.duelHadSupport or seat.releasing or seat.failed
        or not seat.source or not seat.combat or not same(seat.source.actor,owner)
        or not same(seat.actor,target) or not same(seat.carrier,target)
        or type(now)~='number' or type(before)~='number' or type(after)~='number'
        or not (before>after and after>0) then return false end
    local state=seat.combat.poleReaction
    if not state or state.actor~=U.key(target) or state.world~=U.key(seat.world)
        or not U.inWorld(owner,seat.world) or not U.inWorld(target,seat.world) then return false end
    state.impact={at=now,owner=U.key(owner),before=before,after=after}
    return true
end
function Reaction.new(options)
    local self={}
    local name=options.fname or FName
    local find=options.find or StaticFindObject
    local lib
    local function count(asc,tag)
        return call(asc,'GetGameplayTagCount',{TagName=name(tag)})
    end
    local function boardOf(actor)
        local owner=U.field(actor,'Controller')
        if not U.valid(owner) then return nil,'无控制器' end
        local ai=U.field(owner,'SGameAIComponent')
        local aiOwner=call(ai,'GetOwner')
        if not same(aiOwner,owner) and not same(aiOwner,actor) then return nil,'AI归属未确认' end
        local board=U.field(ai,'BlackboardComponent')
        if same(call(board,'GetOwner'),owner) then return board,'同控制器' end
        return nil,'黑板归属未确认'
    end
    local function sample(state,actor,asc,now,source)
        local board,boardStatus=boardOf(actor)
        local bk=U.key(board)
        local payload
        if board then
            if not U.valid(lib) and type(find)=='function' then local ok,v=pcall(find,LIB);if ok then lib=v end end
            payload=call(lib,'GetValueAsObjectByTag',board,{TagName=name('AI.BlackboardKey.Object.LastHitPayloadObject')})
        end
        local pk=U.key(payload)
        local report=now and options.log and (state.reports or 0)<10 and (not state.nextReport or now>=state.nextReport)
        local cls=pk and U.className(payload)
        local target,origin
        if cls=='HitreactPostTakeHitEventPayload' or (pk and report) then
            target=U.key(U.field(payload,'Target'))
            origin=tagText(U.field(payload,'OriginStrength'))
        end
        local originKey=origin and origin:lower()
        local fresh=pk and state.board==bk and state.primed and (state.payload~=pk or
            cls=='HitreactPostTakeHitEventPayload' and state.payload==pk and state.tag~=nil and originKey~=nil
            and (state.tag~=originKey or state.target~=target))
        if state.board~=bk then state.payload=nil end
        if pk then state.payload=pk;state.tag=originKey;state.target=target end
        state.board=bk
        local native
        if fresh and cls=='HitreactPostTakeHitEventPayload' and target and originKey then
            native=false
            if target==state.actor and STRENGTH[(origin or ''):lower():match('^hitreact%.strength%.income%.([^%.]+)')] then native=origin end
        end
        -- AI.OnReceiveHit can store the explosion object itself, even if the
        -- native C++ hit did not dispatch the reflected damage observer.
        local before=state.hp
        state.hp=options.hp and options.hp(actor)
        if fresh and cls=='BP_PBZ_OverlapBullet_C' and source and not source.field
            and (source.team=='red' or source.team=='blue') and same(U.field(payload,'BulletOwnerAvatar'),source.actor)
            and type(before)=='number' and type(state.hp)=='number' and state.hp>0 and state.hp<before then
            local path=call(U.field(payload,'BulletData'),'GetFullName')
            local explosion='/PBZCombatAsset/ActorData/Mobs/LionDancer/BulletData/Prototype/BulletData_LionDancer_Explosion_Pole.BulletData_LionDancer_Explosion_Pole'
            if type(path)=='string' and path:match('^%S+ (/.+)$')==explosion then
                native='本场烈焰桩上爆炸 HP='..tostring(before)..'→'..tostring(state.hp)
            end
        end
        -- Some NPC boards never store the payload. A new strength animation task
        -- on the owned hit component together with the native hit phase is independent of HP / DOT.
        local hc=U.field(actor,'Hitreact Component')
        if not same(call(hc,'GetOwner'),actor) then hc=nil end
        if hc then
            local bound=U.field(hc,'AbilitySystem')
            if U.valid(bound) and not same(bound,asc) then hc=nil end
        end
        local task=U.key(U.field(hc,'StrengthAnimTask'))
        local hitState=tagText(call(hc,'GetCurrentHitState'))
        local phase=count(asc,'CharacterState.Hitreact.Phase.Act')
        local broken=count(asc,'CharacterState.Stand.Break')
        local ownComponent=state.primed and state.hc~=nil and state.hc==U.key(hc)
        local breakEdge=state.primed and state.broken==0 and type(broken)=='number' and broken>0
        local stateTag=hitState and hitState:lower()
        local newState=ownComponent and state.hitState and stateTag~=state.hitState and HARD_STATE[stateTag]
        local newTask=ownComponent and phase and phase>0 and task and task~=state.task
        if report then
            state.reports=(state.reports or 0)+1;state.nextReport=now+4
            local function val(v)return v==nil and '?' or tostring(v) end
            local hp=state.hp
            options.log('[LionPoleCombat] 受击采样 actor='..state.actor..' HP='..val(hp)..' 黑板='..boardStatus..'/'..val(bk)
                ..' 载荷ID='..val(pk)..' 类='..val(cls)..' Target='..val(target)..' OriginStrength='..val(origin)
                ..' 命中组件='..val(U.key(hc))..' 状态='..val(hitState)..' 动画任务='..val(task)..' 受击阶段='..val(phase)..' 破防='..val(broken))
        end
        if state.hc~=U.key(hc) then state.hitState=nil;state.task=nil end
        if stateTag then state.hitState=stateTag end
        if type(broken)=='number' then state.broken=broken end
        state.hc,state.primed=U.key(hc),true
        if task or phase==0 then state.task=task end
        if breakEdge then return native or '本人破防标签0→正',true end
        if native==false or (state.usedAt and pk==state.usedPayload and not fresh and now and now-state.usedAt<1) then return end
        if native then state.usedPayload,state.usedAt=pk,now end
        local why=native or (newState and hitState) or (newTask and '原生受击阶段与新受击动作')
        if why and type(broken)=='number' then return why,broken>0 end
    end
    local function identify(seat)
        local c=seat.combat
        if not c then return end
        local actor=seat.actor
        local asc=U.field(actor,'AbilitySystemComponent')
        if not U.inWorld(actor,seat.world) or not same(call(asc,'GetOwner'),actor) or not same(actor,seat.carrier) then
            c.poleReaction=nil
            return
        end
        local state=c.poleReaction
        if not state or state.actor~=U.key(actor) or state.asc~=U.key(asc) or state.world~=U.key(seat.world) then
            if not U.npcPath(actor) then return end
            state={actor=U.key(actor),asc=U.key(asc),world=U.key(seat.world)}
            c.poleReaction=state
        end
        return state,actor,asc
    end
    function self:prime(seat)
        local state,actor,asc=identify(seat)
        if state and not state.primed then sample(state,actor,asc) end
    end
    function self:tick(seat,now,playPose)
        if not seat.confirmed or type(now)~='number' then return end
        local state,actor,asc=identify(seat)
        if not state then return end
        local c=seat.combat
        local why,broken=sample(state,actor,asc,now,seat.source)
        local hit=state.impact
        state.impact=nil
        if hit and seat.source and hit.owner==U.key(seat.source.actor) and now>=hit.at and now-hit.at<=2.25 then
            local detail='同场烈焰桩上火球 HP='..tostring(hit.before)..'→'..tostring(hit.after)
            if options.log then options.log('[LionPoleCombat] 命中核实 actor='..state.actor..' '..detail) end
            if not why and type(state.broken)=='number' then why,broken=detail,state.broken>0 end
        end
        local active=state.active
        if why and active~=OFF then
            local which=broken and OFF or LEFT[c.clip] and HIT_L or HIT_R
            local ok=playPose(seat,which.clip,false)
            if ok and c.clip==which.clip and position(c.pose)~=nil then
                state.active,state.pose,state.started=which,c.pose,now
                if options.log then options.log('[LionPoleCombat] 桩上原版受击 actor='..state.actor..' 依据='..why..' 动作='..which.clip) end
                return which.kind
            end
            if options.log and (state.failedPoseReports or 0)<2 then
                state.failedPoseReports=(state.failedPoseReports or 0)+1
                options.log('[LionPoleCombat] 桩上受击动作未读回 actor='..state.actor..' 依据='..why..' 动作='..which.clip)
            end
            state.active,state.pose=nil,nil
            return broken and 'exit' or nil
        end
        if not active then return end
        local t=c.pose==state.pose and c.clip==active.clip and position(c.pose) or nil
        if t and t<active.finish and now>=state.started and now-state.started<5 then return active.kind end
        state.active,state.pose=nil,nil
        if active==OFF then return 'exit' end
        if t then
            c.poleIdle,c.poleShoot=active.idle,active.attack
            playPose(seat,c.poleIdle,true)
        end
        return 'done'
    end
    function self:clear(seat)
        if seat.combat then seat.combat.poleReaction,seat.combat.poleIdle,seat.combat.poleShoot=nil,nil,nil end
    end
    return self
end
return Reaction
