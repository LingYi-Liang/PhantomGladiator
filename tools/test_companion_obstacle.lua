package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local argv=arg;arg={[2]='fixture'}
local f=dofile('tools/test_companion.lua')
arg=argv
local find=StaticFindObject
local function scenario(mode)
    local actor,ai=f.unit(true)
    local player,world=f.player,f.world
    local enemy=f.unit(true)
    local h={now=0,protected=false,enabled=1,moves=0,warps=0,traces=0,traced={},floors=0,logs={},present=true,wall=true}
    local x=mode=='idle' and 620 or 360
    local pos={[player]={X=0,Y=0,Z=95},[actor]={X=x,Y=0,Z=95},[enemy]={X=10,Y=250,Z=95}}
    h.actor,h.player,h.ai,h.enemy,h.pos=actor,player,ai,enemy,pos
    for _,a in ipairs({actor,player,enemy})do
        a.GetOuter=function()return world end
        local cap=f.object({},'Capsule')
        function cap:GetScaledCapsuleHalfHeight()return 95 end
        function cap:GetScaledCapsuleRadius()return 40 end
        function cap:GetCollisionObjectType()return 7 end
        function cap:GetCollisionResponseToChannel()return 2 end
        a.CapsuleComponent=cap
        a.CharacterMovement=f.object({MovementMode=1,MaxStepHeight=45},'Movement')
        function a.CharacterMovement:K2_FindFloor(at,out)
            h.floors=h.floors+1
            if h.onFloor then h.onFloor() end
            out.bBlockingHit=true;out.bWalkableFloor=not h.noFloor
            local radius=math.sqrt(at.X^2+at.Y^2)
            out.FloorDist=(h.drop or h.gap and radius>90 and radius<160) and 180 or at.Z-95
            out.bLineTrace=false;out.HitResult={ImpactPoint={X=at.X,Y=at.Y,Z=0}}
        end
        a.hp=100
    end
    h.roster={{actor=actor,team='companion'}}
    actor.Controller.Pawn=actor
    actor.Controller.GetMoveStatus=function()return h.status or 0 end
    ai.bAIStarted=true
    ai.CurrentStateTag={TagName=mode=='idle' and 'AI.State.Idle' or 'AI.State.Combat'}
    player.BP_PBZHatredManagerComponent.HatredList=mode=='idle' and {} or {enemy}
    local terrain=f.object({},'Wall')
    function terrain:GetCollisionObjectType()return 0 end
    function terrain:GetCollisionResponseToChannel()return h.overlap and 1 or 2 end
    local lib=f.object({},'Kismet')
    function lib:LineTraceSingleForObjects(w,from,to,types,complex,ignored,debug,out)
        assert(w==world and types[1]==0 and types[2]==1)
        h.traces=h.traces+1
        h.traced[ignored[1]]=true
        if h.onTrace then h.onTrace() end
        if h.traceError then error('world unavailable') end
        if h.wall and ((from.X>100)~=(to.X>100)) and (not h.wallTop or from.Z<=h.wallTop) then
            out.Component=terrain;out.Distance=math.abs(from.X-100);return true
        end
        return false
    end
    local nav=f.object({SimpleMoveToActor=function(_,controller,goal)
        assert(controller==actor.Controller and (goal==enemy or goal==player))
        h.moves=h.moves+1
    end},'Nav')
    StaticFindObject=function(path)
        if path=='/Script/Engine.Default__KismetSystemLibrary' then return lib end
        if path=='/Script/AIModule.Default__AIBlueprintHelperLibrary' then return nav end
        return find(path)
    end
    actor.K2_GetActorRotation=function()return {Pitch=0,Yaw=0,Roll=0}end
    actor.K2_TeleportTo=function(_,dest)
        h.warps=h.warps+1
        if h.refused then return false end
        if not h.falseReceipt then pos[actor]=dest end
        return true
    end
    h.comp=f.companion.new({getWorld=function()return h.otherWorld or world end,getPlayer=function()return player end,
        getLocation=function(a)return pos[a]end,clock=function()return h.now end,
        members=function()return h.present and h.roster or {} end,hp=function(a)return a.hp end,
        busy=function()return h.busy end,profile=function()return {distance=5,unstuck=h.enabled,behavior='active'}end,
        canRecover=function()return not h.protected end,
        combatTarget=function()return (mode~='idle' and not h.noTarget) and enemy or nil,not h.unknown end,
        log=function(s)h.logs[#h.logs+1]=s end})
    assert(h.comp:prepare(actor,'/Mobs/Companion.Companion_C').ok)
    function h:tick(n,update)
        for _=1,n do
            self.now=self.now+1
            if update then update(self) end
            self.comp:tick()
        end
    end
    return h
end
local passed=0
local function test(name,fn)
    if argv[1] and argv[1]~=name then return end
    fn();passed=passed+1;print('PASS '..name)
end
for _,mode in ipairs({'combat','idle'})do
    test(mode..' across solid scenery',function()
        local h=scenario(mode)
        h:tick(20,function(v)if mode=='combat' then v.enemy.hp=v.enemy.hp-.5 end end)
        assert(h.warps==1 and h.pos[h.actor].X<100,mode..': expected one verified return onto the player side; warps='..h.warps)
        assert(h.moves>=1 and h.comp:status().stuck==1)
        h:tick(15);assert(h.warps==1)
    end)
end
local guards={
    ['clear view']=function(h)h.wall=false end,
    ['decorative overlap']=function(h)h.overlap=true end,
    ['auto rescue disabled']=function(h)h.enabled=0 end,
    ['unreadable trace']=function(h)h.traceError=true end,
    ['player and follower same side']=function(h)h.pos[h.player].X=170 end,
    ['enemy on follower side']=function(h)h.pos[h.enemy].X=250 end,
    ['unknown combat target']=function(h)h.unknown=true end,
    ['boss encounter']=function(h)h.enemy['Actor Config']=f.object({['Difficulty Tag']={TagName='CharacterType.Difficulty.NormalBoss'}},'BossConfig')end,
    ['active ability']=function(h)h.protected=true end,
    ['wait or execution']=function(h)h.busy=true end,
    ['dead']=function(h)h.actor.hp=0 end,
    ['changing map']=function(h)h.otherWorld=f.object({},'OtherWorld') end,
    ['no safe floor']=function(h)h.noFloor=true end,
    ['cliff']=function(h)h.drop=true end,
    ['separate ledge']=function(h)h.gap=true end,
    ['falling player']=function(h)h.player.CharacterMovement.MovementMode=3 end,
    ['arena fighter']=function(h)h.roster[1].team='red' end,
    ['reserve stand']=function(h)h.roster[1].stand=true end,
}
for name,change in pairs(guards)do
    test(name,function()local h=scenario();change(h);h:tick(30);assert(h.warps==0,name)end)
end
test('real movement gives navigation time to take a detour',function()
    local h=scenario();h:tick(25,function(v)v.pos[v.actor].Y=v.now*85 end);assert(h.warps==0)
end)
test('temporary action or time gap restarts observation',function()
    local h=scenario();h:tick(5);h.busy=true;h:tick(12);h.busy=false;h.now=h.now+50;h:tick(3)
    assert(h.warps==0);h:tick(15);assert(h.warps==1)
end)
test('disabling rescue during observation and clearing cancel the pending return',function()
    local h=scenario();h:tick(5);h.enabled=0;h:tick(15);h.enabled=1;h:tick(3);assert(h.warps==0)
    h.present=false;h:tick(30);assert(h.warps==0)
end)
test('a refused teleport or unchanged position does not count as a rescue and retries are paced',function()
    for _,flag in ipairs({'refused','falseReceipt'})do
        local h=scenario();h[flag]=true;h:tick(30)
        assert(h.warps>=1 and h.warps<=5 and h.comp:status().stuck==0)
        h[flag]=false;h:tick(25);assert(h.comp:status().stuck==1 and h.pos[h.actor].X<100)
    end
end)
test('moving path status without actual displacement can still be rescued',function()
    local h=scenario();h.status=3;h:tick(20);assert(h.warps==1 and h.moves==0)
end)
test('an opened door releases the pending rescue',function()
    local h=scenario();h:tick(6);assert(h.moves==1);h.wall=false;h:tick(20);assert(h.warps==0)
end)
test('a rail above step height can block pursuit below the center trace',function()
    local h=scenario();h.wallTop=65;h:tick(20);assert(h.warps==1)
    local curb=scenario();curb.wallTop=30;curb:tick(20);assert(curb.warps==0)
end)
test('idle followers within their chosen following distance can stay',function()
    local h=scenario('idle');h.pos[h.actor].X=350;h:tick(30);assert(h.warps==0 and h.traces==0)
end)
test('a shared ranged enemy can be beyond the ordinary perception radius',function()
    local h=scenario();h.pos[h.enemy].Y=2100;h:tick(24);assert(h.warps==1)
end)
test('confirmed empty target during the player fight can recover across a nearby wall',function()
    local h=scenario();h.noTarget=true;h:tick(20);assert(h.warps==1 and h.pos[h.actor].X<100)
end)
test('actor taking damage restarts observation',function()
    local h=scenario();h:tick(24,function(v)v.actor.hp=v.actor.hp-.5 end);assert(h.warps==0)
end)
for label,change in pairs({
    ['dismissed']=function(h)h.present=false end,
    ['new order']=function(h)h.busy=true end,
    ['target lost']=function(h)h.noTarget=true end,
    ['disabled']=function(h)h.enabled=0 end,
    ['player moved']=function(h)h.pos[h.player].X=1000 end,
    ['player airborne']=function(h)h.player.CharacterMovement.MovementMode=3 end,
    ['dead']=function(h)h.actor.hp=0 end,
})do
    test(label..' during the floor probe',function()
        local h=scenario();h.onFloor=function()change(h)end;h:tick(12)
        assert(h.floors>0 and h.warps==0,label)
    end)
end
test('dismissed during a wall query gets no new movement order',function()
    local h=scenario();h.onTrace=function()h.present=false end;h:tick(12)
    assert(h.traces>0 and h.moves==0 and h.warps==0)
end)
test('many stationary followers share physical queries without starving a member',function()
    local h=scenario('idle');h.wall=false;h.status=3
    for i=2,14 do
        local a=f.unit(true);a.hp=100;a.GetOuter=h.actor.GetOuter
        a.Controller.Pawn=a;a.Controller.GetMoveStatus=h.actor.Controller.GetMoveStatus
        a.CapsuleComponent=h.actor.CapsuleComponent;a.CharacterMovement=h.actor.CharacterMovement
        h.pos[a]={X=620,Y=i,Z=95}
        h.roster[i]={actor=a,team='companion'}
        assert(h.comp:prepare(a,'/Mobs/Companion.Companion_C').ok)
    end
    for i=1,100 do local before=h.traces;h:tick(1);assert(h.traces-before<=4,'probe burst')end
    for _,m in ipairs(h.roster)do assert(h.traced[m.actor],'starved follower')end
    print('MEASURE 14 followers, 100 passes, peak clear-route lines <=4 (2 followers), seen=14, total='..h.traces)
end)
StaticFindObject=find
print(passed..' companion obstacle cases passed')
