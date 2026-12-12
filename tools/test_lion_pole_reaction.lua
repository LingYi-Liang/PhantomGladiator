package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local Reaction=require('lion_pole_reaction')
local serial=0
local function obj(owner)
    serial=serial+1;local id=serial
    return {IsValid=function(self)return not self.gone end,GetAddress=function()return id end,
        GetOuter=function()return owner end,GetOwner=function()return owner end}
end
local function klass(label,parent)
    local cls=obj()
    cls.GetFullName=function()return label end;cls.GetSuperStruct=function()return parent end
    cls.GetFName=function()return {ToString=function()return label end}end
    return cls
end
local npc=klass('Class /Script/ProjectPBZ.PBZCharacter_NPC')
local abilityPayload=klass('HitreactPostTakeHitEventPayload')
local function fixture()
    local h={world=obj(),logs={},now=1}
    function h:add(player)
        local a=obj(h.world);local c=obj(a);local ai=obj(c);local board=obj(c);local asc=obj(a);local hit=obj(a)
        a.Controller=c;c.SGameAIComponent=ai;ai.BlackboardComponent=board
        a.AbilitySystemComponent=asc;a['Hitreact Component']=hit;hit.AbilitySystem=asc
        local actorClass=klass('BlueprintGeneratedClass /Game/Test.Actor',not player and npc or nil)
        a.GetClass=function()return actorClass end
        asc.tags={}
        function asc:GetGameplayTagCount(tag)return self.tags[tag.TagName] or 0 end
        local seat={actor=a,carrier=a,world=h.world,combat={},confirmed=true}
        return seat,board,asc,hit
    end
    local lib=obj()
    function lib:GetValueAsObjectByTag(bb,tag)assert(tag.TagName=='AI.BlackboardKey.Object.LastHitPayloadObject');return bb.payload end
    h.r=Reaction.new({hp=function(actor)return actor.hp end,find=function()return lib end,fname=function(x)return x end,log=function(x)h.logs[#h.logs+1]=x end})
    function h.play(seat,clip,loop)
        local c=seat.combat
        c.clip=clip
        c.pose={at=0,position=function(self)return self.at end}
        return true
    end
    function h:tick(seat,t,fn)self.now=t or self.now+.1;return self.r:tick(seat,self.now,fn or self.play)end
    return h
end
local function payload(actor,strength)
    local p=obj()
    p.GetClass=function()return abilityPayload end
    p.Target=actor;p.OriginStrength={TagName='Hitreact.Strength.Income.'..strength}
    return p
end

do
    local h=fixture()
    local seat=h:add()
    local boss=obj(h.world)
    seat.source={actor=boss}
    seat.duelHadSupport=true
    h.r:prime(seat)
    assert(not Reaction.impact(seat,obj(h.world),seat.actor,100,90,h.now))
    assert(not Reaction.impact(seat,boss,seat.actor,100,100,h.now))
    assert(not Reaction.impact(seat,boss,obj(h.world),100,90,h.now))
    assert(Reaction.impact(seat,boss,seat.actor,100,90,h.now))
    assert(h:tick(seat)=='hit')
    seat.combat.pose.at=3.5
    assert(h:tick(seat)=='done' and not h:tick(seat))
    assert(Reaction.impact(seat,boss,seat.actor,90,80,h.now))
    h.now=h.now+3
    assert(not h:tick(seat),'stale damage cannot replay on another turn')
    print('PASS paired boss projectile damage, same actor only, consumed once and expires')
end
do
    for _,mode in ipairs({'own','other','unchanged','other-skill','map'})do
        local h=fixture()
        local s,board=h:add()
        local owner=obj(h.world)
        s.source={actor=owner,team='red',field=mode=='map'}
        s.actor.hp=90;h.r:prime(s)
        local ball=obj(h.world)
        function ball:GetClass()return klass('BP_PBZ_OverlapBullet_C') end
        ball.BulletOwnerAvatar=mode=='other' and obj(h.world) or owner
        ball.BulletData=obj()
        function ball.BulletData:GetFullName()
            if mode=='other-skill' then return 'Data /Game/Mock.Other' end
            return 'Data /PBZCombatAsset/ActorData/Mobs/LionDancer/BulletData/Prototype/BulletData_LionDancer_Explosion_Pole.BulletData_LionDancer_Explosion_Pole'
        end
        board.payload=ball;s.actor.hp=mode=='unchanged' and 90 or 70
        assert((h:tick(s)=='hit')==(mode=='own'),mode)
    end
end

local h=fixture();local a,board,asc,hit=h:add()
board.payload=payload(a.actor,'Normal.Heavy')
h.r:prime(a);assert(h:tick(a)==nil,'stale pre-board payload')
for i=1,3 do a.actor.hp=100-i;assert(h:tick(a)==nil,'HP loss alone must not play a hit') end
local b,second=h:add();h.r:prime(b)
board.payload=payload(b.actor,'Launchback.Light');assert(h:tick(a)==nil,'another victim')
board.payload=payload(a.actor,'Additive');assert(h:tick(a)==nil,'wrong native strength')
second.payload=payload(b.actor,'Counter');assert(h:tick(b)=='hit' and b.combat.clip:find('B_Hit_01',1,true))
board.payload=payload(a.actor,'Launchback.Light');a.combat.clip='/HuaShira/Characters/EliteBoss/LionDancer_P2/Hun_Anim/B/Hun_LionHead_B_Attack_L.Hun_LionHead_B_Attack_L'
assert(h:tick(a)=='hit' and a.combat.clip:find('B_Hit_02',1,true))
a.combat.pose.at=2.64
assert(h:tick(a)=='done' and a.combat.clip:find('Battle_Idle_R',1,true))
assert(h:tick(a)==nil,'same payload cannot restart the completed reaction')
b.combat.pose.at=3.35;assert(h:tick(b)=='done' and b.combat.clip:find('Idle_L',1,true))
print('PASS cached native target/strength, stale event, two independent reaction sides and idle return')
asc.tags['CharacterState.Stand.Break']=1
assert(h:tick(a)=='break','verified rising break tag must work when the short hit phase is already over')
board.payload=payload(a.actor,'Knockdown')
assert(h:tick(a)=='break' and a.combat.clip:find('B_JumpOut_R',1,true))
a.combat.pose.at=2.54;assert(h:tick(a)=='exit')
h.r:clear(a);assert(not a.combat.poleReaction)
print('PASS only the confirmed broken wearer exits')
local n,nb,na,nh=h:add();n.actor.Controller.SGameAIComponent.BlackboardComponent=nil;h.r:prime(n)
na.tags['CharacterState.Hitreact.Phase.Act']=1
assert(not h:tick(n),'a lingering generic tag is not a new hit')
nh.StrengthAnimTask=obj(n.actor);assert(h:tick(n)=='hit')
n.combat.pose.at=3.35;assert(h:tick(n)=='done');assert(not h:tick(n))
local altered=obj(n.actor);altered.tags={};altered.GetGameplayTagCount=na.GetGameplayTagCount
n.actor.AbilitySystemComponent=altered
assert(not h:tick(n),'replaced ASC starts from fresh evidence')
local player,pb=h:add(true);h.r:prime(player);pb.payload=payload(player.actor,'Normal');assert(not h:tick(player))
local outsider,ob=h:add();h.r:prime(outsider);ob.payload=payload(outsider.actor,'Normal');outsider.world=obj()
assert(not h:tick(outsider),'foreign world')
a.combat.poleReaction=nil;asc.tags['CharacterState.Stand.Break']=0;h.r:prime(a);board.payload=payload(a.actor,'Normal')
assert(not h:tick(a,nil,function()return true end),'unverified pose does not monopolize the turn')
print('PASS scoped state fallback, ASC replacement, actual player/world exclusion, missing pose and cleanup')

local z=fixture();local seat,bb,ability,component=z:add()
function component:GetCurrentHitState()return self.state and {TagName=self.state} end
component.state='CharacterState.Hitreact.State.NormalLoop'
z.r:prime(seat)
component.state='CharacterState.Hitreact.State.Getup';assert(not z:tick(seat))
local other=obj();other.GetClass=function()return klass('DamageTakenPayload') end;bb.payload=other
component.state='CharacterState.HitReact.State.Normal.Heavy'
assert(z:tick(seat)=='hit','a new confirmed heavy reaction can outlast the sampled phase')
seat.combat.pose.at=3.7;assert(z:tick(seat)=='done')
component.state='characterstate.hitreact.state.normal.heavy';assert(not z:tick(seat),'case-only is not a new state')
bb.payload=payload(seat.actor,'Normal.Light')
bb.payload.OriginStrength.TagName='HitReact.Strength.Income.Normal.Light'
assert(z:tick(seat)=='hit','gameplay tag spelling is case-insensitive')
seat.combat.pose.at=4;assert(z:tick(seat)=='done')
bb.payload.OriginStrength.TagName='HitReact.Strength.Income.Launchback.Light'
assert(z:tick(seat)=='hit','a recycled exact payload with changed strength is a new readback')
seat.combat.pose.at=4;assert(z:tick(seat)=='done')
for i=1,100 do assert(not z:tick(seat,10+i)) end
local reports=0
for _,line in ipairs(z.logs) do if line:find('受击采样',1,true) then reports=reports+1;assert(line:find('OriginStrength=',1,true)) end end
assert(reports==10,'stable diagnostics have a finite per-seat budget')
print('PASS native hard-state edge, positive break, case-insensitive strength, payload reuse and bounded diagnostics')
