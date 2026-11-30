package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local originalArgs=arg
arg={'fixture'};local attributes=dofile('tools/test_immortal_teams.lua')
arg={[2]='fixture'};local arenaFixture=dofile('tools/test_arena_controller.lua')
arg=originalArgs
local Immortal=require('immortal_teams')
local failures=0
local function scenario(name,run)
    local ok,why=pcall(run)
    if not ok then failures=failures+1 end
    print((ok and 'PASS ' or 'FAIL ')..name..(ok and '' or ' '..tostring(why)))
end
local function fight(nativeFloor)
    local h=attributes()
    local spawned={}
    local function hp(a)return h.attrs[a].Health.current end
    local function confirmedDead(a)return a.nativeDead==true end
    local arena=arenaFixture({now=function()return h.now end,hp=hp,confirmedDead=confirmedDead,spawnClass=function()
        local a=h.unit('Fighter',100,nativeFloor or 0)
        a.name='fighter'..(#spawned+1);a.alive=true
        spawned[#spawned+1]=a;return a
    end}).arena
    assert(arena:spawn(nil,'blue',1).ok and arena:spawn(nil,'red',1).ok and arena:start().ok)
    local im=Immortal.new({path='R',io=h.io,attributes=h.stats,hp=hp,members=function()return arena:members()end,
        confirmedDead=confirmedDead,clock=function()return h.now end,log=function(line)h.lines[#h.lines+1]=line end})
    local a=spawned[1]
    local function step(time)h.now=time;im:tick()end
    local function hit(amount)
        -- Model ordinary HP damage clamped by the effective floor; the production arena decides the winner.
        local data=h.attrs[a]
        data.Health.current=math.max(data.Health_Min.current,hp(a)-amount)
        local state=arena:status()
        print(('  HP=%g floor=%g blue=%d red=%d winner=%s'):format(hp(a),data.Health_Min.current,state.blue_count,state.red_count,tostring(state.winner)))
        return hp(a),state.winner
    end
    return h,im,a,step,hit,arena
end
scenario('ordinary lethal hit without protection',function()
    local _,_,_,_,hit=fight();local hp,winner=hit(150)
    assert(hp==0 and winner=='red')
end)
scenario('a companion-only setting does not protect the blue team',function()
    local _,im,_,step,hit=fight();im:set('companion','ON');step(0)
    local hp,winner=hit(150);assert(hp==0 and winner=='red' and im:status().failures==0)
end)
scenario('same fighter recovers after three rejected floor writes',function()
    local h,im,_,step,hit=fight();assert(im:set('blue','ON').ok);h.stuck='Health_Min'
    step(0);step(.5);step(1)
    assert(im:status().failures==1)
    local count=#h.writes;for i=1,40 do step(1+i*.01)end
    assert(#h.writes==count,'retries must back off')
    h.stuck=nil;step(6)
    local hp,winner=hit(150)
    assert(hp==100 and winner==nil,'a transient failure left the last fighter unprotected')
    assert(im:status().unprotected==0 and im:status().failures==1)
end)
scenario('a still-unwritable floor really can lose the fight',function()
    local h,im,_,step,hit=fight();h.stuck='Health_Min';im:set('blue','ON')
    for _,t in ipairs({0,.5,1,8,20,50}) do step(t)end
    local live=im:status().unprotected
    local hp,winner=hit(150);step(51)
    assert(hp==0 and winner=='red' and im:status().failures==1)
    assert(live==1 and im:status().unprotected==0,'current danger follows the live fighter')
end)
scenario('full HP cannot mask a lost native floor indefinitely',function()
    local h,im,a,step,hit=fight();im:set('blue','ON');step(0)
    h.attrs[a].Health_Min.current=0
    step(3)
    local hp,winner=hit(150)
    assert(hp==100 and winner==nil and im:status().relocks==1)
end)
scenario('explicit re-enable on the same instance re-arms it',function()
    local h,im,_,step,hit=fight();im:set('blue','ON');h.stuck='Health_Min'
    step(0);step(.5);step(1);im:set('blue','OFF');im:set('blue','ON')
    h.stuck=nil;step(1.1)
    local hp,winner=hit(150);assert(hp==100 and winner==nil)
end)
scenario('turning protection off may delay the result until the original floor is restored',function()
    local h,im,_,step,hit=fight();im:set('blue','ON');step(0)
    h.stuck='Health_Min';im:set('blue','OFF');step(.5)
    local hp,winner=hit(150);assert(hp==100 and winner==nil and im:status().pending_restore==1)
    h.stuck=nil;step(2);hp,winner=hit(150)
    assert(hp==0 and winner=='red' and im:status().pending_restore==0 and im:status().failures==1)
end)
scenario('a native phase floor remains after release',function()
    local _,im,_,step,hit=fight(20);im:set('blue','ON');step(0);im:set('blue','OFF');step(1)
    local hp,winner=hit(150);assert(hp==20 and winner==nil)
end)
scenario('a fractional last HP must become killable again after release',function()
    local h,im,a,step,hit=fight()
    h.attrs[a].Health={base=.25,current=.25};im:set('blue','ON');step(0)
    local hp,winner=hit(150);assert(hp==.25 and winner==nil)
    im:set('blue','OFF');step(1);hp,winner=hit(150)
    assert(hp==0 and winner=='red','a quarter-HP floor was mistaken for its original zero')
end)
scenario('a live actor leaving the managed list gives back only its own floor',function()
    local h=attributes();local im=h.new();local a=h.unit('Leaving',400,15)
    h.members={{actor=a,team='red'}};im:set('red','ON');im:tick();assert(h.attrs[a].Health_Min.current==400)
    h.stuck='Health_Min';h.members={};im:tick()
    assert(im:status().pending_restore==1,'failed release on departure lost its recovery record')
    h.now=2;h.stuck=nil;im:tick()
    assert(h.attrs[a].Health_Min.current==15 and im:status().pending_restore==0)
end)
scenario('a changed native phase floor survives protection and release',function()
    local h,im,a,step,hit=fight(10);im:set('blue','ON');step(0)
    h.attrs[a].Health_Min={base=35,current=35};step(3)
    assert(h.attrs[a].Health_Min.current==100)
    im:set('blue','OFF');step(4);local hp,winner=hit(150);assert(hp==35 and winner==nil)
end)
scenario('a sub-millipoint native floor survives a mod reload',function()
    local h=attributes();local a=h.unit('Tiny',.0256,.0004);h.members={{actor=a,team='blue'}}
    local im=h.new();im:set('blue','ON');im:tick()
    h.npcs={a};h.members={};local nextInstance=h.new();nextInstance:tick()
    assert(math.abs(h.attrs[a].Health_Min.base-.0004)<1e-9,'journal rounding changed a native phase floor')
end)
scenario('a fighter that already died is never revived by recovery',function()
    local h,im,a,step,hit=fight();im:set('blue','ON');step(0)
    h.attrs[a].Health_Min.current=0;local hp,winner=hit(150);step(.5);step(8)
    assert(hp==0 and winner=='red' and h.attrs[a].Health.current==0)
end)
scenario('a lethal transition during a floor repair must not be turned into a revive',function()
    local h,im,a,step,_,arena=fight();im:set('blue','ON');step(0)
    h.attrs[a].Health.current=35;h.attrs[a].Health_Min.current=0
    local write=h.stats.writeBase
    function h.stats:writeBase(actor,field,value)
        local result=write(self,actor,field,value)
        if actor==a and field=='Health_Min' then h.attrs[a].Health.current=0 end
        return result
    end
    step(3)
    -- A direct death bypassed the damage floor. Do not run a second simulated hit.
    assert(h.attrs[a].Health.current==0 and arena:status().winner=='red','recovery overwrote a native death or changed the result')
end)
scenario('a confirmed native death wins over stale positive HP',function()
    local h,im,a,step,_,arena=fight();im:set('blue','ON');step(0)
    a.nativeDead=true;h.attrs[a].Health.current=35
    step(1);assert(h.attrs[a].Health.current==35 and arena:status().winner=='red')
end)
assert(failures==0,failures..' match scenarios failed')
