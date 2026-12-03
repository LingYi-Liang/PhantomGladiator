package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local Match=require('stat_match')
local Fields={'Attack','ShachiAttack','Resistance_Physical','Health_Max','Shachi_Max'}
local function harness()
    local h={files={},writes={},snapshots=0,logs={}}
    local fs={open=function(name,mode)
        if mode=='w' and h.failSave then return nil end
        if mode=='r' and not h.files[name] then return nil end
        local text=h.files[name] or ''
        return {read=function()return text end,write=function(_,s)text=s;return true end,
            close=function()if mode=='w' then h.files[name]=text end;return true end}
    end}
    function h:actor(hp,shachi,attack)
        local actor={values={},mods={}}
        -- Level-1 values as a level-10ish unit would have them: what the game works out damage from.
        for field,value in pairs({Health=hp,Health_Max=hp,Shachi=shachi,Shachi_Max=shachi,Attack=attack,ShachiAttack=15,Resistance_Physical=0.2,
                Health_Max_Lv1=hp/10,Shachi_Max_Lv1=shachi/5,Attack_Lv1=attack/2,ShachiAttack_Lv1=10,Infliction_Max_Lv1=80})do
            actor.values[field]={base=value,current=value}
        end
        return actor
    end
    local adapter={}
    function adapter:read(actor,field)
        local v=actor.values[field]
        return v and {base=v.base,current=v.current} or nil,'missing '..field
    end
    function adapter:snapshot(actor)
        h.snapshots=h.snapshots+1
        local result={}
        for field,v in pairs(actor.values)do result[field]={base=v.base,current=v.current}end
        return result
    end
    function adapter:writeBase(actor,field,value)
        h.writes[#h.writes+1]={actor=actor,field=field,value=value}
        local mod=actor.mods[field] or {}
        if field=='Health' then value=math.min(value,actor.values.Health_Max.current)end
        if field=='Shachi' then value=math.min(value,actor.values.Shachi_Max.current)end
        actor.values[field]={base=value,current=mod.fixed or value*(mod.mul or 1)+(mod.add or 0)}
        if field=='Health_Max' and actor.values.Health.current>value then actor.values.Health.current=value;actor.values.Health.base=value end
        if field=='Shachi_Max' and actor.values.Shachi.current>value then actor.values.Shachi.current=value;actor.values.Shachi.base=value end
        return true
    end
    function adapter:nativeValue(actor,field)
        if h.failNative then return nil end
        return actor.values[field].current
    end
    h.options={path='memory',io=fs,adapter=adapter,fields=Fields,log=function(s)h.logs[#h.logs+1]=s end}
    h.match=Match.new(h.options);return h
end
local count=0
local function test(name,fn)fn();count=count+1;print('PASS '..name)end
test('the first fighter in a new arena supplies the baseline even when companions remain',function()
    local h=harness();local old=h:actor(120,60,20);local friend=h:actor(700,80,55)
    assert(h.match:toggle().ok)
    h.match:roster({{actor=friend,team='companion'},{actor=old,team='blue'}})
    assert(h.match:onSpawn(old,'Old').baseline)
    h.match:roster({{actor=friend,team='companion'}})
    local new=h:actor(900,200,80)
    h.match:roster({{actor=friend,team='companion'},{actor=new,team='red'}})
    local result=h.match:onSpawn(new,'New')
    print('MEASURE rematch with companion: baseline='..h.match:status().baseline_unit..' hp='..new.values.Health_Max.current)
    assert(result.baseline and new.values.Health_Max.current==900 and friend.values.Health_Max.current==700)
end)
test('rejected custom Attack cannot leave an implicit level-one damage override',function()
    for _,route in ipairs({'arena','companion','summon','captured'})do
        local h=harness();local actor=h:actor(1000,80,60)
        local m=route=='companion' and Match.new({path='memory',io=h.options.io,adapter=h.options.adapter,
            customOnly=true,settings='friend.tsv',request='friend-request.tsv'}) or h.match
        h.files[route=='companion' and 'memory/friend-request.tsv' or 'memory/stat-custom-request.tsv']='StatCustomV1\tR1\nAttack\t120\n'
        assert(m:setMode('CUSTOM','R1').ok);actor.mods.Attack={fixed=60}
        local result
        if route=='summon' then result=m:onSummon(actor,'Child')
        elseif route=='captured' then result=m:applyCaptured(actor,'Next form',m:captureCustom())
        else result=m:onSpawn(actor,route) end
        print('MEASURE refused Attack '..route..': ok='..tostring(result.ok)..' native Attack='..actor.values.Attack.current..' Attack_Lv1='..actor.values.Attack_Lv1.current)
        assert(not result.ok and result.rollback_verified and actor.values.Attack_Lv1.current==30)
    end
end)
test('a rejected health floor restores the current health it raised, and independent fields still apply',function()
    local h=harness();local a=h:actor(1000,80,60);a.values.Health={base=125,current=125};a.values.Health_Min={base=0,current=0}
    local adapter=h.options.adapter;local write,native=adapter.writeBase,adapter.nativeValue
    function adapter:writeBase(actor,field,value)
        local ok=write(self,actor,field,value)
        if field=='Health_Min' and value>actor.values.Health.current then actor.values.Health={base=value,current=value} end
        return ok
    end
    function adapter:nativeValue(actor,field)if field=='Health_Min' then return nil end;return native(self,actor,field)end
    h.files['memory/stat-custom-request.tsv']='StatCustomV1\tR1\nAttack\t55\nHealth_Min\t400\n';assert(h.match:setMode('CUSTOM','R1').ok)
    local r=h.match:onSpawn(a,'Test');print('MEASURE rejected floor: current HP='..a.values.Health.current..' floor='..a.values.Health_Min.current)
    assert(r.ok and #r.rejected==1 and a.values.Health_Min.current==0 and a.values.Health.current==125 and a.values.Attack.current==55)
end)
test('explicit level-one and current overrides survive rejection of a different requested field',function()
    local h=harness();local actor=h:actor(500,80,60)
    actor.mods.Attack={fixed=60}
    local native=h.options.adapter.nativeValue
    function h.options.adapter:nativeValue(unit,field)
        if field=='Health_Max' then return nil end
        return native(self,unit,field)
    end
    h.files['memory/stat-custom-request.tsv']='StatCustomV1\tR1\nAttack\t99\nAttack_Lv1\t18\nHealth_Max\t250\nHealth\t125\n'
    assert(h.match:setMode('CUSTOM','R1').ok)
    local r=h.match:onSpawn(actor,'Mixed');assert(r.ok and #r.rejected==2)
    assert(actor.values.Health_Max.current==500 and actor.values.Health_Max_Lv1.current==50 and actor.values.Health.current==125)
    assert(actor.values.Attack.current==60 and actor.values.Attack_Lv1.current==18)
end)
test('a failed automatic level-one write retracts its parent, leaving unrelated custom values intact',function()
    local h=harness();local actor=h:actor(500,80,60)
    actor.mods.Attack_Lv1={fixed=30}
    h.files['memory/stat-custom-request.tsv']='StatCustomV1\tR1\nAttack\t99\nResistance_Physical\t0.5\n'
    assert(h.match:setMode('CUSTOM','R1').ok)
    local r=h.match:onSpawn(actor,'Mixed');assert(r.ok and #r.rejected==1 and r.rejected[1]=='Attack')
    assert(actor.values.Attack.current==60 and actor.values.Attack_Lv1.current==30 and actor.values.Resistance_Physical.current==.5)
end)
test('a bound with no readable original current cannot leak a clamp into the rest of the fight',function()
    local h=harness();local a=h:actor(500,80,60);a.values.Health={base=200,current=200}
    local read=h.options.adapter.read
    local misses=0
    function h.options.adapter:read(actor,field)
        if field=='Health' and misses==0 then misses=1;return nil,'not ready' end
        return read(self,actor,field)
    end
    h.files['memory/stat-custom-request.tsv']='StatCustomV1\tR1\nHealth_Max\t150\n'
    assert(h.match:setMode('CUSTOM','R1').ok)
    local r=h.match:onSpawn(a,'Unready');assert(not r.ok and r.rollback_verified and not next(h.writes))
    assert(a.values.Health.current==200 and a.values.Health_Max.current==500)
end)
test('default off, persisted switch, immutable first-spawn snapshot and full new resources',function()
    local h=harness();local a=h:actor(100,80,20);local b=h:actor(300,200,60)
    assert(h.match:onSpawn(a,'A').ok and h.snapshots==0 and #h.writes==0)
    assert(h.match:toggle().ok and h.match:onSpawn(a,'A').baseline)
    a.values.Health.current=30;a.values.Attack.current=100
    assert(h.match:onSpawn(b,'B').applied)
    assert(b.values.Health.current==100 and b.values.Shachi.current==80 and b.values.Attack.current==20)
    assert(a.values.Health.current==30 and a.values.Attack.current==100,'matching cannot mutate the baseline actor')
    local writes=#h.writes;b.values.Health.current=75
    h.match:roster({a,b});assert(#h.writes==writes and b.values.Health.current==75,'no periodic healing')
    local reloaded=Match.new(h.options);assert(reloaded:status().enabled and reloaded:status().baseline_unit=='','only switch persists')
end)
test('active multipliers are compensated without permanent override effects',function()
    local h=harness();h.match:toggle();h.match:onSpawn(h:actor(100,80,20),'A')
    local b=h:actor(100,80,10);b.mods.Attack={mul=2,add=5};b.values.Attack.current=25
    assert(h.match:onSpawn(b,'B').applied and math.abs(b.values.Attack.base-7.5)<0.0001 and b.values.Attack.current==20)
end)
test('unchanged base with a scaled current value uses a bounded calibration',function()
    local h=harness();h.match:toggle();h.match:onSpawn(h:actor(100,80,70),'A')
    local b=h:actor(100,80,70);b.mods.Attack={mul=1.2};b.values.Attack.current=84
    assert(h.match:onSpawn(b,'B').applied and math.abs(b.values.Attack.current-70)<0.001)
    local writes=0;for _,item in ipairs(h.writes)do if item.field=='Attack' then writes=writes+1 end end
    assert(writes<=3)
end)
test('clear resets the baseline; partial cleanup and switch-off do not rewrite actors',function()
    local h=harness();h.match:toggle();local a=h:actor(100,80,20);h.match:onSpawn(a,'A')
    h.match:roster({a});assert(h.match:status().baseline_unit=='A')
    h.match:roster({});assert(h.match:status().baseline_unit=='')
    local b=h:actor(200,150,45);assert(h.match:onSpawn(b,'B').baseline)
    h.match:toggle();local writes=#h.writes
    local c=h:actor(300,90,60);assert(h.match:onSpawn(c,'C').ok and #h.writes==writes and c.values.Health.current==300)
end)
test('unreachable native override fails and restores the original base',function()
    local h=harness();h.match:toggle();h.match:onSpawn(h:actor(100,80,20),'A')
    local b=h:actor(300,200,60);b.mods.Attack={fixed=90};b.values.Attack.current=90
    local result=h.match:onSpawn(b,'B')
    assert(not result.ok and result.rollback_verified and b.values.Attack.base==60 and b.values.Attack.current==90)
    assert(h.match:status().matched==0)
end)
test('failed independent readback restores maxima before restoring clamped resources',function()
    local h=harness();h.match:toggle();h.match:onSpawn(h:actor(100,80,20),'A')
    local b=h:actor(300,200,60);h.failNative=true
    local result=h.match:onSpawn(b,'B')
    assert(not result.ok and result.rollback_verified,'all modified values must roll back')
    assert(b.values.Health.current==300 and b.values.Shachi.current==200)
end)
test('failed settings readback cannot enable matching',function()
    local h=harness();h.failSave=true
    assert(not h.match:toggle().ok and not h.match:status().enabled)
end)
test('custom values come from the request of the named revision, are validated and persist',function()
    local h=harness()
    h.files['memory/stat-custom-request.tsv']='StatCustomV1\tR1\nHealth_Max\t50000\nAttack\t120\n'
    assert(not h.match:setMode('CUSTOM','R0').ok and h.match:status().mode=='game','another revision is refused')
    local r=h.match:setMode('CUSTOM','R1')
    assert(r.ok and r.message:find('血量上限=50000、攻击=120',1,true),r.message)
    local s=h.match:status()
    assert(s.mode=='custom' and s.enabled and s.custom_count==2 and s.custom.Health_Max==50000)
    assert(h.files['memory/stat-match-settings.tsv']=='StatMatchV2\tcustom\nHealth_Max\t50000\nAttack\t120\n',h.files['memory/stat-match-settings.tsv'])
    local reloaded=Match.new(h.options)
    assert(reloaded:status().mode=='custom' and reloaded:status().custom.Attack==120,'mode and values persist')
    for _,bad in ipairs({'Bogus\t5\n','Health_Max\t0\n','Attack\tabc\n','ShachiAttack\t-1\n',''})do
        h.files['memory/stat-custom-request.tsv']='StatCustomV1\tR2\n'..bad
        assert(not h.match:setMode('CUSTOM','R2').ok and h.match:status().custom.Health_Max==50000,'refused: '..bad)
    end
    assert(not h.match:setMode('ALL','').ok)
    -- Back to the game's numbers keeps the custom values for next time; the old switch goes to the first unit.
    assert(h.match:setMode('GAME','').ok and h.match:status().mode=='game' and h.match:status().custom_count==2)
    assert(h.match:toggle().ok and h.match:status().mode=='match')
    assert(h.match:toggle().ok and h.match:status().mode=='game')
end)
test('custom mode writes only the filled fields, with full bars for new maxima, field by field',function()
    local h=harness()
    h.files['memory/stat-custom-request.tsv']='StatCustomV1\tR1\nHealth_Max\t5000\nAttack\t33\n'
    assert(h.match:setMode('CUSTOM','R1').ok)
    local a=h:actor(100,80,20)
    local result=h.match:onSpawn(a,'A')
    assert(result.ok and result.applied and h.match:status().customized==1,result.message)
    assert(a.values.Health_Max.current==5000 and a.values.Health.current==5000 and a.values.Attack.current==33)
    assert(a.values.Shachi_Max.current==80 and a.values.ShachiAttack.current==15 and a.values.Resistance_Physical.current==0.2,'unfilled fields keep the unit value')
    -- A field the game holds (a fixed override) is rolled back and named; the others stay.
    local b=h:actor(300,200,60);b.mods.Attack={fixed=90};b.values.Attack.current=90
    local partial=h.match:onSpawn(b,'B')
    assert(partial.ok and partial.applied and partial.rejected[1]=='Attack' and #partial.rejected==1,partial.message)
    assert(b.values.Health_Max.current==5000 and b.values.Health.current==5000 and b.values.Attack.base==60 and b.values.Attack.current==90)
    assert(partial.message:find('1 项游戏没接受',1,true) and h.match:status().rejected[1]=='Attack')
    -- Nothing read back: every field is rolled back, maxima before their current values.
    h.failNative=true
    local c=h:actor(1000,500,70);local failed=h.match:onSpawn(c,'C')
    assert(not failed.ok and failed.rollback_verified and failed.message:find('自定义数值失败',1,true),failed.message)
    assert(c.values.Health_Max.current==1000 and c.values.Health.current==1000 and c.values.Attack.current==70)
    h.failNative=false
    -- Companions are excluded by main.lua; a later unit gets the same values.
    local d=h:actor(1000,500,70);assert(h.match:onSpawn(d,'D').applied and d.values.Health.current==5000)
end)
test('custom fields beyond the matched ones: maxima first, an explicit current kept, unreadable ones named',function()
    local h=harness()
    h.files['memory/stat-custom-request.tsv']='StatCustomV1\tR1\nHealth\t100\nShield\t50\nHealth_Max\t5000\n'
    assert(h.match:setMode('CUSTOM','R1').ok and h.match:status().custom_count==3 and h.match:status().custom_fields==227)
    local a=h:actor(300,80,20);local r=h.match:onSpawn(a,'A')
    assert(r.ok and a.values.Health_Max.current==5000 and a.values.Health.current==100,'the maximum is written before the current value')
    assert(#r.rejected==1 and r.rejected[1]=='Shield','an attribute this unit cannot read is named, not fatal')
    local wrote={};for _,w in ipairs(h.writes)do wrote[#wrote+1]=w.field end
    assert(table.concat(wrote,',')=='Health_Max_Lv1,Health_Max,Health',table.concat(wrote,','))
end)
test('custom HP and attack move their level-1 values by the same ratio; an explicit level-1 value wins',function()
    local h=harness()
    h.files['memory/stat-custom-request.tsv']='StatCustomV1\tR1\nHealth_Max\t5000\nAttack\t33\n'
    assert(h.match:setMode('CUSTOM','R1').ok)
    local a=h:actor(100,80,20);local r=h.match:onSpawn(a,'A')
    assert(r.ok and a.values.Health_Max_Lv1.current==500 and math.abs(a.values.Attack_Lv1.current-16.5)<1e-9,r.message)
    assert(a.values.Shachi_Max_Lv1.current==16 and a.values.ShachiAttack_Lv1.current==10,'untouched values keep their level-1 values')
    local linked;for _,s in ipairs(h.logs)do if s:find('联动1级值',1,true) then linked=s end end
    assert(linked and linked:find('Health_Max_Lv1 10→500',1,true),linked)
    h.files['memory/stat-custom-request.tsv']='StatCustomV1\tR2\nHealth_Max\t5000\nHealth_Max_Lv1\t7\n'
    assert(h.match:setMode('CUSTOM','R2').ok)
    local b=h:actor(100,80,20);assert(h.match:onSpawn(b,'B').ok and b.values.Health_Max_Lv1.current==7 and b.values.Health_Max.current==5000)
end)
test('equal stats copies the level-1 values, so matched units take and deal the same hits',function()
    local h=harness();h.match:toggle()
    local a=h:actor(100,80,20);assert(h.match:onSpawn(a,'A').baseline)
    local b=h:actor(300,200,60);assert(h.match:onSpawn(b,'B').applied)
    for _,field in ipairs({'Health_Max_Lv1','Shachi_Max_Lv1','Attack_Lv1','ShachiAttack_Lv1','Infliction_Max_Lv1'})do
        assert(b.values[field].current==a.values[field].current,field)
    end
end)
test('a second set keeps its own files, takes no matching and leaves the first alone',function()
    local h=harness()
    local logs={}
    local options={path='memory',io=h.options.io,adapter=h.options.adapter,fields=Fields,tag='[CompanionStats]',customOnly=true,
        settings='companion-stats-settings.tsv',request='companion-stats-request.tsv',log=function(s)logs[#logs+1]=s end}
    local companions=Match.new(options)
    assert(companions:status().mode=='game')
    -- Each reads its own request: the same revision in the other file does not count.
    h.files['memory/stat-custom-request.tsv']='StatCustomV1\tR1\nAttack\t999\n'
    assert(not companions:setMode('CUSTOM','R1').ok and companions:status().mode=='game')
    h.files['memory/companion-stats-request.tsv']='StatCustomV1\tR2\nAttack\t40\nShachiAttack\t5\n'
    assert(not h.match:setMode('CUSTOM','R2').ok and h.match:status().mode=='game')
    assert(companions:setMode('CUSTOM','R2').ok and companions:status().custom_count==2)
    assert(h.files['memory/companion-stats-settings.tsv']=='StatMatchV2\tcustom\nAttack\t40\nShachiAttack\t5\n')
    assert(h.files['memory/stat-match-settings.tsv']==nil,'the arena settings were not written')
    assert(h.match:setMode('CUSTOM','R1').ok and h.match:status().custom.Attack==999 and companions:status().custom.Attack==40)
    -- Their units get their numbers, with the level-1 value moved by the same ratio so damage follows; the log says whose.
    local unit=h:actor(100,80,20)
    local result=companions:onSpawn(unit,'C')
    assert(result.ok and result.applied and unit.values.Attack.current==40 and unit.values.ShachiAttack.current==5)
    assert(unit.values.Attack_Lv1.current==20 and unit.values.Health_Max.current==100,'attack doubled, empty fields kept')
    assert(companions:status().customized==1 and h.match:status().customized==0)
    assert(table.concat(logs,'\n'):find('[CompanionStats] 自定义应用并读回 unit=C',1,true),table.concat(logs,'\n'))
    assert(not table.concat(logs,'\n'):find('[StatMatch]',1,true))
    -- No first-unit matching here, from a command or from a stray file.
    local refused=companions:setMode('MATCH','')
    assert(not refused.ok and refused.message:find('GAME 或 CUSTOM',1,true) and companions:status().mode=='custom')
    h.files['memory/companion-stats-settings.tsv']='StatMatchV2\tmatch\n'
    assert(Match.new(options):status().mode=='game')
    assert(companions:setMode('GAME','').ok and companions:status().custom_count==2,'the values are kept for next time')
    -- Back to the game's numbers: nothing written.
    local writes=#h.writes
    assert(companions:onSpawn(h:actor(100,80,20),'D').ok and #h.writes==writes)
end)
test('what a unit brings in takes custom values only, and stays out of the counts the app shows',function()
    local h=harness()
    -- The game's numbers and matching leave them alone; no baseline comes from them.
    local pet=h:actor(100,80,20)
    assert(h.match:onSummon(pet,'Pet').ok and #h.writes==0)
    assert(h.match:toggle().ok and h.match:onSummon(pet,'Pet').ok and #h.writes==0 and h.match:status().baseline_unit=='')
    assert(h.match:toggle().ok)
    h.files['memory/stat-custom-request.tsv']='StatCustomV1\tR1\nAttack\t40\nHealth_Max\t500\nResistance_Physical\t0.5\n'
    assert(h.match:setMode('CUSTOM','R1').ok)
    local before=h.match:status().message
    local result=h.match:onSummon(pet,'Pet')
    assert(result.ok and result.applied and pet.values.Attack.current==40 and pet.values.Health_Max.current==500)
    assert(pet.values.Attack_Lv1.current==20,'the level-1 value moves by the same ratio, so its hits change too')
    assert(pet.values.Health.current==500,'a new maximum comes with a full bar')
    local s=h.match:status()
    assert(s.customized==0 and s.failures==0 and s.message==before,'the card keeps talking about the units the player summoned')
    assert(table.concat(h.logs,'\n'):find('[StatMatch] 召唤物或随行单位 自定义应用并读回 unit=Pet verified=',1,true),table.concat(h.logs,'\n'))
    -- A field the game refuses on it is named in the log, not in the card; the unit keeps its own value for that field.
    local odd=h:actor(100,80,20);odd.values.Resistance_Physical=nil
    local partly=h.match:onSummon(odd,'Odd')
    assert(partly.ok and odd.values.Attack.current==40 and #h.match:status().rejected==0)
    assert(table.concat(h.logs,'\n'):find('自定义未生效 Resistance_Physical',1,true))
    -- Nothing it can take: reported to the caller, no failure on the card.
    local empty={values={},mods={}}
    local none=h.match:onSummon(empty,'Empty')
    assert(not none.ok and h.match:status().failures==0)
    -- A unit that keeps summoning does not fill the log; the counter starts over with new settings.
    local lines=#h.logs
    for i=1,60 do h.match:onSummon(h:actor(100,80,20),'Many'..i) end
    assert(#h.logs-lines<=30,'log lines '..(#h.logs-lines))
    assert(table.concat(h.logs,'\n'):find('之后的不再逐条记录',1,true))
    assert(h.match:setMode('CUSTOM','R1').ok and h.match.summons==0)
end)
test('the v1 switch file still reads as matching',function()
    local h=harness();h.files['memory/stat-match-settings.tsv']='StatMatchV1\t1\n'
    assert(Match.new(h.options):status().mode=='match')
end)
test('partial custom success never hides an unverified field rollback',function()
    for _,summon in ipairs({false,true})do
        local h=harness();local actor=h:actor(100,80,20)
        h.files['memory/stat-custom-request.tsv']='StatCustomV1\tR1\nAttack\t33\nShachiAttack\t40\n'
        assert(h.match:setMode('CUSTOM','R1').ok)
        local adapter=h.options.adapter
        local write,native=adapter.writeBase,adapter.nativeValue
        function adapter:writeBase(unit,field,value)
            if field=='Attack' and value==20 then return false,'restore refused' end
            return write(self,unit,field,value)
        end
        function adapter:nativeValue(unit,field)
            if field=='Attack' then return nil end
            return native(self,unit,field)
        end
        local result=summon and h.match:onSummon(actor,'Pet') or h.match:onSpawn(actor,'Direct')
        assert(actor.values.ShachiAttack.current==40 and actor.values.Attack.base==33,'fixture must keep one verified field and one failed restore')
        assert(not result.ok and result.rollback_verified==false,'a failed custom rollback must not report successful activation')
        assert(h.match:status().customized==0,'an unsafe partial customization is not a completed unit')
    end
end)
test('all refused summon values report a verified rollback to activation callers',function()
    local h=harness();local actor=h:actor(100,80,20)
    h.files['memory/stat-custom-request.tsv']='StatCustomV1\tR1\nAttack\t33\n'
    assert(h.match:setMode('CUSTOM','R1').ok)
    h.failNative=true
    local result=h.match:onSummon(actor,'Pet')
    assert(not result.ok and result.rollback_verified==true,'safe all-refused summons must distinguish restored values from an unsafe rollback')
    assert(actor.values.Attack.base==20 and result.message)
end)
print('stat_match: PASS ('..count..' lifecycle, calibration and rollback regressions)')
