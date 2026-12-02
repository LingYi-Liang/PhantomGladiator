-- Drive the production private-group and healer paths with the placed script's native contract.
package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local previous=arg[1];arg[1]='fixture'
local h=dofile('tools/test_huashan_formation.lua');arg[1]=previous
local E=require('boss_entourage')
local root='/PBZCombatAsset/ActorData/Mobs/'
local xue=root..'027_XiaoXue/BP_Monster_XiaoXue.BP_Monster_XiaoXue_C'
local doctor=root..'058_MadDoctor/BP_Monster_Maddoctor_Elite.BP_Monster_Maddoctor_Elite_C'
local ritual='/PBZCombatAsset/Prototypes/AI/AIScript_Sacrifice.AIScript_Sacrifice_C'
local OFFER='CharacterState.AIState.Sacrifice.Offering'
local HOLD='CharacterState.AIState.CanNotMove'
local savedCtor=h.options.construct
local scripts,fail={},false
local sys=h.options.find('/Script/Engine.Default__KismetSystemLibrary')
function sys:K2_IsTimerActiveHandle(s,timer)return timer~=nil and s.ticking==true end
h.options.construct=function(cls,outer,...)
    if cls~=h.tree(ritual) then return savedCtor(cls,outer,...) end
    local s=h.instance(ritual,outer);s.Offerings={};s.RitualTimer={Handle=#scripts+1}
    local names={'AI.DisableCombatAI','CharacterState.Stand.IgnoreAllHits'}
    s.OfferingTags={GameplayTags={}}
    for i,name in ipairs(names) do s.OfferingTags.GameplayTags[i]={TagName=h.options.fname(name)} end
    scripts[#scripts+1]=s
    function s:Init(ai)
        self.Pawn=ai.Pawn;assert(self:GetOuter()==ai and ai.SpawnedAIScripts[#ai.SpawnedAIScripts]==self)
        self.starts=(self.starts or 0)+1
        local sp=self.Pawn:GetAISpawnerInterface()
        assert(sp==self.Pawn.Spawner and sp.MobGroup==self.Pawn.MobGroup)
        for _,row in ipairs(sp.MobGroup:GetMemberInterfaces())do
            local role=false
            for _,t in ipairs(row.SpawnInfo.DefaultGameplayTags.GameplayTags)do
                if t.TagName:ToString()==OFFER then role=true end
            end
            if row.ShouldSpawn and role then
                assert(not row.InitialSpawn and not row.AutoRespawnOnDead and row:GetPawn().hp>0)
                local who=row:GetPawn();assert(who.tags[OFFER]==1)
                self.Offerings[who]=true
                for _,name in ipairs(names) do who.tags[name]=(who.tags[name] or 0)+1 end
            end
        end
        self.ticking=true;self.Pawn.tags[HOLD]=1
        self.Pawn.tags['AI.Hatred.CanNotBeHatred']=1;self.Pawn.tags['CharacterState.Unselectable.Force.Hide']=1
    end
    function s:PostInitialize()if fail then self.ticking=false end end
    function s:RemoveOffering(a)
        assert(self.Offerings[a]);self.Offerings[a]=nil
        for _,name in ipairs(names) do a.tags[name]=a.tags[name]-1 end
    end
    function s:FinishSacrifice()
        self.Pawn.tags[HOLD]=0;self.Pawn.tags['AI.Hatred.CanNotBeHatred']=0;self.Pawn.tags['CharacterState.Unselectable.Force.Hide']=0
    end
    function s:OnOfferingDead(sp)
        self:RemoveOffering(sp:GetPawn());if not next(self.Offerings) then self:FinishSacrifice() end
    end
    function s:Deinit()self.stops=(self.stops or 0)+1;self.ticking=false;self.Offerings={} end
    return s
end
local gas=h.options.find('/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary')
local send=gas.SendGameplayEventToActor
function gas:SendGameplayEventToActor(a,event,data)
    if event.TagName:ToString()=='GameplayEvent.AI.OverrideCombatStateMachineConfig' then
        assert(data.Instigator==a);return
    end
    return send(self,a,event,data)
end
local pools={}
local poolLib=h.options.find('/Script/PBZCombatAsset.Default__PBZSharedHealthPool')
function poolLib:FindPoolForGroup(group)return pools[group] end
local function prepare(id,team,x)
    local token,rows=h.party(id,team,x)
    assert(h.manage:prepare(token,rows,h.world,team));assert(h.manage:ready(token))
    return token,rows
end
for _,team in ipairs({'blue','red','companion','neutral'})do
    local token,rows=prepare(xue,team,200);local owner=rows[1].actor
    assert(#owner.MobGroup.Members==1 and owner:GetAISpawnerInterface():GetPawn()==owner)
    assert(h.manage:activated(token) and not h.manage:xuePool(owner))
    local pool=h.instance('/Script/PBZCombatAsset.PBZSharedHealthPool',h.world)
    function pool:IsPoolInitialized()return true end
    function pool:IsShuttingDown()return false end
    pools[owner.MobGroup]=pool;assert(h.manage:xuePool(owner)==pool)
    assert(h.manage:abort(token) and owner.SpawnerInterface==nil and not h.manage:xuePool(owner))
end
-- An already granted passive can be idle while the native AI is binding the shared pool.
do
    local token,rows=prepare(xue,'blue',500)
    local owner=rows[1].actor;local asc=owner.AbilitySystemComponent
    local pool=h.instance('/Script/PBZCombatAsset.PBZSharedHealthPool',h.world)
    function pool:IsPoolInitialized()return true end
    function pool:IsShuttingDown()return false end
    function pool:GetLiveMinionCount()return self.living or 0 end
    pools[owner.MobGroup]=pool
    local native=h.instance('/Script/PBZCombatAsset.AIScript_PBZSharedHealthPool',owner.ai)
    native.Pawn=owner;native.bIsPoolAnchor=true;local linked
    function native:GetPool()return linked end
    local abilityPath=root..'027_XiaoXue/Ability/GA_SummonPassive_XiaoXue.GA_SummonPassive_XiaoXue_C'
    local inst=h.instance(abilityPath,owner);inst.bIsActive=true
    function inst:GetAvatarActorFromActorInfo()return owner end
    native.SummonAbility=inst:GetClass()
    local spec={Ability=inst,ActiveCount=0,NonReplicatedInstances={inst}}
    asc.ActivatableAbilities.Items={spec};owner.ai.SpawnedAIScripts={native}
    local attempts,forwarded=0,0
    function asc:TryActivateAbilityByClass(cls,remote)
        assert(cls==native.SummonAbility and remote==false);attempts=attempts+1;return attempts==2
    end
    h.options.entouragePassive=function(actual)assert(actual==inst);forwarded=forwarded+1 end
    assert(h.manage:activated(token))
    h.setTime(0);h.manage:tick();assert(attempts==0,'a different pool cannot activate this actor')
    linked=pool
    for i=1,6 do h.setTime(i);h.manage:tick() end
    assert(attempts==2 and forwarded==0,'retry only a refused activation')
    spec.ActiveCount=1;h.setTime(7);h.manage:tick();assert(forwarded==1)
    pool.living=1;h.setTime(8);h.manage:tick()
    pool.living=0;h.setTime(20);h.manage:tick();assert(forwarded==1 and attempts==2)
    assert(h.manage:abort(token));h.setTime(0)
end
-- #56: native registration tests for inclusion of the offering tag, not an empty initial tag container.
for _,team in ipairs({'blue','red'})do
    for _,case in ipairs({'inherited','other','alreadyArmed','both','actorFallback'})do
        local token,rows=prepare(doctor,team,200)
        local row=rows[2];local sp=row.actor.Spawner
        local tags=sp.SpawnInfo.DefaultGameplayTags
        tags.GameplayTags={{TagName=h.options.fname(case=='inherited' and OFFER or 'Test.Other')}}
        sp.ShouldSpawn=case=='alreadyArmed' or case=='both'
        local utils=h.options.find('/Script/SGameUtils.Default__AbilityUtils')
        local add,addAsc=utils.AddLooseGameplayTag,utils.AddLooseGameplayTagForSystem
        if case=='actorFallback' then
            utils.AddLooseGameplayTag=function()end
            function utils:AddLooseGameplayTagForSystem(asc,t)
                for _,other in ipairs(rows)do if other.actor.AbilitySystemComponent==asc then other.actor.tags[t.TagName:ToString()]=1 end end
            end
        end
        local ok,why=h.manage:activated(token);assert(ok,why)
        utils.AddLooseGameplayTag,utils.AddLooseGameplayTagForSystem=add,addAsc
        local sc=scripts[#scripts];local n=0
        for a in pairs(sc.Offerings)do n=n+1 end
        assert(n==6 and #rows==10 and sc.ticking and not sp.ShouldSpawn)
        local seen={}
        for _,t in ipairs(sp.SpawnInfo.DefaultGameplayTags.GameplayTags)do seen[t.TagName:ToString()]=true end
        assert(seen[OFFER] and (case=='inherited' or seen['Test.Other']))
        assert(h.manage:abort(token) and not sc.ticking)
    end
end
do
    local token,rows=prepare(doctor,'blue',200)
    local sp=rows[3].actor.Spawner
    sp.ShouldSpawn=nil
    local ok,why=h.manage:activated(token)
    assert(not ok and why:find('祭品 3',1,true) and why:find('ShouldSpawn 不可读',1,true),why)
    assert(h.manage:abort(token))
    assert((rows[2].actor.tags[OFFER] or 0)==0)
end
local function startDoctor(team,x,setup)
    local token,rows=prepare(doctor,team,x)
    if setup then setup(rows) end
    local existing=h.instance('/Game/Other.Script',rows[1].actor.ai)
    rows[1].actor.ai.SpawnedAIScripts={existing}
    assert(h.manage:activated(token))
    local sc=scripts[#scripts];assert(sc.starts==1 and sc.ticking)
    assert(#rows==10 and rows[1].actor.ai.SpawnedAIScripts[1]==existing)
    assert(h.manage:ownsOrder(rows[1].actor) and h.manage:ritualHidden(rows[1].actor))
    assert(not h.manage:ritualHidden(rows[2].actor),'a fighter can still attack the offerings')
    local count=0
    for i,row in ipairs(rows)do
        assert(not row.actor.Spawner.ShouldSpawn)
        if sc.Offerings[row.actor] then
            count=count+1;assert(h.manage:ownsOrder(row.actor))
        elseif i>1 then assert(not h.manage:ownsOrder(row.actor)) end
    end
    assert(count==6);return token,rows,sc,existing
end
local function testPose(mode)
    h.options.ground=function()return 20 end
    local token,a,sa=startDoctor('blue',500)
    local leader=a[1].actor
    local abilityPath='/PBZCombatAsset/Prototypes/Abilities/GA_RitualistPassive.GA_RitualistPassive_C'
    sa.RitualistAnimation=h.tree(abilityPath)
    local anim=h.instance('/Game/TestAnim.TestAnim',leader)
    local mesh=h.instance('/Game/TestMesh.TestMesh',leader);leader.Mesh=mesh
    function mesh:GetAnimInstance()return anim end
    function mesh:DoesSocketExist()return true end
    function mesh:GetSocketLocation()return {X=0,Y=0,Z=anim.playing and 150 or 20} end
    function anim:GetCurrentActiveMontage()return self.playing end
    local asc=leader.AbilitySystemComponent;asc.ActivatableAbilities={Items={}}
    leader.tags['CharacterState.AIState.Sacrifice.HasOffering.L']=1
    local requests,activations,updates=0,0,0
    local ability=h.instance(abilityPath,asc)
    function ability:GetAvatarActorFromActorInfo()return leader end
    ability.bIsActive=true
    local cdo=h.instance(abilityPath,asc);local getClass=cdo.GetClass
    local spec={Ability=cdo,ActiveCount=1,NonReplicatedInstances={ability}}
    if mode=='unknown' or mode=='inactive' then
        asc.ActivatableAbilities.Items={spec}
        if mode=='unknown' then cdo.GetClass=function()return nil end else spec.ActiveCount=0 end
    end
    ability['Try Update Sacrifice Animation']=function()
        updates=updates+1
        anim.playing=h.tree('/HuaShira/Characters/Monster/MadDocter/Anim/Montage/MadDoctors_Show_Loop_Montage.MadDoctors_Show_Loop_Montage')
    end
    function asc:K2_GiveAbilityAndActivateOnce(cls)
        assert(cls==sa.RitualistAnimation);requests=requests+1
        if mode=='refused' then return {Handle=-1} end
        if mode=='ambiguous' then error('result unavailable after delivery') end
        if mode=='normal' then self.ActivatableAbilities.Items={spec} end
        return {Handle=81}
    end
    function asc:TryActivateAbilityByClass(cls)
        assert(cls==sa.RitualistAnimation);activations=activations+1;return true
    end
    for i=1,40 do
        if i==9 then
            cdo.GetClass=getClass;spec.ActiveCount=1;asc.ActivatableAbilities.Items={spec}
        end
        h.setTime(i);h.manage:tick()
    end
    local wanted=(mode=='unknown' or mode=='inactive') and 0 or mode=='refused' and 2 or 1
    assert(requests==wanted and activations==(mode=='inactive' and 1 or 0) and updates==1 and sa.ticking,
        mode..' grants='..requests..' activations='..activations..' updates='..updates)
    local log=table.concat(h.logs,'\n');assert(log:find('原版悬空循环播放中',1,true) and log:find('脚骨至地面=130.0cm',1,true))
    assert(h.manage:abort(token));h.setTime(0);h.options.ground=nil
end
for _,mode in ipairs({'normal','unknown','refused','delayed','ambiguous','inactive'})do testPose(mode) end
local ta,a,sa,original=startDoctor('blue',0)
local tb,b,sb=startDoctor('companion',4000)
assert(a[1].actor.MobGroup~=b[1].actor.MobGroup and not sa.Offerings[b[2].actor])
for i=2,7 do a[i].actor.hp=0;a[i].actor.tags['CharacterState.Dead']=1 end
h.setTime(1);h.manage:tick();h.setTime(3);h.manage:tick()
assert(not next(sa.Offerings) and not h.manage:ownsOrder(a[1].actor) and not h.manage:ritualHidden(a[1].actor) and h.manage:ownsOrder(b[1].actor))
assert(h.manage:abort(ta) and not sa.ticking and sa.stops==1)
assert(#a[1].actor.ai.SpawnedAIScripts==1 and a[1].actor.ai.SpawnedAIScripts[1]==original)
assert(sb.ticking and h.manage:abort(tb) and sb.stops==1)
for _,row in ipairs(b)do assert(not row.actor.tags[OFFER] or row.actor.tags[OFFER]==0);assert((row.actor.tags['AI.DisableCombatAI']or 0)==0)end
local td,d,sd=startDoctor('red',5200)
d[1].actor.hp=0;d[1].actor.tags['CharacterState.Dead']=1
h.setTime(4);h.manage:tick();assert(not sd.ticking and sd.stops==1)
for i=2,7 do assert(not sd.Offerings[d[i].actor] and (d[i].actor.tags['AI.DisableCombatAI'] or 0)==0) end
assert(h.manage:abort(td) and sd.stops==1)
-- The game's Deinitialize Sacrifice empties its map before the next tick and leaves native offering tags.
local ignore='CharacterState.Stand.IgnoreAllHits'
local teardown,survivors,ended,prior=startDoctor('red',5400,function(rows)rows[3].actor.tags[ignore]=2 end)
ended:Deinit()
survivors[1].actor.ai.SpawnedAIScripts={prior}
survivors[1].actor.tags['CharacterState.Dead']=1
survivors[1].actor.hp=0
h.setTime(5);h.manage:tick()
assert(survivors[3].actor.tags['AI.DisableCombatAI']==0 and survivors[3].actor.tags[ignore]==2,
    'early native teardown left a surviving offering unable to fight or removed a preexisting protection')
assert(ended.stops==1 and h.manage:abort(teardown))
do
    h.setTime(0)
    local t,group,sc,previous=startDoctor('blue',5500,function(rows)rows[3].actor.tags[ignore]=2 end)
    local chief,offering=group[1].actor,group[3].actor
    sc.Pawn=nil;h.setTime(1);h.manage:tick();sc.Pawn=chief
    local name=chief.GetFullName;chief.GetFullName=function()return nil end
    h.setTime(2);h.manage:tick();chief.GetFullName=name
    h.setTime(3);h.manage:tick()
    assert(sc.ticking and sc.Offerings[offering] and not sc.stops)
    sc:Deinit();chief.ai.SpawnedAIScripts={previous};chief.hp=0;chief.tags['CharacterState.Dead']=1
    local asc=offering.AbilitySystemComponent;local read=asc.GetGameplayTagCount
    local missedBefore,missedAfter=false,false
    function asc:GetGameplayTagCount(tag)
        local n=read(self,tag)
        if tag.TagName:ToString()==ignore then
            if n==3 and not missedBefore then missedBefore=true;return nil end
            if n==2 and not missedAfter then missedAfter=true;return nil end
        end
        return n
    end
    for time=4,20 do h.setTime(time);h.manage:tick() end
    assert(missedBefore and missedAfter and offering.tags[ignore]==2 and offering.tags['AI.DisableCombatAI']==0)
    assert(sc.stops==1 and h.manage:abort(t));h.setTime(0)
end
local bad,rows=prepare(doctor,'neutral',6000);fail=true
assert(not h.manage:activated(bad))
assert(h.manage:abort(bad) and #rows[1].actor.ai.SpawnedAIScripts==0)
assert(scripts[#scripts].stops==1 and not scripts[#scripts].ticking)
-- No-team fights still use the private seven-person group and a verified field target.
local neutralEnemy=h.actor('/Game/Local.Local_C',{X=0,Y=0,Z=10})
h.options.neutralOpponent=function()return neutralEnemy end
local nw,white=prepare(false,'neutral',8000);assert(h.manage:activated(nw))
local nr,red=prepare(true,'neutral',9000);assert(h.manage:activated(nr))
local wl,rl=white[1].actor,red[1].actor
wl.combat=true;rl.combat=true
local wp,rp=wl.Spawner.GetOtherAliveMembersInGroup,rl.Spawner.GetOtherAliveMembersInGroup
wl.Spawner.GetOtherAliveMembersInGroup=function()return {} end
rl.Spawner.GetOtherAliveMembersInGroup=function()return {} end
local before,redBefore=#h.events,#h.intro
h.setTime(5);h.manage:tick();h.setTime(6);h.manage:tick()
assert(#h.events==before and #h.intro==redBefore,'leader opener waits for the actual peer list')
wl.Spawner.GetOtherAliveMembersInGroup=wp;rl.Spawner.GetOtherAliveMembersInGroup=rp
local branchRoot=root..'035_HuaShan/BehaviorTree/Troop/Init/BT_HuaShan_Troop_Init_01'
white[2].actor.Controller.tree=h.tree(branchRoot..'.BT_HuaShan_Troop_Init_01')
h.setTime(7);h.manage:tick();assert(#h.events==before,'do not interrupt a native member mid-opener')
white[2].actor.Controller.tree=nil
h.setTime(8);h.manage:tick()
assert(#h.events==before+1 and #h.intro==redBefore+1)
assert(wl.MobGroup.MobDomain:IsActorInMobDomain(neutralEnemy) and not neutralEnemy.MobGroup)
local form='/PBZCombatAsset/ActorData/Mobs/035_HuaShan/BehaviorTree/'
red[2].actor.Controller.tree=h.tree(form..'RedTroop/Attack_01/BT_HuaShan_RedTroop_Attack_01_01.BT_HuaShan_RedTroop_Attack_01_01')
assert(h.manage:ownsOrder(red[2].actor) and not h.manage:beforeAttack(red[2].actor,neutralEnemy))
red[2].actor.Controller.tree=nil;assert(not h.manage:ownsOrder(red[2].actor,true))
local function support(owner,name)
    local ga=h.instance('/PBZCombatAsset/ActorData/Mobs/035_HuaShan/Abilities/Troop/'..name..'.'..name..'_C',owner)
    function ga:GetAvatarActorFromActorInfo()return owner end;return ga
end
local child=white[4].actor
child.hp=0;child.tags['CharacterState.AbilityState.Troop.ReadyForResurrection']=1
local res=support(wl,'GA_HuaShan_Troop_Resurrection')
local heal=support(white[2].actor,'GA_HuaShan_Troop_Healing')
assert(h.manage:keepsSupportTarget(res,child) and not h.manage:keepsSupportTarget(res,red[2].actor))
assert(h.manage:keepsSupportTarget(heal,wl) and not h.manage:keepsSupportTarget(heal,rl))
local rise=support(child,'GA_HuaShan_Troop_Resurrection_02')
rise.bIsActive=true;h.manage:started(rise,'GA_HuaShan_Troop_Resurrection_02_C')
assert(h.manage:supportingActor(child) and h.manage:keepsSupportTarget(rise,child))
child.hp=90;rise.bIsActive=false;h.setTime(11);h.manage:tick()
assert(not h.manage:supportingActor(child) and table.concat(h.logs,'\n'):find('0→90',1,true))
assert(h.manage:abort(nw) and h.manage:abort(nr))
for _,q in ipairs({{X=0,Y=0,Z=0,W=1},{X=0,Y=0,Z=.70710678,W=.70710678}}) do
    local f,r=1-2*q.Z*q.Z,2*q.W*q.Z
    local left,right=0,0
    for i=1,6 do
        local t={};E.placeOffering(t,{Translation={X=190,Y=260,Z=80},Rotation=q},i)
        local p=t.Translation;local cross=f*(p.Y-260)-r*(p.X-190)
        if cross>0 then left=left+1 elseif cross<0 then right=right+1 end
    end
    assert(left==3 and right==3,'the ritual needs its actual left and right offering tags at either arena heading')
end
print('PASS actual story parties, separate Xue anchors, original ritual registration, guarded allies, death, cleanup and failed initialization')
