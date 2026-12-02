package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local arg0=arg;arg={[2]='fixture'}
local arenaFixture=dofile('tools/test_arena_controller.lua')
local combatFixture,obj=dofile('tools/test_combat_continuity.lua')
arg=arg0
local opening=require('lengtu_opening')
local P='CharacterState.AbilityState.LengTu.'
local function scenario(side)
    local c=combatFixture()
    local h={now=0,requests=0,attacks={},allowed=true}
    local actor,enemy=c.actor,c.boss
    actor.name,enemy.name='LengTu','MoTian';actor.alive,enemy.alive=true,true
    actor.ai.Pawn=actor;actor.ai.bAIStarted=true
    local native=obj('Class /Script/ProjectPBZ.PBZCharacter_NPC')
    local cls=obj('BlueprintGeneratedClass '..opening.path)
    function cls:GetSuperStruct()return native end
    function actor:GetClass()return cls end
    for _,t in ipairs({'Phase.P1','FirstTimeSummon','OffCombat','IsInvulnerable'})do actor.tags[P..t]=1 end
    actor.tags['CharacterState.Unselectable.Force.Perform']=1
    local pending={actor,enemy}
    local hook=opening.new({fname=FName,text=tostring,world=function()return c.world end,ai=function(a)return a.ai end,
        player=function()return c.ally end,paused=function()return h.paused end,log=function()end,
        hostile=function(a,b)return a==actor and b==enemy and h.allowed end,
        hasTarget=function(a,b)return h.target==b end,
        engage=function(a,b)
            assert(a==actor and b==enemy);h.requests=h.requests+1
            if not h.reject then actor.ai.CurrentStateTag.TagName='AI.State.Combat';h.target=b end
        end})
    local f=arenaFixture({spawnClass=function()return table.remove(pending,1)end,
        now=function()return h.now end,untargetable=function(a)return a==actor or (a==enemy and h.enemyProtected==true)end,
        dormant=function(a)return a.reserve==true end,
        actionBusy=function(a)return c.c:actionBusy(a)end,lengTuClass=opening.path,openLengTu=hook,
        forceAttack=function(a,b)h.attacks[#h.attacks+1]={a,b};return true end})
    assert(f.arena:spawn(opening.path,side or 'red',1).ok)
    assert(f.arena:spawn('/Game/Test/Foe.Foe_C',side=='blue' and 'red' or 'blue',1).ok)
    h.a,h.actor,h.enemy,h.c=f.arena,actor,enemy,c
    function h:tick(t)self.now=t;c.now=t;self.a:tickReinforcements()end
    return h
end
for _,side in ipairs({'blue','red'})do
    local h=scenario(side)
    for i=1,7 do
        local reserve=obj('Stand'..i,h.c.world);reserve.name='Stand'..i;reserve.alive=true;reserve.reserve=true
        assert(h.a:adoptSummon(reserve,h.actor,'/Game/Test/Doll_Stand.Doll_Stand_C','native owner').ok)
    end
    assert(h.a:start().ok)
    assert(h.requests==1 and h.target==h.enemy and h.actor.ai.CurrentStateTag.TagName=='AI.State.Combat')
    for i=1,165 do h:tick(i)end
    assert(h.requests==1 and #h.attacks==0 and h.actor.tags[P..'IsInvulnerable']==1)
    local wave=h.c.ally;wave.alive=true;wave.name='Scavenger'
    assert(h.a:adoptSummon(wave,h.actor,'/Game/Test/Scavenger.Scavenger_C','native owner').ok)
    for i=166,173 do h:tick(i)end
    local found=false
    for _,p in ipairs(h.attacks)do assert(p[2]~=h.actor);if p[1]==h.enemy and p[2]==wave then found=true end end
    assert(found,'opponent must target an actual eligible wave member')
end
local h=scenario();h.reject=true
assert(not h.a:start().ok and h.requests==1)
h:tick(.1);assert(h.requests==1)
h.reject=false;h:tick(2);assert(h.requests==2 and h.target==h.enemy)
for _,change in ipairs({
    function(s)s.actor.casting=true end,
    function(s)s.actor.tags['Ability.Executed']=1 end,
    function(s)s.actor.tags['Ability.Action']=1 end,
    function(s)s.actor.tags[P..'Phase.P2']=1 end,
    function(s)s.actor.tags[P..'FirstTimeSummon']=0 end,
    function(s)s.actor.ai.Pawn=s.enemy end,
    function(s)s.actor.Controller.BrainComponent.paused=true end,
    function(s)s.paused=true end,
    function(s)s.allowed=false end,
    function(s)s.enemyProtected=true end,
    function(s)s.actor.GetClass=function()return nil end end
})do
    local s=scenario();change(s);s.a:start();s:tick(3);assert(s.requests==0)
end
local s=scenario();s.reject=true;s.a:start();s.a:stop();s:tick(10);assert(s.requests==1)
print('PASS protected Leng Tu P1 on both sides, native state/target readback, actual adopted target, retry, clear and exclusions')
