package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local Params=require('ai_params')
local address=0
local function object(name,fields)
    address=address+1;local a=address
    local o=fields or {}
    o.alive=true
    o.IsValid=function(self)return self.alive end
    o.GetAddress=function()return a end
    o.GetFullName=function()return name..' /Fixture.'..a end
    local class={GetFName=function()return {ToString=function()return name end}end,IsValid=function()return true end}
    o.GetClass=function()return class end
    return o
end
FName=function(text)return {name=text,ToString=function()return text end} end
local function map(store,broken)
    return {
        Add=function(_,key,value)if broken then error('no map write') end;store[key.name]=value end,
        Contains=function(_,key)return store[key.name]~=nil end,
        Find=function(_,key)
            local value=store[key.name]
            if value==nil then error('missing map entry') end
            return value
        end,
        Remove=function(_,key)store[key.name]=nil end,
    }
end
local function harness(opts)
    opts=opts or {}
    local h={t=0,logs={},members={},files={},hooks={},now=0}
    local real={open=io.open}
    io.open=function(path,mode)
        if mode=='r' then
            if not h.files[path] then return nil end
            local text=h.files[path]
            return {read=function()return text end,close=function()end}
        end
        if h.readOnly then return nil end
        return {write=function(_,s)h.files[path]=s;return true end,close=function()return not h.closeError or nil end}
    end
    h.fileOps={
        remove=function(path)
            h.files[path]=nil
            return true
        end,
        rename=function(from,to)
            if h.failRename==from or not h.files[from] or h.files[to] then return nil end
            h.files[to],h.files[from]=h.files[from],nil
            return true
        end,
    }
    h.restore=function()io.open=real.open end
    RegisterHook=function(path,pre,post)h.hooks[path]=pre;return #h.logs+1,2 end
    UnregisterHook=function(path)h.hooks[path]=nil end
    function h.unit(name,started,defaults,boss)
        local store={}
        for k,v in pairs(defaults or {})do store[k]=v end
        local controller=object('Controller',{store=store})
        local comp=object('AIComp',{bAIStarted=started~=false,AIController=controller,
            MergedParameterCollection={FloatParameters=map(store,opts.broken),BoolParameters=map(store,opts.broken),IntParameters=map(store,opts.broken)}})
        local actor=object(name,{comp=comp})
        controller.Pawn=actor
        h.members[#h.members+1]={actor=actor,team='blue',boss=boss}
        return actor,comp,controller,store
    end
    local function ask(kind,library,controller,name)
        h.findCalls=(h.findCalls or 0)+1
        local hook=h.hooks['/Script/SGameAI.SGameAIFunctionLibrary:'..kind]
        if hook then
            local answer=hook(library,controller,name)
            if answer~=nil then return answer end
        end
        return controller.store[name.name]
    end
    h.library=object('Lib',{FindFloatParameter=function(l,c,n)return ask('FindFloatParameter',l,c,n)end,
        FindBoolParameter=function(l,c,n)return ask('FindBoolParameter',l,c,n)end,FindIntParameter=function(l,c,n)return ask('FindIntParameter',l,c,n)end})
    h.tensionLib=object('Tension',{HasActiveSession=function()return true end,GetTensionReadout=function()return {Raw=12,Confidence=0.5,PeakLast10s=20} end})
    h.world=object('World')
    h.params=Params.new({path='R',os=h.fileOps,log=function(m)h.logs[#h.logs+1]=m end,clock=function()return h.now end,members=function()return h.members end,
        aiComp=function(actor)return actor.comp end,lib=function()return h.library end,tension=function()return h.tensionLib,h.world end})
    function h.all()return table.concat(h.logs,'\n') end
    function h.step(seconds)h.now=h.now+(seconds or 1);h.params:tick() end
    function h.send(rev,body)
        h.files['R/ai-params-request.tsv']='AIParamsV1\t'..rev..'\n'..body
        return h.params:setRequest(rev)
    end
    return h
end
local function test(name,fn)fn();print('ok - '..name)end

test('no values: nothing is written; the first unit of a class logs what the game gave it',function()
    local h=harness()
    local _,_,_,store=h.unit('BP_Monster_A_C',true,{['近距离进攻概率']=0.4})
    h.unit('BP_Monster_A_C',true,{})
    h.step()
    assert(store['近距离进攻概率']==0.4 and h.params:status().applied==0)
    assert(h.all():find('读回 BP_Monster_A_C 游戏给的 近距离进攻概率=0.4',1,true),h.all())
    local _,n=h.all():gsub('游戏给的','')
    assert(n==1,'once per class')
    h.restore()
end)

test('values reach a unit once its AI has started, and are read back',function()
    local h=harness()
    local _,comp,_,store=h.unit('BP_Monster_A_C',false,{['近距离进攻概率']=0.4})
    assert(h.send('R1','近距离进攻概率\t1\n减帧时允许格挡\t0\n受击-正面脱离计数\t3\nBogus\t9\n').ok)
    h.step()
    assert(store['近距离进攻概率']==0.4,'AI not started yet')
    comp.bAIStarted=true
    h.step()
    assert(store['近距离进攻概率']==1 and store['减帧时允许格挡']==false and store['受击-正面脱离计数']==3 and store.Bogus==nil)
    assert(h.all():find('近距离进攻概率 原值=0.4 -> 目标=1 写表=true 读回=1 结果=生效',1,true),h.all())
    assert(h.params:status().count==3 and h.params:status().applied==3 and h.params:status().failures==0)
    h.restore()
end)

test('values that could not be saved say so, and still apply for now',function()
    local h=harness()
    h.readOnly=true
    local answer=h.send('R4','中距离进攻概率\t0.5\n')
    h.readOnly=false
    assert(answer.ok==false and answer.message:find('保存未确认',1,true) and h.params:status().count==1,tostring(answer.message))
    h.restore()
end)

test('a close or replacement failure reports unsaved and preserves the last settings',function()
    local h=harness()
    local name='近距离进攻概率'
    local path='R/ai-params-settings.tsv'
    local original='AIParamsV1\n'..name..'\t0.25\n'
    h.files[path]=original
    h.closeError=true
    assert(not h.send('R1',name..'\t1\n').ok,'buffered write success is not a saved file')
    assert(h.files[path]==original and h.params.values[name]==1)
    h.closeError=false
    h.failRename=path..'.pending'
    assert(not h.send('R2',name..'\t0.75\n').ok)
    assert(h.files[path]==original and h.params.values[name]==0.75)
    h.restore()
end)

test('a reload recovers the previous settings if replacement was interrupted',function()
    local h=harness()
    local path='R/ai-params-settings.tsv'
    local text='AIParamsV1\n近距离进攻概率\t0.25\n'
    h.files[path..'.previous']=text
    local reloaded=Params.new({path='R',os=h.fileOps,members=function()return {} end,aiComp=function()end})
    assert(reloaded.values['近距离进攻概率']==0.25 and h.files[path]==text)
    h.restore()
end)

test('a request with the wrong revision is refused; saved values come back after a reload',function()
    local h=harness()
    h.files['R/ai-params-request.tsv']='AIParamsV1\tR2\n近距离进攻概率\t1\n'
    assert(h.params:setRequest('R9').ok==false and h.params:status().count==0)
    assert(h.send('R3','中距离进攻概率\t0.5\n').ok)
    assert(h.files['R/ai-params-settings.tsv']:find('^AIParamsV1\n中距离进攻概率\t0.5\n'),h.files['R/ai-params-settings.tsv'])
    local again=Params.new({path='R',members=function()return {} end,aiComp=function()end})
    assert(again:status().count==1)
    h.restore()
end)

test('taking a value off puts back what the game gave that unit',function()
    local h=harness()
    local _,_,_,store=h.unit('BP_Monster_A_C',true,{['远距离进攻概率']=0.25})
    h.send('R1','远距离进攻概率\t1\n');h.step()
    assert(store['远距离进攻概率']==1)
    h.send('R2','');h.step()
    assert(store['远距离进攻概率']==0.25,tostring(store['远距离进攻概率']))
    assert(h.params:status().count==0)
    h.restore()
end)

test('clearing settings restores a false entry and removes a newly added one',function()
    local h=harness()
    local boolean,absent='减帧时允许格挡','远距离进攻概率'
    local _,_,_,store=h.unit('BP_Monster_A_C',true,{[boolean]=false})
    assert(h.send('R1',boolean..'\t1\n'..absent..'\t0.75\n').ok)
    h.step()
    assert(store[boolean]==true and store[absent]==0.75)
    assert(h.send('R2','').ok)
    h.step()
    assert(store[boolean]==false and store[absent]==nil,'restore the original map entries')
    h.restore()
end)
test('temporary identity and component gaps preserve original map entries',function()
    local field='近距离进攻概率'
    for _,gap in ipairs({'name','address','component','replace'})do
        local h=harness();local actor,comp,_,values=h.unit('SameFighter',true,{[field]=.4})
        assert(h.send('R1',field..'\t1\n').ok);h.step();assert(values[field]==1)
        local name,address=actor.GetFullName,actor.GetAddress
        if gap=='name' then actor.GetFullName=function()return nil end
        elseif gap=='address' then actor.GetAddress=function()return nil end
        else actor.comp=nil end
        h.step()
        assert(h.send('R2','').ok);h.step()
        actor.GetFullName,actor.GetAddress,actor.comp=name,address,comp
        if gap=='replace' then
            local _,newComp,controller,newValues=h.unit('Replacement',true,{[field]=.7})
            table.remove(h.members);actor.comp=newComp;controller.Pawn=actor
            h.step();assert(newValues[field]==.7)
        else h.step();assert(values[field]==.4,gap) end
        h.restore()
    end
end)

test('a failed restoration keeps the original for the next attempt',function()
    local h=harness()
    local key='减帧时允许格挡'
    local _,comp,_,store=h.unit('BP_Monster_A_C',true,{[key]=false})
    assert(h.send('R1',key..'\t1\n').ok)
    h.step()
    local map=comp.MergedParameterCollection.BoolParameters
    local add=map.Add
    map.Add=function()error('temporary map write failure')end
    assert(h.send('R2','').ok)
    h.step()
    assert(store[key]==true)
    map.Add=add
    h.step()
    assert(store[key]==false,'the retry restores the first snapshot')
    h.restore()
end)
test('returning AI components restore their own baselines after a phase change',function()
    local chance='受击-转格挡概率'
    local flag='减帧时允许格挡'
    local added='受击-正面脱离计数'
    for _,scenario in ipairs({'unchanged','map-rebuilt','read-late','reused-address'})do
        local h=harness()
        local a,first,_,one=h.unit('Fighter',true,{[chance]=.4,[flag]=false})
        local _,second,ctrl,two=h.unit('Phase',true,{[chance]=.7,[flag]=true,[added]=4})
        table.remove(h.members);ctrl.Pawn=a
        assert(h.send('R1',chance..'\t0.1\n'..flag..'\t1\n'..added..'\t2').ok);h.step()
        a.comp=second;h.step();assert(two[chance]==.1 and two[added]==2)
        if scenario=='map-rebuilt' then one[chance]=.9 end
        assert(h.send('R2','').ok);h.step();assert(two[chance]==.7 and two[flag]==true and two[added]==4)
        if scenario=='reused-address' then
            local _,fresh,control,store=h.unit('NewPhase',true,{[chance]=.1,[added]=2})
            table.remove(h.members);control.Pawn=a;fresh.GetAddress=first.GetAddress
            a.comp=fresh;h.step();assert(store[chance]==.1 and store[added]==2)
        else
            a.comp=first
            if scenario=='read-late' then
                local floats=first.MergedParameterCollection.FloatParameters;local contains=floats.Contains
                floats.Contains=function()error('native float map pending')end
                h.step();assert(one[chance]==.1 and one[flag]==false and one[added]==nil)
                floats.Contains=contains
            end
            for _=1,60 do h.step() end
            print('MEASURE phase return '..scenario..': probability='..one[chance]..' bool='..tostring(one[flag])..' added='..tostring(one[added]))
            assert(one[chance]==(scenario=='map-rebuilt' and .9 or .4) and one[flag]==false and one[added]==nil)
        end
        h.restore()
    end
end)

test('a map override is restored even after a later override needs the hook',function()
    local h=harness()
    local flag,chance='减帧时允许格挡','远距离进攻概率'
    local _,comp,controller,store=h.unit('BP_Monster_A_C',true,{[flag]=false,[chance]=0.2})
    assert(h.send('R1',flag..'\t1\n').ok)
    h.step()
    assert(store[flag]==true)
    comp.MergedParameterCollection.FloatParameters.Add=function()error('map write blocked')end
    assert(h.send('R2',flag..'\t1\n'..chance..'\t0.75\n').ok)
    h.step()
    assert(h.params:status().hooked and h.library:FindFloatParameter(controller,FName(chance))==0.75)
    assert(h.send('R3','').ok)
    h.step()
    assert(store[flag]==false and h.library:FindFloatParameter(controller,FName(chance))==0.2)
    h.restore()
end)

test('drift in a later configured parameter is detected',function()
    local h=harness()
    local a,b='近距离进攻概率','远距离进攻概率'
    local _,_,_,store=h.unit('BP_Monster_A_C',true,{[a]=0.2,[b]=0.2})
    assert(h.send('R1',a..'\t1\n'..b..'\t1\n').ok)
    h.step()
    local first=next(h.params.values)
    local later=first==a and b or a
    store[later]=0.2
    h.step()
    assert(store[later]==1 and h.params:status().rewritten==1,'the second key is checked as well')
    h.restore()
end)

test('continued merges preserve a scoped zero block setting without endless per-tick rewrites',function()
    local h=harness();local name='减帧时允许格挡'
    local _,_,controller,store=h.unit('FixtureBoss',true,{[name]=true})
    local original=FName(name)
    assert(h.send('R1',name..'\t0\n').ok);h.step()
    for i=1,120 do store[name]=true;h.step() end
    -- One last native merge, then let the map settle. Even a max-backoff field is still monitored.
    store[name]=true
    for i=1,31 do h.step() end
    local read=h.library:FindBoolParameter(controller,original)
    print('MEASURE repeated merges (120 checks): requested=false, effective='..tostring(read)..' repairs='..h.params:status().rewritten)
    assert(read==false and h.params:status().rewritten>=5 and h.params:status().rewritten<=15,'native read reverted permanently or retried without bound')
    assert(not h.params:status().hooked,'a successful direct write must not install a global hook just because the game merges again')
    local other=object('Controller',{store={[name]=true}})
    assert(h.library:FindBoolParameter(other,original)==true)
    assert(h.send('R2','').ok);h.step();assert(h.library:FindBoolParameter(controller,original)==true)
    h.restore()
end)
test('a value that drifts back (the game merged again) is written again with bounded attempts',function()
    local h=harness()
    local _,_,_,store=h.unit('BP_Monster_A_C',true,{['近距离进攻概率']=0.4})
    h.send('R1','近距离进攻概率\t1\n');h.step()
    store['近距离进攻概率']=0.4;h.step()
    assert(store['近距离进攻概率']==1 and h.params:status().rewritten==1)
    for _=1,8 do store['近距离进攻概率']=0.4;h.step() end
    assert(h.params:status().rewritten>=5 and h.params:status().rewritten<9,'repeated merges must back off')
    h.restore()
end)
test('each parameter name is checked before writing or accepting a readback',function()
    local original=FName
    local field='受击-转格挡概率'
    FName=function(text)return original(text==field and 'fixture unrelated' or text)end
    local h=harness();local _,_,controller,store=h.unit('FixtureBoss',true,{[field]=.75,['fixture unrelated']=.25})
    assert(h.send('R1',field..'\t0\n').ok);h.step()
    local actual=h.library:FindFloatParameter(controller,original(field))
    print('MEASURE isolated name mismatch: requested=0 effective='..tostring(actual)..' unrelated='..tostring(store['fixture unrelated']))
    assert(actual==0 and store['fixture unrelated']==.25,'a different FName accepted the write/read pair')
    assert(h.send('R2','').ok);h.step()
    assert(h.library:FindFloatParameter(controller,original(field))==.75)
    FName=original;h.restore()
end)

test('when the map write does not take, the Find functions are hooked for these units only',function()
    local h=harness({broken=true})
    local _,_,controller,store=h.unit('BP_Monster_A_C',true,{['近距离进攻概率']=0.4,['减帧时允许格挡']=true})
    h.send('R1','近距离进攻概率\t1\n减帧时允许格挡\t0\n');h.step()
    assert(store['近距离进攻概率']==0.4,'nothing written')
    assert(h.params:status().hooked==true and h.hooks['/Script/SGameAI.SGameAIFunctionLibrary:FindFloatParameter'],h.all())
    assert(h.library:FindFloatParameter(controller,FName('近距离进攻概率'))==1)
    assert(h.library:FindBoolParameter(controller,FName('减帧时允许格挡'))==false,'false is an answer too')
    local stranger=object('Controller',{store={['近距离进攻概率']=0.7}})
    assert(h.library:FindFloatParameter(stranger,FName('近距离进攻概率'))==0.7,'other AI keeps its own')
    assert(h.library:FindFloatParameter(controller,FName('中距离进攻概率'))==nil,'a value not set: the game answers')
    local second=h.unit('BP_Monster_B_C',true,{['近距离进攻概率']=0.2})
    h.step()
    assert(h.all():find('读回 BP_Monster_B_C 游戏给的 近距离进攻概率=0.2',1,true),'with the hook on, what the game gave is still read: '..h.all())
    assert(h.params:status().failures==0,h.all())
    assert(h.all():find('近距离进攻概率 原值=0.4 %-> 目标=1 写表=false%(.-%) 读回=1 结果=生效'),h.all())
    h.params:silence(true);assert(next(h.hooks)==nil)
    h.restore()
end)

test('parameter names that do not survive FName go to the hook, without writing to a wrong key',function()
    local real=FName
    FName=function(text)return {name='?'..text,ToString=function()return '??' end} end
    local h=harness()
    local _,_,controller,store=h.unit('BP_Monster_A_C',true,{['近距离进攻概率']=0.4})
    h.send('R1','近距离进攻概率\t1\n');h.step()
    assert(h.all():find('一致=false',1,true) and h.params:status().hooked==true,h.all())
    assert(store['近距离进攻概率']==0.4 and store['?近距离进攻概率']==nil,'no write to a wrong key')
    local hook=h.hooks['/Script/SGameAI.SGameAIFunctionLibrary:FindFloatParameter']
    assert(hook(h.library,controller,{ToString=function()return '近距离进攻概率' end})==1,'the game\'s own name is matched as text')
    FName=real
    h.restore()
end)

test('a gone unit is forgotten; a unit logs the tension meter now and then',function()
    local h=harness()
    local actor=h.unit('BP_Monster_Boss_C',true,{},true)
    h.step()
    assert(h.all():find('压力值 BP_Monster_Boss_C 会话=true Raw=12 Confidence=0.5 峰值10秒=20',1,true),h.all())
    local count=#h.logs
    h.step(5);assert(#h.logs==count,'not every second')
    actor.alive=false;h.step(20)
    h.step(20);assert(h.params:status().applied==0)
    h.restore()
end)
test('confirmed fallback answers do not re-read the entire preset on every tick',function()
    local h=harness({broken=true});local _,_,controller=h.unit('Hun',true,{})
    local body={};for i=1,27 do body[i]=Params.fields[i][1]..'\t1' end
    assert(h.send('R1',table.concat(body,'\n')).ok);h.step()
    local start=h.findCalls
    for i=1,60 do h.step()end
    print('MEASURE 27 confirmed fallback parameters, 60 seconds: extra Find calls='..(h.findCalls-start))
    assert(h.findCalls==start,'the hook was repeatedly asked for its own answer')
    assert(h.library:FindFloatParameter(controller,FName(Params.fields[1][1]))==1)
    local foreign=object('MapNPC');controller.Pawn=foreign
    assert(h.library:FindFloatParameter(controller,FName(Params.fields[1][1]))==nil,'a controller re-possessing a different pawn must not inherit the preset')
    h.restore()
end)
test('steady direct readback is bounded and still finds a later changed field on every unit',function()
    local h=harness();local stores,body={},{}
    for i,row in ipairs(Params.fields)do body[i]=row[1]..'\t1'end
    for i=1,12 do local _,_,_,s=h.unit('Unit'..i,true,{});stores[i]=s end
    assert(h.send('R1',table.concat(body,'\n')).ok);h.step()
    local started,peak=h.findCalls,0
    for i=1,20 do
        local n=h.findCalls;h.step();peak=math.max(peak,h.findCalls-n)
    end
    print('MEASURE 12 units, 65 direct parameters, 20 seconds: '..(h.findCalls-started)..' Find calls; peak='..peak)
    assert(peak<=32,'steady readback exceeds the roster budget')
    local key=Params.fields[#Params.fields][1]
    for _,s in ipairs(stores)do s[key]=false end
    for i=1,40 do h.step()end
    for i,s in ipairs(stores)do assert(s[key]==true,'skipped drift at unit '..i)end
    h.restore()
end)
test('a missing fallback hook can recover without duplicating successful hooks',function()
    local h=harness({broken=true});local _,_,controller=h.unit('Hun',true,{})
    local register=RegisterHook;local available=false;local attempts={}
    RegisterHook=function(path,...)
        attempts[path]=(attempts[path] or 0)+1
        if path:find('FindBoolParameter',1,true) and not available then return nil,nil end
        return register(path,...)
    end
    local flag='减帧时允许格挡';assert(h.send('R1','近距离进攻概率\t1\n'..flag..'\t1').ok);h.step()
    available=true
    for i=1,16 do h.step()end
    assert(h.library:FindBoolParameter(controller,FName(flag))==true,'the failed hook never retried')
    assert(attempts['/Script/SGameAI.SGameAIFunctionLibrary:FindFloatParameter']==1)
    h.restore()
end)
test('an interrupted restore eventually returns every original entry without rewriting other fields',function()
    local h=harness();local field='远距离进攻概率'
    local _,comp,_,store=h.unit('Hun',true,{[field]=.1})
    assert(h.send('R1',field..'\t1').ok);h.step()
    local map=comp.MergedParameterCollection.FloatParameters;local add=map.Add;local attempts=0
    map.Add=function(...)attempts=attempts+1;error('native map is being rebuilt')end
    assert(h.send('R2','').ok)
    for i=1,80 do h.step()end
    assert(attempts>=5 and attempts<12 and store[field]==1,'back off while native storage is unavailable')
    map.Add=add
    for i=1,31 do h.step()end
    assert(store[field]==.1,'exhausting normal drift retries must not abandon a saved original')
    h.restore()
end)
test('a failed unregister is inert, can be retried, and cannot override a replacement pawn',function()
    local h=harness({broken=true});local actor,_,controller=h.unit('Hun',true,{})
    local field='近距离进攻概率';assert(h.send('R1',field..'\t1').ok);h.step()
    local path='/Script/SGameAI.SGameAIFunctionLibrary:FindFloatParameter'
    local cb=assert(h.hooks[path]);local unregister=UnregisterHook;local attempts=0
    local staleReads=0
    local stale={IsValid=function()return false end,GetAddress=function()staleReads=staleReads+1;error('invalid object')end}
    assert(cb(h.library,stale,FName(field))==nil and staleReads==0,'invalid native controller must not be dereferenced')
    UnregisterHook=function(...)attempts=attempts+1;if attempts==1 then return false end;return unregister(...)end
    h.members={};h.step();assert(cb(h.library,controller,FName(field))==nil)
    for i=1,5 do h.step()end
    assert(h.hooks[path]==nil and attempts==2)
    h.members={{actor=actor,team='companion'}};h.step()
    assert(h.library:FindFloatParameter(controller,FName(field))==1 and cb(h.library,controller,FName(field))==nil)
    h.params:silence(false)
    assert(h.hooks[path] and h.hooks[path](h.library,controller,FName(field))==nil,'off-thread shutdown must silence without entering the engine')
    h.params:silence(true);assert(next(h.hooks)==nil)
    h.restore()
end)
test('all configured fields survive sustained remerges and clear independently',function()
    local h=harness()
    local request,defaults={},{}
    for i,row in ipairs(Params.fields)do
        defaults[row[1]]=row[2]=='bool' or (row[2]=='int' and 4 or .4)
        request[i]=row[1]..'\t0'
    end
    local _,_,ctl,store=h.unit('Direct',true,defaults)
    local _,_,other,otherStore=h.unit('Peer',true,defaults)
    assert(h.send('R1',table.concat(request,'\n')).ok);h.step()
    for second=1,1800 do
        if second%7==0 then for name,v in pairs(defaults)do store[name]=v end end
        h.step()
    end
    for _=1,90 do h.step() end
    local find={float='FindFloatParameter',bool='FindBoolParameter',int='FindIntParameter'}
    for _,row in ipairs(Params.fields)do
        local fn=h.library[find[row[2]]];local name=FName(row[1])
        local expected=0;if row[2]=='bool' then expected=false end
        assert(fn(h.library,ctl,name)==expected and fn(h.library,other,name)==expected,row[1])
    end
    assert(h.send('R2','').ok);h.step()
    for name,v in pairs(defaults)do assert(store[name]==v and otherStore[name]==v,name)end
    print('MEASURE 1800 simulated seconds, two actors, native override/clear verified for '..#Params.fields..' fields each')
    h.restore()
end)
print('ai_params: all tests passed')
