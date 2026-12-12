package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local LionNPC=require('lion_npc')
local bossPath='/Game/RenewalContent/Actors/Mobs/Normal/BP_Monster_LionDancer_P2.BP_Monster_LionDancer_P2_C'
local polePath='/Game/RenewalContent/Actors/SpecialMove/Volume/BP_LionDancing_Pole_Base.BP_LionDancing_Pole_Base_C'
local onPole='CharacterState.AbilityState.LionDancer.OnPole'
local protected='CharacterState.Unselectable.Force.Perform'
local address=0
local function object(fields)
    address=address+1
    fields.address=address
    fields.IsValid=function(self)return not self.gone end
    fields.GetOuter=function(self)assert(not self.gone);return self.outer end
    fields.GetAddress=function(self)assert(not self.gone);return self.address end
    return fields
end
local function ignores(component,other)
    for _,ignored in ipairs(component.MoveIgnoreComponents)do
        if ignored==other then return true end
    end
    return false
end
local function collider(outer,channel)
    return object({outer=outer,channel=channel,responses={},MoveIgnoreComponents={},
        GetCollisionObjectType=function(self)return self.channel end,
        GetCollisionResponseToChannel=function(self,key)return self.responses[key] or 0 end,
        SetCollisionResponseToChannel=function(self,key,value)self.responses[key]=value end,
        SetCollisionEnabled=function(self,value)self.mode=value end,
        GetCollisionEnabled=function(self)return self.mode end,
        CopyArrayOfMoveIgnoreComponents=function(self)
            return {table.unpack(self.MoveIgnoreComponents)}
        end,
        IgnoreComponentWhenMoving=function(self,other,ignore)
            assert(other:IsValid())
            for i,component in ipairs(self.MoveIgnoreComponents)do
                if component==other then
                    if not ignore then table.remove(self.MoveIgnoreComponents,i) end
                    return
                end
            end
            if ignore then self.MoveIgnoreComponents[#self.MoveIgnoreComponents+1]=other end
        end,
        SetGenerateOverlapEvents=function(self,value)self.overlapEvents=value end})
end
local function fixture(combat,nativeWave)
    local h={now=0,world=object({}),poles={},resume={},log={},members={},timers={},timerId=0,battle={battle_active=true}}
    local npcBase=object({GetFullName=function()return 'Class /Script/ProjectPBZ.PBZCharacter_NPC' end})
    function h:unit(path,team,mode,radius,x)
        local actor=object({outer=self.world,hp=100,tags={},at={X=x or 250,Y=0,Z=radius*2+3},moves={},teleports={}})
        local cls=object({GetFullName=function()return 'BlueprintGeneratedClass '..path end,GetSuperStruct=function()return npcBase end})
        actor.GetFullName=function(self)return 'NPC '..self.address end
        actor.GetClass=function()return cls end
        actor.K2_GetActorRotation=function()return {Pitch=0,Yaw=180,Roll=0} end
        actor.K2_TeleportTo=function(a,dest)
            assert(not a.gone)
            a.at=dest
            a.teleports[#a.teleports+1]=dest
            a.CharacterMovement.base=nil
            return true
        end
        actor.K2_SetActorLocationAndRotation=function(a,dest,_,sweep,hit,teleport)
            assert(not a.gone and sweep and not teleport)
            if self.block and self.block(a,dest,hit) then return false end
            a.at=dest
            a.moves[#a.moves+1]=dest
            a.CharacterMovement.base=nil
            return true
        end
        actor.CapsuleComponent=collider(actor,19)
        actor.CapsuleComponent.GetScaledCapsuleRadius=function()return radius end
        actor.CapsuleComponent.GetScaledCapsuleHalfHeight=function()return radius*2 end
        actor.CharacterMovement=object({outer=actor,MovementMode=mode,bCanWalkOffLedges=true,bCanWalkOffLedgesWhenCrouching=true,
            GetMovementBase=function(self)return self.base end,
            StopMovementImmediately=function()end,
            SetMovementMode=function(move,value)
                move.MovementMode=value
                move.base=nil
                if value~=1 or self.noBase then return end
                for _,pole in ipairs(self.area.ActivatedPoles)do
                    local top=pole.StandPoint:K2_GetComponentLocation()
                    if pole.SM_WoodPost_001 and not pole.gone
                        and not ignores(actor.CapsuleComponent,pole.SM_WoodPost_001)
                        and math.abs(actor.at.Z-top.Z-radius*2-3)<1
                        and (actor.at.X-top.X)^2+(actor.at.Y-top.Y)^2<1 then
                        move.base=pole.SM_WoodPost_001
                        break
                    end
                end
            end})
        actor.AbilitySystemComponent=object({outer=actor,GetGameplayTagCount=function(_,value)
            if actor.noTags then return nil end
            return actor.tags[value.TagName] or 0
        end})
        if team then self.members[#self.members+1]={actor=actor,class_path=path,team=team} end
        return actor
    end
    h.boss=h:unit(bossPath,'red',5,50,0)
    h.boss.at.Z=603
    h.boss.tags[onPole]=1
    h.area=object({outer=h.world,ActivatedPoles={},DeactivatedPoles={},EncounterPolePoolsMerged=false,
        CheckIfPointLiesInsideArea=function()return true end})
    h.anchor=object({outer=h.world,Area=h.area,Activated=true,Occupied=true,
        StandPoint=object({K2_GetComponentLocation=function()return {X=0,Y=0,Z=500} end})})
    h.area.ActivatedPoles[1]=h.anchor
    h.area.ReceiveActorBeginOverlap=function(area,pole)
        assert(pole.Owner and pole.Occupied and not pole.PlayerCanJump and not pole.CanCreateLink)
        pole.Area=area
        area.ActivatedPoles[#area.ActivatedPoles+1]=pole
    end
    h.area.UnregisterPole=function(area,pole)
        assert(pole~=h.anchor,'original map pole must not be touched')
        for i,other in ipairs(area.ActivatedPoles)do
            if other==pole then table.remove(area.ActivatedPoles,i);break end
        end
    end
    local poleClass=object({GetFullName=function()return 'BlueprintGeneratedClass '..polePath end})
    local statics=object({
        BeginDeferredActorSpawnFromClass=function(_,world,cls,transform,collision,owner,scale)
            assert(world==h.world and cls==poleClass and collision==1 and scale==1)
            local at=transform.Translation
            local pole=object({outer=world,Owner=owner,Activated=true,scale=transform.Scale3D,
                StandPoint=object({K2_GetComponentLocation=function()return {X=at.X,Y=at.Y,Z=at.Z+500.126801} end})})
            pole.SM_WoodPost_001=collider(pole,1)
            pole.SetActorEnableCollision=function(self,on)self.collision=on end
            pole.IsOverlappingActor=function(self,area)
                return self.collision and self.SM_WoodPost_001.overlapEvents and area==h.area and not h.noOverlap
            end
            pole.K2_DestroyActor=function(self)
                for _,other in ipairs(h.area.ActivatedPoles)do assert(other~=self) end
                self.gone=true
            end
            h.poles[#h.poles+1]=pole
            return pole
        end,
        FinishSpawningActor=function(_,pole)
            assert(pole.Occupied and not pole.PlayerCanJump and not pole.CanCreateLink)
            return pole
        end})
    local library=object({ResumeLionDancerPoleClusterActions=function(_,area,actor)
        assert(area==h.area and actor.at.Z>200 and #h.area.ActivatedPoles>1)
        if h.checkResume then h.checkResume(actor) end
        h.resume[#h.resume+1]=actor
        return h.resumeCount or 1
    end})
    -- Movement fixtures start after a completed pickup; the wave controller tests actual admission.
    h.challenge={holdsHead=function()return true end,ticket=function()return {} end,award=function()return true end}
    if nativeWave then
        h.challenge=require('lion_challenge').new({world=function()return h.world end,hp=function(a)return a.hp end,
            clock=function()return h.now end,tag=function(a,t)return a.tags[t] end,
            companionOpponent=function(a)return a.target end,findAll=function()return h.passives or {} end})
    end
    h.adapter=LionNPC.new({challenge=h.challenge,log=function(message)h.log[#h.log+1]=message end,
        now=function()return h.now end,paused=function()return h.paused end,world=function()return h.world end,area=function()return h.area end,
        location=function(a)assert(not a.gone);return a.at end,hp=function(a)assert(not a.gone);h.healthReads=(h.healthReads or 0)+1;return a.hp end,
        ground=function()if not h.noTrace then return h.testGround or 0 end end,isDestroying=function(a)return a.gone end,
        statics=function()return statics end,find=function(path)
            if path=='/Script/MotionWarping.MotionWarpingComponent' then return h.warpClass end
            assert(path==polePath);return poleClass
        end,
        library=function()return library end,range=function(a)return a.range end,
        duelExit={request=function(_,seat,why,sources,seats)
            assert(seat.duelHadSupport and sources[tostring(seat.source.actor.address)]==seat.source and seats[seat.key]==seat)
            h.exitEvents=h.exitEvents or {};h.exitEvents[#h.exitEvents+1]=why
        end,tick=function()end,clear=function()end},
        opponent=function(a)return a.target end,carrier=function(a)if not a.mountPending then return a.mount or a end end,
        fname=function(s)return s end,combat=combat,busy=function(actor)return actor.executing==true end,
        loop=function(ms,fn)
            assert(ms==16)
            h.timerId=h.timerId+1
            h.timers[h.timerId]=fn
            return h.timerId
        end,
        cancel=function(id)h.timers[id]=nil end})
    function h:frames(seconds)
        local untilTime=self.now+seconds
        while self.now<untilTime do
            self.now=math.min(self.now+0.016,untilTime)
            for _,callback in pairs(self.timers)do callback() end
        end
    end
    function h:tick(seconds)
        self:frames(seconds or 0.5)
        if nativeWave then self.challenge:sync(self.members,self.battle.battle_active)end
        self.adapter:tick(self.members,self.battle)
    end
    function h:board()
        self:tick();self:tick();self:tick(1.4);self:tick()
    end
    return h
end
local function enemy(h,mode,radius,path)
    local npc=h:unit(path or '/Test/CustomNPC.CustomNPC_C','blue',mode or 1,radius or 35)
    npc.target=h.boss
    return npc
end
local function test(name,fn)fn();print('ok - '..name)end
test('active ordinary arena skips pole health scans and wakes for a late lion',function()
    local h=fixture();h.members={}
    for i=1,32 do h:unit('/Test/Ordinary.Ordinary_C',i%2==0 and 'red' or 'blue',1,35) end
    for _=1,120 do h:tick() end
    assert((h.healthReads or 0)==0 and #h.poles==0)
    h.members[#h.members+1]={actor=h.boss,class_path=bossPath,team='red'}
    h.members[1].actor.target=h.boss;h:board()
    assert(#h.resume==1 and #h.poles==1)
end)

test('idle arena and companions without a live field wave do not read fighter HP',function()
    local h=fixture()
    h.battle.battle_active=false
    enemy(h);enemy(h)
    h:unit('/Test/Companion.Companion_C','companion',1,35)
    h:tick()
    assert((h.healthReads or 0)==0 and #h.poles==0,'do not verify health for unrelated inactive combatants')
end)

test('native phase protection and unknown tags keep opponents on the ground',function()
    local h=fixture()
    local npc=enemy(h)
    h.boss.tags[protected]=1
    h:tick()
    h.boss.noTags=true
    h:tick()
    assert(#h.poles==0 and #npc.moves==0)
end)

test('native lion dance movement is not treated as a stuck actor',function()
    local h=fixture()
    assert(h.adapter:keepsMovement(h.boss,bossPath))
    h.boss.tags[onPole]=0
    assert(not h.adapter:keepsMovement(h.boss,bossPath))
    assert(not h.adapter:keepsMovement(enemy(h),'/Test/CustomNPC.CustomNPC_C'))
end)
test('a pole left in the area list from another world cannot anchor an arena jump',function()
    local h=fixture();local a=enemy(h)
    local old=object({});h.anchor.outer=old
    h:tick()
    print('MEASURE lion foreign anchor spawned poles='..#h.poles)
    assert(#h.poles==0 and not h.adapter:holds(a))
    h.anchor.outer=h.world;h:board()
    assert(#h.poles==1 and #h.resume==1)
    assert(h.adapter:stop() and h.poles[1].gone and not h.anchor.gone)
end)

test('an arbitrary native walker boards an owned pole and restores the movement snapshot',function()
    local h=fixture()
    local npc=enemy(h,2)
    h:tick()
    assert(#h.poles==1 and #npc.moves==0 and #h.resume==0)
    h:tick()
    h:frames(0.8)
    assert(h.adapter:holds(npc) and #npc.moves>1 and npc.at.Z>73 and npc.at.Z<700 and #npc.teleports==0)
    assert(npc.CharacterMovement.MovementMode==5 and #h.resume==0)
    h:tick(0.6)
    assert(math.abs(npc.at.Z-573)<0.01)
    assert(npc.CharacterMovement.MovementMode==1 and not npc.CharacterMovement.bCanWalkOffLedges)
    assert(npc.CapsuleComponent.responses[1]==2 and h.poles[1].Area==h.area)
    assert(#h.resume==0,'position alone does not confirm a walking unit has a floor')
    h:tick()
    assert(#h.resume==1 and h.resume[1]==npc and npc.hp==100)
    h.boss.tags[onPole]=0
    h:tick()
    assert(npc.at.Z==73 and npc.CharacterMovement.MovementMode==2 and npc.CharacterMovement.bCanWalkOffLedges)
    assert(npc.CapsuleComponent.responses[1]==0 and h.poles[1].gone and h.adapter:count()==0)
    assert(#h.area.ActivatedPoles==1 and h.area.ActivatedPoles[1]==h.anchor)
end)

test('first landing is planned only within a real jump of the carrier',function()
    local h=fixture();local npc=enemy(h);local x=npc.at.X
    npc.at.X=x+5000;h:tick();h:tick(1)
    assert(#h.poles==0 and #npc.teleports==0,'do not reserve an unreachable pole or consume this head opportunity')
    npc.at.X=x;h:board();assert(#h.resume==1 and npc.CharacterMovement.base==h.poles[1].SM_WoodPost_001)
end)
test('a first landing without support can return to ground and use another pole',function()
    local h=fixture();local npc=enemy(h);h.noBase=true;h:board()
    h:tick(1.5);h:tick();assert(#h.resume==0 and h.poles[1].gone)
    h.noBase=false;h:tick(5.1);h:tick();h:tick(1.4);h:tick()
    assert(#h.poles==2 and #h.resume==1 and npc.CharacterMovement.base==h.poles[2].SM_WoodPost_001)
end)
test('a rider waits for its own mount and only the carrier is moved',function()
    local h=fixture()
    local rider=enemy(h,0)
    rider.mountPending=true
    h:tick()
    assert(#h.poles==0)
    rider.mount=h:unit('/Test/Mount.Mount_C',nil,1,95)
    rider.mountPending=false
    h:board()
    assert(#rider.moves==0 and #rider.mount.moves>1 and h.resume[1]==rider.mount)
    assert(h.poles[1].Owner==rider.mount and h.poles[1].scale.X>=3)
    assert(h.adapter:stop() and h.poles[1].gone and rider.mount.at.Z==193)
end)

test('the last lion execution can finish over a prepared pole without missing the next idle tick',function()
    local h=fixture()
    local npc=enemy(h,5)
    npc.executing=true
    h:tick()
    assert(#h.poles==1 and #npc.moves==0,'prepare the pole during the execution tail')
    for _=1,8 do h:tick() end
    assert(#npc.moves==0 and not h.poles[1].gone,'keep waiting through the rest of the execution')
    npc.executing=false
    npc.CharacterMovement.MovementMode=1
    h:tick()
    assert(npc.CharacterMovement.MovementMode==5 and next(h.timers),'start the jump when the execution releases the actor')
    h:tick(1.4)
    h:tick()
    assert(#h.resume==1 and h.adapter:holds(npc))
end)

test('an elevated boss can be located by its actual feet and the registered pole top',function()
    local h=fixture()
    local npc=enemy(h)
    h.anchor.Occupied=false
    h:board()
    assert(#h.resume==1 and #npc.moves>1,'the temporary Occupied flag can be cleared by native transitions')
end)

test('flying units retain their movement mode and continue after leaving the pole',function()
    local h=fixture()
    local npc=enemy(h,5)
    h:board()
    assert(#h.resume==1 and npc.CharacterMovement.MovementMode==5 and npc.CharacterMovement.bCanWalkOffLedges)
    npc.at={X=750,Y=0,Z=600}
    h:tick();h:tick(1.2);h:tick()
    assert(#npc.teleports==0 and npc.at.X==750 and npc.CharacterMovement.MovementMode==5 and h.poles[1].gone)
end)

test('unsupported and busy movement waits rather than interrupting an action',function()
    local h=fixture()
    local npc=enemy(h,3)
    h:tick()
    assert(#h.poles==0)
    npc.CharacterMovement.MovementMode=1
    npc.tags['Ability.Action']=1
    h:tick(6)
    assert(#h.poles==0)
    npc.tags['Ability.Action']=0
    h:tick(6);h:tick();h:tick(1.4);h:tick()
    assert(#h.resume==1)
end)

test('failed pole registration leaves the actor and its collisions untouched',function()
    local h=fixture()
    local npc=enemy(h)
    h.noOverlap=true
    h:tick();h:tick();h:tick()
    assert(h.poles[1].gone and #npc.moves==0 and #h.resume==0)
    assert(npc.CapsuleComponent.responses[1]==nil and npc.CharacterMovement.bCanWalkOffLedges)
end)

test('the original scatter resumes only after a real physical floor readback',function()
    local h=fixture()
    local npc=enemy(h)
    h.noBase=true
    h:board();h:tick(2);h:tick()
    assert(#h.resume==0 and npc.at.Z==73 and #npc.teleports==1 and h.poles[1].gone)
end)

test('a nearby walkable floor hit on the intended pole can confirm landing before the movement base updates',function()
    local h=fixture()
    local npc=enemy(h)
    local reportedComponent=collider(h.world,1)
    local distance=3
    h.noBase=true
    function npc.CharacterMovement:K2_FindFloor(at,out)
        assert(at.X==npc.at.X and at.Y==npc.at.Y and at.Z==npc.at.Z and self.MovementMode==1)
        assert(not ignores(npc.CapsuleComponent,h.poles[1].SM_WoodPost_001),'restore pole collision before checking its floor')
        out.bWalkableFloor=true
        out.FloorDist=distance
        out.HitResult={Component=reportedComponent}
    end
    h:tick();h:tick();h:frames(1.4)
    h:tick(0.01)
    assert(#h.resume==0 and not npc.CharacterMovement.bForceNextFloorCheck,'an unrelated floor must not confirm the target pole')
    reportedComponent=h.poles[1].SM_WoodPost_001
    distance=80
    h:tick(0.1)
    assert(#h.resume==0 and not npc.CharacterMovement.bForceNextFloorCheck,'a distant floor must not confirm landing')
    distance=3
    h:tick(0.1);h:tick(0.1)
    assert(#h.resume==1 and npc.CharacterMovement.base==nil and npc.CharacterMovement.bForceNextFloorCheck)
    assert(#npc.teleports==0 and h.adapter:holds(npc) and h.adapter:stop())
end)

test('partial relocation and actor invalidation both clean up owned poles',function()
    local h=fixture()
    local npc=enemy(h)
    h.block=function(_,dest)return dest.Z>200 end
    h:tick();h:tick();h:tick(1.4);h:tick()
    assert(npc.at.Z==73 and h.poles[1].gone and #h.resume==0)
    h.block=nil
    h:tick(6)
    assert(#h.poles==1,'one failure per native phase avoids repeated actor creation')
    h.boss.tags[onPole]=0;h:tick()
    h.boss.tags[onPole]=1;h:board()
    npc.gone=true
    h:tick()
    assert(h.poles[2].gone and h.adapter:count()==0 and #h.area.ActivatedPoles==1)
end)

test('inactive fights and map changes do not take over other actors',function()
    local h=fixture()
    local npc=enemy(h)
    h.battle.battle_active=false
    h:tick()
    assert(#h.poles==0)
    h.battle.battle_active=true
    h:tick();h:tick();h:frames(0.8)
    local moved=#npc.moves
    h.world=object({})
    h.members={}
    h:tick()
    assert(#npc.moves==moved and not next(h.timers) and not h.poles[1].gone and h.adapter:count()==0)
end)

test('opponents on other targets and non-fighting actors stay put',function()
    local h=fixture()
    local npc=enemy(h)
    h.members[2].stand=true
    local other=enemy(h)
    other.target=h:unit('/Test/Other.Other_C','red',1,30)
    h:tick()
    assert(#h.poles==0 and #npc.moves==0 and #other.moves==0)
end)

local function combatFixture()
    local combat={hops=0,landings=0,turn=false,restored=0}
    function combat:arm(seat)seat.combat={};return true end
    function combat:held(seat)return seat.combat~=nil end
    function combat:tick()
        local requested=self.turn
        self.turn=false
        return true,requested,self.mode
    end
    function combat:beginHop(_,first,mode)self.hops=self.hops+1;self.lastMode=mode;return true end
    function combat:endHop()self.landings=self.landings+1;return true end
    function combat:release(seat)seat.combat=nil;return true end
    function combat:captureWeapon()return {} end
    function combat:restoreWeapon()self.restored=self.restored+1;return true end
    return combat
end

local function travelFixture()
    local combat=combatFixture()
    local h=fixture(combat)
    local npc=enemy(h,1,42)
    h:board()
    local origin=npc.at.X
    h.boss.at.X=origin+3820
    h.anchor.StandPoint.K2_GetComponentLocation=function()return {X=h.boss.at.X,Y=0,Z=500} end
    function h:platform(x,z,opts)
        opts=opts or {}
        local pole=object({outer=opts.world or self.world,Area=opts.area or self.area,PlayerCanJump=opts.jumpable~=false,Activated=true,Occupied=opts.occupied or false,
            StandPoint=object({K2_GetComponentLocation=function()return {X=origin+x,Y=0,Z=z or 500} end})})
        pole.SM_WoodPost_001=collider(pole,1)
        pole.SM_WoodPost_001.mode=3;pole.SM_WoodPost_001.responses[19]=2
        self.area.ActivatedPoles[#self.area.ActivatedPoles+1]=pole
        return pole
    end
    function h:turn()
        combat.turn=true
        self:tick();self:tick();self:tick(1.4)
    end
    return h,npc,origin,combat
end

test('ordinary moves use short authorized posts and native dashes use the farther lateral post',function()
    for _,mode in ipairs({'move','dash'})do
        local h,npc,origin,combat=travelFixture()
        h.boss.at.X=origin+650
        local function platform(x,y,jumpable,cabbage)
            local p=h:platform(x,nil,{jumpable=jumpable})
            p.StandPoint.K2_GetComponentLocation=function()return {X=origin+x,Y=y,Z=500} end
            p.CabbageActivated=cabbage
            return p
        end
        -- The eligible native posts fit the real direction cone and actor clearance.
        local short=platform(220,0,true,false)
        local long=platform(330,0,true,false)
        local side1,side2=platform(0,220,true,false),platform(0,445,true,false)
        local locked=platform(0,490,false,false)
        h.area.EncounterPolePoolsMerged=false
        combat.mode=mode;combat.turn=true
        h:tick()
        local seat=h.adapter.seats[tostring(npc.address)]
        assert(seat.flight and seat.flight.platform.pole==(mode=='move' and short or side2),'must start the approved native hop in the request tick')
        assert(combat.lastMode==mode and not locked.Occupied)
        h:tick(1.5);h:tick()
        assert(npc.CharacterMovement.base==(mode=='move' and short or side2).SM_WoodPost_001)
        h.adapter:stop()
    end
end)

test('merged pools admit a previously restricted native dash pole and cabbage moves use dash timing',function()
    local h,npc,origin,combat=travelFixture()
    h.boss.at.X=origin+640;h.area.EncounterPolePoolsMerged=true
    local p=h:platform(300,nil,{jumpable=false});p.CabbageActivated=true
    combat.mode='move';combat.turn=true;h:tick()
    local seat=h.adapter.seats[tostring(npc.address)]
    assert(seat.flight and seat.flight.platform.pole==p and combat.lastMode=='dash')
    h:frames(.4);assert(npc.at.X>origin,'dash should lift in its own motion window')
    h:tick(1.4);h.adapter:stop()
end)

test('a real reaction during relay cook cancels the next platform before the jumper moves',function()
    local h,npc,_,combat=travelFixture()
    local first=npc.CharacterMovement.base
    local calls=0
    combat.react=function()calls=calls+1;return 'hit' end
    combat.mode='dash';combat.turn=true
    h:tick()
    assert(calls==0 and #h.poles==2 and not h.poles[2].gone)
    h:tick()
    assert(calls==1 and h.poles[2].gone and npc.CharacterMovement.base==first)
    assert(not h.exitEvents and #npc.teleports==0)
    h.adapter:stop()
end)

test('locked public poles leave room for an independent local step without opening the pool',function()
    local h,npc,origin,combat=travelFixture()
    h.boss.at.X=origin+1450
    local locked=h:platform(215,nil,{jumpable=false})
    h.area.EncounterPolePoolsMerged=false
    combat.mode='move';combat.turn=true
    h:tick();h:tick();h:tick(1.4)
    assert(#h.poles==2 and npc.CharacterMovement.base==h.poles[2].SM_WoodPost_001)
    local top=h.poles[2].StandPoint:K2_GetComponentLocation()
    assert((top.X-origin-215)^2+top.Y^2>=(42+25+75)^2)
    assert(not locked.Occupied and not locked.PlayerCanJump and not h.area.EncounterPolePoolsMerged)
    h.adapter:stop()
end)

test('a supported BvB landing keeps only the outstanding second projectile on its game clock',function()
    for _,case in ipairs({'timed','hit','support','stop','world','single'})do
        local h,npc,origin,combat=travelFixture()
        h.boss.at.X=origin+640;h:platform(300)
        local fired={}
        function combat:beginHop(seat,first,mode,now)
            self.hops=self.hops+1
            if not first then
                self.start=now
                seat.combat.volley={at=now+.8364,finish=now+2.1667,extra=false}
            end
            return true
        end
        function combat:travel(seat,now)
            local v=seat.combat and seat.combat.volley
            if v and v.at and now>=v.at then
                fired[#fired+1]=now-self.start
                if v.extra or case=='single' then v.at=nil
                else v.extra=true;v.at=self.start+1.4966 end
            end
        end
        function combat:react(seat,now)
            if case=='hit' and now-self.start>1.4 then seat.combat.volley=nil;return 'hit' end
        end
        combat.mode='move';combat.turn=true;h:tick()
        h:frames(1.42);h:tick(.005)
        assert(#fired==1 and npc.CharacterMovement.base,'expected the first projectile and real landing')
        local sweepCount=#npc.moves
        if case=='support' then npc.CharacterMovement.base=nil; npc.at.X=npc.at.X+400 end
        if case=='stop' then assert(h.adapter:stop()) end
        if case=='world' then h.world=object({}) end
        h:frames(.50)
        if case=='timed' then
            assert(#fired==2 and fired[2]>=1.4966 and fired[2]-1.4966<.017,'delayed second shot missed its native timestamp')
            assert(#npc.moves==sweepCount,'landed shot wake must not drive the character')
        else assert(#fired==1,case) end
        assert(next(h.timers)==nil,'no timer remains after the single pending shot')
    end
end)

test('map challengers retain their established two-shot movement entry',function()
    local h,npc,origin,combat=travelFixture()
    local seat=h.adapter.seats[tostring(npc.address)]
    seat.source.field=true;seat.source.team='map';h.battle.battle_active=false
    h.members[2].team='companion'
    h.challenge.fieldSource=function(_,a)if a==npc then return h.boss end end
    local readCount=0
    h.area.CheckIfPointLiesInsideArea=function()readCount=readCount+1;return true end
    combat.mode='dash';combat.turn=true
    h:tick()
    assert(h.adapter.seats[seat.key]==seat and not combat.turn and not seat.flight and not seat.nextPole and #h.poles==1 and readCount==0,
        'a map challenger was routed through the new arena planner')
    h.adapter:stop()
end)

test('native free platforms carry a distant challenger forward without backtracking or a teleport',function()
    local h,npc,origin=travelFixture()
    local foreign=h:platform(1150,500,{world=object({})})
    local occupied=h:platform(1180,500,{occupied=true})
    local tooHigh=h:platform(1250,1500)
    local one,two,three=h:platform(850),h:platform(1970),h:platform(3070)
    local last=origin
    for _,pole in ipairs({one,two,three})do
        h:turn()
        assert(npc.CharacterMovement.base==pole.SM_WoodPost_001 and pole.Occupied,'did not land on the next free native pole')
        assert(npc.at.X>last and npc.at.X-last<=1300);last=npc.at.X
    end
    assert(#npc.teleports==0 and #h.poles==1)
    assert(occupied.Occupied and not foreign.Occupied and not tooHigh.Occupied)
    h.adapter:stop()
    for _,pole in ipairs({one,two,three})do assert(not pole.Occupied and not pole.gone) end
end)

test('a distant duel with no usable native poles advances inside the area in bounded hops',function()
    local h,npc,origin=travelFixture()
    local last=origin
    h.area.CheckIfPointLiesInsideArea=function()return true end
    for _=1,3 do
        h:turn()
        assert(npc.at.X>last+100 and npc.at.X-last<=1300,'route did not advance within a single hop')
        assert(npc.CharacterMovement.base and #npc.teleports==0)
        last=npc.at.X
    end
    h.adapter:stop()
    for _,pole in ipairs(h.poles)do assert(pole.gone) end
end)

test('no outer platform is created when the arena rejects every intermediate top',function()
    local h,npc=travelFixture()
    local base=npc.CharacterMovement.base
    h.area.CheckIfPointLiesInsideArea=function()return false end
    h:turn();h:turn()
    assert(npc.CharacterMovement.base==base and #h.poles==1 and #npc.teleports==0)
    h.adapter:stop()
end)

test('the owned query box can confirm a relay point without a baked map spline',function()
    local h,npc,origin=travelFixture()
    h.area.Owner=h.boss
    h.area.CheckIfPointLiesInsideArea=function()return false end
    local comp=object({outer=h.area,MeshBodySetup=object({AggGeom={BoxElems={{X=10400,Y=10400,Z=3800}}}})})
    comp.GetOwner=function()return h.area end
    comp.GetClosestPointOnCollision=function(_,top)assert(top.X>origin);return 0 end
    h.area.DynamicMeshComponent=comp
    h:turn()
    assert(npc.at.X>origin+100 and #npc.teleports==0 and npc.CharacterMovement.base~=nil)
    h.adapter:stop()
end)

local function modelPoleRims(h)
    local bypassed={}
    h.block=function(actor,dest,hit)
        if dest.Z>=actor.at.Z then return false end
        for _,pole in ipairs(h.area.ActivatedPoles)do
            local mesh=pole.SM_WoodPost_001
            if mesh and not pole.gone then
                local top=pole.StandPoint:K2_GetComponentLocation()
                local offset=(dest.X-top.X)^2+(dest.Y-top.Y)^2
                local clearance=dest.Z-top.Z-actor.CapsuleComponent:GetScaledCapsuleHalfHeight()
                if offset>2^2 and offset<70^2 and clearance>8 and clearance<140 then
                    -- An oversized rim can intercept the capsule before its center reaches StandPoint.
                    if not ignores(actor.CapsuleComponent,mesh) then
                        hit.bBlockingHit=true
                        hit.Component=mesh
                        return true
                    end
                    bypassed[pole]=true
                end
            end
        end
        return false
    end
    return bypassed
end

test('a staged pickup selects the newly registered pole at the native warp target',function()
    local combat=combatFixture()
    local h=fixture(combat,true)
    local npc,other=enemy(h),enemy(h)
    local wave=require('lion_challenge')
    local victim=h:unit(wave.CUB,'red',1,25)
    h.members[#h.members].summoner=h.boss
    h:tick();assert(#h.poles==0 and not h.adapter:beginPickup(npc,victim,h.members,h.battle))
    victim.tags[wave.LAST]=1
    assert(h.adapter:beginPickup(npc,victim,h.members,h.battle))
    h.adapter:pickupEnded(npc,false)
    assert(not h.challenge:holdsHead(npc,h.boss) and combat.restored==1)
    npc.target=victim;npc.executing=true
    assert(h.adapter:beginPickup(npc,victim,h.members,h.battle))
    h:tick()
    assert(#h.poles==0,'wait for the actual pole plan before choosing the first landing')
    local top={X=440,Y=0,Z=500}
    local pole=object({outer=h.world,Area=h.area,Activated=true,Occupied=false,
        StandPoint=object({K2_GetComponentLocation=function()return top end})})
    pole.SM_WoodPost_001=collider(pole,1)
    pole.SM_WoodPost_001.mode=3
    pole.SM_WoodPost_001.responses[19]=2
    h.area.ActivatedPoles[#h.area.ActivatedPoles+1]=pole
    local function post(x,y)
        local p=object({outer=h.world,Area=h.area,Activated=true,Occupied=false,PlayerCanJump=false,
            StandPoint=object({K2_GetComponentLocation=function()return {X=x,Y=y,Z=500} end})})
        p.SM_WoodPost_001=collider(p,1);p.SM_WoodPost_001.mode=3;p.SM_WoodPost_001.responses[19]=2
        h.area.ActivatedPoles[#h.area.ActivatedPoles+1]=p
        return p
    end
    local own,foreign=post(230,0),post(280,80)
    local function namedClass(n)
        return object({GetFName=function()return {ToString=function()return n end} end})
    end
    local action=object({NotifyBossAfterPlayerPlan=true,LionDanceArea=h.area,Poles={pole,own},
        GetClass=function()return namedClass('GAA_FindOrCreatePole_C') end,GetAvatarActor=function()return npc end})
    local timeline=object({Actions={{Action=action}}})
    npc.AbilitySystemComponent.LocalAnimMontageInfo={AnimatingAbility=object({
        GetClass=function()return namedClass('GA_Hun_BEx_HouHouHou_01_C') end,GetTimelineByName=function()return timeline end})}
    h.warpClass=object({})
    local warp=object({WarpTargets={{Name={ToString=function()return 'Pole' end},Location=top}}})
    function npc:GetComponentByClass(cls)assert(cls==h.warpClass);return warp end
    npc.tags['CharacterState.HasTempWeapon.HouHouHouHead']=1
    assert(h.adapter:pickupReady(npc))
    assert(#h.poles==0 and pole.Occupied)
    victim.hp=0;h.adapter:pickupEnded(npc,true)
    npc.AbilitySystemComponent.LocalAnimMontageInfo=nil
    assert(h.challenge:holdsHead(npc,h.boss) and not h.challenge:holdsHead(other,h.boss))
    npc.executing=false;h:tick(.15)
    assert(pole.Occupied and combat.restored==1,'a just-finished cub still on the blackboard must not release the rewarded pole')
    npc.target=nil;h:tick(.15)
    assert(pole.Occupied and not pole.gone,'a one-tick gap before retarget must keep this wave and pole')
    npc.target=h.boss
    h:tick();h:tick(1.4);h:tick()
    assert(combat.hops==1 and combat.landings==1 and npc.CharacterMovement.base==pole.SM_WoodPost_001)
    assert(#npc.teleports==0 and #h.resume==1)
    combat.turn=true;h:tick();h:tick(1.5)
    assert(npc.CharacterMovement.base==own.SM_WoodPost_001 and own.Occupied and not foreign.Occupied)
    assert(not own.PlayerCanJump and not foreign.PlayerCanJump and not h.area.EncounterPolePoolsMerged)
    assert(h.adapter:stop() and combat.restored==2 and not pole.Occupied and not pole.gone)
    assert(not own.Occupied and not own.gone and not foreign.gone)
end)

test('confirmed poles can be reused for a second and third landing without a ground reset',function()
    local combat=combatFixture()
    local h=fixture(combat)
    local npc=enemy(h)
    h:board()
    assert(combat.hops==1 and combat.landings==1)
    combat.turn=true
    h:tick();h:tick();h:tick(1.4)
    assert(#h.poles==2 and combat.landings==2 and not h.poles[1].gone
        and npc.CharacterMovement.base==h.poles[2].SM_WoodPost_001)
    combat.turn=true
    h:tick();h:tick();h:tick(1.4)
    assert(#h.poles==2 and combat.landings==3 and #npc.teleports==0
        and npc.CharacterMovement.base==h.poles[1].SM_WoodPost_001)
    assert(h.adapter:stop() and h.poles[1].gone and h.poles[2].gone and #h.area.ActivatedPoles==1)
end)

test('a native custom movement mode does not hide the source pole from a pending hop',function()
    local combat=combatFixture()
    local h=fixture(combat)
    local npc=enemy(h)
    h:board()
    h.boss.CharacterMovement.MovementMode=6
    combat.turn=true
    h:tick()
    assert(#h.poles==2,'the source geometry remains readable in native custom movement')
    assert(combat.landings==1,'a requested hop is not a completed landing')
    h:tick();h:tick(1.4)
    assert(combat.landings==2 and npc.CharacterMovement.base==h.poles[2].SM_WoodPost_001)
end)

test('a blocking target rim allows the centered landing on both the first and next pole',function()
    local combat=combatFixture()
    local h=fixture(combat)
    local npc=enemy(h,1,95)
    npc.at.X=620
    local bypassed=modelPoleRims(h)
    local previousIgnore=collider(h.world,1)
    npc.CapsuleComponent:IgnoreComponentWhenMoving(previousIgnore,true)
    h:tick();h:tick();h:tick(1.8);h:tick()
    assert(combat.landings==1 and npc.CharacterMovement.base==h.poles[1].SM_WoodPost_001,'first jump must land on the modeled rim')
    assert(#npc.CapsuleComponent.MoveIgnoreComponents==1 and ignores(npc.CapsuleComponent,previousIgnore))
    combat.turn=true
    h:tick();h:tick();h:tick(1.8);h:tick()
    assert(combat.landings==2 and npc.CharacterMovement.base==h.poles[2].SM_WoodPost_001,'the next jump must land on the modeled rim')
    assert(bypassed[h.poles[1]] or bypassed[h.poles[2]],'at least one angled descent must exercise the pole ignore')
    assert(#npc.teleports==0 and #npc.CapsuleComponent.MoveIgnoreComponents==1 and ignores(npc.CapsuleComponent,previousIgnore))
    assert(h.adapter:stop())
end)

test('takeoff keeps the owned same-area link bypass until leaving the pole',function()
    local h=fixture()
    local npc=enemy(h)
    local startZ=npc.at.Z
    local secondPole=object({outer=h.world,Area=h.area})
    local link=object({outer=h.world,LinkedPoleA=h.anchor,LinkedPoleB=secondPole})
    local box=collider(link,1)
    box.mode=1
    box.responses[19]=2
    box.responses[2]=0
    function box:GetOwner()return link end
    link.Box=box
    local otherArea=object({outer=h.world})
    local foreignLink=object({outer=h.world,LinkedPoleA=h.anchor,LinkedPoleB=object({Area=otherArea})})
    foreignLink.Box=collider(foreignLink,1)
    h.area.ActivatedLinks={link,foreignLink}
    local passed,blocked=0,0
    h.block=function(actor,dest,hit)
        if dest.Z<=startZ or dest.Z>=startZ+80 then return false end
        if box:GetCollisionResponseToChannel(actor.CapsuleComponent:GetCollisionObjectType())~=2 then return false end
        if ignores(actor.CapsuleComponent,box) then passed=passed+1;return false end
        blocked=blocked+1
        hit.bBlockingHit=true
        hit.bStartPenetrating=true
        hit.Component=box
        return true
    end
    h:tick();h:tick()
    assert(ignores(npc.CapsuleComponent,box),'the selected stage link must be ignored before the first move')
    assert(not ignores(npc.CapsuleComponent,foreignLink.Box),'a link with a foreign-area endpoint must keep its collision')
    h:tick(1.8);h:tick()
    assert(passed>0 and blocked==0 and #h.resume==1 and #npc.teleports==0)
    assert(npc.CharacterMovement.base==h.poles[1].SM_WoodPost_001)
    assert(ignores(npc.CapsuleComponent,box) and #npc.CapsuleComponent.MoveIgnoreComponents==1)
    assert(box.mode==1 and box.responses[19]==2 and box.responses[2]==0)
    assert(h.adapter:stop() and not ignores(npc.CapsuleComponent,box))
end)

test('two registered stage components can block the same sweep without canceling the jump',function()
    local h=fixture()
    local npc=enemy(h)
    h:tick()
    local components={}
    for i=1,2 do
        local pole=object({outer=h.world,Area=h.area,Activated=true,Occupied=false,
            StandPoint=object({K2_GetComponentLocation=function()return {X=2000+i*100,Y=0,Z=500} end})})
        local mesh=collider(pole,1)
        function mesh:GetOwner()return pole end
        pole.SM_WoodPost_001=mesh
        if i==1 then h.area.DeactivatedPoles={pole}
        else h.area.ActivatedPoles[#h.area.ActivatedPoles+1]=pole end
        components[i]=mesh
    end
    local blocks={0,0}
    local passed=0
    local startZ=npc.at.Z
    h.block=function(actor,dest,hit)
        if dest.Z<=startZ or dest.Z>=startZ+80 then return false end
        for i,component in ipairs(components)do
            if not ignores(actor.CapsuleComponent,component) then
                blocks[i]=blocks[i]+1
                hit.bBlockingHit=true
                hit.Component=component
                return true
            end
        end
        passed=passed+1
        return false
    end
    h:tick();h:tick(1.8);h:tick()
    assert(blocks[1]==1 and blocks[2]==1 and passed>0,'both blockers must be handled during the same move')
    assert(#h.resume==1 and npc.CharacterMovement.base==h.poles[1].SM_WoodPost_001 and #npc.teleports==0)
    assert(#npc.CapsuleComponent.MoveIgnoreComponents==0 and h.adapter:stop())
end)

test('leaving the phase in midair restores only the temporary pole collision ignore',function()
    local h=fixture()
    local npc=enemy(h)
    local previousIgnore=collider(h.world,1)
    npc.CapsuleComponent:IgnoreComponentWhenMoving(previousIgnore,true)
    h:tick();h:tick();h:frames(0.8)
    assert(ignores(npc.CapsuleComponent,h.poles[1].SM_WoodPost_001) and next(h.timers))
    h.boss.tags[onPole]=0
    h:tick()
    assert(h.poles[1].gone and not next(h.timers) and h.adapter:count()==0)
    assert(#npc.CapsuleComponent.MoveIgnoreComponents==1 and ignores(npc.CapsuleComponent,previousIgnore))
    assert(npc.CharacterMovement.MovementMode==1 and npc.CapsuleComponent.responses[1]==0)
end)

test('an obstructed hop returns to the last supported pole and keeps the weapon mode',function()
    local combat=combatFixture()
    local h=fixture(combat)
    local npc=enemy(h)
    h:board()
    local first={X=npc.at.X,Y=npc.at.Y,Z=npc.at.Z}
    combat.turn=true
    h:tick()
    local obstacles=0
    h.block=function(_,dest)
        if (dest.X-first.X)^2+(dest.Y-first.Y)^2<=30^2 then return false end
        obstacles=obstacles+1
        return true
    end
    h:tick();h:tick(1.4);h:tick(0.8)
    assert(h.poles[2].gone and not h.poles[1].gone and h.adapter:holds(npc))
    assert(npc.CharacterMovement.base==h.poles[1].SM_WoodPost_001 and #npc.teleports==0)
    assert(obstacles>0 and #npc.CapsuleComponent.MoveIgnoreComponents==0)
    assert(combat.landings==2 and h.adapter:stop())
end)

test('same-area links cannot cancel the final descent on the first or consecutive poles',function()
    local combat=combatFixture()
    local h=fixture(combat)
    local npc=enemy(h)
    local secondPole=object({outer=h.world,Area=h.area})
    local link=object({outer=h.world,LinkedPoleA=h.anchor,LinkedPoleB=secondPole})
    local box=collider(link,1)
    function box:GetOwner()return link end
    function box:GetFullName()return 'BoxComponent /Test/World.BP_LionDancing_Link.Box' end
    link.Box=box
    h.area.ActivatedLinks={link}
    local descents,blocked=0,0
    h.block=function(actor,dest,hit)
        if dest.Z>=actor.at.Z then return false end
        for _,pole in ipairs(h.poles)do
            if not pole.gone then
                local top=pole.StandPoint:K2_GetComponentLocation()
                local floorZ=top.Z+actor.CapsuleComponent:GetScaledCapsuleHalfHeight()+3
                if (dest.X-top.X)^2+(dest.Y-top.Y)^2<=8^2 and dest.Z>=floorZ-8 and dest.Z<=floorZ+35 then
                    descents=descents+1
                    if ignores(actor.CapsuleComponent,box) then return false end
                    blocked=blocked+1
                    hit.bBlockingHit=true;hit.Component=box;hit.PenetrationDepth=0
                    return true
                end
            end
        end
        return false
    end
    h:board()
    assert(combat.landings==1 and npc.CharacterMovement.base==h.poles[1].SM_WoodPost_001,
        'the first landing must not be canceled by a stage link at 100%')
    assert(ignores(npc.CapsuleComponent,box),'keep only the owned link bypass while standing on poles')
    for expected=2,3 do
        combat.turn=true
        h:tick();h:tick();h:tick(1.8);h:tick()
        assert(combat.landings==expected,'the next pole must also finish its final descent')
    end
    assert(descents>0 and blocked==0 and #npc.teleports==0)
    assert(h.adapter:stop() and not ignores(npc.CapsuleComponent,box),'restore the link bypass on exit')
end)

test('a newly activated same-area link is bypassed during the landing sweep',function()
    local h=fixture(combatFixture())
    local npc=enemy(h)
    local link=object({outer=h.world,LinkedPoleA=h.anchor,LinkedPoleB=object({outer=h.world,Area=h.area})})
    local box=collider(link,1)
    function box:GetOwner()return link end
    link.Box=box
    h.area.ActivatedLinks={}
    local blocked=0
    h.block=function(actor,dest,hit)
        if dest.Z>=actor.at.Z then return false end
        local pole=h.poles[1]
        if not pole then return false end
        local top=pole.StandPoint:K2_GetComponentLocation()
        local z=top.Z+actor.CapsuleComponent:GetScaledCapsuleHalfHeight()+3
        if (dest.X-top.X)^2+(dest.Y-top.Y)^2<=8^2 and dest.Z>=z-8 and dest.Z<=z+35 then
            h.area.ActivatedLinks={link}
            if not ignores(actor.CapsuleComponent,box) then
                blocked=blocked+1;hit.bBlockingHit=true;hit.Component=box;return true
            end
        end
        return false
    end
    h:board()
    assert(blocked>0 and #h.resume==1 and npc.CharacterMovement.base==h.poles[1].SM_WoodPost_001 and #npc.teleports==0,
        'late link: blocked='..blocked..' resumed='..#h.resume..'\n'..table.concat(h.log,'\n'))
    assert(h.adapter:stop() and not ignores(npc.CapsuleComponent,box))
end)

test('an existing link ignore is preserved when the pole controller releases its own changes',function()
    local h=fixture()
    local npc=enemy(h)
    local link=object({outer=h.world,LinkedPoleA=h.anchor,LinkedPoleB=object({outer=h.world,Area=h.area})})
    local box=collider(link,1)
    function box:GetOwner()return link end
    link.Box=box;h.area.ActivatedLinks={link}
    npc.CapsuleComponent:IgnoreComponentWhenMoving(box,true)
    h:board()
    assert(#h.resume==1 and h.adapter:stop())
    assert(ignores(npc.CapsuleComponent,box) and #npc.CapsuleComponent.MoveIgnoreComponents==1)
end)

test('a dense cluster of arena poles stays traversable with bounded sweeps per frame',function()
    local h=fixture()
    local npc=enemy(h,1,48)
    local pieces={}
    for i=1,12 do
        local pole=object({outer=h.world,Area=h.area})
        local mesh=collider(pole,1)
        function mesh:GetOwner()return pole end
        pole.SM_WoodPost_001=mesh
        h.area.DeactivatedPoles[#h.area.DeactivatedPoles+1]=pole
        pieces[i]=mesh
    end
    local when,probes,maxProbes=nil,0,0
    h.block=function(actor,dest,hit)
        if dest.Z<=actor.at.Z or dest.Z<180 then return false end
        if when~=h.now then when,probes=h.now,0 end
        probes=probes+1;maxProbes=math.max(probes,maxProbes)
        for _,mesh in ipairs(pieces)do
            if not ignores(actor.CapsuleComponent,mesh)then hit.Component=mesh;hit.bBlockingHit=true;return true end
        end
        return false
    end
    h:board()
    assert(#h.resume==1 and npc.CharacterMovement.base==h.poles[1].SM_WoodPost_001)
    assert(maxProbes<=5 and #npc.teleports==0,'a dense field must not force a long loop or teleport')
    for _,mesh in ipairs(pieces)do assert(not ignores(npc.CapsuleComponent,mesh))end
end)

test('a first jump obstructed by a character can retry a different landing site in the same phase',function()
    local h=fixture()
    local npc=enemy(h)
    function h.boss.CapsuleComponent:GetOwner()return h.boss end
    h.block=function(_,dest,hit)
        if dest.Z>200 then hit.Component=h.boss.CapsuleComponent;return true end
    end
    h:tick();h:tick();h:tick(1.4);h:tick()
    assert(#h.poles==1 and h.poles[1].gone)
    h.block=nil;h:tick(6);h:tick();h:frames(1.5);h:tick()
    assert(#h.poles==2 and npc.CharacterMovement.base==h.poles[2].SM_WoodPost_001,'recover from a transient intercept')
    local a,b=h.poles[1].StandPoint:K2_GetComponentLocation(),h.poles[2].StandPoint:K2_GetComponentLocation()
    assert(a.X~=b.X or a.Y~=b.Y,'retry a different angle')
    assert(h.adapter:stop())
end)

test('owned companions can take confirmed head rewards from a map wave without an arena battle',function()
    local combat=combatFixture()
    local h=fixture(combat)
    local npc=enemy(h)
    local wave=require('lion_challenge')
    local victim=h:unit(wave.CUB,'red',1,25)
    local unauthorized=enemy(h)
    h.members={{actor=npc,team='companion'}}
    h.battle.battle_active=false
    local allowed,awarded=true,false
    h.challenge.fieldSource=function(_,a)if a==npc and not h.paused then return h.boss end end
    h.challenge.canFieldTarget=function(_,a,v)return allowed and a==npc and v==victim end
    h.challenge.ticket=function(_,a,v)if allowed and a==npc and v==victim then return {wave={field=true}} end end
    h.challenge.award=function(_,_,a,b)awarded=a==npc and b==h.boss and victim.hp==0;return awarded end
    h.challenge.holdsHead=function(_,a,b)return awarded and a==npc and b==h.boss end
    h:tick()
    assert(not h.adapter:beginPickup(unauthorized,victim,h.members,h.battle))
    assert(h.adapter:beginPickup(npc,victim,h.members,h.battle))
    assert(#h.poles==0 and #npc.moves==0)
    npc.tags['CharacterState.HasTempWeapon.HouHouHouHead']=1;victim.hp=0
    h.adapter:pickupEnded(npc,true)
    h:board()
    assert(awarded and combat.landings==1 and #unauthorized.moves==0)
    local at=npc.at
    h.paused=true;h.adapter:tick(h.members,h.battle)
    assert(h.adapter:holds(npc) and npc.at==at and combat.restored==0,'frozen target polling must not force a dismount')
    h.paused=false;h:tick()
    assert(h.adapter:holds(npc) and combat.restored==0)
    assert(h.adapter:stop() and combat.restored==1)
end)


-- Run the real wave, movement and combat controllers together. Advancing the
-- animation clock separately from the support tick models the game-thread loop.
local function duel(side)
    local env=setmetatable({arg={'combat-fixture'}},{__index=_G})
    local kit=assert(loadfile('tools/test_lion_pole_combat.lua','t',env))()()
    local h=fixture(kit.combat,true)
    local npc=enemy(h)
    local wave=require('lion_challenge')
    local victim=h:unit(wave.CUB,'red',1,25)
    h.members[#h.members].summoner=h.boss
    if side=='red' then
        for _,row in ipairs(h.members)do row.team=row.team=='red' and 'blue' or 'red' end
    elseif side=='companion' then
        h.members={{actor=npc,team='companion'}}
        h.battle.battle_active=false
        npc['Faction Component']=object({GetFactionRelation=function(_,other)
            return (other==victim or other==h.boss) and 2 or 1
        end})
        local path='/PBZCombatAsset/ActorData/Mobs/LionDancer_P2/Ability/GA_SummonPassive_LionDancer_P2.GA_SummonPassive_LionDancer_P2_C'
        local passiveClass=object({GetFullName=function()return 'BlueprintGeneratedClass '..path end})
        h.passives={object({bIsActive=true,GetClass=function()return passiveClass end,
            GetAvatarActorFromActorInfo=function()return h.boss end,
            SpawnedSummonInstances={{Pawn=victim,bPawnPending=false}}})}
    end
    kit.world,kit.boss=h.world,h.boss
    npc.Mesh,npc.Controller,npc.brain=kit.actor.Mesh,kit.actor.Controller,kit.actor.brain
    npc.RootComponent=npc.CapsuleComponent
    npc.AddComponentByClass=kit.actor.AddComponentByClass
    npc.K2_SetActorRotation=kit.actor.K2_SetActorRotation
    kit.actor=npc
    h.kit=kit
    h.checkResume=function(actor)
        h.tagAtResume=actor.tags[onPole] or 0
    end
    h.writes,h.removals,h.restores=0,0,0
    kit.utils=object({
        AddLooseGameplayTag=function(_,a,t)
            assert(a==npc and t.TagName==onPole and a.CharacterMovement.base,'tag must wait for a physical landing')
            h.writes=h.writes+1
            if not h.reject then a.tags[onPole]=(a.tags[onPole] or 0)+1 end
        end,
        RemoveLooseGameplayTag=function(_,a,t)
            assert(a==npc and t.TagName==onPole)
            h.removals=h.removals+1
            a.tags[onPole]=a.tags[onPole]-1
        end})
    local head='CharacterState.HasTempWeapon.HouHouHouHead'
    local configs={[0]=object({}),[1]=object({})}
    local weapon=object({current=0})
    npc['Character Weapons Component']=weapon
    function weapon:GetCurrentWeaponIndex()return self.current end
    function weapon:GetSlotWeapon(_,index,out)out.WeaponConfig=configs[index] end
    function weapon:SetCurrentWeapon(_,index)
        assert(index==0)
        h.restores=h.restores+1
        self.current=index;npc.tags[head]=0
    end
    local oldFrames=h.frames
    function h:frames(seconds)
        local untilTime=self.now+seconds
        while self.now<untilTime do
            local step=math.min(.016,untilTime-self.now)
            kit.time=self.now+step
            oldFrames(self,step)
        end
    end
    function h:interrupt()
        function self.boss.CapsuleComponent:GetOwner()return h.boss end
        self.block=function(_,dest,hit)
            if dest.Z>200 then hit.Component=h.boss.CapsuleComponent;return true end
        end
        for _=1,5 do self:tick() end
        self.block=nil
    end
    function h:land()
        for _=1,26 do
            self:tick()
            if #self.resume>0 then break end
        end
        assert(#self.resume==1 and npc.CharacterMovement.base,'no physical landing')
    end
    h:tick()
    victim.tags[wave.LAST]=1
    npc.target=victim;npc.executing=true
    assert(h.adapter:beginPickup(npc,victim,h.members,h.battle))
    weapon.current=1;npc.tags[head]=1
    h.adapter:pickupReady(npc)
    victim.hp=0;h.adapter:pickupEnded(npc,true)
    assert(h.challenge:holdsHead(npc,h.boss))
    npc.executing=false;npc.target=h.boss
    return h,npc,weapon
end

test('a real landing announces this challenger before resuming the native cluster',function()
    local h,npc,weapon=duel()
    h:tick()
    assert(h.writes==0)
    h:land()
    print('MEASURE first landing: native weapon='..weapon.current..' tag='..(npc.tags[onPole] or 0))
    assert(h.writes==1 and npc.tags[onPole]==1 and h.tagAtResume==1)
    for _=1,20 do
        h:tick(.25)
        if #h.kit.bullets>0 then break end
    end
    assert(#h.kit.bullets==1 and h.kit.bullets[1].BulletOwnerAvatar==npc)
    assert(h.kit.bullets[1].CurrentTarget.Component==h.boss.CapsuleComponent)
    assert(h.adapter:stop() and h.writes==1 and h.removals==1 and npc.tags[onPole]==0)
    assert(h.restores==1 and weapon.current==0 and not npc.brain.paused)
end)

test('an obstructed first jump keeps the earned weapon and chooses a fresh pole',function()
    local h,npc,weapon=duel()
    h:interrupt()
    print('MEASURE returning to ground: weapon='..weapon.current..' restores='..h.restores)
    assert(h.writes==0 and h.restores==0 and not npc.brain.paused and weapon.current==1)
    h:land()
    assert(h.writes==1 and not h.kit.head and #h.poles==2)
    assert(h.poles[1].gone and npc.CharacterMovement.base==h.poles[2].SM_WoodPost_001)
    assert(h.adapter:stop() and h.removals==1 and h.restores==1 and weapon.current==0)
end)

test('an existing native pole tag is preserved and late writes are retried',function()
    local h,npc=duel()
    npc.tags[onPole]=1;h:land();h:tick()
    assert(h.adapter:stop() and h.writes==0 and h.removals==0 and npc.tags[onPole]==1)
    h,npc=duel()
    h.reject=true;h:board();assert(not npc.tags[onPole] and #h.resume==0)
    h.reject=false
    for _=1,6 do h:tick(.5) end
    assert(h.writes==2 and npc.tags[onPole]==1 and h.tagAtResume==1)
    assert(h.adapter:stop() and h.removals==1)
end)

test('ending a duel during retry restores only the earned weapon and cannot board again',function()
    for _,reason in ipairs({'clear','phase','target','owner'})do
        local h,npc,weapon=duel()
        h:interrupt()
        assert(weapon.current==1)
        if reason=='clear' then assert(h.adapter:stop())
        elseif reason=='phase' then h.boss.tags[onPole]=0
        elseif reason=='target' then npc.target=enemy(h)
        else assert(h.adapter:releaseActor(h.boss)) end
        h:tick()
        assert(weapon.current==0 and h.restores==1 and h.writes==0 and not npc.brain.paused)
        npc.target=h.boss
        for _=1,16 do h:tick() end
        assert(#h.resume==0 and not h.adapter:engaged(npc) and #h.poles==1)
    end
end)

test('a short HP gap preserves a jump, an earned seat and an outstanding retry',function()
    for _,phase in ipairs({'flight','seat','retry'})do
        local h,npc,weapon=duel()
        if phase=='flight' then h:tick()
        elseif phase=='seat' then h:land()
        else h:interrupt() end
        h.boss.hp=nil;h:tick(.25)
        assert(weapon.current==1 and h.restores==0)
        h.boss.hp=100;h:tick(.25)
        h:land()
        assert(weapon.current==1 and npc.tags[onPole]==1 and h.writes==1,phase)
        assert(h.adapter:stop() and h.restores==1 and h.removals==1)
    end
end)

test('a blocked first sweep without a component stays eligible for a bounded head retry',function()
    local h,npc,weapon=duel()
    local intercepted=false
    h.block=function(_,dest,hit)
        if not intercepted and dest.Z>200 then intercepted=true;hit.bBlockingHit=true;return true end
    end
    for _=1,32 do
        h:tick()
        if #h.poles>=2 and npc.CharacterMovement.base==h.poles[2].SM_WoodPost_001 then break end
    end
    assert(intercepted and #h.poles==2 and npc.CharacterMovement.base==h.poles[2].SM_WoodPost_001)
    assert(h.restores==0 and weapon.current==1)
    assert(h.adapter:stop() and h.restores==1)
end)

test('a retry waits through a stale lock but cannot outlive the two-attempt budget',function()
    local h,npc,weapon=duel()
    h:interrupt()
    npc.target=nil
    h:land()
    assert(h.writes==1 and weapon.current==1)
    npc.target=h.boss
    assert(h.adapter:stop() and h.restores==1)

    h,npc,weapon=duel()
    function h.boss.CapsuleComponent:GetOwner()return h.boss end
    h.block=function(_,dest,hit)
        if dest.Z>200 then hit.Component=h.boss.CapsuleComponent;return true end
    end
    for _=1,72 do h:tick() end
    assert(#h.poles==3 and h.restores==1 and weapon.current==0 and not npc.brain.paused)
    assert(h.writes==0 and not h.adapter:engaged(npc) and not h.challenge:holdsHead(npc,h.boss))
end)

test('a finished duel returns its former head holder to confirmed ground before notifying',function()
    for _,case in ipairs({'returned','target','changed carrier','still on wood','unreadable ground','manual stop'})do
        local h,npc=duel();h:land()
        local seat=h.adapter.seats[tostring(npc.address)]
        assert(seat.duelHadSupport and seat.pickup and seat.pickup.headSeen)
        h.challenge.holdsHead=function()return false end
        if case=='target' then npc.target=nil
        elseif case=='changed carrier' then npc.mount=h:unit('/Test/Mount.Mount_C',nil,1,40)
        elseif case=='still on wood' then h.testGround=seat.top.Z
        elseif case=='unreadable ground' then h.noTrace=true end
        if case=='returned' then
            local teleport=npc.K2_TeleportTo
            npc.K2_TeleportTo=function()return false end
            h:tick(.1);assert(not seat.returnedGround and not h.exitEvents)
            npc.K2_TeleportTo=teleport
        end
        if case=='manual stop' then h.adapter:stop('manual',true) end
        h:tick(.1);h:tick(.1)
        if case=='returned' then
            assert(seat.returnedGround and h.exitEvents and #h.exitEvents==1 and h.exitEvents[1]=='returned_ground')
        else assert(not h.exitEvents,case) end
    end
end)

test('losing a physical seat requests the current native duel exit once before cleanup',function()
    local h,npc=duel();h:land()
    assert(not h.exitEvents)
    npc.CharacterMovement.base=nil;npc.at.X=npc.at.X+350
    h:tick(.2);h:tick(1.2);h:tick(.2)
    assert(h.exitEvents and #h.exitEvents==1 and h.exitEvents[1]=='support_lost')
    h.adapter:stop()
    local other=duel();other:land();other.adapter:stop('manual clear',true)
    assert(not other.exitEvents,'manual stop must not end the boss native phase')
    for _,case in ipairs({'target','target-and-fall','broken','dead'})do
        local h,npc=duel();h:land()
        if case=='broken' then
            local seat=h.adapter.seats[tostring(npc.address)]
            seat.failed,seat.knockedOff,seat.knockReason=true,true,'guard_break'
        elseif case=='dead' then npc.hp=0
        else
            npc.target=h:unit('/Test/Other.Other_C',nil,1,40)
            if case=='target-and-fall' then npc.CharacterMovement.base=nil;npc.at.X=npc.at.X+350 end
        end
        h:tick(.2);h:tick(.2)
        if case=='target' then assert(not h.exitEvents,'a mere target change ended the native stage')
        else
            local expected=case=='broken' and 'guard_break' or case=='dead' and 'challenger_dead' or 'support_lost'
            assert(h.exitEvents and #h.exitEvents==1 and h.exitEvents[1]==expected,case)
        end
        h.adapter:stop()
    end
end)

test('a confirmed native shot can lead to another physical seat, then release the weapon and tag once',function()
    local h,npc,weapon=duel()
    h:land()
    local first=npc.CharacterMovement.base
    for _=1,96 do
        h:tick(.25)
        for _,bullet in ipairs(h.kit.bullets)do
            if bullet.BulletStatus==2 then
                assert(bullet.BulletOwnerAvatar==npc and bullet.CurrentTarget.Component==h.boss.CapsuleComponent)
                bullet.BulletStatus=3
            end
        end
        if npc.CharacterMovement.base and npc.CharacterMovement.base~=first then break end
    end
    assert(#h.kit.bullets==1 and #h.poles==2 and npc.CharacterMovement.base==h.poles[2].SM_WoodPost_001)
    h:tick()
    assert(h.writes==1 and h.removals==0 and h.restores==0 and weapon.current==1)
    print('MEASURE physical poles=2, targeted fireballs=1, owned tag additions='..h.writes)
    h.boss.tags[onPole]=0;h:tick()
    assert(h.poles[1].gone and h.poles[2].gone and not npc.brain.paused)
    assert(h.writes==1 and h.removals==1 and h.restores==1 and weapon.current==0)
    assert(h.adapter:stop() and h.removals==1 and h.restores==1)
end)

test('clearing a duel spares a platform transferred to another area or carrier',function()
    for _,field in ipairs({'Area','Owner'})do
        local h=duel()
        h:land()
        local pole=h.poles[1]
        pole[field]=object({outer=h.world})
        assert(h.adapter:stop() and not pole.gone and h.removals==1 and h.restores==1)
    end
end)

test('the red side and a companion against a native map wave retain the same challenger on retry',function()
    for _,side in ipairs({'red','companion'})do
        local h,npc,weapon=duel(side)
        h:interrupt()
        if side=='companion' then
            h.passives={}
            assert(h.adapter:stop('arena stopped',true) and weapon.current==1)
        end
        h:land()
        assert(h.tagAtResume==1 and h.writes==1 and weapon.current==1 and not h.kit.head)
        npc.hp=nil;h:tick(.3)
        npc.hp=100;h:tick(.3)
        assert(h.adapter:holds(npc) and h.restores==0)
        h.boss.tags[onPole]=0;h:tick()
        assert(h.restores==1 and h.removals==1 and not npc.brain.paused and not h.adapter:engaged(npc))
    end
end)

test('an eligible jumper can use a free moment before the next long native attack',function()
    local h,npc,weapon=duel()
    h:interrupt()
    for i=1,18 do
        if i==5 then npc.tags['Ability.Action']=1 end
        h:tick(.5)
        if #h.resume>0 then break end
    end
    assert(#h.resume==1 and npc.CharacterMovement.base and h.writes==1 and weapon.current==1)
    npc.tags['Ability.Action']=nil
    assert(h.adapter:stop() and h.restores==1)
end)
