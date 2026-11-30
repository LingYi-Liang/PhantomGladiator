-- Run the real arena scan and animation guard with a controlled native fall-safety script.
package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local saved=arg
arg={[2]='fixture'}
local arenaFixture=dofile('tools/test_arena_controller.lua')
local combatFixture,obj=dofile('tools/test_combat_continuity.lua')
arg=saved
local riderPath='/PBZCombatAsset/ActorData/Mobs/053_ChangHong_P2/BP_Monster_ChangHong_P2.BP_Monster_ChangHong_P2_C'
local scriptPath='/SGameAI/Core/AIScript/AIScript_GroundCheck.AIScript_GroundCheck_C'
local effectPath='/SGameAI/GameplayEffect/GE_GroundCheckFailed.GE_GroundCheckFailed_C'
local block='AI.DisableCombatAI'
local function classOf(o,path)
    local cls=obj('BlueprintGeneratedClass '..path)
    function o:GetClass()return cls end
end
local function fixture(fraction,team)
    local h=combatFixture()
    local rider,foe=h.actor,h.boss
    rider.alive,foe.alive=true,true
    rider.name,foe.name='Rider','Puppet'
    rider.hp=674900*(fraction or 1)
    classOf(rider,riderPath)
    local cmc=obj('CharacterMovement',rider)
    cmc.MovementMode=5
    cmc.Velocity={X=0,Y=0,Z=0}
    rider.CharacterMovement=cmc
    rider.at={X=10,Y=0,Z=115}
    h.floor={bBlockingHit=true,bWalkableFloor=true,bLineTrace=false,FloorDist=11}
    h.floorChecks,h.stops,h.generic=0,0,0
    function cmc:K2_FindFloor(at,out)
        assert(at.X==rider.at.X and at.Z==rider.at.Z)
        h.floorChecks=h.floorChecks+1
        for k,v in pairs(h.floor)do out[k]=v end
        if h.onFloor then h.onFloor() end
    end
    function rider:K2_TeleportTo()error('no teleport while an animation is playing')end
    function cmc:SetMovementMode()error('only the original fall-safety script may resume physics')end
    local script=obj('GroundCheck',rider.ai)
    classOf(script,scriptPath)
    local effect=obj('Default__GE_GroundCheckFailed_C')
    classOf(effect,effectPath)
    local asc=rider.AbilitySystemComponent
    script.Pawn,script.CMC,script.AIComponent,script.AbilitySystemComponent=rider,cmc,rider.ai,asc
    rider.ai.Pawn=rider
    rider.ai.SpawnedAIScripts={script}
    script.GroundCheckFailedHandle={Handle=37}
    h.handles={{Handle=49},{Handle=37}}
    function asc:GetActiveEffects()return h.handles end
    function h.lib:GetGameplayEffectFromActiveEffectHandle(handle)
        if handle.Handle==37 then return effect end
    end
    function script:StopGroundCheckAndResumeFalling()
        h.stops=h.stops+1
        if h.reject then return end
        self.GroundCheckFailedHandle={Handle=-1}
        h.handles={{Handle=49}}
        rider.tags[block]=rider.tags[block]-1
        cmc.MovementMode=3
    end
    rider.tags[block]=0
    cmc.MovementMode=1
    local ok,ground=pcall(require,'changhong_ground')
    -- Before this fix the arena never asks for native recovery during a montage.
    local rescue=ok and ground.new({aiOf=h.options.aiOf,world=h.options.world,location=function(a)return a.at end,
        name=FName,find=function()return h.lib end,log=h.options.log})
    local actors={rider,foe}
    local f=arenaFixture({now=function()return h.now end,hp=function(a)return a.hp end,
        spawnClass=function()return table.remove(actors,1)end,
        phaseBusy=function(a)return a.phase==true end,
        actionBusy=function(a)return h.c:actionBusy(a)end,
        unstick=function(a)if a==rider then h.generic=h.generic+1 end end,
        groundCheckClass=riderPath,
        resumeGroundCheck=function(a,path,current)
            h.resolved,h.attempted=rescue:resume(a,path,current)
            return h.resolved,h.attempted
        end,
        maintainTarget=function(a,b)return h.c:maintain(a,b)end})
    h.arena,h.script,h.effect,h.cmc=f.arena,script,effect,cmc
    assert(f.arena:spawn(riderPath,team or 'blue',1).ok)
    assert(f.arena:spawn('/Game/Test/Puppet.Puppet_C',team=='red' and 'blue' or 'red',1).ok)
    assert(f.arena:start().ok)
    rider.casting=true;cmc.MovementMode=5;rider.tags[block]=1
    rider.ai.CurrentStateTag.TagName='AI.State.Idle'
    h.generic=0;h.resolved,h.attempted=nil,nil
    function h:scan(t)self.now=t;f.arena:tickReinforcements()end
    return h
end
local cases=0
local function test(label,fn)fn();cases=cases+1;print('PASS '..label)end
for _,hp in ipairs({1,.55})do
    for _,team in ipairs({'red','blue'})do
        test(('native ground release at %.0f%% on %s during hit montage'):format(hp*100,team),function()
            local h=fixture(hp,team)
            h:scan(1)
            assert(h.stops==1 and h.resolved and h.cmc.MovementMode==3 and h.actor.tags[block]==0,
                ('first scan: native stops=%d, floor checks=%d, mode=%d, block=%d, state=%s'):format(
                    h.stops,h.floorChecks,h.cmc.MovementMode,h.actor.tags[block],h.actor.ai.CurrentStateTag.TagName))
            assert(h.actor.casting and h.generic==0 and h.actor.ai.CurrentStateTag.TagName=='AI.State.Idle')
            assert(#h.handles==1 and h.handles[1].Handle==49)
            h:scan(2)
            assert(h.stops==1 and h.generic==0)
            -- Native landing and end of hit reaction are separate engine events. Ordinary AI may then re-engage.
            h.cmc.MovementMode=1;h.actor.casting=false;h:scan(3)
            assert(h.actor.ai.CurrentStateTag.TagName=='AI.State.Combat')
        end)
    end
end
local exclusions={
    ['native attack']=function(h)h.actor.tags['Ability.Action']=1 end,
    ['rider synergy']=function(h)h.actor.tags['CharacterState.AbilityState.ChangHong.P2.Synergy']=1 end,
    ['scripted flight']=function(h)h.actor.tags['AI.DisableGroundCheck']=1 end,
    ['forced performance']=function(h)h.actor.tags['CharacterState.Unselectable.Force.Perform']=1 end,
    ['execution']=function(h)h.actor.tags['Ability.Executed']=1 end,
    ['native formation order']=function(h)h.options.nativeOrder=function()return true end end,
    ['phase transition']=function(h)h.actor.phase=true end,
    ['unreadable animation']=function(h)h.actor.Mesh.live=false end,
    ['another combat lock']=function(h)h.actor.tags[block]=2 end,
    ['in combat']=function(h)h.actor.ai.CurrentStateTag.TagName='AI.State.Combat' end,
    ['moving through the air']=function(h)h.cmc.Velocity.Z=100 end,
    ['ordinary falling']=function(h)h.cmc.MovementMode=3 end,
    ['unknown velocity']=function(h)h.cmc.Velocity=nil end,
    ['different actor class']=function(h)classOf(h.actor,'/Other/Rider.Rider_C')end,
    ['foreign script class']=function(h)classOf(h.script,'/Other/Script.Script_C')end,
    ['foreign pawn']=function(h)h.script.Pawn=h.boss end,
    ['foreign ASC']=function(h)h.script.AbilitySystemComponent=h.boss.AbilitySystemComponent end,
    ['foreign movement']=function(h)h.script.CMC=h.boss end,
    ['expired handle']=function(h)h.script.GroundCheckFailedHandle.Handle=-1 end,
    ['handle active on another actor']=function(h)h.handles={{Handle=49}}end,
    ['foreign effect class']=function(h)classOf(h.effect,'/Other/Effect.Effect_C')end,
    ['no blocking floor']=function(h)h.floor.bBlockingHit=false end,
    ['unwalkable slope']=function(h)h.floor.bWalkableFloor=false end,
    ['drop']=function(h)h.floor.FloorDist=80 end,
    ['distant line hit']=function(h)h.floor.bLineTrace=true;h.floor.LineDist=100 end,
    ['world changed during probe']=function(h)h.onFloor=function()h.world=obj('OtherWorld')end end,
    ['death during probe']=function(h)h.onFloor=function()h.actor.hp=0 end end,
    ['new native order during probe']=function(h)h.onFloor=function()h.actor.phase=true end end,
    ['handle replaced during probe']=function(h)h.onFloor=function()h.script.GroundCheckFailedHandle={Handle=66}end end,
    ['clear during probe']=function(h)h.onFloor=function()h.stopped=h.arena:stop().ok end end,
    ['effect ends during probe']=function(h)h.onFloor=function()h.handles={{Handle=49}}end end,
}
for label,change in pairs(exclusions)do
    test(label,function()
        local h=fixture();change(h);h:scan(1);assert(h.stops==0 and h.generic==0,label)
        if label=='clear during probe' then assert(h.stopped,'arena must actually finish clearing') end
    end)
end
test('native ground release is also preferred while the actor is idle between montages',function()
    local h=fixture();h.actor.casting=false;h:scan(1)
    assert(h.stops==1 and h.resolved and h.generic==0 and h.cmc.MovementMode==3)
end)
test('native refusal is not success and retries are paced',function()
    local h=fixture();h.reject=true;h:scan(1)
    assert(h.stops==1 and h.attempted==true and h.resolved==false and h.actor.tags[block]==1)
    h:scan(2);h:scan(3);assert(h.stops==1)
    h.reject=false;h:scan(7);assert(h.stops==2 and h.resolved and h.actor.tags[block]==0)
end)
test('identical rider class still requires the script and effect on this instance',function()
    local first,second=fixture(),fixture()
    first.actor.ai.SpawnedAIScripts={second.script,first.script}
    first:scan(1);assert(first.stops==1 and second.stops==0 and second.actor.tags[block]==1)
    second:scan(1);assert(second.stops==1)
end)
print(cases..' Chang Hong ground-check cases passed')
