-- Native faction/blackboard updates may lag the arena's confirmed ownership of a new summon.
package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local U=require('ue_observe')
local env=setmetatable({arg={'startup-fixture'}},{__index=_G})
local f=assert(loadfile('tools/test_huashan_bvb.lua','t',env))()
local e,arena=f.engine,f.arena
f.enable(false)
local root='/PBZCombatAsset/ActorData/Mobs/YingMei/'
local function path(id)return root..id..'.'..id..'_C'end
local leaderPath=path('BP_Monster_YingMei_RedShadowBoneBlade')
local childPath=path('BP_Monster_YingMei_RedSummonSelf')
assert(arena:spawn(leaderPath,'companion',1).ok and arena:spawn(leaderPath,'companion',1).ok)
assert(arena:spawn(leaderPath,'red',1).ok)
local snapshot=arena:members()
local leader,twin,red=snapshot[1].actor,snapshot[2].actor,snapshot[3].actor
local function clone()
    local actor=e.actor(childPath,{X=100,Y=0,Z=60})
    function actor:GetClass()return e.tree(childPath) end
    actor:GetClass().GetSuperStruct=function()return e.tree('/Script/ProjectPBZ.PBZCharacter_NPC') end
    return actor
end
local own,twinChild,redChild,mapEnemy=clone(),clone(),clone(),clone()
local targeting=e.instance('/Fixture/Target.Target',leader)
leader['Targeting Component']=targeting;function targeting:GetOwner()return leader end
local bb=leader.ai.BlackboardComponent
local handler=e.instance('/Fixture/Handler.Handler',leader)
handler.Blackboard=bb;handler['Target Key']='target';handler.LastSensedActorKey='last'
targeting.DefaultTargetHandler=handler
local faction=e.instance('/Fixture/Faction.Faction',leader)
leader['Faction Component']=faction
function faction:GetFactionRelation(actor)return 2 end
function bb:GetValueAsObject(key)return self[key] end

local file=assert(io.open('Mods/PhantomGladiator/Scripts/main.lua','rb'))
local src=file:read('*a');file:close()
local a=assert(src:find("local companionTargets=require('companion_target')",1,true))
local b=assert(src:find('-- An owned follower',a,true))
local host={arenaSupport={},arena=arena,UEObserve=U,log=function()end,GetHP=e.options.hp,GetCurrentWorld=function()return e.world end,
    GetPlayerPawn=f.options.getPlayer,GetAIComp=e.options.aiOf}
local reader=assert(load(src:sub(a,b-1)..'\nreturn companionTargets','packaged target adapter','t',setmetatable(host,{__index=_G})))()
reader:sync(snapshot)
local support=host.arenaSupport
local hp=own.hp
bb.target=own
assert(support:skillOpponent(leader,'companion')==own,'before ownership, a positively hostile native map NPC is eligible')
assert(arena:adoptSummon(own,leader,childPath,'native list').ok)
assert(arena:adoptSummon(twinChild,twin,childPath,'native list').ok)
assert(arena:adoptSummon(redChild,red,childPath,'native list').ok)
local lateSync=reader.sync
reader.sync=function()error('a spell read must not resync the entire roster')end
bb.target=own
local result=support:skillOpponent(leader,'companion')
print('MEASURE same frame; confirmed companion child returned to offensive skill='..tostring(result==own))
assert(result==nil,'same-frame adoption allowed a skill to aim at its newly owned child')
assert(reader:lastEnemy(leader)==nil and reader:current(leader,own,own:GetFullName())==nil,
    'same-frame adoption leaked through retained spell or remembered enemy')
bb.last=mapEnemy
assert(support:skillOpponent(leader,'companion')==mapEnemy,'late ownership should still allow a genuinely hostile fallback')
bb.target=twinChild;bb.last=nil
assert(support:skillOpponent(leader,'companion')==nil,'another companion party is friendly as well')
bb.target=redChild
assert(support:skillOpponent(leader,'companion')==redChild,'an opposing party can own an enemy of the same class')
bb.target=mapEnemy
assert(support:skillOpponent(leader,'companion')==mapEnemy,'unowned enemy of the same class is still targetable')
reader.sync=lateSync
assert(hp==own.hp and arena:clearCompanions().ok and redChild.live and mapEnemy.live)
assert(arena:stop().ok and not redChild.live and mapEnemy.live)
print('PASS late ownership, live and remembered targets, two companion parties, hostile same-class summons and cleanup')
