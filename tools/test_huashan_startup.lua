package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local function fresh()
    return assert(loadfile('tools/test_huashan_bvb.lua','t',setmetatable({arg={'startup-fixture'}},{__index=_G})))()
end
local function cleanup(team,destroyLate)
    local h=fresh();local arena=h.arena
    h.enable(false);assert(arena:spawn(h.blue,'blue',1).ok)
    local previous=arena:members()[1].actor
    h.enable(true)
    local statics=h.engine.options.statics()
    local begin=statics.BeginDeferredActorSpawnFromClass
    function statics:BeginDeferredActorSpawnFromClass(...)
        local a=begin(self,...)
        if a.SpawnInfo then a.SpawnInfo.DefaultGameplayTags={} end
        return a
    end
    local abort=h.options.abortFormation;local tries=0
    h.options.abortFormation=function(...)
        tries=tries+1
        if not destroyLate and tries==1 then return false end
        return abort(...)
    end
    local destroy=h.options.destroy
    if destroyLate then h.options.destroy=function()end end
    local r=arena:spawn(h.blue,team,1)
    assert(not r.ok and r.activated_count==0 and r.spawned_count==1 and r.escort_count==6,r.message)
    assert(r.message:find('白衣剑阵出生标签未读回',1,true),r.message)
    assert(#arena:members()==8 and not arena:start().ok)
    local group={};for i,u in ipairs(arena:members())do if i>1 then group[#group+1]=u.actor end end
    h.options.destroy=destroy
    for i=1,12 do h.tick(i);arena:tickDefeatedFormations() end
    assert(#arena:members()==1 and arena:members()[1].actor==previous and previous.live,
        'failed seven-actor formation remained registered after retry')
    for _,a in ipairs(group)do assert(not a.live) end
    statics.BeginDeferredActorSpawnFromClass=begin
    assert(arena:spawn(h.blue,'red',1).ok and arena:start().ok)
    assert(arena:stop().ok)
end
local intro='/PBZCombatAsset/ActorData/Mobs/035_HuaShan/Abilities/GA_HuaShan_Story_Intro.GA_HuaShan_Story_Intro_C'
local function jin(team,mode)
    local h=fresh();local arena=h.arena
    h.enable(false);assert(arena:spawn(h.blue,team=='red' and 'blue' or 'red',1).ok)
    h.enable(true);assert(arena:spawn(h.red,team,1).ok)
    local a=arena:members()[2].actor;local asc=a.AbilitySystemComponent
    local spec={Ability=h.engine.instance(intro,a)};asc.ActivatableAbilities.Items={spec}
    if mode~='unreadable' then spec.ActiveCount=0 end
    if mode=='airborne' then a.tags['CharacterState.Space.Ground']=0 end
    local tries=0
    function asc:TryActivateAbilityByClass(c)
        assert(c==spec.Ability:GetClass());tries=tries+1
        if mode=='refused' and tries==1 then return false end
        if mode=='ambiguous' then error('response unavailable after delivery') end
        spec.ActiveCount=1;return true
    end
    assert(arena:start().ok)
    if mode=='unreadable' or mode=='airborne' then
        assert(tries==0,'preconditions unavailable; no activation should be sent')
        spec.ActiveCount=0;a.tags['CharacterState.Space.Ground']=1
    end
    for i=1,14 do h.tick(i) end
    assert(tries==(mode=='refused' and 2 or 1),mode..' attempts='..tries)
    assert(arena:stop().ok)
end
local function fieldJin()
    local h=fresh()
    local engine=h.engine
    local token,rows=engine.party(true,'companion',3000)
    assert(h.manager:prepare(token,rows,engine.world,'companion') and h.manager:ready(token) and h.manager:activated(token))
    local lead=rows[1].actor
    local enemy=engine.actor('/Game/Test/Foe.Foe_C',{X=4000,Y=0,Z=64})
    engine.options.companionOpponent=function()return enemy end
    lead.busy=true;lead.combat=true
    h.tick(1);h.tick(14);assert(#engine.intro==0)
    lead.busy=false;lead.combat=false;h.tick(15);h.tick(17)
    lead.combat=true;h.tick(18);h.tick(19)
    assert(#engine.intro==1 and engine.intro[1]==lead,'an unused first encounter must not consume the transformation')
    lead.combat=false;h.tick(21);h.tick(23);lead.combat=true;h.tick(24);h.tick(25)
    assert(#engine.intro==1,'an already submitted transformation is not repeated after re-engagement')
    assert(h.manager:abort(token))
end
if arg[1]~='jin' then
    for _,team in ipairs({'red','blue'})do cleanup(team,false);cleanup(team,true) end
    print('PASS seven-actor pre-activation failures reclaimed after delayed detach or destruction; neighboring group preserved')
end
if arg[1]~='chief' then
    for _,team in ipairs({'red','blue'})do
        for _,mode in ipairs({'unreadable','airborne','refused','ambiguous'})do
            if not arg[2] or arg[2]==mode then jin(team,mode) end
        end
    end
    if not arg[2] or arg[2]=='field' then fieldJin() end
    print('PASS Jin waits for readable specs and ground, retries refusal once and never replays an ambiguous delivery')
end
