package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local saved=arg;arg={'fixture'};local h=dofile('tools/test_huashan_formation.lua');arg=saved
local E=require('boss_entourage')
local path='/PBZCombatAsset/ActorData/Mobs/HuoTongRen/HuoTongRen_BP/BP_Monster_HuoTongRen_Fist.BP_Monster_HuoTongRen_Fist_C'
assert(E.nativeGroup(path) and #E.nativeGroup(path).members==3 and E.parties[E.id(path)][1].count==2,'trio must spawn exactly two extra fist fighters')
local roster={}
local function single(side,x)
    local a=h.actor(path,{X=x,Y=0,Z=60})
    roster[#roster+1]={actor=a,class_path=path,team=side,formation=false}
    return a
end
local a,b=single('blue',0),single('blue',120)
local red=single('red',240)
h.manage:roster(roster);h.manage:tick();assert(not a.MobGroup and not red.MobGroup)
local c=single('blue',360);local d,e,f=single('blue',420),single('blue',450),single('blue',500)
h.manage:roster(roster);h.setTime(2);h.manage:tick()
assert(a.MobGroup and a.MobGroup==b.MobGroup and b.MobGroup==c.MobGroup,'three manually placed units must share a real group')
assert(d.MobGroup and d.MobGroup~=a.MobGroup and d.MobGroup==e.MobGroup and d.MobGroup==f.MobGroup and not red.MobGroup)
assert(#a.MobGroup:GetMemberInterfaces()==3 and a:GetAISpawnerInterface():GetPawn()==a)
local sub='/PBZCombatAsset/ActorData/Mobs/HuoTongRen/BehaviorTree/Troop/Troop04/BT_Monster_HuoTongen_Fist_Troop_04_R'
b.Controller.tree=h.tree(sub..'.'..sub:match('[^/]+$'))
assert(h.manage:ownsOrder(b,true) and not h.manage:beforeAttack(b,red),'requested copper subtree must survive ordinary pursuit')
b.Controller.tree=nil
local original,sp=b.MobGroup,b.Spawner
b.MobGroup=nil
setmetatable(b,{__index=function(obj,field)
    if field=='MobGroup' then setmetatable(obj,nil);rawset(obj,field,original);error('reflection pending') end
end})
h.manage:roster(roster);h.manage:tick()
assert(b.MobGroup==original and sp.live and a.MobGroup==original,'unrelated roster notification dismantled a live trio')
table.remove(roster,2);h.manage:roster(roster);h.setTime(4);h.manage:tick()
assert(not a.MobGroup and not b.MobGroup and d.MobGroup==f.MobGroup,'removing a manual member only releases its trio')
h.manage:roster({});assert(not d.MobGroup and not e.MobGroup)
local token,rows=h.party(path,'companion',1500)
assert(h.manage:prepare(token,rows,h.world,'companion') and h.manage:ready(token) and h.manage:activated(token))
assert(#rows==3 and #rows[1].actor.MobGroup:GetMemberInterfaces()==3)
assert(h.manage:abort(token))
roster={};h.manage:roster(roster)
local late={single('blue',20),single('blue',40),single('blue',60)}
late[3].ai.Pawn=nil
local prepare=h.manage.prepare;local attempts,reads=0,0
function h.manage:prepare(...)
    attempts=attempts+1
    return prepare(self,...)
end
local hp=h.options.hp
h.options.hp=function(unit)reads=reads+1;return hp(unit)end
h.manage:roster(roster)
for t=5,64 do h.setTime(t);h.manage:tick() end
assert(attempts==0 and reads<100,'waiting for the controller should use low-frequency observations')
late[3].ai.Pawn=late[3]
for t=65,80 do h.setTime(t);h.manage:tick() end
local group=late[1].MobGroup
assert(group and late[3].MobGroup==group and attempts==1,'late controller must form a trio without a roster edit')
h.manage:roster(roster)
for t=81,160 do h.setTime(t);h.manage:tick() end
assert(attempts==1 and late[1].MobGroup==group,'a completed trio was recreated')
h.manage:roster({});roster={}
local blocked={single('blue',0),single('blue',120),single('blue',220)}
local ready={single('red',360),single('red',420),single('red',450)}
local refused=0
function h.manage:prepare(token,batch,world,side)
    if side=='blue' and refused<4 then refused=refused+1;return false end
    return prepare(self,token,batch,world,side)
end
h.manage:roster(roster)
for t=161,170 do h.setTime(t);h.manage:tick();h.manage:roster(roster) end
assert(refused>0 and refused<4 and ready[1].MobGroup==ready[3].MobGroup and ready[1].MobGroup)
for t=171,300 do h.setTime(t);h.manage:tick() end
assert(refused==4 and blocked[1].MobGroup and blocked[1].MobGroup~=ready[1].MobGroup)
h.manage:roster({});roster={};h.manage.prepare=prepare
local peer=single('blue',0);single('blue',60);local last=single('blue',120)
single('red',400);single('red',460);local enemy=single('red',520)
local address=last.GetAddress;last.GetAddress=function()return nil end
h.manage:roster(roster);h.setTime(302);h.manage:tick()
assert(enemy.MobGroup and not peer.MobGroup)
last.GetAddress=address
for t=303,335 do h.setTime(t);h.manage:tick() end
assert(peer.MobGroup and peer.MobGroup==last.MobGroup and peer.MobGroup~=enemy.MobGroup,
    'a roster cached by the other team must pick up a late actor address')
h.manage:roster({})
print('PASS manual and card copper trios, isolated squads, native member orders and cleanup')
