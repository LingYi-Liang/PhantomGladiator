package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local E=require('boss_entourage')
local function fresh()
    local env=setmetatable({arg={'startup-fixture'}},{__index=_G})
    return assert(loadfile('tools/test_huashan_bvb.lua','t',env))()
end
local function path(folder,id)
    return '/PBZCombatAsset/ActorData/Mobs/'..folder..'/'..id..'.'..id..'_C'
end
local parties={E.copperPath,'/Game/RenewalContent/Actors/Mobs/Normal/BP_Monster_JadeMaskMan.BP_Monster_JadeMaskMan_C',
    path('035_HuaShan','BP_Monster_HuaShan_JianOu'),path('034_EMei','BP_Monster_EMei_Sword_JianZhen'),path('027_XiaoXue',E.xiao)}
local function rollback(p,mode,side)
    local f=fresh();local arena=f.arena
    f.enable(false);assert(arena:spawn(f.blue,side=='blue' and 'red' or 'blue',1).ok)
    local kept=arena:members()[1].actor
    f.enable(true)
    local lib=f.engine.options.statics();local begin=lib.BeginDeferredActorSpawnFromClass
    function lib:BeginDeferredActorSpawnFromClass(...)
        local a=begin(self,...)
        if a.SpawnInfo then a.GetPawn=function()return nil end end
        return a
    end
    local detach,destroy=f.options.abortFormation,f.options.destroy
    if mode=='detach' then f.options.abortFormation=function()return false end
    else f.options.destroy=function()end end
    local failure=arena:spawn(p,side,1)
    assert(not failure.ok and failure.activated_count==0 and failure.message:find('出生器没有读回本组队员',1,true),failure.message)
    local count=#E.nativeGroup(p).members
    local rows=arena:members();assert(#rows==count+1 and not arena:start().ok)
    f.options.abortFormation,f.options.destroy=detach,destroy
    for t=1,12 do f.tick(t);arena:tickDefeatedFormations() end
    assert(#arena:members()==1 and arena:members()[1].actor==kept and kept.live,p..' '..mode)
    for i=2,#rows do assert(not rows[i].actor.live) end
    lib.BeginDeferredActorSpawnFromClass=begin
    f.options.finishSpawn=function(a)
        assert(a.Spawner and a.MobGroup and #a.MobGroup:GetMemberInterfaces()==count)
        a.finished=true;return true
    end
    local retried=arena:spawn(p,side,1)
    assert(retried.ok and retried.activated_count==count and arena:start().ok,retried.message)
    assert(arena:stop().ok and #arena:members()==0)
end
local function death(mode)
    local f=fresh();local arena=f.arena
    assert(arena:spawn(f.blue,'blue',1).ok);arena:status()
    local units=arena:members();local leader,a,other=units[1].actor,units[2].actor,units[3].actor
    local sp=a.Spawner
    local script=f.engine.instance('/Fixture/Script.AIScript_HuaShan_Troop_Blue_Dead_C',leader.ai)
    local sent=0
    function script:OnGroupMemberDead(s)assert(s==sp and s.SpawnedAI==a);sent=sent+1 end
    script.Pawn=leader;leader.ai.SpawnedAIScripts={script}
    local name,address=a.GetFullName,a.GetAddress
    if mode=='name' then a.GetFullName=function()return nil end end
    if mode=='address' then a.GetAddress=function()return nil end;f.manager:roster(units) end
    a.hp=0;a.tags['CharacterState.Dead']=1;sp.SpawnedAI=nil
    arena:status();f.tick(1);assert(sent==0)
    if mode=='clear' then assert(arena:stop().ok)
    elseif mode=='revive' then a.hp=10;a.tags['CharacterState.Dead']=0;arena:status()
    elseif mode=='replace' then sp.SpawnedAI=other;f.tick(2)
    elseif mode=='listener' then sp.WaitSpawnedAIDeadAsyncAction=script end
    a.GetFullName=name;a.GetAddress=address;sp.SpawnedAI=a
    for t=3,12 do arena:status();f.tick(t) end
    assert(sent==((mode=='late' or mode=='name' or mode=='address') and 1 or 0),mode..' sent='..sent)
    if mode=='late' or mode=='revive' then
        a.hp=10;a.tags['CharacterState.Dead']=0;arena:status()
        a.hp=0;a.tags['CharacterState.Dead']=1;arena:status();f.tick(13);f.tick(14)
        assert(sent==(mode=='late' and 2 or 1),'new death after revival')
    end
    assert(arena:stop().ok)
end
if arg[1]~='deaths' then
    for _,p in ipairs(parties)do for _,side in ipairs({'blue','red'})do
        rollback(p,'detach',side);rollback(p,'destroy',side)
    end end
    print('PASS five party cards, both teams, delayed cleanup and successful rematch')
end
if arg[1]~='parties' then
    for _,mode in ipairs({'late','name','address','revive','replace','clear','listener'})do death(mode) end
    print('PASS delayed disciple death binding, revival, replacement, clear and native listener')
end
