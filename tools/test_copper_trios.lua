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
table.remove(roster,2);h.manage:roster(roster);h.setTime(4);h.manage:tick()
assert(not a.MobGroup and not b.MobGroup and d.MobGroup==f.MobGroup,'removing a manual member only releases its trio')
h.manage:roster({});assert(not d.MobGroup and not e.MobGroup)
local token,rows=h.party(path,'companion',1500)
assert(h.manage:prepare(token,rows,h.world,'companion') and h.manage:ready(token) and h.manage:activated(token))
assert(#rows==3 and #rows[1].actor.MobGroup:GetMemberInterfaces()==3)
assert(h.manage:abort(token))
print('PASS manual and card copper trios, isolated squads, native member orders and cleanup')
