local fixture,stageCount=assert(loadfile('tools/test_arena_controller.lua','t',setmetatable({arg={[2]='fixture'}},{__index=_G})))()

if not arg[1] or arg[1]=='adapter' then
    local file=assert(io.open('Mods/PhantomGladiator/Scripts/main.lua','r'))
    local src=file:read('*a');file:close()
    local a=assert(src:find('    dormant=function(actor)',1,true))
    local b=assert(src:find('    untargetable=function(actor)',a,true))
    local U=dofile('Mods/PhantomGladiator/Scripts/ue_observe.lua')
    local env={UEObserve=U,GetAIComp=function(actor)return actor.Controller and actor.Controller.SGameAIComponent end,
        FNameToString=function(v)return v:ToString()end}
    local opts=assert(load('return {\n'..src:sub(a,b-1)..'}','packaged reserve adapter','t',setmetatable(env,{__index=_G})))()
    local valid=function()return true end
    local unit={IsValid=valid,bHidden=false}
    assert(opts.dormant(unit)==false)
    unit.bHidden=nil;assert(opts.dormant(unit)==nil,'an unreadable bHidden must not make a reserve visible')
    unit.bHidden=true;assert(opts.dormant(unit)==true)
    local ai={IsValid=valid};unit.Controller={IsValid=valid,SGameAIComponent=ai}
    assert(opts.dormant(unit)==nil)
    ai.CurrentStateTag={TagName={ToString=function()return 'None'end}};assert(opts.dormant(unit)==true)
    ai.CurrentStateTag.TagName.ToString=function()return 'AI.State.Combat'end;assert(opts.dormant(unit)==false)
end

if not arg[1] or arg[1]=='reserve' then
    -- Sample a hidden reserve on the very tick both direct fighters fall. An unknown visibility
    -- must leave a live reserve available for a later reveal without voting in this tick.
    for _,revealed in ipairs({false,true})do
        local h=fixture({now=function()return 1 end,dormant=function(a)return a.hidden end})
        assert(h.arena:spawn(nil,'blue',1).ok and h.arena:spawn(nil,'red',1).ok)
        local doll={alive=true,name='reserve',hp=100,hidden=true}
        assert(h.arena:adoptSummon(doll,h.actors[2],'/Catalog/Doll.Doll_C','fixture').ok)
        assert(h.arena:status().reserve_count==1 and h.arena:start().ok)
        doll.hidden=nil
        local attacks=stageCount(h,'attack')
        h.arena:tickReinforcements()
        local sent=stageCount(h,'attack')-attacks
        h.actors[1].hp=0;h.actors[2].hp=0
        local members,s=h.arena:snapshot()
        print('MEASURE reserve status pending: winner='..tostring(s.winner)..' attacks='..sent..' red='..s.red_count..' unknown='..s.red_unreadable)
        assert(sent==0,'a reserve with unreadable visibility must not acquire an attack')
        assert(not s.winner and s.red_count==0 and s.red_unreadable==1 and members[3].reserve,
            'visibility pending prematurely reported winner='..tostring(s.winner))
        doll.hidden=not revealed
        s=h.arena:status()
        assert(s.winner==(revealed and 'red' or 'draw') and s.red_unreadable==0)
        assert(h.arena:stop().ok)
    end
end

if not arg[1] or arg[1]=='adoption' then
    local reads=0
    local f=fixture({maxUnits=0,actorKey=function(a)reads=reads+1;return tostring(a) end})
    assert(f.arena:spawn(nil,'blue',48).ok)
    local children={}
    for i=1,6 do
        children[i]={alive=true,name='pending'..i,hp=100}
        assert(f.arena:adoptSummon(children[i],f.actors[1],'/Catalog/Helper.Helper_C','fixture','pending').ok)
    end
    reads=0
    for _=1,120 do for _,c in ipairs(children)do
        assert(f.arena:adoptSummon(c,f.actors[1],'/Catalog/Helper.Helper_C','fixture','pending').pending)
    end end
    print('MEASURE 120 ticks, 48 fighters and 6 pending helpers: adoption address reads='..reads)
    assert(reads<=120*6*6,'pending allegiance rechecked the full roster')
    assert(#f.arena:members()==48 and f.arena:actorOf(tostring(children[1]))==nil)
    assert(f.arena:adoptSummon(children[1],f.actors[1],'/Catalog/Helper.Helper_C','fixture','opposing').aid)
    assert(f.arena:actorOf(tostring(children[1]))==children[1] and #f.arena:members()==49)
    assert(f.arena:stop().ok)
end
