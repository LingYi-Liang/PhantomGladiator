-- Private Niagara systems and collections for owned attacks; the world's player position is never written.
local U=require('ue_observe')
local Effects={}
Effects.paths={asset='/Script/Niagara.NiagaraComponent:SetAsset',activate='/Script/Engine.ActorComponent:Activate'}
Effects.paths.maskDeactivated='/Script/PBZCombatAsset.PBZ_ParticleBullet:OnParticleDeactivated'
Effects.systems={NS_ZuoShangLongTi_SwordFormation_202=true,
    NS_MengHua_SpaceTear_001=true,NS_Troop_WireAtk_001_Wire=true,
    NS_ChiYingGuRen_MaskRing_001=true,NS_ChiYingGuRen_MaskRing_002=true}
local COLLECTION='/PBZVFXPack/VFX/A_Niagara/CommonNPC/NPC_CharInfo_001.NPC_CharInfo_001'
local MASK_DIR='/PBZCombatAsset/ActorData/Mobs/YingMei/Ability/YingMei_RedShadowBoneBlade/BulletData/Mask/'
local MASK_LIFE={}
for leaf,seconds in pairs({BD_YingMei_RedShadowBoneBlade_Skill_Buff=6,BD_YingMei_RedShadowBoneBlade_Skill_SwordMode_Buff=2.4})do
    MASK_LIFE[MASK_DIR..leaf..'.'..leaf]=seconds
end
local LIB='/Script/Niagara.Default__NiagaraFunctionLibrary'
local LIMIT_SECONDS=20
local function call(object,method,...)
    if not U.valid(object) then return false end
    local args={...};local ok,value=pcall(function()return object[method](object,table.unpack(args))end)
    return ok,U.unwrap(value)
end
local function name(object)
    local ok,value=call(object,'GetFullName');return ok and type(value)=='string' and value or nil
end
local function short(object)
    if not U.valid(object)then return nil end
    local ok,value=pcall(function()return object:GetFName():ToString()end)
    return ok and type(value)=='string' and value or nil
end
local function color(value)
    if not value then return nil end
    local ok,r,g,b,a=pcall(function()return value.R,value.G,value.B,value.A end)
    if ok and type(r)=='number' and type(g)=='number' and type(b)=='number' and type(a)=='number' then return {R=r,G=g,B=b,A=a}end
end
local function same(a,b)
    return a and b and math.abs(a.R-b.R)<0.5 and math.abs(a.G-b.G)<0.5 and math.abs(a.B-b.B)<0.5 and math.abs(a.A-b.A)<0.001
end
local function privateArray(copy,template,field)
    local a,b=U.field(copy,field),U.field(template,field)
    if U.kind(a)=='table'and U.kind(b)=='table'then return a~=b end
    if U.kind(a)~='TArray'or U.kind(b)~='TArray'then return false end
    local ok,x,y=pcall(function()return a:GetArrayDataAddress(),b:GetArrayDataAddress()end)
    return ok and type(x)=='number'and type(y)=='number'and(x==0 or y==0 or x~=y)
end
local function at(actor)
    local mesh=U.field(actor,'Mesh')
    local ok,spot=call(mesh,'K2_GetComponentLocation')
    if not ok then ok,spot=call(actor,'K2_GetActorLocation')end
    if not ok or not spot then return nil end
    local got,x,y,z=pcall(function()return spot.X,spot.Y,spot.Z end)
    local function finite(n)return type(n)=='number'and n==n and math.abs(n)<math.huge end
    if got and finite(x)and finite(y)and finite(z)then return {R=x,G=y,B=z,A=1}end
end
function Effects.new(options)
    local self={alive=true,changed=0,failed=0,state='idle'}
    local clock=options.clock or os.clock
    local find,construct=options.find or StaticFindObject,options.construct or StaticConstructObject
    local register,unregister=options.register or RegisterHook,options.unregister or UnregisterHook
    local groups,records,hooks,failAt={},{},{},{}
    local heldMasks={}
    local serial,frame,armedUntil,nextScan,loop,internal=0,0,0,0,nil,0
    local loopGeneration,cancelAt=0,0
    local nextHook=0
    local messages={}
    local messageKeys,messageAt={},0
    local function log(key,text)
        if messages[key]==text then return end
        if messages[key]==nil then
            messageAt=messageAt%256+1
            local expired=messageKeys[messageAt]
            if expired then messages[expired]=nil end
            messageKeys[messageAt]=key
        end
        messages[key]=text;(options.log or function()end)('[EffectAim] '..text)
    end
    local function thread()
        if not options.inGameThread then return true end
        local ok,yes=pcall(options.inGameThread);return ok and yes==true
    end
    local function world()
        local value=options.world();return U.valid(value) and value or nil
    end
    local function own(comp)
        local ok,owner=call(comp,'GetOwner')
        return options.ownerOf(ok and U.valid(owner) and owner or comp)
    end
    local function allowed(key)
        return key and options.allowed(key)==true
    end
    local function maskShot(bullet,comp,original,key)
        if not key or not U.valid(bullet) or U.key(U.field(bullet,'ParticleComponent'))~=U.key(comp) then return end
        local data=U.field(bullet,'BulletData')
        local path=name(data)
        local life=path and MASK_LIFE[path:match('^%S+ (/.+)$')]
        if not life or U.key(U.field(data,'Particle'))~=U.key(original) then return end
        local caster=U.field(bullet,'BulletOwnerAvatar')
        local w=world()
        if U.key(caster)~=key or not U.inWorld(caster,w) or not U.inWorld(bullet,w) or not U.inWorld(comp,w) then return end
        local _,owner=call(comp,'GetOwner')
        if U.key(owner)~=U.key(bullet) then
            if not U.valid(owner) or U.valid(U.field(owner,'AbilitySystemComponent')) or U.field(owner,'BulletStatus')~=nil then return end
            local _,attached=call(comp,'GetAttachParent')
            local root=U.key(U.field(bullet,'SceneRoot'))
            if not root or U.key(attached)~=root or U.key(select(2,call(attached,'GetOwner')))~=U.key(bullet) then return end
        end
        return life
    end
    local function mutate(comp,method,...)
        internal=internal+1;local ok,value=call(comp,method,...);internal=internal-1
        return ok,value
    end
    local function markShot(item)
        item.world=U.key(world())
        item.data=U.key(U.field(item.bullet,'BulletData'))
        item.ability=U.key(U.field(item.bullet,'BulletSourceAbility'))
        item.task=U.key(U.field(item.bullet,'TimeToDestroyTask'))
    end
    local function sameShot(item)
        local task=U.key(U.field(item.bullet,'TimeToDestroyTask'))
        if item.task and task~=item.task and (task or U.field(item.bullet,'BulletStatus')==2) then return false end
        if not item.task then item.task=task end
        return item.world==U.key(world()) and item.data==U.key(U.field(item.bullet,'BulletData'))
            and item.ability==U.key(U.field(item.bullet,'BulletSourceAbility'))
            and maskShot(item.bullet,item.comp,item.original,item.key)
    end
    local function unpause(h)
        if h.held and select(2,call(h.comp,'IsPaused'))==true then mutate(h.comp,'SetPaused',false) end
    end
    local function sameMaskAsset(h)
        local asset=U.key(U.field(h.comp,'Asset'))
        local item=records[U.key(h.comp)]
        return asset==U.key(h.original) or item and asset==U.key(item.copy)
    end
    local function retire(h)
        if select(2,call(h.comp,'IsActive'))~=false then mutate(h.comp,'Deactivate') end
        if not sameShot(h) or not sameMaskAsset(h) then return true end
        if select(2,call(h.comp,'IsActive'))~=false then return false end
        unpause(h)
        return true
    end
    -- BulletStatus and OnParticleDeactivated have priority over this finite observation
    -- window. GetLifeSpan, when available, is remaining time; pooled actor age is not.
    local function holdMask(comp,bullet,original,key,life)
        local id=U.key(comp)
        if not id or heldMasks[id] or U.field(bullet,'BulletStatus')~=2 then return end
        local ok,on=call(comp,'IsActive');local read,paused=call(comp,'IsPaused')
        if not ok or on~=true or not read or paused~=false then return end
        local now=clock()
        local item=records[id]
        local deadline=(item and item.since or now)+life
        local _,remaining=call(bullet,'GetLifeSpan')
        if type(remaining)=='number' and remaining>0 then deadline=math.min(deadline,now+remaining) end
        local called=mutate(comp,'SetPaused',true)
        local _,back=call(comp,'IsPaused')
        if called and back==true then
            local h={bullet=bullet,key=key,comp=comp,original=original,deadline=deadline,
                waitUntil=now+0.4,held=true,last=now}
            markShot(h);heldMasks[id]=h
            log('mask-wait:'..id,'面具等待有效对手：本枚暂停读回=true；源='..key)
        end
    end
    local function copy(template,outer,label)
        if type(construct)~='function' or not U.valid(template) or not U.valid(outer) then return nil end
        local got,class=call(template,'GetClass')
        local valid,isClass=call(class,'IsAnyClass')
        if not got or not valid or isClass~=true then return nil end
        serial=serial+1
        local ok,value=pcall(construct,class,outer,FName('PG_Aim_'..label..'_'..serial),0x40,0,false,false,template)
        if not ok or not U.valid(value) or U.key(value)==U.key(template) then return nil end
        local sameClass,readClass=call(value,'GetClass')
        local sameOuter,readOuter=call(value,'GetOuter')
        if not sameClass or U.key(readClass)~=U.key(class) or not sameOuter or U.key(readOuter)~=U.key(outer)then return nil end
        return value
    end
    local function defaultColor(currentWorld,parent)
        local found,lib=pcall(find,LIB)
        if not found or not U.valid(lib)then return nil end
        local ok,instance=call(lib,'GetNiagaraParameterCollection',currentWorld,parent)
        local read,value=call(instance,'GetColorParameter','CharRootPos')
        return ok and read and color(value) or nil
    end
    local function makeGroup(key,actor,currentWorld)
        local old=groups[key]
        if old and old.name==name(actor) and old.world==U.key(currentWorld) and U.valid(old.collection) then return old end
        local found,parent=pcall(find,COLLECTION)
        local template=found and U.field(parent,'DefaultInstance')
        if not U.valid(parent) or not U.valid(template) or U.key(U.field(template,'Collection'))~=U.key(parent) then return nil,'原版集合或模板未确认' end
        local instance=copy(template,actor,'Collection')
        if not instance or U.key(U.field(instance,'Collection'))~=U.key(parent) or U.valid(U.field(instance,'SourceMaterialCollectionInstance'))then return nil,'集合副本或材质来源未隔离' end
        local original=U.struct(U.field(template,'ParameterStorage'),'ParameterData')
        local cloned=U.struct(U.field(instance,'ParameterStorage'),'ParameterData')
        local unique,sourceAddress,copyAddress=pcall(function()return original:GetArrayDataAddress(),cloned:GetArrayDataAddress()end)
        if not unique or type(sourceAddress)~='number' or type(copyAddress)~='number' or sourceAddress==0 or copyAddress==0 or sourceAddress==copyAddress then return nil,'参数内存独立性未确认' end
        local before=defaultColor(currentWorld,parent)
        local variables=U.array(U.field(parent,'Parameters'))
        local overrides={}
        for _,variable in ipairs(variables or {})do
            local id=U.struct(variable,'Name')
            local ok,label=pcall(function()return id:ToString()end)
            if ok and type(label)=='string'and (label=='CharRootPos'or label:match('%.CharRootPos$'))then overrides[#overrides+1]=variable end
        end
        if #overrides~=1 then return nil,'CharRootPos参数声明未确认' end
        if not privateArray(instance,template,'OverridenParameters')then return nil,'集合覆盖列表内存未隔离' end
        local marked=pcall(function()
            local old=instance.OverridenParameters
            if U.kind(old)=='TArray'then old:Empty()end
            instance.OverridenParameters=overrides
        end)
        local markedBack=U.array(U.field(instance,'OverridenParameters'))
        if not marked or not markedBack or #markedBack~=1 then return nil,'集合覆盖列表写后读回失败' end
        local probe={R=31415.5,G=-27182.25,B=16180.75,A=1}
        local wrote=call(instance,'SetColorParameter','CharRootPos',probe)
        local read,value=call(instance,'GetColorParameter','CharRootPos')
        local unchanged=defaultColor(currentWorld,parent)
        if not wrote or not read or not same(color(value),probe) or not same(before,unchanged)then return nil,'私有参数探针或世界原值读回失败' end
        local group={actor=actor,name=name(actor),world=U.key(currentWorld),collection=instance,parent=parent,systems={},last=clock()}
        groups[key]=group
        log('collection:'..key,'创建私有目标集合：源='..tostring(group.name)..'；参数内存独立=true；写后读回=true；世界玩家参数未变=true')
        return group
    end
    local function system(group,original)
        local id=U.key(original);local known=id and group.systems[id]
        if known and known.name==name(original) and U.valid(known.copy)then return known.copy end
        if U.className(original)~='NiagaraSystem' then return nil,'系统类型不匹配' end
        local value=copy(original,group.actor,'System')
        if not value then return nil,'系统副本构造未确认' end
        local a,b=U.array(U.field(original,'EmitterHandles')),U.array(U.field(value,'EmitterHandles'))
        if not a or not b or #a==0 or #a~=#b then return nil,'系统发射器副本未确认' end
        for _,field in ipairs({'SystemSpawnScript','SystemUpdateScript'})do
            local source=U.field(original,field)
            if not U.valid(source) or U.key(U.field(value,field))~=U.key(source)then return nil,'系统脚本副本未确认：'..field end
        end
        local existing=U.array(U.field(original,'ParameterCollectionOverrides'))
        if not existing then return nil,'原版系统覆盖列表未确认' end
        local wanted={}
        for _,instance in ipairs(existing)do
            if not U.valid(instance)then return nil,'原版系统含失效覆盖集合' end
            if U.key(U.field(instance,'Collection'))~=U.key(group.parent)then wanted[#wanted+1]=instance end
        end
        wanted[#wanted+1]=group.collection
        if not privateArray(value,original,'ParameterCollectionOverrides')then return nil,'系统覆盖列表内存未隔离' end
        local wrote=pcall(function()
            local previous=value.ParameterCollectionOverrides
            if U.kind(previous)=='TArray'then previous:Empty()end
            value.ParameterCollectionOverrides=wanted
        end)
        local back=U.array(U.field(value,'ParameterCollectionOverrides'))
        if not wrote or not back or #back~=#wanted then return nil,'系统覆盖数量读回失败' end
        for i,instance in ipairs(wanted)do if U.key(back[i])~=U.key(instance)then return nil,'系统覆盖集合读回不一致' end end
        group.systems[id]={copy=value,name=name(original)}
        return value
    end
    local function updateGroup(group,key)
        if group.frame==frame then return true end
        local currentWorld=world()
        if not currentWorld or group.world~=U.key(currentWorld)or not U.inWorld(group.actor,currentWorld)then return false end
        local target=options.targetOf(key)
        if not U.valid(target)or not U.inWorld(target,currentWorld)then return nil end
        local spot=at(target)
        if not spot then return nil end
        local wrote=call(group.collection,'SetColorParameter','CharRootPos',spot)
        local read,value=call(group.collection,'GetColorParameter','CharRootPos')
        if not wrote or not read or not same(color(value),spot)then return false end
        group.frame=frame;group.last=clock();group.point=spot;group.target=target
        return true
    end
    local function restore(item,reason,reactivate)
        if not U.valid(item.comp)or not U.valid(item.original)then return true end
        if U.key(U.field(item.comp,'Asset'))~=U.key(item.copy) or item.bullet and not sameShot(item) then return true end
        local currentWorld=world()
        if not currentWorld or item.world~=U.key(currentWorld) or not U.inWorld(item.comp,currentWorld)then return true end
        if clock()<(item.restoreAt or 0)then return false end
        item.restoreAt=clock()+1
        -- Retiring a system must not start its original, player-targeting attack again.
        local stopped=mutate(item.comp,'Deactivate')
        local checked,active=call(item.comp,'IsActive')
        if not stopped or not checked or active~=false then
            log('stop:'..tostring(U.key(item.comp)),'特效停止未确认（'..reason..'），暂不切回原资产')
            return false
        end
        if U.key(U.field(item.comp,'Asset'))~=U.key(item.copy) or item.bullet and not sameShot(item) then return true end
        local changed=mutate(item.comp,'SetAsset',item.original,false)
        local good=U.key(U.field(item.comp,'Asset'))==U.key(item.original)
        if good and reactivate==true and not item.bullet and own(item.comp)==item.key and allowed(item.key)then mutate(item.comp,'Activate',true)end
        log('restore:'..tostring(U.key(item.comp)),'还原特效资产（'..reason..'）：调用='..tostring(changed)..'；读回='..tostring(good))
        return good
    end
    local function bind(comp,key,original)
        local currentWorld=world();local actor=options.actorOf(key)
        if options.paused and options.paused()then return nil end
        if not allowed(key) or not U.valid(actor) or not currentWorld or not U.inWorld(actor,currentWorld)
            or not U.valid(comp) or not U.inWorld(comp,currentWorld) or not Effects.systems[short(original)] then return nil end
        local stamp=key..'|'..tostring(U.key(original))
        if clock()<(failAt[stamp] or 0)then return nil end
        local group,problem=makeGroup(key,actor,currentWorld)
        local asset
        if group then asset,problem=system(group,original)end
        local ready
        if asset then ready=updateGroup(group,key) end
        if asset and ready==nil then return nil end -- a late AI target can arrive before this short-lived emitter ends
        if not asset or not ready then
            failAt[stamp]=clock()+5;self.failed=self.failed+1
            log('failed:'..stamp,'私有特效目标准备未确认：'..tostring(problem or '当前敌人或坐标读回失败')..'；源='..tostring(name(actor))..'；系统='..tostring(name(original))..'；未写世界玩家坐标')
            return nil
        end
        return {comp=comp,key=key,actor=actor,actorName=name(actor),original=original,copy=asset,group=group,world=U.key(currentWorld),since=clock(),stamp=stamp}
    end
    local function ensure(comp,key,original,bullet)
        local id=U.key(comp);if not id then return end
        if not bullet then
            local _,owner=call(comp,'GetOwner')
            if maskShot(owner,comp,original,key) then bullet=owner end
        end
        if bullet and not heldMasks[id] and select(2,call(comp,'IsPaused'))==true then return end
        local previous=records[id]
        if previous and previous.key==key and U.key(U.field(comp,'Asset'))==U.key(previous.copy)then return end
        if previous then if not restore(previous,'归属变化')then return end;records[id]=nil end
        local item=bind(comp,key,original)
        if not item then
            local life=bullet and maskShot(bullet,comp,original,key)
            if life and not (options.paused and options.paused()) then holdMask(comp,bullet,original,key,life) end
            return
        end
        item.bullet=bullet
        if bullet then markShot(item) end
        local known,active=call(comp,'IsActive')
        if not known or type(active)~='boolean'then return end
        records[id]=item
        if not mutate(comp,'SetAsset',item.copy,false)or U.key(U.field(comp,'Asset'))~=U.key(item.copy)then
            failAt[item.stamp]=clock()+5;self.failed=self.failed+1
            item.recover='绑定未确认';item.reactivate=active
            if restore(item,'绑定未确认',active)then records[id]=nil end
            return
        end
        if active then
            local read,running=call(comp,'IsActive')
            if not read or not running then mutate(comp,'Activate',true)end
            local checked,playing=call(comp,'IsActive')
            if not checked or playing~=true then
                failAt[item.stamp]=clock()+5;self.failed=self.failed+1
                item.recover='副本未运行';item.reactivate=true
                if restore(item,'副本未运行',true)then records[id]=nil end
                return
            end
        end
        records[id]=item;self.changed=self.changed+1
        log('bind:'..id,'隔离特效目标：源='..tostring(item.actorName)..'；对手='..tostring(name(item.group.target))..'；系统='..tostring(short(original))..'；组件资产读回=true；世界玩家参数不写入')
    end
    local function scan()
        local ok,bullets=pcall(options.collect or FindAllOf,'PBZ_ParticleBullet')
        if not ok or type(bullets)~='table'then return end
        for _,bullet in ipairs(bullets)do
            local status=U.field(bullet,'BulletStatus')
            if status==1 or status==2 then
                local key=options.ownerOf(bullet)
                local comp=U.field(bullet,'ParticleComponent')
                local got,owner=call(comp,'GetOwner')
                if allowed(key) and U.valid(comp)and got then
                    local current=U.field(comp,'Asset')
                    if U.valid(current)and Effects.systems[short(current)]then
                        local mask=maskShot(bullet,comp,current,key)
                        if mask then
                            if select(2,call(comp,'IsActive'))==true then ensure(comp,key,current,bullet) end
                        elseif U.key(owner)==U.key(bullet) then ensure(comp,key,current) end
                    end
                end
            end
        end
    end
    local function stopLoop()
        if not loop or clock()<cancelAt then return end
        cancelAt=clock()+1
        local ok,result=pcall(options.cancel or CancelDelayedAction,loop)
        if ok and result~=false then loop=nil;loopGeneration=loopGeneration+1;cancelAt=0 end
    end
    local function run()
        if not self.alive or not thread()then return end
        if not options.active()then armedUntil=0 end
        frame=frame+1
        if clock()<armedUntil and clock()>=nextScan then nextScan=clock()+0.25;scan()end
        for id,item in pairs(records)do
            local key=U.valid(item.comp)and own(item.comp)
            local bullet=select(2,call(item.comp,'GetOwner'))
            if item.bullet then
                bullet=item.bullet
                key=sameShot(item) and clock()>=item.since and item.key or nil
            end
            local status=U.field(bullet,'BulletStatus')
            local ended=status~=nil and status~=1 and status~=2 or clock()-item.since>LIMIT_SECONDS
            if not U.valid(item.comp)or U.key(U.field(item.comp,'Asset'))~=U.key(item.copy)then records[id]=nil
            elseif item.bullet and not key then
                records[id]=nil -- no longer the same bullet, component and owner; do not rewrite a pooled occupant
            elseif item.recover then
                if restore(item,item.recover,item.reactivate)then records[id]=nil end
            elseif key~=item.key or not allowed(key)or name(item.actor)~=item.actorName or ended then
                if restore(item,'结束或移交')then records[id]=nil end
            elseif not options.paused or not options.paused()then
                local ready=updateGroup(item.group,key)
                if not ready and item.bullet then
                    local life=maskShot(item.bullet,item.comp,item.original,item.key)
                    if life then holdMask(item.comp,item.bullet,item.original,key,life) end
                end
            end
        end
        for id,h in pairs(heldMasks)do
            local item=records[id]
            local asset=U.key(U.field(h.comp,'Asset'))
            local now=clock()
            if not sameShot(h) or now<h.last
                or not (asset==U.key(h.original) or item and asset==U.key(item.copy)) then
                heldMasks[id]=nil -- already handed off: never set the new user's pause or asset
            else
                local _,active=call(h.comp,'IsActive')
                local status=U.field(h.bullet,'BulletStatus')
                local ready=item and asset==U.key(item.copy) and item.group.frame==frame and not item.recover
                if status~=2 or active==false or not allowed(h.key) or now>=h.deadline or h.held and now>=h.waitUntil and not ready then
                    if retire(h) then
                        heldMasks[id]=nil
                        log('mask-end:'..id,'面具等待结束，本枚停止读回=true')
                    end
                else
                    h.last=now
                    if h.held and ready then
                        mutate(h.comp,'SetPaused',false);local _,paused=call(h.comp,'IsPaused')
                        if paused==false then h.held=false;log('mask-ready:'..id,'面具跟随已确认的私有坐标，暂停读回=false') end
                    elseif not h.held and not ready and not (options.paused and options.paused()) then
                        local _,paused=call(h.comp,'IsPaused')
                        if paused==false then
                            mutate(h.comp,'SetPaused',true)
                            h.held=select(2,call(h.comp,'IsPaused'))==true;h.waitUntil=now+0.4
                        end
                    end
                end
            end
        end
        if clock()>=armedUntil and not next(records)and not next(heldMasks)then stopLoop()end
    end
    local function startLoop()
        if loop then return end
        loopGeneration=loopGeneration+1;local generation=loopGeneration
        local ok,handle=pcall(options.loop or LoopInGameThreadWithDelay,50,function()
            if generation==loopGeneration and self.alive then run()end
        end)
        if ok and handle~=nil and handle~=false then loop=handle
        else loopGeneration=loopGeneration+1;log('loop','特效隔离循环注册未确认')end
    end
    function self:arm()
        if not self.alive or not thread()then return end
        armedUntil=math.max(armedUntil,clock()+LIMIT_SECONDS);startLoop()
    end
    function self:tick()
        if not self.alive or not thread()then return end
        if options.active()and clock()>=nextHook then
            nextHook=clock()+3
            for kind,path in pairs(Effects.paths)do
                if not hooks[kind]then
                    local found,fn=pcall(find,path)
                    if found and U.valid(fn)then
                        local ok,a,b=pcall(register,path,function(context,asset)
                            if not self.alive or internal>0 or not thread()or not options.active()and not next(records) and not next(heldMasks)then return end
                            if kind=='maskDeactivated' then
                                local bullet,comp=U.unwrap(context),U.unwrap(asset);local id=U.key(comp)
                                local item,h=records[id],heldMasks[id]
                                if not item and not h then return end
                                local old=h or item
                                if U.key(old.bullet)~=U.key(bullet) or not sameShot(old) or not sameMaskAsset(old)
                                    or select(2,call(comp,'IsActive'))~=false then return end
                                if h then unpause(h) end
                                heldMasks[id]=nil
                                if item and U.key(U.field(comp,'Asset'))==U.key(item.copy) then
                                    mutate(comp,'SetAsset',item.original,false)
                                    if U.key(U.field(comp,'Asset'))==U.key(item.original) then records[id]=nil end
                                end
                                return
                            end
                            if kind=='activate'and clock()>=armedUntil and not next(records)then return end
                            local comp=U.unwrap(context);local id=U.key(comp)
                            if not id then return end
                            local original=kind=='asset'and U.unwrap(asset)or U.field(comp,'Asset')
                            if not records[id]and(not U.valid(original)or not Effects.systems[short(original)])then return end
                            local old=records[id];local source=own(comp)
                            if old and old.bullet then source=sameShot(old) and old.key or nil end
                            if old and old.bullet and not source then records[id]=nil;old=nil end
                            if old and source~=old.key then
                                if not restore(old,'激活前归属变化')then return end
                                records[id]=nil
                                if kind=='activate'then original=U.field(comp,'Asset')end
                            end
                            if kind=='asset' and allowed(source)then
                                if U.valid(original)and Effects.systems[short(original)]then self:arm()end
                            elseif kind=='activate'and allowed(source)then
                                if U.valid(original)and Effects.systems[short(original)]then ensure(comp,source,original);startLoop()end
                            end
                        end,function()end)
                        if ok and type(a)=='number'and type(b)=='number'then hooks[kind]={a,b}end
                    end
                end
            end
        end
        local used={};for _,item in pairs(records)do used[item.group]=true end
        for key,group in pairs(groups)do
            if not U.valid(group.actor)or group.name~=name(group.actor)or clock()-group.last>5 and not used[group]then groups[key]=nil end
        end
        for key,untilAt in pairs(failAt)do if clock()>=untilAt then failAt[key]=nil end end
    end
    function self:status()return {changed=self.changed,failed=self.failed,running=next(records)~=nil}end
    function self:silence()
        self.alive=false;stopLoop()
        if thread() then
            for id,h in pairs(heldMasks) do
                local item=records[id]
                local asset=U.key(U.field(h.comp,'Asset'))
                if h.held and sameShot(h) and (asset==U.key(h.original) or item and asset==U.key(item.copy)) and retire(h)
                    and item and asset==U.key(item.copy) then restore(item,'卸载') end
            end
        end
        for kind,ids in pairs(hooks)do pcall(unregister,Effects.paths[kind],ids[1],ids[2])end
    end
    return self
end
return Effects
