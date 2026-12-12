package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local Exit=require('lion_duel_exit')
local Wave=require('lion_challenge')
local serial=0
local function object(label,outer)
    serial=serial+1
    local v={key=tostring(serial),label=label,outer=outer,hp=100,tags={}}
    function v:IsValid()return not self.gone end
    function v:GetFullName()return self.label end
    function v:GetAddress()return self.key end
    function v:GetOuter()return self.outer end
    return v
end
local function fixture()
    local h={now=0,events={},log={},reads=0}
    local w=object('World One')
    local base=object('Class /Script/ProjectPBZ.PBZCharacter_NPC')
    local cls=object('BlueprintGeneratedClass '..Wave.BOSS)
    function cls:GetSuperStruct()return base end
    local b=object('LionDancer_C Map.Lion_1',w)
    function b:GetClass()return cls end
    b.AbilitySystemComponent=object('ASC Lion',b)
    b.tags[Wave.ON_POLE]=1
    local a=object('NPC Map.Challenger_1',w)
    local p=object('Hero Map.Player',w)
    local area=object('Area Map.Area',w);area.InTriggerActors={b,p}
    local wave={actor=b,name=b.label,claimed=true}
    local source={actor=b,area=area}
    local proof={wave=wave,name=a.label,key=a.key,actor=a}
    local pickup={world=w,area=area,source=b,ticket=proof,actor=a,key=a.key,headSeen=true,ended=0,planned=true}
    local seat={world=w,area=area,actor=a,carrier=a,source=source,pickup=pickup,confirmed=true,duelHadSupport=true,knockedOff=true}
    local lib=object('Library')
    function lib:SendGameplayEventToActor(target,event,payload)
        assert(event.TagName=='Ability.SpecialMove.Pole.ForceExit' and next(payload)==nil)
        h.events[#h.events+1]=target
        if h.immediate then target.tags[Wave.ON_POLE]=0 end
    end
    h.world=w;h.boss=b;h.actor=a;h.player=p;h.sources={[b.key]=source};h.seats={[a.key]=seat}
    h.target=a;h.targetRead=true;h.seat=seat;h.cls=cls
    h.exit=Exit.new({world=function()return h.world end,now=function()return h.now end,
        player=function()return h.player end,hp=function(x)return x.hp end,
        opponent=function()return h.target,h.targetRead end,
        tag=function(x,t)h.reads=h.reads+1;if not x.unread then return x.tags[t] or 0 end end,
        find=function(path)assert(path:match('Default__AbilitySystemBlueprintLibrary$'));return lib end,
        fname=function(t)return t end,log=function(s)h.log[#h.log+1]=s end})
    function h:request(why)return self.exit:request(seat,why or 'support_lost',self.sources,self.seats) end
    function h:tick(t)self.now=t;self.exit:tick(self.sources,self.seats) end
    return h
end
local function last(h,needle)return h.log[#h.log] and h.log[#h.log]:find(needle,1,true) end

-- Model the field log: grounded challenger, surviving on-pole boss, no acknowledgement
-- until the original receiver has actually removed its own tag.
do
    local h=fixture();assert(h:request() and #h.events==1 and h.boss.tags[Wave.ON_POLE]==1)
    h.seats={};h:tick(.5);assert(#h.events==1)
    h:tick(1);assert(#h.events==2 and h.events[1]==h.boss and h.events[2]==h.boss)
    h.boss.tags[Wave.ON_POLE]=0;h.sources={};h:tick(1.5)
    assert(last(h,'烈焰桩标签读回=0'))
    local reads=h.reads;for t=2,120 do h:tick(t) end;assert(h.reads==reads)
end
do
    local h=fixture()
    assert(not h:request('returned_ground') and #h.events==0)
    h.seat.returnedGround=true
    assert(h:request('returned_ground') and #h.events==1)
    assert(not h:request('returned_ground'))
end
do
    local h=fixture();assert(h:request('guard_break'));assert(not h:request('guard_break'))
    for i=1,100 do h:tick(i/10) end
    assert(#h.events==3 and last(h,'退出未确认'))
    local reads=h.reads;h:tick(200);assert(h.reads==reads)
end
for _,fault in ipairs({'player-head','player-pole','player-target','other-target','unknown-target','player-missing',
    'another-seat','another-source','native-boss','unknown-registry','wrong-parent','unclaimed','missing-tag',
    'no-landing','hp-unread','same-name','actor-replaced','teardown','old-world','false-death','false-leave'})do
    local h=fixture();local s=h.seat;local reason='support_lost'
    if fault=='player-head' then h.player.tags['CharacterState.HasTempWeapon.HouHouHouHead']=1
    elseif fault=='player-pole' then h.player.tags[Wave.ON_POLE]=1
    elseif fault=='player-target' then h.target=h.player
    elseif fault=='other-target' then h.target=object('another NPC',h.world)
    elseif fault=='unknown-target' then h.target=nil;h.targetRead=false
    elseif fault=='player-missing' then h.player=nil
    elseif fault=='another-seat' then h.seats.elsewhere={source=s.source}
    elseif fault=='another-source' then h.sources.elsewhere={area=s.area,actor=object('Another Boss',h.world)}
    elseif fault=='native-boss' then
        local other=object(h.boss.label,h.world);function other:GetClass()return h.cls end
        s.area.InTriggerActors[3]=other
    elseif fault=='unknown-registry' then s.area.InTriggerActors=nil
    elseif fault=='wrong-parent' then s.pickup.source=object(h.boss.label,h.world)
    elseif fault=='unclaimed' then s.pickup.ticket.wave.claimed=false
    elseif fault=='missing-tag' then h.boss.unread=true
    elseif fault=='no-landing' then s.duelHadSupport=false
    elseif fault=='hp-unread' then h.boss.hp=nil
    elseif fault=='same-name' then h.sources[h.boss.key]={actor=object(h.boss.label,h.world),area=s.area}
    elseif fault=='actor-replaced' then s.actor=object(h.actor.label,h.world)
    elseif fault=='teardown' then reason='stop'
    elseif fault=='old-world' then h.world=object('World Two')
    elseif fault=='false-death' then reason='challenger_dead'
    elseif fault=='false-leave' then reason='challenger_left' end
    h:request(reason);h:tick(2);h:tick(7)
    assert(#h.events==0,fault)
end
for _,change in ipairs({'new-world','new-wave','new-asc','joined-player','new-claim','cancel'})do
    local h=fixture();assert(h:request() and #h.events==1)
    if change=='new-world' then h.world=object('New world')
    elseif change=='new-wave' then h.sources[h.boss.key]={actor=h.boss,area=h.seat.area}
    elseif change=='new-asc' then h.boss.AbilitySystemComponent=object('next ASC',h.boss)
    elseif change=='joined-player' then h.target=h.player
    elseif change=='new-claim' then h.seats.next={source=h.seat.source}
    else h.exit:clear(true) end
    h:tick(2);h:tick(7);assert(#h.events==1,change)
end
for _,why in ipairs({'guard_break','challenger_dead','challenger_left'}) do
    local h=fixture();h.target=nil;h.targetRead=true;h.immediate=true
    if why=='challenger_dead' then h.actor.hp=0 elseif why=='challenger_left' then h.actor.gone=true end
    assert(h:request(why) and #h.events==1 and last(h,'烈焰桩标签读回=0'),why)
end
do
    local h=fixture();h.seat.source.field=true;assert(h:request());h.exit:clear(true)
    h:tick(1.1);assert(#h.events==2)
    h.exit:clear();h:tick(4);assert(#h.events==2)
end
do
    local h=fixture();assert(h:request());h.target=h.player
    h:tick(1);h.target=h.actor;h:tick(2);assert(#h.events==1,'never resume a request after a player took over')
end
do
    local h=fixture();h.target=nil;h.targetRead=false;assert(h:request() and #h.events==0)
    h.targetRead=true;h:tick(.5);assert(#h.events==1,'a confirmed empty native target can resolve a short blind spot')
    h.actor.label='recycled NPC';h:tick(3);assert(#h.events==1)
end
do
    local h=fixture();assert(h:request())
    h.boss.tags[Wave.ON_POLE]=0;h.sources={};h:tick(60)
    assert(last(h,'退出未确认'),'a later phase cannot acknowledge an expired request')
end
print('lion duel exit: PASS targeted event, delayed acknowledgement, bounded retries and isolated ownership')
