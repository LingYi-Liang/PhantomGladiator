package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local policy=require('companion_grabs')
local prop='Cooldown_2_C711E94E40D3CE24089AD884023A69F9'
local serial,now,handlers=0,100,{}
local function obj(name,outer)
    serial=serial+1
    local key=serial
    return {IsValid=function()return true end,GetAddress=function()return key end,GetFullName=function()return name end,
        GetOuter=function()return outer end}
end
local world=obj('World /Map')
local player=obj('Player /Map.P',world)
local base=obj('BlueprintGeneratedClass /SGameExecution/GA/GA_ExecutionAbilityBase_Grab.GA_ExecutionAbilityBase_Grab_C')
local function fighter(label)
    local actor=obj(label,world)
    local items={}
    actor.AbilitySystemComponent=obj('ASC',actor);actor.AbilitySystemComponent.ActivatableAbilities={Items=items}
    local function ability(name,parent)
        local cls=obj('BlueprintGeneratedClass /Game/'..name)
        cls.GetSuperStruct=function()return parent end
        cls.GetFName=function()return {ToString=function()return name end}end
        local cdo=obj('Default__'..name)
        local inst=obj(name..' /Map.'..label)
        inst.GetClass=function()return cls end;cdo.GetClass=inst.GetClass
        inst.GetAvatarActorFromActorInfo=function()return actor end
        inst['Cooldown Data']={[prop]=7};inst['Cooldown Mark Time']=20
        inst.K2_CancelAbility=function()inst.cancelled=true end
        items[#items+1]={Ability=cdo,NonReplicatedInstances={inst},ReplicatedInstances={}}
        return inst
    end
    return actor,ability('Grab',base),ability('Normal'),ability('Execution')
end
local ally,grab,normal,execution=fighter('Ally')
local red,enemyGrab=fighter('Enemy')
local list={{actor=ally,team='companion'},{actor=red,team='red'},{actor=player,team='companion'}}
local saved
local file=require('companion_profile')
file.read=function()return saved end
file.write=function(_,txt)saved=txt;return true end
IsInGameThread=function()return true end
StaticFindObject=function()return base end
RegisterHook=function(_,pre)handlers.start=pre;return 1,2 end
UnregisterHook=function()handlers.start=nil;return true end
local o={world=function()return world end,player=function()return player end,hp=function()return 100 end,
    now=function()return now end,members=function()return list end,path='unused',log=function()end}
local g=policy.new(o);assert(not g.on and g:set('ON').ok)
assert(grab['Cooldown Data'][prop]==2 and grab['Cooldown Mark Time']==100)
for _,x in ipairs({normal,execution,enemyGrab})do assert(x['Cooldown Data'][prop]==7 and x['Cooldown Mark Time']==20)end
now=101;g:tick(list);assert(grab['Cooldown Mark Time']==101)
handlers.start(enemyGrab);handlers.start(normal);handlers.start(execution);handlers.start(grab)
assert(grab.cancelled and not normal.cancelled and not enemyGrab.cancelled and not execution.cancelled)
list[1].team='blue';g:tick(list);assert(grab['Cooldown Data'][prop]==7 and grab['Cooldown Mark Time']==20)
list[1].team='companion';g:tick(list);assert(grab['Cooldown Data'][prop]==2)
assert(g:set('OFF').ok and grab['Cooldown Data'][prop]==7 and grab['Cooldown Mark Time']==20)
assert(not policy.new(o).on and not handlers.start)
list={};assert(g:set('ON').ok and policy.new(o).on)
list={{actor=ally,team='companion'}};grab.cancelled=false
g:prepare();handlers.start(grab);assert(grab.cancelled,'new follower before first roster tick')
g:tick(list);g:silence(true);assert(grab['Cooldown Data'][prop]==7 and not handlers.start)
print('PASS companion-only grab gating, activation fallback, native cooldown restoration and persistence')

-- An address can temporarily fail to read even though the wrapper and owner remain valid.
local wall=0;local originalClock=os.clock;os.clock=function()return wall end
saved=nil;now=200;local recover=policy.new(o);assert(recover:set('ON').ok)
local address=grab.GetAddress;function grab:GetAddress()error('temporarily unavailable')end
assert(recover:set('OFF').ok and grab['Cooldown Data'][prop]==2)
grab.GetAddress=address;wall=2;recover:tick(list)
assert(grab['Cooldown Data'][prop]==7 and grab['Cooldown Mark Time']==20)
print('PASS disable receipt followed by verified cooldown restoration when identity returns')
local reads,total={},0;list={};saved=nil
for i=1,16 do
    local a=fighter('Squad'..i);local asc=a.AbilitySystemComponent;local specs=asc.ActivatableAbilities
    asc.ActivatableAbilities=nil
    setmetatable(asc,{__index=function(_,key)if key=='ActivatableAbilities' then
        reads[i]=(reads[i] or 0)+1;total=total+1;return specs end end})
    list[i]={actor=a,team='companion'}
end
local squad=policy.new(o);squad:set('ON');assert(total<=2)
for i=1,120 do local before=total;now=now+.5;squad:tick(list);assert(total-before<=2) end
for i=1,16 do assert((reads[i] or 0)>=10) end
squad:set('OFF');local before=total;squad:tick(list);assert(total==before)
os.clock=originalClock
print('PASS 16 existing followers, 60 seconds, at most two rescans per pass, no starvation; scans='..total)
do
    local backup='CompanionGrabBlockV1\t1\n'
    local primary
    file.read=function(path)if path:match('%.bak$') then return backup end;return primary end
    local buddy,instance,ordinary=fighter('Late')
    local cdo=buddy.AbilitySystemComponent.ActivatableAbilities.Items[1].Ability
    local get=cdo.GetClass
    local cls=get(cdo);local parent=cls.GetSuperStruct
    list={{actor=buddy,team='companion'}}
    for _,gap in ipairs({'class','parent','name'})do
        primary=backup
        local names=cls.GetFullName
        if gap=='class' then cdo.GetClass=function()return nil end
        elseif gap=='parent' then cls.GetSuperStruct=function()return nil end
        else cls.GetFullName=function()error('one class read failed')end;cls.GetSuperStruct=function()return nil end end
        local guard=policy.new(o);guard:tick(list)
        cdo.GetClass,cls.GetSuperStruct,cls.GetFullName=get,parent,names
        now=now+3;guard:tick(list)
        assert(instance['Cooldown Data'][prop]==2 and ordinary['Cooldown Data'][prop]==7,'late '..gap..' was permanently excluded')
        guard:silence(true);assert(instance['Cooldown Data'][prop]==7)
    end
    primary=nil;assert(policy.new(o).on,'an interrupted replacement must recover the saved grab switch')
    primary='CompanionGrabBlockV1\t0\n';assert(not policy.new(o).on)
end
