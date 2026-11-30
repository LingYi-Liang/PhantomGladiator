package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local P=require('companion_profile')
local Manager=require('companion_manager')
local args=arg;arg={[2]='fixture'};local arenaFixture=dofile('tools/test_arena_controller.lua');arg=args
local failures=0
local function test(label,fn)
    local ok,why=pcall(fn)
    print((ok and 'PASS ' or 'FAIL ')..label..(ok and '' or ' '..tostring(why)))
    if not ok then failures=failures+1 end
end
local function setup()
    local h={now=0,actors={},children={},requests={},quarantined={},logs={}}
    local f=arenaFixture({now=function()return h.now end,log=function(s)h.logs[#h.logs+1]=s end})
    h.arena,h.options,h.world=f.arena,f.options,f.world
    f.catalog.registerPath=function(_,p)return {path=p} end
    f.catalog.resolvePath=function(_,p)return f.cls,nil,{path=p} end
    local o=f.options
    o.getWorld=function()return h.world end
    o.inCompanionWorld=function(a,w)return a.world==w end
    o.actorKey=function(a)if a.keyUnreadable then return nil end;return a.key or tostring(a) end
    o.name=function(a)if a.nameUnreadable then error('name unreadable')end;return a.name end
    o.isDestroying=function(a)
        if a.unreadable then a.unreadable=false;return nil end
        return false
    end
    o.spawnClass=function(_,t,w,entry)
        local a={alive=true,name='Mu'..(#h.actors+1),world=w,hp=100,shachi=40,target=nil,path=entry.path}
        h.actors[#h.actors+1]=a;return a
    end
    o.finishSpawn=function()return true end
    o.activate=function()return true end
    o.companionTransfer=function(r)
        return {transform={Translation={X=50,Y=0,Z=0}},hp=r.actor.hp,shachi=r.actor.shachi,target=r.actor.target}
    end
    o.companionRestore=function(_,a,x)a.hp,a.shachi,a.target=x.hp,x.shachi,x.target;return true end
    o.companionCommitReady=function()return true end
    o.companionChildren=function(a)return h.children[a] or {} end
    o.quarantineCompanion=function(a)h.quarantined[a]=true end
    o.destroy=function(a)
        h.requests[a]=(h.requests[a] or 0)+1
        if h.onDestroy then h.onDestroy(a) end
        if not a.delay then a.alive=false end
    end
    function h.spawn(phase)
        assert(f.arena:spawn(phase==2 and P.second or P.first,'companion',1,true,true).ok)
        return h.actors[#h.actors]
    end
    return h
end
for phase=1,2 do
    for _,mode in ipairs({'immediate','old_delayed','old_read_unknown','new_read_unknown','new_key_unknown','destroy_throws_after_request'})do
        test(('phase %d -> %d, %s'):format(phase,3-phase,mode),function()
            local h=setup();local old=h.spawn(phase)
            local child={alive=true,name='stand',world=h.world};h.children[old]={child}
            local record=h.arena:members()[1];old.hp=47;old.shachi=18;old.target={}
            h.onDestroy=function(a)
                if a~=old then return end
                if mode=='old_delayed' or mode=='old_read_unknown' then old.delay=true end
                if mode=='old_read_unknown' then old.unreadable=true end
                if mode=='new_read_unknown' then h.actors[2].unreadable=true end
                if mode=='new_key_unknown' then h.actors[2].keyUnreadable=true end
                if mode=='destroy_throws_after_request' then old.delay=true;error('native retirement already queued') end
            end
            local result=h.arena:replaceCompanion(record,3-phase,phase==1 and 'combat' or 'quiet',{})
            local new=h.actors[2];local before=h.arena:members()
            if old.delay then old.alive=false end
            new.keyUnreadable=false;h.now=1;h.arena:recoverCompanionCleanup()
            local after=h.arena:members()
            print(('  roster=%d -> %d, newAlive=%s, newDestroy=%d'):format(#before,#after,tostring(new.alive),h.requests[new] or 0))
            assert(result.ok and #before==1 and before[1].actor==new and #after==1 and after[1].actor==new)
            assert(new.alive and not h.requests[new] and not h.quarantined[new] and not child.alive)
            assert(#h.actors==2 and new.hp==47 and new.shachi==18 and new.target==old.target)
            assert(after[1].dual and #h.arena:companionSquad()==1 and h.arena:companionSquad()[1].dual)
        end)
    end
end
test('two companions switch independently while one outgoing actor is late',function()
    local h=setup();local old=h.spawn(1);local peer=h.spawn(1)
    local rows=h.arena:members();old.delay=true
    assert(h.arena:replaceCompanion(rows[1],2,'combat',{}).ok)
    local first=h.actors[3];assert(h.quarantined[old] and not h.quarantined[first])
    assert(h.arena:replaceCompanion(rows[2],2,'combat',{}).ok,'one late retirement blocked an independent companion')
    local second=h.actors[4];assert(first.alive and second.alive and not peer.alive)
    local again=h.arena:replaceCompanion(h.arena:members()[1],1,'manual',{})
    assert(not again.ok and #h.actors==4,'do not start an extra replacement while this companion still has outgoing actors')
    local tries=h.requests[old];for _=1,60 do h.arena:recoverCompanionCleanup()end
    assert(h.requests[old]==tries,'cleanup of a stubborn actor must back off')
    h.now=3;old.delay=false;assert(h.arena:recoverCompanionCleanup());assert(not old.alive)
    assert(h.arena:clearCompanions().ok and #h.arena:members()==0 and not first.alive and not second.alive)
end)
test('handoff is visible to callbacks before the old actor can disappear',function()
    local h=setup();local old=h.spawn(1);local current=h.arena:members()[1];local observed
    h.onDestroy=function(a)
        if a==old then
            local rows=h.arena:members();observed=#rows==1 and rows[1].actor==h.actors[2]
            h.arena:recoverCompanionCleanup()
        end
    end
    assert(h.arena:replaceCompanion(current,2,'combat',{}).ok)
    assert(observed and h.requests[old]==1 and not h.requests[h.actors[2]])
end)
test('automatic low-health and out-of-combat switches retain the same manager record',function()
    local h=setup();local old=h.spawn(1);old.hp=42;old.combat=true
    local manager=Manager.new({path='R',read=function()end,write=function()return true end,now=function()return h.now end,
        identity=function(a)if a.alive then return tostring(a),a.name end end,session=function()return 'world',true end,
        sample=function(r)local a=r.actor;return {hp=a.hp,max=100,safe=true,known=true,canSwitch=true,combat=a.combat==true} end,
        swap=function(...)return h.arena:replaceCompanion(...)end,release=function()return true end})
    old.delay=true;manager:tick(h.arena:members());local queen=h.actors[2]
    local r=queen and manager:lookup(queen);assert(r and r.phase==2 and not manager:lookup(old))
    local id=r.id;local rev=r.rev;r.p.distance=12
    old.alive=false;h.now=1;h.arena:recoverCompanionCleanup()
    queen.combat=false
    for i=1,16 do h.now=i;manager:tick(h.arena:members())end
    local one=h.arena:members();local same=manager:lookup(one[1].actor)
    assert(#h.actors==3 and #one==1 and same==r and same.id==id and same.phase==1 and same.rev==rev+1)
    assert(one[1].actor.hp==42 and same.p.distance==12)
end)
test('a manual retry during old-form cleanup leaves the verified new actor available for recall',function()
    local h=setup();local old=h.spawn(1);old.delay=true;local recalled
    local manager=Manager.new({path='R',read=function()end,write=function()return true end,now=function()return h.now end,
        identity=function(a)if a.alive then return tostring(a),a.name end end,session=function()return 'world',true end,
        sample=function(r)return {hp=r.actor.hp,max=100,combat=false,safe=true,known=true,canSwitch=true}end,
        swap=function(...)return h.arena:replaceCompanion(...)end,recall=function(a)recalled=a;return {ok=true}end})
    manager:tick(h.arena:members());local r=manager:lookup(old);r.p.policy='manual'
    local function cmd(verb)return manager:command(r.id..'|'..r.rev..'|'..verb..'|')end
    assert(cmd('switch').ok);local queen=r.actor
    for _=1,5 do assert(not cmd('switch').ok) end
    assert(cmd('recall').ok and recalled==queen and #h.actors==2 and not r.blocked and not r.failures)
    old.alive=false;h.now=5;assert(h.arena:recoverCompanionCleanup())
    assert(cmd('switch').ok and r.phase==1 and #h.actors==3)
end)
test('a transient unreadable old name retains cleanup ownership; a reused identity is left alone',function()
    for _,reused in ipairs({false,true})do
        local h=setup();local old=h.spawn(1);old.delay=true
        local new=assert(h.arena:replaceCompanion(h.arena:members()[1],2,'combat',{}).actor)
        local attempts=h.requests[old]
        old.nameUnreadable=true;h.now=3;assert(not h.arena:recoverCompanionCleanup() and h.requests[old]==attempts)
        old.nameUnreadable=false;old.delay=false;if reused then old.name='OtherNPC' end
        h.now=6;assert(h.arena:recoverCompanionCleanup())
        assert(old.alive==reused and h.requests[old]==attempts+(reused and 0 or 1) and not h.requests[new])
    end
end)
test('dismissal during retirement clears both generations without summoning again',function()
    local h=setup();local old=h.spawn(2);old.delay=true
    local new=assert(h.arena:replaceCompanion(h.arena:members()[1],1,'quiet',{}).actor)
    assert(not h.arena:clearCompanions().ok and not new.alive)
    old.delay=false;h.now=4;assert(h.arena:recoverCompanionCleanup())
    for _=1,5 do assert(h.arena:recoverCompanionCleanup()) end
    assert(not old.alive and #h.arena:members()==0 and #h.actors==2)
end)
test('a delayed outgoing queen retires a late native helper without touching either active companion',function()
    local h=setup();local old=h.spawn(2);old.delay=true;local peer=h.spawn(1)
    local new=assert(h.arena:replaceCompanion(h.arena:members()[1],1,'quiet',{}).actor)
    local late={alive=true,name='late old stand',world=h.world}
    h.children[old]={late,new,peer};h.now=3;old.delay=false
    assert(h.arena:recoverCompanionCleanup() and not old.alive and not late.alive,'a late old helper escaped its retirement')
    assert(new.alive and peer.alive and not h.requests[new] and not h.requests[peer])
end)
test('cleanup cannot touch a different world or a different companion supplied as a helper',function()
    local h=setup();local old=h.spawn(2);local other=h.spawn(1)
    h.children[old]={other}
    assert(not h.arena:replaceCompanion(h.arena:members()[1],1,'quiet',{}).ok)
    assert(old.alive and other.alive and not h.actors[3].alive and not h.requests[other])
    h.children[old]={};old.delay=true
    local new=assert(h.arena:replaceCompanion(h.arena:members()[1],1,'quiet',{}).actor)
    local tries=h.requests[old];h.world={alive=true,name='another world'};h.now=6
    assert(h.arena:recoverCompanionCleanup() and h.requests[old]==tries and new.alive and other.alive)
end)
test('late roster notification is retried without changing the committed form',function()
    local h=setup();local old=h.spawn(1);local callback=h.options.onUnitsChanged;local first=true
    h.options.onUnitsChanged=function(rows)
        if first then first=false;error('notification unavailable')end
        callback(rows)
    end
    local new=assert(h.arena:replaceCompanion(h.arena:members()[1],2,'manual',{}).actor)
    assert(h.arena:recoverCompanionCleanup() and h.arena:members()[1].actor==new and not h.requests[new] and not old.alive)
end)
test('precommit uncertainty or a dead incoming form leaves the old, living companion in charge',function()
    for _,fault in ipairs({'name','dead'})do
        local h=setup();local old=h.spawn(1)
        h.options.companionCommitReady=function(_,new)
            if fault=='name' then new.nameUnreadable=true else new.hp=0 end
            return true
        end
        assert(not h.arena:replaceCompanion(h.arena:members()[1],2,'combat',{}).ok)
        local staged=h.actors[2];staged.nameUnreadable=false;h.now=3;assert(h.arena:recoverCompanionCleanup())
        assert(#h.arena:members()==1 and h.arena:members()[1].actor==old and not h.requests[old] and not staged.alive)
    end
end)
test('an unreadable spawn result cannot acquire another live companion as the staged form',function()
    local h=setup();local old=h.spawn(1);local peer=h.spawn(2)
    local record=h.arena:members()[1]
    local original=h.options.actorKey;local miss=false
    h.options.actorKey=function(a)
        if a==peer and miss then miss=false;return nil end
        return original(a)
    end
    h.options.spawnClass=function()miss=true;return peer end
    assert(not h.arena:replaceCompanion(record,2,'combat',{}).ok)
    local rows=h.arena:members()
    assert(#rows==2 and rows[1].actor==old and rows[2].actor==peer and not next(h.requests))
end)
test('an unreadable wrapper is retained until it can be distinguished from a real removal',function()
    local h=setup();local old=h.spawn(1)
    local new=assert(h.arena:replaceCompanion(h.arena:members()[1],2,'combat',{}).actor)
    local state=require('engine_object_state').new({find=function()return nil end})
    local original=h.options.valid
    h.options.valid=function(a)if a==new then return state:tracked(a) end;return original(a)end
    function new:IsValid()error('unavailable')end
    assert(#h.arena:members()==1 and h.arena:members()[1].actor==new)
    function new:IsValid()return self.alive end
    assert(h.arena:ownsDirectCompanion(new));new.alive=false;assert(#h.arena:members()==0 and #h.actors==2)
end)
test('single-form summons and genuinely removed replacements never create extra instances',function()
    local h=setup()
    assert(h.arena:spawn(P.first,'companion',1,true,false).ok)
    assert(not h.arena:replaceCompanion(h.arena:members()[1],2,'manual',{}).ok and #h.actors==1)
    h.spawn(1);local new=assert(h.arena:replaceCompanion(h.arena:members()[2],2,'combat',{}).actor)
    new.alive=false;h.now=5;h.arena:recoverCompanionCleanup()
    assert(#h.arena:members()==1 and h.arena:members()[1].actor==h.actors[1] and #h.actors==3)
end)
assert(failures==0,failures..' companion handoff scenarios failed')
