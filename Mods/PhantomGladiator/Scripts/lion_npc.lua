-- Separate physical poles for NPC opponents. Only poles created here may be removed.
local U=require('ue_observe')
local LionNPC={}
local BOSS='/Game/RenewalContent/Actors/Mobs/Normal/BP_Monster_LionDancer_P2.BP_Monster_LionDancer_P2_C'
local POLE='/Game/RenewalContent/Actors/SpecialMove/Volume/BP_LionDancing_Pole_Base.BP_LionDancing_Pole_Base_C'
local ON_POLE='CharacterState.AbilityState.LionDancer.OnPole'
local PROTECTED={'CharacterState.Unselectable.Force.Perform','CharacterState.Stand.Invulnerable.Unselectable'}
local BUSY={'Ability.Action','CharacterState.InLevelSequence','CharacterState.Stand.Break',
    'CharacterState.Hitreact.State.Lying','AI.DisableCombatAI'}
local POLE_TOP=500.126801 -- the native wood mesh's local upper bound
local RETRY,SETTLE,HANDOFF=5,0.4,4
local MOTION_WARP='/Script/MotionWarping.MotionWarpingComponent'
local FIRST_START,FIRST_LAND=0.235649,1.044753
local JUMP_START,JUMP_LAND=0.513629,1.249791

local function call(object,method,...)
    if not U.valid(object) then return false end
    local ok,value=pcall(function(target,key,...)return target[key](target,...)end,object,method,...)
    return ok,U.unwrap(value)
end
local function same(a,b)
    local key=U.key(a)
    return key~=nil and key==U.key(b)
end
local function vector(value)
    local x,y,z=U.struct(value,'X'),U.struct(value,'Y'),U.struct(value,'Z')
    if type(x)=='number' and type(y)=='number' and type(z)=='number' then return {X=x,Y=y,Z=z} end
end
local function rotationOf(actor)
    local ok,value=call(actor,'K2_GetActorRotation')
    if not ok then return nil end
    local pitch,yaw,roll=U.struct(value,'Pitch'),U.struct(value,'Yaw'),U.struct(value,'Roll')
    if type(pitch)=='number' and type(yaw)=='number' and type(roll)=='number' then
        return {Pitch=pitch,Yaw=yaw,Roll=roll}
    end
end
local function distance2(a,b)
    return (a.X-b.X)^2+(a.Y-b.Y)^2
end
local function reachable(from,top,body)
    return from and top and distance2(from,top)<=1300^2 and math.abs(top.Z+body.half+3-from.Z)<=850
end
local function contains(list,actor)
    for _,value in ipairs(U.array(list) or {})do if same(value,actor) then return true end end
    return false
end

function LionNPC.new(options)
    local self={seats={},sources={}}
    local find=options.find or StaticFindObject
    local load=options.load or LoadAsset
    local name=options.fname or FName
    local combat=options.combat
    local loop=options.loop or LoopInGameThreadWithDelay
    local cancel=options.cancel or CancelDelayedAction
    local pickups={}
    local retryAt,waiting,failedFor={},{},{}
    local currentWorld,poleClass
    local function say(text)options.log('[LionNPC] '..text)end
    local function arenaSource(source)
        return source and source.field==false and (source.team=='red' or source.team=='blue')
    end
    local function arenaPole(seat)
        return arenaSource(seat.source) and seat.confirmed and seat.duelHadSupport
    end
    local function stopLandedShot(seat,discard)
        local watch=seat.landedShot
        if not watch then return end
        seat.landedShot=nil
        if watch.handle then pcall(cancel,watch.handle) end
        if discard and seat.combat and seat.combat.volley==watch.volley and watch.volley.at==watch.due then
            watch.volley.at=nil
        end
    end
    local function gone(actor)
        return not U.valid(actor) or options.isDestroying(actor)==true
    end
    local function life(actor)
        if gone(actor) then return false end
        local hp=options.hp(actor)
        if type(hp)=='number' and math.abs(hp)<math.huge then return hp>0 end
    end
    local function alive(actor)return life(actor)==true end
    local function location(actor)
        return not gone(actor) and vector(options.location(actor)) or nil
    end
    local function tag(actor,text)
        local ok,value=call(U.field(actor,'AbilitySystemComponent'),'GetGameplayTagCount',{TagName=name(text)})
        return ok and type(value)=='number' and value or nil
    end
    local function clearTags(actor,tags)
        for _,text in ipairs(tags)do if tag(actor,text)~=0 then return false end end
        return true
    end
    local function idle(actor)
        if gone(actor) then return false,'角色已离场' end
        if options.busy and options.busy(actor) then return false,'处决或受抓尚未结束' end
        for _,text in ipairs(BUSY)do
            local count=tag(actor,text)
            if count~=0 then return false,text..'='..tostring(count) end
        end
        local montage=U.field(U.field(actor,'AbilitySystemComponent'),'LocalAnimMontageInfo')
        local ability=U.struct(montage,'AnimatingAbility')
        if U.kind(ability)=='FWeakObjectPtr' then
            local ok,value=pcall(function()return ability:Get()end)
            if not ok then return false,'当前动作未读回' end
            ability=U.unwrap(value)
        end
        if U.valid(ability) and U.field(ability,'bIsActive')~=false then return false,'原生招式仍在执行' end
        return true
    end
    local function wait(actor,why)
        local key=U.key(actor)
        if key and waiting[key]~=why then
            waiting[key]=why
            say('等待上桩 actor='..key..' 读回='..why)
        end
        return nil
    end
    local function shape(actor,geometryOnly)
        local capsule=U.field(actor,'CapsuleComponent')
        local okRadius,radius=call(capsule,'GetScaledCapsuleRadius')
        local okHalf,half=call(capsule,'GetScaledCapsuleHalfHeight')
        local movement=U.field(actor,'CharacterMovement')
        local mode=tonumber((U.field(movement,'MovementMode')))
        if not okRadius or not okHalf or type(radius)~='number' or type(half)~='number'
            or radius<=0 or half<radius or not U.valid(movement) then return nil end
        if geometryOnly then
            if not mode or mode<0 or mode>6 then return nil end
        elseif mode~=0 and mode~=1 and mode~=2 and mode~=5 then return nil end
        return {capsule=capsule,radius=radius,half=half,movement=movement,mode=mode}
    end
    local function sourceAnchor(source)
        local at=location(source.actor)
        local body=shape(source.actor,true)
        if not at or not body then return nil,'烈焰位置或胶囊未读回' end
        local feet=at.Z-body.half
        local best,closest
        local under,underDistance
        for _,pole in ipairs(U.array(U.field(source.area,'ActivatedPoles')) or {})do
            local owned=false
            for _,seat in pairs(self.seats)do
                if same(pole,seat.pole) or (seat.otherPole and same(pole,seat.otherPole.pole))
                    or (seat.nextPole and same(pole,seat.nextPole.pole)) then owned=true;break end
            end
            if not owned and not gone(pole) and U.inWorld(pole,currentWorld) and same(U.field(pole,'Area'),source.area)
                and U.field(pole,'Activated')==true then
                local ok,point=call(U.field(pole,'StandPoint'),'K2_GetComponentLocation')
                point=ok and vector(point) or nil
                local d=point and distance2(point,at)
                if d and d<600^2 then
                    if U.field(pole,'Occupied')==true and (not closest or d<closest) then best,closest=point,d end
                    local height=math.abs(point.Z-feet)
                    if height<=160 then
                        local distance=d+height^2
                        if not underDistance or distance<underDistance then under,underDistance=point,distance end
                    end
                end
            end
        end
        if best then return best,'原版占用桩' end
        if under then return under,'烈焰脚下的原版桩' end
        return nil,'烈焰身边的桩顶未读回'
    end
    local function areaTops(area,world)
        local tops,seen={},{}
        for _,field in ipairs({'ActivatedPoles','DeactivatedPoles'})do
            local poles=U.array(U.field(area,field))
            if not poles then return end
            for _,pole in ipairs(poles)do
                local key=U.key(pole)
                if key and not seen[key] and not gone(pole) and U.inWorld(pole,world) and same(U.field(pole,'Area'),area) then
                    local mesh=U.field(pole,'SM_WoodPost_001')
                    local active=field=='ActivatedPoles' and U.field(pole,'Activated')==true
                    local solid=active
                    if not solid then
                        local _,mode=call(mesh,'GetCollisionEnabled')
                        solid=mode==1 or mode==3
                    end
                    if solid then
                        local _,point=call(U.field(pole,'StandPoint'),'K2_GetComponentLocation')
                        local top=vector(point)
                        if not top then return end
                        do
                            seen[key]=true
                            local _,scale=call(mesh,'K2_GetComponentScale')
                            scale=vector(scale)
                            local radius=math.max(75,scale and 40*math.max(math.abs(scale.X),math.abs(scale.Y)) or 0)
                            tops[#tops+1]={pole=pole,top=top,radius=radius,free=active and U.field(pole,'Occupied')==false}
                        end
                    end
                end
            end
        end
        return tops
    end
    local function clearsPoles(top,body,tops,occupiedOnly)
        for _,row in ipairs(tops)do
            if (not occupiedOnly or not row.free) and distance2(row.top,top)<(body.radius+25+row.radius)^2 then return false end
        end
        return true
    end
    local function poleSpacing(actor,body,bossBody)
        local gap=body.radius+bossBody.radius+45
        local range=options.range(actor)
        return gap,type(range)=='number' and math.max(gap,math.min(range*0.65,1000)) or gap+80
    end
    local function clearsSeats(candidate,actor,body)
        for _,seat in pairs(self.seats)do
            local minimum=(body.radius+seat.body.radius+75)^2
            if (seat.top and distance2(candidate,seat.top)<minimum)
                or (seat.otherPole and distance2(candidate,seat.otherPole.top)<minimum)
                or (seat.blockedTop and same(seat.actor,actor) and distance2(candidate,seat.blockedTop)<minimum)
                or (seat.nextPole and distance2(candidate,seat.nextPole.top)<minimum) then return false end
        end
        return true
    end
    local function chooseSpot(actor,carrier,source,body,anchor,retry)
        local at=location(carrier)
        local bossBody=shape(source.actor,true)
        if not at or not bossBody then return nil end
        local gap=body.radius+bossBody.radius+45
        local range=options.range(actor)
        local reach=type(range)=='number' and math.max(gap,math.min(range*0.65,1000)) or gap+80
        local angle=math.atan(at.Y-anchor.Y,at.X-anchor.X)+math.rad(retry==1 and 65 or retry==2 and -65 or 0)
        for _,degrees in ipairs({0,45,-45,90,-90,135,-135,180})do
            local radians=angle+math.rad(degrees)
            local candidate={X=anchor.X+math.cos(radians)*reach,Y=anchor.Y+math.sin(radians)*reach,Z=anchor.Z}
            local free=true
            for _,seat in pairs(self.seats)do
                local minimum=(body.radius+seat.body.radius+75)^2
                if (seat.top and distance2(candidate,seat.top)<minimum)
                    or (seat.otherPole and distance2(candidate,seat.otherPole.top)<minimum)
                    or (seat.blockedTop and same(seat.actor,actor) and distance2(candidate,seat.blockedTop)<minimum)
                    or (seat.nextPole and distance2(candidate,seat.nextPole.top)<minimum) then free=false;break end
            end
            if free and reachable(at,candidate,body) then return candidate end
        end
    end
    local function classOfPole()
        if U.valid(poleClass) then return poleClass end
        local ok,value=pcall(find,POLE)
        if not ok or not U.valid(value) then
            ok,value=pcall(load,POLE)
            if not ok or not U.valid(value) then ok,value=pcall(find,POLE) end
        end
        local named,full=call(value,'GetFullName')
        if named and full=='BlueprintGeneratedClass '..POLE then poleClass=value;return value end
    end
    local function write(object,field,value)
        if not U.valid(object) then return false end
        local ok=pcall(function()object[field]=value end)
        return ok and U.field(object,field)==value
    end
    local function poleWarp(actor)
        local ok,cls=pcall(find,MOTION_WARP)
        if not ok or not U.valid(cls) then return nil end
        local _,component=call(actor,'GetComponentByClass',cls)
        for _,target in ipairs(U.array(U.field(component,'WarpTargets')) or {})do
            local targetName=U.struct(target,'Name')
            local named,text=pcall(function()return targetName:ToString()end)
            if named and text=='Pole' then return vector(U.struct(target,'Location')) end
        end
    end
    local function nativePlatform(pole,top,pawnChannel,now)
        local mesh=U.field(pole,'SM_WoodPost_001')
        local _,response=call(mesh,'GetCollisionResponseToChannel',pawnChannel)
        local _,mode=call(mesh,'GetCollisionEnabled')
        local _,channel=call(mesh,'GetCollisionObjectType')
        if tonumber(response)==2 and (tonumber(mode)==1 or tonumber(mode)==3) and type(channel)=='number' then
            return {pole=pole,mesh=mesh,top=top,poleChannel=channel,pawnChannel=pawnChannel,borrowed=true,
                ownerKey=U.key(U.field(pole,'Owner')) or false,returned=false,createdAt=now-SETTLE,readyToCheck=true}
        end
    end
    -- In the shipped execution action, only GetPlayerPawn(0) makes PlayerCanJump true.
    -- Read the actual holder's own action output before it ends; nearby newly seen posts
    -- are not evidence that this execution generated them.
    local function captureExecutionPoles(pickup)
        if pickup.field then return end
        local montage=U.field(U.field(pickup.actor,'AbilitySystemComponent'),'LocalAnimMontageInfo')
        local ability=U.struct(montage,'AnimatingAbility')
        if U.kind(ability)=='FWeakObjectPtr' then
            local ok,value=pcall(function()return ability:Get()end)
            ability=ok and U.unwrap(value) or nil
        end
        if U.className(ability)~='GA_Hun_BEx_HouHouHou_01_C' then return end
        local _,timeline=call(ability,'GetTimelineByName',name('ExecutionTimeline'))
        for _,event in ipairs(U.array(U.field(timeline,'Actions')) or {})do
            local action=U.struct(event,'Action')
            if U.className(action)=='GAA_FindOrCreatePole_C' and U.field(action,'NotifyBossAfterPlayerPlan')==true
                and same(U.field(action,'LionDanceArea'),pickup.area) then
                local _,avatar=call(action,'GetAvatarActor')
                if same(avatar,pickup.actor) then
                    for _,pole in ipairs(U.array(U.field(action,'Poles')) or {})do
                        local key=U.key(pole)
                        local owner=U.field(pole,'Owner')
                        if key and not pickup.prior[key] and not gone(pole) and U.inWorld(pole,pickup.world)
                            and same(U.field(pole,'Area'),pickup.area) and U.field(pole,'Activated')==true
                            and (not U.valid(owner) or same(owner,pickup.actor) or same(owner,pickup.area)) then
                            pickup.ownPosts=pickup.ownPosts or {}
                            pickup.ownPosts[key]=U.key(owner) or false
                        end
                    end
                end
            end
        end
    end
    local function canUsePost(seat,pole,merged)
        if merged or U.field(pole,'PlayerCanJump')==true then return true end
        local pickup,key=seat.pickup,U.key(pole)
        if not key or not pickup or not pickup.planned or not pickup.ended or not pickup.ownPosts then return false end
        if pickup.ownPosts[key]~=(U.key(U.field(pole,'Owner')) or false) then return false end
        for _,other in pairs(pickups)do
            if other~=pickup and other.ownPosts and other.ownPosts[key]~=nil then return false end
        end
        return true
    end
    local function pickupPole(pickup,body,carrier,now)
        if not pickup or not pickup.planned or pickup.retryUntil then return nil end
        local warp=pickup.warp or poleWarp(pickup.actor)
        local at=location(carrier)
        if not warp or not at then return nil end
        local _,pawnChannel=call(body.capsule,'GetCollisionObjectType')
        if type(pawnChannel)~='number' then return nil end
        local chosen,closest
        for _,pole in ipairs(U.array(U.field(pickup.area,'ActivatedPoles')) or {})do
            local key=U.key(pole)
            if key and not pickup.prior[key] and not gone(pole) and U.inWorld(pole,pickup.world)
                and same(U.field(pole,'Area'),pickup.area) and U.field(pole,'Occupied')==false
                and U.field(pole,'Activated')==true then
                local _,value=call(U.field(pole,'StandPoint'),'K2_GetComponentLocation')
                local top=vector(value)
                local gap=top and distance2(top,warp)
                if gap and gap<=80^2 and math.abs(top.Z-warp.Z)<=180 and reachable(at,top,body)
                    and (not closest or gap<closest) then
                    local mesh=U.field(pole,'SM_WoodPost_001')
                    local _,response=call(mesh,'GetCollisionResponseToChannel',pawnChannel)
                    local _,mode=call(mesh,'GetCollisionEnabled')
                    local _,channel=call(mesh,'GetCollisionObjectType')
                    if tonumber(response)==2 and (tonumber(mode)==1 or tonumber(mode)==3) and type(channel)=='number' then
                        chosen={pole=pole,mesh=mesh,top=top,poleChannel=channel,pawnChannel=pawnChannel,
                            createdAt=now-SETTLE,readyToCheck=true}
                        closest=gap
                    end
                end
            end
        end
        return chosen
    end
    local function paused()return options.paused and options.paused()==true end
    local function fieldSource(actor)
        return options.challenge.fieldSource and options.challenge:fieldSource(actor)
    end
    local function arenaSide(team)return team=='blue' or team=='red' end
    local function selectable(entry)
        return not entry.stand and not entry.reserve and not entry.aid
    end
    function self:beginPickup(actor,victim,members,status)
        if not combat or paused() then return false end
        local world=options.world()
        if not U.inWorld(actor,world) then return false end
        local owner,team,source
        for _,entry in ipairs(members)do
            if same(entry.actor,victim) then owner=entry.summoner end
            if selectable(entry) and same(entry.actor,actor) then team=entry.team end
        end
        local field=team=='companion'
        if field then
            if not options.challenge.canFieldTarget or not options.challenge:canFieldTarget(actor,victim) then return false end
            source=fieldSource(actor)
        elseif status and status.battle_active and arenaSide(team) then
            for _,entry in ipairs(members)do
                if entry.class_path==BOSS and arenaSide(entry.team) and team~=entry.team and same(entry.actor,owner) then
                    source=entry.actor;break
                end
            end
        end
        if not source or (tag(source,ON_POLE) or 0)<=0 then return false end
        local area=options.area(source,world)
        local poles=U.array(U.field(area,'ActivatedPoles'))
        if not poles or not U.inWorld(area,world) then return false end
        local key=U.key(actor)
        if not key or pickups[key] then return false end
        local weapon=combat:captureWeapon(actor,world)
        if field and not weapon then return false end
        local ticket=options.challenge:ticket(actor,victim)
        if not ticket then return false end
        local prior={}
        for _,pole in ipairs(poles)do
            local poleKey=U.key(pole)
            if poleKey then prior[poleKey]=true end
        end
        pickups[key]={key=key,actor=actor,ticket=ticket,victim=victim,source=source,area=area,world=world,prior=prior,
            weapon=weapon,field=field}
        return true
    end
    function self:observeHead(actor)
        local pickup=pickups[U.key(actor)]
        if not pickup or not same(options.world(),pickup.world) then return false end
        if (tag(actor,'CharacterState.HasTempWeapon.HouHouHouHead') or 0)>0 then
            pickup.headSeen=true
            if combat.observeWeapon then combat:observeWeapon(pickup.weapon) end
        end
        return pickup.headSeen==true
    end
    function self:pickupEnded(actor,completed)
        local pickup=pickups[U.key(actor)]
        if not pickup then return end
        captureExecutionPoles(pickup)
        pickup.ended=options.now()
        if pickup.ended then pickup.handoffUntil=pickup.ended+HANDOFF end
        pickup.planned=completed==true and self:observeHead(actor) and options.challenge:award(pickup.ticket,actor,pickup.source,true)
        if pickup.field then say('地图原版处决及狮头归属读回='..tostring(pickup.planned==true)..' actor='..pickup.key) end
        pickup.cancelled=not pickup.planned
        if pickup.cancelled and options.challenge.cancelTicket then options.challenge:cancelTicket(pickup.ticket) end
        local seat=self.seats[U.key(options.carrier(actor))]
        if pickup.cancelled and not (seat and seat.pickup==pickup) and combat:restoreWeapon(pickup.weapon) then pickups[pickup.key]=nil end
    end
    local function stopFlight(seat)
        stopLandedShot(seat,true)
        local flight=seat.flight
        if flight and flight.handle then
            pcall(cancel,flight.handle)
            flight.handle=nil
        end
    end
    local function ignoredComponents(capsule)
        local ok,items=call(capsule,'CopyArrayOfMoveIgnoreComponents')
        return ok and U.array(items) or nil
    end
    local function ignoreForFlight(flight,component,pending)
        if not U.valid(component) then return false end
        local list=pending or ignoredComponents(flight.capsule)
        if not list then return false end
        if contains(list,component) then return true end
        local key=U.key(component)
        if not key then return false end
        flight.ignored[key]=component
        if not call(flight.capsule,'IgnoreComponentWhenMoving',component,true) then return false end
        if pending then pending[#pending+1]=component;return true end
        return contains(ignoredComponents(flight.capsule),component)
    end
    local function restoreFlightCollision(flight)
        if not flight or not U.valid(flight.capsule) then return true end
        for key,component in pairs(flight.ignored)do
            if U.valid(component) then
                call(flight.capsule,'IgnoreComponentWhenMoving',component,false)
            else flight.ignored[key]=nil end
        end
        local list=ignoredComponents(flight.capsule)
        if list then
            for key,component in pairs(flight.ignored)do
                if not contains(list,component) then flight.ignored[key]=nil end
            end
        end
        return not next(flight.ignored)
    end
    local function hitComponent(hit)
        local component=U.struct(hit,'Component')
        if U.kind(component)=='FWeakObjectPtr' then
            local ok,value=pcall(function()return component:Get()end)
            component=ok and U.unwrap(value) or nil
        end
        return U.valid(component) and component or nil
    end
    local function stageHit(seat,component)
        local ok,owner=call(component,'GetOwner')
        if not ok or not U.inWorld(owner,seat.world) then return false end
        if same(U.field(owner,'Area'),seat.area) and (contains(U.field(seat.area,'ActivatedPoles'),owner)
            or same(U.field(owner,'SM_WoodPost_001'),component) and contains(U.field(seat.area,'DeactivatedPoles'),owner)) then return 'pole' end
        local a,b=U.field(owner,'LinkedPoleA'),U.field(owner,'LinkedPoleB')
        if contains(U.field(seat.area,'ActivatedLinks'),owner) and same(U.field(owner,'Box'),component)
            and same(U.field(a,'Area'),seat.area) and same(U.field(b,'Area'),seat.area) then return 'link' end
        return false
    end
    local function linkCollision(seat,capsule)
        if not seat.linkCollision then seat.linkCollision={capsule=capsule,ignored={}} end
        if same(seat.linkCollision.capsule,capsule) then return seat.linkCollision end
    end
    local function ignoreStageLinks(seat,flight)
        local owned=linkCollision(seat,flight.capsule)
        if not owned then return false end
        local pending=ignoredComponents(flight.capsule)
        if not pending then return false end
        for _,link in ipairs(U.array(U.field(seat.area,'ActivatedLinks')) or {})do
            local a,b=U.field(link,'LinkedPoleA'),U.field(link,'LinkedPoleB')
            if not gone(link) and U.inWorld(link,seat.world) and U.inWorld(a,seat.world) and U.inWorld(b,seat.world) and same(U.field(a,'Area'),seat.area)
                and same(U.field(b,'Area'),seat.area) then
                local box=U.field(link,'Box')
                if U.valid(box) and not ignoreForFlight(owned,box,pending) then return false end
            end
        end
        local after=ignoredComponents(flight.capsule)
        if not after then return false end
        for _,component in pairs(owned.ignored)do if not contains(after,component) then return false end end
        return true
    end
    local function restoreFields(seat)
        local body=seat.body
        local restored=true
        for _,flag in ipairs({'bCanWalkOffLedges','bCanWalkOffLedgesWhenCrouching'})do
            if seat[flag]~=nil and U.valid(body.movement) then
                local value=U.field(body.movement,flag)
                if value==false then restored=write(body.movement,flag,seat[flag]) and restored
                elseif value~=true then restored=false end
            end
        end
        if seat.oldResponse~=nil and U.valid(body.capsule) then
            local ok,response=call(body.capsule,'GetCollisionResponseToChannel',seat.poleChannel)
            if not ok or not tonumber(response) then restored=false
            elseif tonumber(response)==2 then
                call(body.capsule,'SetCollisionResponseToChannel',seat.poleChannel,seat.oldResponse)
                local read,after=call(body.capsule,'GetCollisionResponseToChannel',seat.poleChannel)
                restored=read and tonumber(after)==seat.oldResponse and restored
            end
        end
        if seat.flight and U.valid(body.movement) and tonumber((U.field(body.movement,'MovementMode')))==5 and body.mode~=5 then
            call(body.movement,'SetMovementMode',body.mode,0)
            restored=tonumber((U.field(body.movement,'MovementMode')))==body.mode and restored
        elseif seat.changedMode and U.valid(body.movement) then
            local mode=tonumber((U.field(body.movement,'MovementMode')))
            if mode==1 or (seat.flight and mode==3) then
                call(body.movement,'SetMovementMode',body.mode,0)
                restored=tonumber((U.field(body.movement,'MovementMode')))==body.mode and restored
            elseif not mode then restored=false end
        end
        return restored
    end
    local function teleport(actor,destination,rotation)
        local ok,result=call(actor,'K2_TeleportTo',destination,rotation)
        local after=location(actor)
        return ok and result==true and after and distance2(after,destination)<=25^2 and math.abs(after.Z-destination.Z)<=25
    end
    local function nativeLease(seat,pole)
        if seat.borrowed and same(seat.pole,pole) then return seat end
        local nextPole,previous=seat.nextPole,seat.otherPole
        if nextPole and nextPole.borrowed and same(nextPole.pole,pole) then return nextPole end
        if previous and previous.borrowed and same(previous.pole,pole) then return previous end
    end
    local function reassigned(seat,pole)
        local area=U.field(pole,'Area')
        local owner=U.field(pole,'Owner')
        if U.valid(area) and not same(area,seat.area) then return true end
        local lease=nativeLease(seat,pole)
        if lease then return (U.key(owner) or false)~=lease.ownerKey end
        return U.valid(owner) and not same(owner,seat.carrier)
    end
    local function removePole(seat,pole)
        if gone(pole) or not U.inWorld(pole,seat.world) or reassigned(seat,pole) then return true end
        local lease=nativeLease(seat,pole)
        if lease then
            if lease.returned or not same(U.field(pole,'Area'),seat.area) then return true end
            lease.returned=U.field(pole,'Occupied')==false or write(pole,'Occupied',false)
            return lease.returned
        end
        if not gone(seat.area) and U.inWorld(seat.area,seat.world) then
            if not call(seat.area,'UnregisterPole',pole) then return false end
            if contains(U.field(seat.area,'ActivatedPoles'),pole) or contains(U.field(seat.area,'DeactivatedPoles'),pole) then return false end
        end
        call(pole,'K2_DestroyActor')
        return gone(pole)
    end
    local function finishPickup(pickup)
        if not combat:restoreWeapon(pickup.weapon) then return false end
        if options.challenge.retireHead then options.challenge:retireHead(pickup.ticket) end
        if options.challenge.cancelTicket then options.challenge:cancelTicket(pickup.ticket) end
        if pickups[pickup.key]==pickup then pickups[pickup.key]=nil end
        return true
    end
    local function release(seat,why,keepPickup)
        stopFlight(seat)
        -- A map transition invalidates the whole old world. Never call its actors again.
        if not same(currentWorld,seat.world) or not same(options.world(),seat.world) then return true end
        if not restoreFlightCollision(seat.flight) then return false end
        if not restoreFlightCollision(seat.linkCollision) then return false end
        local carrierHere=U.inWorld(seat.carrier,seat.world)
        local returned=false
        if seat.moved and carrierHere and alive(seat.carrier) then
            local at=location(seat.carrier)
            local body=seat.body
            local ignored
            if arenaPole(seat) then
                ignored={seat.carrier,seat.area}
                if not same(seat.actor,seat.carrier) then ignored[#ignored+1]=seat.actor end
                for _,platform in pairs({seat,seat.otherPole,seat.nextPole})do
                    if not gone(platform.pole) then ignored[#ignored+1]=platform.pole end
                end
            end
            local ground=at and options.ground(seat.world,at.X,at.Y,at.Z-body.half,0,ignored)
            local dest=type(ground)=='number' and {X=at.X,Y=at.Y,Z=ground+body.half+3} or seat.original
            local rotation=rotationOf(seat.carrier) or seat.rotation
            if not teleport(seat.carrier,dest,rotation)
                and (dest==seat.original or not teleport(seat.carrier,seat.original,rotation)) then
                wait(seat.actor,'下桩位置尚未读回')
                return false
            end
            if seat.groundExitEligible then
                local landed=location(seat.carrier)
                if landed then
                    local floor=options.ground(seat.world,landed.X,landed.Y,landed.Z-body.half+35,0,ignored)
                    local feet=landed.Z-body.half
                    local clearOfPost=distance2(landed,seat.top)>(body.radius+35)^2 or math.abs(feet-seat.top.Z)>40
                    seat.returnedGround=type(floor)=='number' and math.abs(feet-floor)<=30 and clearOfPost
                end
            end
            seat.moved=false
            returned=true
        end
        if carrierHere and not gone(seat.carrier) and not restoreFields(seat) then return false end
        if combat and not combat:release(seat) then return false end
        if seat.pickup and not keepPickup and not finishPickup(seat.pickup) then return false end
        if seat.nextPole and not removePole(seat,seat.nextPole.pole) then return false end
        if seat.otherPole and not removePole(seat,seat.otherPole.pole) then return false end
        if not removePole(seat,seat.pole) then return false end
        say('下桩与独立桩清理 actor='..seat.key..' 原因='..why..' 返地读回='..tostring(returned)..' 属性/桩移除读回=true')
        return true
    end
    local function spawnPole(seat,top,now)
        local cls,statics=classOfPole(),options.statics()
        if not U.valid(cls) or not U.valid(statics) or not U.valid(seat.carrier) or not U.valid(currentWorld) then return nil end
        local body,carrier=seat.body,seat.carrier
        local scale=math.max(1,(body.radius+25)/40)
        local transform={Translation={X=top.X,Y=top.Y,Z=top.Z-POLE_TOP},Rotation={X=0,Y=0,Z=0,W=1},Scale3D={X=scale,Y=scale,Z=1}}
        local began,pole=call(statics,'BeginDeferredActorSpawnFromClass',currentWorld,cls,transform,1,carrier,1)
        if not began or gone(pole) then return nil end
        local platform={pole=pole,top=top,createdAt=now,borrowed=false,ownerKey=false,returned=false}
        local configured=write(pole,'Occupied',true) and write(pole,'PlayerCanJump',false) and write(pole,'CanCreateLink',false)
        local finished=configured and U.valid(cls) and U.valid(currentWorld)
            and call(statics,'FinishSpawningActor',pole,transform,1)
        local mesh=U.field(pole,'SM_WoodPost_001')
        local okType,pawnType=call(body.capsule,'GetCollisionObjectType')
        local poleTypeRead,poleType=call(mesh,'GetCollisionObjectType')
        if finished and same(U.field(pole,'Owner'),carrier) and U.inWorld(pole,currentWorld)
            and okType and poleTypeRead and tonumber(pawnType) and tonumber(poleType) then
            platform.mesh=mesh
            platform.poleChannel=tonumber(poleType)
            platform.pawnChannel=tonumber(pawnType)
            platform.readyToCheck=call(mesh,'SetCollisionResponseToChannel',platform.pawnChannel,2)
                and call(mesh,'SetGenerateOverlapEvents',true) and call(pole,'SetActorEnableCollision',true)
                and call(mesh,'SetCollisionEnabled',1)
        end
        say('准备独立桩 actor='..seat.key..' 体型半径='..body.radius..' 移动模式='..body.mode
            ..' 生成所有者读回='..tostring(same(U.field(pole,'Owner'),carrier))..' 碰撞准备调用='..tostring(platform.readyToCheck==true))
        return platform
    end
    local function validatePole(seat,platform)
        if not platform.readyToCheck or platform.returned or gone(seat.area) or gone(platform.pole) then return false end
        local pole=platform.pole
        if reassigned(seat,pole) then return false end
        local _,overlap=call(pole,'IsOverlappingActor',seat.area)
        if (not platform.borrowed or not arenaPole(seat)) and overlap==true and not contains(U.field(seat.area,'ActivatedPoles'),pole) then
            call(seat.area,'ReceiveActorBeginOverlap',pole)
        end
        local ok,point=call(U.field(pole,'StandPoint'),'K2_GetComponentLocation')
        local top=ok and vector(point) or nil
        local _,poleResponse=call(platform.mesh,'GetCollisionResponseToChannel',platform.pawnChannel)
        local _,collisionMode=call(platform.mesh,'GetCollisionEnabled')
        local registered=same(U.field(pole,'Area'),seat.area) and contains(U.field(seat.area,'ActivatedPoles'),pole)
        if not top or not registered or tonumber(poleResponse)~=2 or (tonumber(collisionMode)~=1 and tonumber(collisionMode)~=3)
            or U.field(pole,'Activated')~=true or U.field(pole,'Occupied')~=true then return false end
        platform.top=top
        return true
    end
    local function create(actor,carrier,source,now)
        local key=U.key(carrier)
        if not key or not alive(carrier) or not U.inWorld(carrier,currentWorld) then return end
        if not U.npcPath(actor) or not U.npcPath(carrier) then return wait(actor,'未读到原生NPC身份') end
        local body=shape(carrier)
        if not body then return wait(actor,'载体胶囊或移动模式未读回') end
        local finishing=options.busy and options.busy(actor)
        if not finishing then
            local ready,reason=idle(actor)
            if not ready then return wait(actor,reason) end
            if not same(actor,carrier) then
                ready,reason=idle(carrier)
                if not ready then return wait(actor,'坐骑'..reason) end
            end
        end
        local pickup=pickups[U.key(actor)]
        if pickup and (not same(pickup.source,source.actor) or not same(pickup.area,source.area)) then pickup=nil end
        if pickup and pickup.retryUntil and (now>pickup.retryUntil or not same(pickup.retryCarrier,carrier)
            or (tag(actor,'CharacterState.HasTempWeapon.HouHouHouHead') or 0)<=0) then return end
        if not pickup and not options.challenge:holdsHead(actor,source.actor) then return end
        if pickup and not pickup.planned then return wait(actor,'等待原版狮头桩升起') end
        local platform=pickupPole(pickup,body,carrier,now)
        local anchorRead='处决升起的原版桩'
        local top
        if not platform then
            local anchor
            anchor,anchorRead=sourceAnchor(source)
            if not anchor then return wait(actor,anchorRead) end
            local retry=pickup and pickup.retries or source.retries and source.retries[U.key(actor)]
            top=chooseSpot(actor,carrier,source,body,anchor,retry)
        end
        local original=location(carrier)
        local rotation=rotationOf(carrier)
        if (not platform and not top) or not original or not rotation then return wait(actor,'落点未读回') end
        local seat={actor=actor,carrier=carrier,key=key,source=source,area=source.area,world=currentWorld,
            body=body,original=original,rotation=rotation,pickup=pickup}
        if platform then
            platform.borrowed=true;platform.ownerKey=U.key(U.field(platform.pole,'Owner')) or false
            platform.readyToCheck=write(platform.pole,'Occupied',true)
        else platform=spawnPole(seat,top,now) end
        if not platform then return wait(actor,'独立桩生成未读回') end
        if pickup then pickup.retryUntil,pickup.retryCarrier=nil,nil end
        for field,value in pairs(platform)do seat[field]=value end
        self.seats[key]=seat
        seat.failed=not seat.readyToCheck
        say('上桩点准备 actor='..key..' 桩顶依据='..anchorRead..' 处决收尾='..tostring(finishing==true))
    end
    function self:pickupReady(actor)
        local pickup=pickups[U.key(actor)]
        if not pickup then return false end
        captureExecutionPoles(pickup)
        pickup.warp=pickup.warp or poleWarp(actor)
        local now=options.now()
        if type(now)~='number' or not same(currentWorld,pickup.world)
            or not self:observeHead(actor)
            or not clearTags(pickup.source,PROTECTED) then
            return false
        end
        pickup.planned=true
        local carrier=options.carrier(actor)
        local key=U.key(carrier)
        local source=self.sources[U.key(pickup.source)]
        if key and not self.seats[key] and source and same(source.area,pickup.area) then
            create(actor,carrier,source,now)
        end
        local seat=self.seats[key]
        if not seat or seat.pickup~=pickup or seat.failed or now-seat.createdAt<SETTLE then return false end
        return validatePole(seat,seat)
    end
    local beginFlight
    local function board(seat,now)
        if now-seat.createdAt<SETTLE then return end
        local actor=seat.carrier
        local ready,reason=idle(seat.actor)
        if not ready then return wait(seat.actor,reason) end
        if not same(seat.actor,actor) then
            ready,reason=idle(actor)
            if not ready then return wait(seat.actor,'坐骑'..reason) end
        end
        local body=shape(actor)
        local original,rotation=location(actor),rotationOf(actor)
        if not body or not original or not rotation then return wait(seat.actor,'收尾后位置、胶囊或移动模式未读回') end
        if not same(body.capsule,seat.body.capsule) then seat.failed=true;return end
        seat.body,seat.original,seat.rotation=body,original,rotation
        if not validatePole(seat,seat) then
            seat.failed=true
            return wait(seat.actor,'桩高度、登记或双向碰撞未读回')
        end
        local read,old=call(body.capsule,'GetCollisionResponseToChannel',seat.poleChannel)
        if not read or not tonumber(old) then seat.failed=true;return end
        if tonumber(old)~=2 then
            seat.oldResponse=tonumber(old)
            call(body.capsule,'SetCollisionResponseToChannel',seat.poleChannel,2)
            local _,response=call(body.capsule,'GetCollisionResponseToChannel',seat.poleChannel)
            if tonumber(response)~=2 then seat.failed=true;return end
        end
        if body.mode==1 or body.mode==2 then
            for _,flag in ipairs({'bCanWalkOffLedges','bCanWalkOffLedgesWhenCrouching'})do
                local before=U.field(body.movement,flag)
                if type(before)~='boolean' then seat.failed=true;return end
                seat[flag]=before
                if not write(body.movement,flag,false) then seat.failed=true;return end
            end
        end
        if body.mode==2 then
            seat.changedMode=true
            call(body.movement,'SetMovementMode',1,0)
            if tonumber((U.field(body.movement,'MovementMode')))~=1 then seat.failed=true;return end
        end
        if combat and not seat.combat and not combat:arm(seat,now) then seat.failed=true;return end
        if not beginFlight(seat,seat,now,false) then seat.failed=true end
    end
    local function supported(seat,platform)
        local ok,base=call(seat.body.movement,'GetMovementBase')
        local physical=ok and (same(base,platform.mesh) or same(U.field(base,'Owner'),platform.pole))
        local mode=tonumber((U.field(seat.body.movement,'MovementMode')))
        local at=location(seat.carrier)
        local inPlace=at and distance2(at,platform.top)<(seat.body.radius+35)^2
            and math.abs(at.Z-platform.top.Z-seat.body.half)<40
        if not physical and inPlace and (mode==1 or mode==2 or mode==0 or mode==5) then
            local floor={}
            local read=call(seat.body.movement,'K2_FindFloor',at,floor)
            local walkable=U.struct(floor,'bWalkableFloor')
            local distance=U.struct(floor,'FloorDist')
            if read and (walkable==true or walkable==1) and type(distance)=='number' and distance>=0 and distance<=40
                and same(hitComponent(U.struct(floor,'HitResult')),platform.mesh) then
                physical=true
                write(seat.body.movement,'bForceNextFloorCheck',true)
            end
        end
        local stationary=(seat.body.mode==0 or seat.body.mode==5) and mode==seat.body.mode and inPlace
        return inPlace and (physical or stationary),physical,inPlace,mode
    end
    -- Movement stops at landing. Only a still-pending second shot needs a final
    -- game-clock wake, even if the normal support tick has not yet advanced.
    local function watchSecondShot(seat,platform,arrived,flight)
        local control=seat.combat
        local volley=control and control.volley
        if not flight.handle or not arenaPole(seat) or not combat or not combat.travel or not volley or not volley.extra
            or type(volley.at)~='number' or type(volley.finish)~='number' or volley.at>volley.finish
            or volley.at<arrived or volley.finish<=arrived then return end
        local watch={flight=flight,volley=volley,due=volley.at,last=arrived,stalled=0}
        seat.landedShot=watch
        local function check()
            if seat.landedShot~=watch then return end
            local time=options.now()
            if self.seats[seat.key]~=seat or seat.combat~=control or control.volley~=volley or volley.at~=watch.due then
                stopLandedShot(seat,false);return
            end
            if type(time)~='number' or time<watch.last or time>volley.finish or seat.failed or seat.releasing
                or not same(options.world(),seat.world) then stopLandedShot(seat,true);return end
            if paused() then stopLandedShot(seat,false);return end
            watch.stalled=time==watch.last and watch.stalled+1 or 0;watch.last=time
            if watch.stalled>60 then stopLandedShot(seat,false);return end
            if time<watch.due then return end
            local here=seat.flight and seat.flight.arrived and seat.flight.platform==platform
                or not seat.flight and same(seat.pole,platform.pole)
            local _,physical,inPlace=supported(seat,platform)
            if here and physical and inPlace and self.sources[U.key(seat.source.actor)]==seat.source
                and not gone(platform.pole) and U.inWorld(platform.pole,seat.world)
                and U.field(platform.pole,'Activated')==true and same(U.field(platform.pole,'Area'),seat.area)
                and alive(seat.carrier) and alive(seat.actor) and alive(seat.source.actor)
                and (tag(seat.source.actor,ON_POLE) or 0)>0 and clearTags(seat.source.actor,PROTECTED)
                and not (combat.react and combat:react(seat,time)) then
                combat:travel(seat,time)
            end
            stopLandedShot(seat,true)
        end
        watch.check,watch.handle=check,flight.handle
        flight.handle=nil
        return true
    end

    local function verifySeat(seat,now)
        local ready,physical,inPlace,mode=supported(seat,seat)
        if ready then
            if physical and arenaSource(seat.source) then seat.duelHadSupport=true end
            seat.lostAt=nil
            if not seat.confirmed then
                seat.confirmed=true
                say('NPC上桩确认 actor='..seat.key..' 物理基底='..tostring(physical)..' 原移动模式='..seat.body.mode..' 当前='..tostring(mode))
            end
            local canResume=true
            if physical and combat and combat.confirmLanding then canResume=combat:confirmLanding(seat,now) end
            if canResume and not seat.source.resumed and now>=(seat.source.resumeAt or 0) then
                seat.source.resumeAt=now+1
                local library=options.library()
                if U.valid(library) and U.valid(seat.area) and alive(seat.carrier) then
                    local resumed,count=call(library,'ResumeLionDancerPoleClusterActions',seat.area,seat.carrier)
                    if resumed and type(count)=='number' then
                        seat.source.resumed=count>0
                        if seat.source.resumeRead~=count then
                            seat.source.resumeRead=count
                            say('用已上桩NPC继续原版桩群 actor='..seat.key..' 读回排入数量='..count)
                        end
                    end
                end
            end
            return true
        end
        seat.lostAt=seat.lostAt or now
        if now-seat.lostAt>1 then
            -- Allow native knockback to land normally. Restore the weapon when leaving.
            if seat.confirmed and (inPlace==false or (inPlace==true and not physical and mode==3)) then
                seat.moved=false
                if seat.duelHadSupport then seat.knockedOff=true;seat.exitReason='support_lost' end
            end
            seat.failed=true
            wait(seat.actor,'脚下支撑已离开')
        end
    end

    beginFlight=function(seat,platform,now,returning)
        local actor,movement=seat.carrier,seat.body.movement
        local from,rotation=location(actor),rotationOf(actor)
        if not from or not rotation or not U.valid(movement) or not validatePole(seat,platform)
            or platform.poleChannel~=seat.poleChannel or type(loop)~='function' or type(cancel)~='function' then
            return false
        end
        local top=platform.top
        local to={X=top.X,Y=top.Y,Z=top.Z+seat.body.half+3}
        local dx,dy,dz=to.X-from.X,to.Y-from.Y,to.Z-from.Z
        if not reachable(from,top,seat.body) then
            if not seat.confirmed then seat.retryFirst=true end
            return false
        end
        local first=not seat.confirmed
        stopLandedShot(seat,true)
        local mode=(first or (not returning and seat.hopMode=='dash')) and 'dash' or 'move'
        if combat and not returning and not combat:beginHop(seat,first,mode,now) then return false end
        if not restoreFlightCollision(seat.flight) then return false end
        local flight={platform=platform,returning=returning,started=now,first=first,
            capsule=seat.body.capsule,ignored={},additionalIgnores=0}
        seat.flight=flight
        if not ignoreForFlight(flight,seat.mesh) or not ignoreForFlight(flight,platform.mesh)
            or (returning and seat.nextPole and not ignoreForFlight(flight,seat.nextPole.mesh))
            or not ignoreStageLinks(seat,flight) then
            say('跳桩碰撞忽略未读回 actor='..seat.key)
            return false
        end
        local yaw=math.deg(math.atan(dy,dx))
        if dx*dx+dy*dy<1 then yaw=rotation.Yaw end
        local turn=(yaw-rotation.Yaw+180)%360-180
        local lift=math.max(120,math.abs(dz)*0.42+75)
        local clearance=35
        local takeoff,arrival=JUMP_START,JUMP_LAND
        if mode=='dash' then takeoff,arrival=FIRST_START,FIRST_LAND end
        local landMode=seat.body.mode==2 and 1 or seat.body.mode
        call(movement,'StopMovementImmediately')
        call(movement,'SetMovementMode',5,0)
        if tonumber((U.field(movement,'MovementMode')))~=5 then return false end
        seat.moved=true
        local function fail(reason)
            flight.error=reason
            stopFlight(seat)
            if same(options.world(),seat.world) and not restoreFlightCollision(flight) then
                say('跳桩碰撞恢复待重试 actor='..seat.key)
            end
        end
        local function sweep(desired,angle)
            local hit={}
            local called=call(actor,'K2_SetActorLocationAndRotation',desired,angle,true,hit,false)
            local actual=location(actor)
            local reached=called and actual and distance2(actual,desired)<=8^2 and math.abs(actual.Z-desired.Z)<=8
            return reached,actual,hit
        end
        local function move(desired,angle,linksOnly)
            local reached,actual,hit=sweep(desired,angle)
            local added=0
            while not reached do
                local component=hitComponent(hit)
                local kind=stageHit(seat,component)
                local owned=kind=='link' and linkCollision(seat,flight.capsule) or flight
                if not kind or (linksOnly and kind~='link') or not owned
                    or contains(ignoredComponents(flight.capsule),component) then break end
                -- Continue from the swept position next frame when several registered poles overlap.
                if added==4 then return false,actual,hit,true end
                if not ignoreForFlight(owned,component) then break end
                added=added+1
                flight.additionalIgnores=flight.additionalIgnores+1
                if flight.additionalIgnores<=4 then
                    say('跳跃暂让场地部件 actor='..seat.key..' 部件='..tostring(U.key(component))..' 忽略读回=true')
                end
                reached,actual,hit=sweep(desired,angle)
            end
            return reached,actual,hit
        end
        local function pointText(point)
            return point and string.format('%.1f,%.1f,%.1f',point.X,point.Y,point.Z) or '未读回'
        end
        local function blocked(progress,hit,desired,actual)
            local component=hitComponent(hit)
            local _,full=call(component,'GetFullName')
            local ownerOK,owner=call(component,'GetOwner')
            if flight.first and not U.valid(component) and seat.pickup and seat.pickup.planned and seat.pickup.ended then
                -- A blocked sweep can omit its component. Use the same bounded
                -- retry as a known obstruction, without ignoring the blocker.
                seat.retryFirst=true
            elseif flight.first and ownerOK and U.inWorld(owner,seat.world) then
                seat.retryFirst=stageHit(seat,component) or same(component,U.field(owner,'CapsuleComponent')) and U.npcPath(owner)
                    or same(U.field(owner,'Area'),seat.area) and same(component,U.field(owner,'SM_WoodPost_001'))
            end
            fail(string.format('跳跃位移未到位 %.0f%% 碰撞部件=%s 深度=%s 目标=%s 实际=%s',
                progress*100,tostring(full or '未读回'),tostring(U.struct(hit,'PenetrationDepth')),pointText(desired),pointText(actual)))
        end
        local function land(time)
            call(movement,'StopMovementImmediately')
            if landMode~=5 then call(movement,'SetMovementMode',landMode,0) end
            if tonumber((U.field(movement,'MovementMode')))~=landMode then fail('落脚移动模式未读回');return end
            flight.arrived=time
            if first or returning or not watchSecondShot(seat,platform,time,flight) then stopFlight(seat) end
        end
        local function step()
            local watch=seat.landedShot
            if watch and watch.flight==flight then
                if not pcall(watch.check) and seat.landedShot==watch then stopLandedShot(seat,true) end
                return
            end
            if self.seats[seat.key]~=seat or seat.flight~=flight or flight.error or flight.arrived then return end
            if not same(options.world(),seat.world) then fail('跳跃世界变更');return end
            if paused() then return end
            local carrierLive,bossLive=life(actor),life(seat.source.actor)
            if carrierLive==false or bossLive==false
                or (tag(seat.source.actor,ON_POLE) or 0)<=0 or not clearTags(seat.source.actor,PROTECTED)
                or gone(platform.pole) or U.field(platform.pole,'Activated')~=true
                or not same(U.field(actor,'CharacterMovement'),movement) then fail('角色、场地或桩状态变化');return end
            if not carrierLive or not bossLive then
                if seat.pickup and options.challenge:headReadPending(seat.actor,seat.source.actor) then return end
                fail('跳跃生命状态未读回');return
            end
            if tonumber((U.field(movement,'MovementMode')))~=5 then fail('原生动作接管了移动');return end
            local time=options.now()
            if type(time)~='number' then fail('跳跃时钟未读回');return end
            local elapsed=time-flight.started
            if elapsed>3.5 then fail('跳跃动画没有推进');return end
            if arenaPole(seat) and not returning and not first and combat and combat.travel then combat:travel(seat,time) end
            local angle={Pitch=rotation.Pitch,Yaw=rotation.Yaw+turn*math.min(1,elapsed/takeoff),Roll=rotation.Roll}
            if flight.descending then
                local alpha=math.min(1,(time-flight.descending)/0.13)
                local desired={X=to.X,Y=to.Y,Z=to.Z+clearance*(1-alpha)}
                local reached,actual,hit,deferred=move(desired,angle,true)
                if deferred then return end
                if not reached then
                    local onTop=actual and distance2(actual,to)<=8^2 and actual.Z>=to.Z-8
                        and actual.Z<=to.Z+clearance and same(hitComponent(hit),platform.mesh)
                    if onTop then land(time) else blocked(1,hit,desired,actual) end
                elseif alpha>=1 then land(time) end
                return
            end
            local frame=not returning and combat and combat.jumpPosition and combat:jumpPosition(seat)
            if type(frame)~='number' then frame=elapsed end
            local progress=returning and elapsed/0.65 or (frame-takeoff)/(arrival-takeoff)
            progress=math.min(1,math.max(0,progress))
            if progress<=0 then
                call(actor,'K2_SetActorRotation',angle,false)
                return
            end
            local horizontal=progress*progress*(3-2*progress)
            local desired={X=from.X+dx*horizontal,Y=from.Y+dy*horizontal,
                Z=from.Z+(dz+clearance)*progress+4*lift*progress*(1-progress)}
            local reached,actual,hit,deferred=move(desired,angle,false)
            if deferred then return end
            if not reached then blocked(progress,hit,desired,actual);return end
            if progress>=1 then
                if not restoreFlightCollision(flight) then fail('落脚前碰撞恢复未读回');return end
                flight.descending=time
                say('到达目标桩正上方 actor='..seat.key..' 桩体碰撞已恢复，横杆避让保持，开始落脚；途中避让='..flight.additionalIgnores)
            end
        end
        local registered,handle=pcall(loop,16,function()
            local ok,err=pcall(step)
            if not ok then fail('跳跃更新异常 '..tostring(err)) end
        end)
        if not registered or handle==nil or handle==false then return false end
        flight.handle=handle
        local label=returning and '回到上一根桩' or (flight.first and '首次上桩起跳' or '跨桩起跳')
        say(string.format('%s actor=%s 目标桩读回=true 距离=%.0f 高差=%.0f',label,seat.key,math.sqrt(dx*dx+dy*dy),dz))
        return true
    end

    local function finishFlight(seat,now)
        local flight=seat.flight
        local landed,physical
        if flight.arrived then landed,physical=supported(seat,flight.platform) end
        if landed then
            if flight.platform~=seat then
                local old={pole=seat.pole,mesh=seat.mesh,top=seat.top,createdAt=seat.createdAt,
                    poleChannel=seat.poleChannel,pawnChannel=seat.pawnChannel,readyToCheck=seat.readyToCheck,
                    borrowed=seat.borrowed,ownerKey=seat.ownerKey,returned=seat.returned}
                for field,value in pairs(flight.platform)do seat[field]=value end
                seat.otherPole=old
            elseif flight.returning and seat.nextPole then
                if not removePole(seat,seat.nextPole.pole) then seat.failed=true;return end
                if seat.otherPole==seat.nextPole then seat.otherPole=nil end
            end
            seat.nextPole,seat.flight=nil,nil
            seat.boardedAt=now
            seat.lostAt=nil
            if combat and not combat:endHop(seat,now) then seat.failed=true;return end
            local label=flight.returning and '已回上一根桩' or (flight.first and '首次落桩' or '跨桩落脚')
            say(label..' actor='..seat.key..' 桩上支撑读回='..tostring(physical))
            return
        end
        if not flight.error and (not flight.arrived or now-flight.arrived<=1.25) then return end
        local reason=flight.error or '到达桩顶后未读到物理基底'
        say('跳桩待恢复 actor='..seat.key..' 读回='..reason)
        if flight.first and flight.arrived and not flight.error then seat.retryFirst=true end
        if not flight.first and not flight.returning then
            seat.blockedTop=flight.platform.top
            if beginFlight(seat,seat,now,true) then return end
        end
        seat.failed=true
    end

    local function hop(seat,now,alreadyChecked)
        local platform=seat.nextPole
        if arenaPole(seat) and not alreadyChecked and combat.react then
            local reaction=combat:react(seat,now)
            if reaction=='hit' or reaction=='break' or reaction=='exit' then
                if not removePole(seat,platform.pole) then seat.failed=true;return end
                if seat.otherPole==platform then seat.otherPole=nil end
                seat.nextPole=nil;seat.hopMode=nil
                return
            end
        end
        local waitForSettle=not arenaPole(seat) or not platform.borrowed
        if (waitForSettle and now<platform.createdAt+SETTLE) or not idle(seat.actor) or not idle(seat.carrier) then return end
        if combat:held(seat) and beginFlight(seat,platform,now,false) then return end
        if seat.flight then seat.failed=true;return end
        if not removePole(seat,platform.pole) then seat.failed=true;return end
        if seat.otherPole==platform then seat.otherPole=nil end
        seat.nextPole=nil
        if not combat:endHop(seat,now) then seat.failed=true end
        say('取消换桩 actor='..seat.key..' 起跳准备未读回，继续当前桩')
    end

    -- Evaluate the area's registered tops once per hop. Native platforms keep their original
    -- collision and lifetime. Only reserve one after confirming its material support and ownership.
    local function relayInside(seat,top)
        local _,inside=call(seat.area,'CheckIfPointLiesInsideArea',top)
        if inside==true then return true end
        -- A runtime-owned volume has one cooked query box without a baked map spline.
        local owner=U.field(seat.area,'Owner')
        if not same(owner,seat.source.actor) and not self.sources[U.key(owner)] then return false end
        local comp=U.field(seat.area,'DynamicMeshComponent')
        local _,area=call(comp,'GetOwner')
        if not same(area,seat.area) then return false end
        local boxes=U.array(U.struct(U.field(U.field(comp,'MeshBodySetup'),'AggGeom'),'BoxElems'))
        if not boxes or #boxes~=1 then return false end
        local _,distance=call(comp,'GetClosestPointOnCollision',top,{},name('None'))
        return distance==0
    end

    local function planHop(seat,anchor,now,mode)
        local at,bossAt=location(seat.carrier),location(seat.source.actor)
        local bossBody=shape(seat.source.actor,true)
        if not at or not bossAt or not bossBody then return nil,nil,'位置或体型未读回' end
        local gap,reach=poleSpacing(seat.actor,seat.body,bossBody)
        local distance=math.sqrt(distance2(at,anchor))
        local far=distance>1300+reach or math.abs(anchor.Z-seat.top.Z)>850
        local tops=areaTops(seat.area,seat.world)
        if not tops then return nil,nil,'本区桩清单未读回' end
        local function clear(top,occupiedOnly)
            return distance2(top,bossAt)>=gap^2 and clearsSeats(top,seat.actor,seat.body)
                and clearsPoles(top,seat.body,tops,occupiedOnly)
        end
        local dash=mode=='dash'
        local localRange=dash and 500 or 350
        local merged=U.field(seat.area,'EncounterPolePoolsMerged')==true
        local heading=math.atan(anchor.Y-at.Y,anchor.X-at.X)
        local direction=heading
        if dash or distance<=reach+100 then direction=heading+math.pi/2 end
        local dx,dy=math.cos(direction),math.sin(direction)
        local close,byKey,farther={},{}
        local count,bestScore=0,nil
        for _,row in ipairs(tops)do
            local pole,top=row.pole,row.top
            local allowed=canUsePost(seat,pole,merged)
            if row.free and allowed and reachable(at,top,seat.body) and clear(top,true) then
                local cabbage=U.field(pole,'CabbageActivated')==true
                local length=math.sqrt(distance2(at,top))
                local progress=distance-math.sqrt(distance2(top,anchor))
                local platform=nativePlatform(pole,top,seat.pawnChannel,now)
                if platform and platform.poleChannel==seat.poleChannel then
                    count=count+1
                    if length>1 and length<=(cabbage and 500 or localRange) then
                        close[#close+1]=pole
                        byKey[U.key(pole)]=platform
                    elseif far and progress>100 and (not bestScore or progress>bestScore) then
                        farther,bestScore=platform,progress
                    end
                end
            end
        end
        local function directional(x,y)
            if #close==0 then return end
            local library=options.library()
            local ok,pick=call(library,'PickPoleJumpTarget',at,{X=x,Y=y,Z=0},90,localRange,true,close,dash,500)
            if ok then return byKey[U.key(pick)] end
            -- Older bindings can lack the array call. Preserve the range, direction and
            -- near/far preference with the already validated candidates.
            local selected,bestLength
            for _,pole in ipairs(close)do
                local p=byKey[U.key(pole)]
                local vx,vy=p.top.X-at.X,p.top.Y-at.Y
                local len=math.sqrt(vx*vx+vy*vy)
                if vx*x+vy*y>=len*.70710678 and (not bestLength or
                    (dash and len>bestLength) or (not dash and len<bestLength)) then selected,bestLength=p,len end
            end
            return selected
        end
        local best=directional(dx,dy)
        if not best and (dash or distance<=reach+100) then best=directional(-dx,-dy) end
        local distanceText=string.format(' 双方=%.1fm 原版候选=%d/%d',math.sqrt(distance2(at,bossAt))/100,count,#tops)
        if best then return best,nil,'原版桩'..distanceText end
        if far and farther then return farther,nil,'原版中继桩'..distanceText end
        if not far then
            local previous=seat.otherPole
            if previous and validatePole(seat,previous) and reachable(at,previous.top,seat.body)
                and (not previous.borrowed or canUsePost(seat,previous.pole,merged))
                and distance2(at,previous.top)<=localRange^2 and distance2(previous.top,bossAt)>=gap^2 then
                return previous,nil,'近距换回已确认桩'..distanceText
            end
            -- A rejected native pole remains occupied space even when its pool is locked.
            for _,turn in ipairs({0,45,-45,90,-90,180})do
                local angle=direction+math.rad(turn)
                local step=dash and 450 or 280
                local top={X=at.X+math.cos(angle)*step,Y=at.Y+math.sin(angle)*step,Z=seat.top.Z}
                if reachable(at,top,seat.body) and clear(top,false) and relayInside(seat,top) then
                    return nil,top,'近距独立桩'..distanceText
                end
            end
            return nil,nil,'无可用近距落点'..distanceText
        end
        -- Advance from the current supported pole, not from the boss. Keep individual
        -- steps inside the native jump envelope, including the height of the landing.
        for _,step in ipairs({1100,800,500})do
            for _,turn in ipairs({0,30,-30,55,-55})do
                local angle=heading+math.rad(turn)
                local travel=math.min(step,math.max(0,distance-gap))
                local z=seat.top.Z+math.max(-650,math.min(650,(anchor.Z-seat.top.Z)*travel/math.max(distance,1)))
                local top={X=at.X+math.cos(angle)*travel,Y=at.Y+math.sin(angle)*travel,Z=z}
                if reachable(at,top,seat.body) and math.sqrt(distance2(top,anchor))<distance-100 and clear(top,false) then
                    if relayInside(seat,top) then return nil,top,'分段独立桩'..distanceText end
                end
            end
        end
        return nil,nil,'没有已确认在本区的可达中继点'..distanceText
    end

    local function fight(seat,now)
        if not combat then return end
        if not seat.combat and not combat:arm(seat,now) then seat.failed=true;return end
        local ok,wantsHop,mode=combat:tick(seat,now,idle(seat.actor) and idle(seat.carrier))
        if not ok then seat.failed=true;return end
        if not wantsHop then return end
        if not arenaPole(seat) then
            if seat.otherPole and validatePole(seat,seat.otherPole) then
                seat.nextPole=seat.otherPole
                return
            end
            if seat.otherPole and not removePole(seat,seat.otherPole.pole) then seat.failed=true;return end
            seat.otherPole=nil
            local anchor,anchorRead=sourceAnchor(seat.source)
            local top=anchor and chooseSpot(seat.actor,seat.carrier,seat.source,seat.body,anchor)
            if top and distance2(top,seat.top)<=1300^2 then seat.nextPole=spawnPole(seat,top,now) end
            if not seat.nextPole then
                local why=not anchor and anchorRead or not top and '没有满足体型间距的候选点'
                    or distance2(top,seat.top)>1300^2 and '目标桩超过跳跃范围' or '独立桩生成未读回'
                say('本轮换桩未开始 actor='..seat.key..' 原因='..tostring(why)
                    ..' 烈焰移动模式='..tostring(U.field(U.field(seat.source.actor,'CharacterMovement'),'MovementMode')))
            end
            if not seat.nextPole and not combat:endHop(seat,now) then seat.failed=true end
            return
        end
        mode=mode=='dash' and 'dash' or 'move'
        local anchor,why=sourceAnchor(seat.source)
        local platform,top
        if anchor then platform,top,why=planHop(seat,anchor,now,mode) end
        if (platform or top) and platform~=seat.otherPole and seat.otherPole then
            if not removePole(seat,seat.otherPole.pole) then seat.failed=true;return end
            seat.otherPole=nil
        end
        if platform then
            if platform==seat.otherPole then seat.nextPole=platform
            elseif U.field(platform.pole,'Occupied')==false and (U.key(U.field(platform.pole,'Owner')) or false)==platform.ownerKey then
                platform.readyToCheck=write(platform.pole,'Occupied',true)
                seat.nextPole=platform
            end
        elseif top then
            seat.nextPole=spawnPole(seat,top,now)
        end
        if seat.nextPole and U.field(seat.nextPole.pole,'CabbageActivated')==true then mode='dash' end
        seat.hopMode=mode
        local route=mode..'/'..tostring(why):match('^%S+')
        if now>=(seat.nextRouteLog or 0) or seat.routeReason~=route then
            seat.nextRouteLog=now+10;seat.routeReason=route
            local dest=seat.nextPole and seat.nextPole.top
            say('换桩选位 actor='..seat.key..' 动作='..mode..' '..tostring(why)..(dest and
                string.format(' 落点=%.0f,%.0f,%.0f 本跳=%.1fm',dest.X,dest.Y,dest.Z,math.sqrt(distance2(seat.top,dest))/100)
                or ' 本轮留桩'))
        end
        if seat.nextPole then hop(seat,now,true)
        elseif not combat:endHop(seat,now) then seat.failed=true end
    end

    function self:stop(why,arenaOnly)
        if options.duelExit then options.duelExit:clear(arenaOnly) end
        local complete=true
        for key,seat in pairs(self.seats)do
            if not arenaOnly or not seat.source.field then
                seat.groundExitEligible=false
                if release(seat,why or '停止') then self.seats[key]=nil else complete=false end
            end
        end
        for key,pickup in pairs(pickups)do
            if not arenaOnly or not pickup.field then
                if not same(options.world(),pickup.world) then pickups[key]=nil
                elseif not finishPickup(pickup) then complete=false end
            end
        end
        if complete and not arenaOnly then self.sources={};retryAt={};waiting={};failedFor={} end
        return complete
    end
    function self:releaseActor(actor)
        local complete=true
        for key,seat in pairs(self.seats)do
            if same(actor,seat.actor) or same(actor,seat.carrier) or same(actor,seat.source.actor) then
                seat.groundExitEligible=false
                -- The caller will destroy this carrier immediately after the owned state is restored.
                if same(actor,seat.carrier) then seat.moved=false end
                if release(seat,'角色清理') then self.seats[key]=nil else complete=false end
            end
        end
        for _,pickup in pairs(pickups)do
            if (same(actor,pickup.actor) or same(actor,pickup.source) or same(actor,pickup.retryCarrier))
                and same(options.world(),pickup.world) and not finishPickup(pickup) then complete=false end
        end
        return complete
    end
    function self:silence()
        for _,seat in pairs(self.seats)do stopFlight(seat) end
    end
    function self:holds(actor)
        for _,seat in pairs(self.seats)do
            if seat.moved and (same(actor,seat.carrier) or same(actor,seat.actor)) then return true end
        end
        return false
    end
    function self:engaged(actor)
        return pickups[U.key(actor)]~=nil or self:holds(actor)
    end
    function self:keepsMovement(actor,classPath)
        if self:holds(actor) then return true end
        return classPath==BOSS and (tag(actor,ON_POLE) or 0)>0
    end
    function self:count()
        local n=0
        for _ in pairs(self.seats)do n=n+1 end
        return n
    end
    function self:tick(members,status)
        local world=options.world()
        if not U.valid(world) then return end
        if currentWorld and not same(world,currentWorld) then
            if options.duelExit then options.duelExit:clear() end
            self:silence()
            pickups={}
            self.seats={};self.sources={};retryAt={};waiting={};failedFor={}
        end
        currentWorld=world
        if paused() then return end
        local now=options.now()
        if type(now)~='number' then return end
        local arenaActive=status and status.battle_active
        local active,roster,fieldTargets={},{},{}
        local function addSource(actor,team)
            local key=U.key(actor)
            if not key or active[key] or not alive(actor) or not U.inWorld(actor,world) or (tag(actor,ON_POLE) or 0)<=0 then return end
            local field=team=='map'
            local previous=self.sources[key]
            local source=previous and previous.field==field and same(previous.actor,actor) and previous or {actor=actor,field=field}
            if gone(source.area) then source.area=options.area(actor,world) end
            if not gone(source.area) and U.inWorld(source.area,world) then
                source.team=team
                active[key]=source
            end
        end
        for _,entry in ipairs(members or {})do
            if selectable(entry) then
                local actor=entry.actor
                if arenaActive and arenaSide(entry.team) and entry.class_path==BOSS then
                    addSource(actor,entry.team)
                elseif entry.team=='companion' then
                    local target=fieldSource(actor)
                    local key=target and U.key(actor)
                    if target and key and alive(actor) and U.inWorld(actor,world) then
                        roster[key]=entry
                        fieldTargets[key]=target
                        addSource(target,'map')
                    end
                end
            end
        end
        self.sources=active
        if options.duelExit then options.duelExit:tick(active,self.seats) end
        if not next(active) and not next(self.seats) and not next(pickups) then
            retryAt,waiting,failedFor={},{},{}
            return
        end
        if arenaActive then
            for _,entry in ipairs(members or {})do
                if arenaSide(entry.team) and selectable(entry) then
                    local actor=entry.actor;local key=U.key(actor)
                    if key and alive(actor) and U.inWorld(actor,world) then roster[key]=entry end
                end
            end
        end
        local function assignedOpponent(actor,entry)
            if entry.team=='companion' then return fieldTargets[U.key(actor)] end
            return options.opponent(actor)
        end
        local function opponent(actor,entry)
            local key=U.key(actor)
            local target=assignedOpponent(actor,entry)
            local pickup=pickups[key]
            if pickup and pickup.planned and pickup.ended and now<=pickup.handoffUntil
                and (not U.valid(target) or same(target,pickup.victim))
                and active[U.key(pickup.source)] and options.challenge:holdsHead(actor,pickup.source) then
                return pickup.source
            end
            return target
        end
        for key,seat in pairs(self.seats)do
            local actorKey=U.key(seat.actor)
            local owner=roster[actorKey]
            local target=owner and opponent(seat.actor,owner)
            local carrier=owner and options.carrier(seat.actor)
            local source=seat.source
            local pickup=seat.pickup
            local pending=pickup and options.challenge.headReadPending
                and options.challenge:headReadPending(seat.actor,source.actor)
            local inDuel=active[U.key(source.actor)]==source and owner and same(carrier,seat.carrier)
                and (not pickup or not pickup.cancelled and (not pickup.ended or options.challenge:holdsHead(seat.actor,source.actor)))
                and (same(target,source.actor) or (pickup and not pickup.ended))
                and clearTags(source.actor,PROTECTED) and alive(seat.carrier)
            if pending and not seat.releasing then
                -- Keep the same physical seat until the wave controller can resolve a missing HP sample.
                self.sources[U.key(source.actor)]=source
            elseif seat.releasing or not inDuel or gone(seat.pole) or reassigned(seat,seat.pole)
                or U.field(seat.pole,'Activated')~=true or seat.failed then
                local attempts=pickup and pickup.retries or source.retries and source.retries[actorKey] or 0
                local retry=inDuel and seat.failed and seat.retryFirst and attempts<2
                if pickup then
                    retry=retry and pickup.planned and pickup.ended and options.challenge:holdsHead(seat.actor,source.actor)
                        and (tag(seat.actor,'CharacterState.HasTempWeapon.HouHouHouHead') or 0)>0
                end
                local reason=seat.knockedOff and (seat.knockReason or seat.exitReason)
                if gone(seat.actor) then reason='challenger_left'
                elseif life(seat.actor)==false then reason='challenger_dead' end
                if not reason and not inDuel and seat.duelHadSupport and not seat.flight and not seat.nextPole
                    and same(carrier,seat.carrier) and U.inWorld(seat.carrier,seat.world) then
                    -- A target change can coincide with a real fall and skip the normal support check.
                    -- Missing position data or an actor still standing on the wood is insufficient.
                    local _,physical,inPlace,mode=supported(seat,seat)
                    if physical==false and inPlace==false and type(mode)=='number' then
                        seat.knockedOff=true;seat.moved=false;reason='support_lost'
                    end
                end
                if arenaPole(seat) and options.duelExit and reason and not seat.releasing and seat.duelHadSupport and pickup and pickup.ended
                    and pickup.planned and active[U.key(source.actor)]==source then
                    options.duelExit:request(seat,reason,active,self.seats)
                end
                -- A still-live holder can be returned to the ground after losing its weapon or pole.
                -- A previous retry, unrelated target change or manual clear cannot end the boss's native phase.
                local sameGroundDuel=arenaPole(seat) and options.duelExit and not reason and not retry and seat.confirmed and seat.duelHadSupport
                    and pickup and pickup.ended and pickup.headSeen and pickup.planned and not pickup.cancelled and owner
                    and active[U.key(source.actor)]==source and same(carrier,seat.carrier) and alive(seat.actor)
                    and alive(seat.carrier) and same(assignedOpponent(seat.actor,owner),source.actor) and clearTags(source.actor,PROTECTED)
                if not seat.releasing then
                    seat.groundExitEligible=sameGroundDuel and not seat.flight and not seat.nextPole
                    seat.releaseRead=reason or (active[U.key(source.actor)]~=source and '烈焰阶段不在'
                        or not owner and '执行者不在本场名单' or not same(carrier,seat.carrier) and '载体变更'
                        or not same(target,source.actor) and '当前对手已变更' or seat.failed and '跳跃或支撑未确认'
                        or '武器、保护或桩状态变更')
                end
                seat.releasing=true
                if release(seat,seat.releaseRead,retry) then
                    if sameGroundDuel and seat.groundExitEligible and seat.returnedGround and not seat.duelExitRequested then
                        options.duelExit:request(seat,'returned_ground',active,self.seats)
                    end
                    self.seats[key]=nil
                    actorKey=actorKey or key
                    -- Recheck a verified arena head holder between native actions without extending its original retry window.
                    retryAt[actorKey]=now+(retry and pickup and arenaSource(source) and 1.25 or RETRY)
                    if retry then
                        if pickup then
                            -- Keep the retry budget on the award even across an unreadable source tick.
                            pickup.retries=attempts+1
                            pickup.retryUntil=now+RETRY+HANDOFF
                            pickup.handoffUntil=pickup.retryUntil
                            pickup.retryCarrier=carrier
                        else
                            source.retries=source.retries or {}
                            source.retries[actorKey]=attempts+1
                        end
                        say('首跳遇阻，返地后重新选桩 actor='..actorKey..' 重试='..(attempts+1)..' 保留原版狮头='..tostring(pickup~=nil))
                    elseif seat.failed then failedFor[actorKey]=source end
                end
            elseif seat.flight then finishFlight(seat,now)
            elseif seat.nextPole then hop(seat,now)
            elseif seat.boardedAt then
                if verifySeat(seat,now) then fight(seat,now) end
            elseif options.challenge:holdsHead(seat.actor,seat.source.actor) then board(seat,now) end
        end
        for key,pickup in pairs(pickups)do
            local owner=roster[key]
            local carrier=owner and options.carrier(pickup.actor)
            if not self.seats[U.key(carrier)] and not (options.challenge.headReadPending
                and options.challenge:headReadPending(pickup.actor,pickup.source)) then
                local stale=not owner or not active[U.key(pickup.source)] or pickup.cancelled
                if pickup.retryUntil then
                    stale=stale or not same(carrier,pickup.retryCarrier) or not same(opponent(pickup.actor,owner),pickup.source)
                        or not options.challenge:holdsHead(pickup.actor,pickup.source)
                        or tag(pickup.actor,'CharacterState.HasTempWeapon.HouHouHouHead')==0
                end
                if stale or pickup.ended and now>pickup.handoffUntil then
                    pickup.cancelled=true
                    finishPickup(pickup)
                end
            end
        end
        if not next(active) then return end
        -- At most one new native actor per support tick, including multi-opponent battles.
        for key,entry in pairs(roster)do
            if entry.class_path~=BOSS and (not retryAt[key] or now>=retryAt[key]) then
                local target=opponent(entry.actor,entry)
                local source=active[U.key(target)]
                local pickup=pickups[key]
                if source and source~=failedFor[key] and source.team~=entry.team
                    and (not pickup or not pickup.cancelled and same(pickup.source,source.actor) and same(pickup.area,source.area))
                    and options.challenge:holdsHead(entry.actor,source.actor) and clearTags(source.actor,PROTECTED) then
                    local carrier=options.carrier(entry.actor)
                    if U.valid(carrier) and not self.seats[U.key(carrier)] then
                        retryAt[key]=now+0.5
                        create(entry.actor,carrier,source,now)
                        break
                    end
                end
            end
        end
    end
    return self
end

return LionNPC
