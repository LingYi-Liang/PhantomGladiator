-- Follow the player's dynamic material values on private NPC instances. Geometry and animation stay in hun_look.
local U=require('ue_observe')
local Materials={}
local SLOT_BUDGET=12
local OVERRIDES={'ScalarParameterValues','VectorParameterValues','TextureParameterValues'}

-- Native scalar, color and texture overrides. Bound reflection on unusually large or opaque materials.
-- Those still receive the engine's quick parameter copy at a slower interval.
local function arrayAt(a,i)return U.unwrap(a[i]) end
local function length(a)return #a end
local function fingerprint(material,text)
    local values,entries={},{}
    local total=0
    for _,field in ipairs(OVERRIDES) do
        local rows=U.field(material,field)
        if not rows then return end
        local ok,n=pcall(length,rows)
        if not ok or type(n)~='number' or n<0 or total+n>32 then return end
        total=total+n
        for i=1,n do
            local got,row=pcall(arrayAt,rows,i)
            if not got or not row then return end
            local info=U.struct(row,'ParameterInfo')
            local name=text(U.struct(info,'Name'))
            local layer=U.struct(info,'Association')
            local index=U.struct(info,'Index')
            if not name or type(layer)~='number' or type(index)~='number' then return end
            local key=field..':'..#name..':'..name..':'..layer..':'..index
            local val,read=U.struct(row,'ParameterValue')
            if not read then return end
            local value
            if field=='ScalarParameterValues' then
                if type(val)~='number' then return end
                value=tostring(val)
            elseif field=='VectorParameterValues' then
                local r,g,b,a=U.struct(val,'R'),U.struct(val,'G'),U.struct(val,'B'),U.struct(val,'A')
                if type(r)~='number' or type(g)~='number' or type(b)~='number' or type(a)~='number' then return end
                value=table.concat({r,g,b,a},',')
            else
                value=U.key(val) or '-'
            end
            entries[key]=value
            values[#values+1]=key..'='..value
        end
    end
    return {key=table.concat(values,'|'),entries=entries}
end
local function copiedOverrides(source,destination)
    if not source or not destination then return false end
    for k,v in pairs(source.entries) do if destination.entries[k]~=v then return false end end
    return true
end

function Materials.new(o)
    local self={}
    local call=o.call
    local function ownerKey(comp)
        local _,owner=call(comp,'GetOwner')
        return U.key(owner)
    end
    local function shown(comp,slot,cache)
        local got,value=call(comp,'IsMaterialSectionShown',slot,0)
        if got and type(value)=='boolean' then return value end
        local key=U.key(comp)
        if not key then return end
        local lod=cache[key]
        if not lod then
            local info=U.field(comp,'LODInfo')
            local size=U.arraySize(info)
            lod={}
            if size==0 then
                lod.count=0
            elseif size and size>0 then
                local ok,first=pcall(arrayAt,info,1)
                local flags=ok and U.struct(first,'HiddenMaterials') or nil
                lod.flags,lod.count=flags,U.arraySize(flags)
            end
            cache[key]=lod
        end
        if not lod.count then return end
        if slot>=lod.count then return true end
        local read,hidden=pcall(arrayAt,lod.flags,slot+1)
        if read and type(hidden)=='boolean' then return not hidden end
    end
    local function ownsSection(group,part)
        local actor=U.key(group.actor)
        return actor and actor~=part.sourceOwner and ownerKey(part.dest)==actor and ownerKey(part.source)==part.sourceOwner
            and part.asset and part.asset==part.sourceAsset and U.key(o.asset(part.dest))==part.asset
            and U.key(o.asset(part.source))==part.asset and (not group.still or group.still())
    end
    local function reportSection(group,part,slot,wanted,observed,now)
        if now then
            if group.sectionReport and now>=group.sectionReport and now-group.sectionReport<60 then return end
            group.sectionReport=now
        else
            if (group.sectionBirthReports or 0)>=2 then return end
            group.sectionBirthReports=(group.sectionBirthReports or 0)+1
        end
        o.say('同步部位显隐 实例='..group.name..' 部件='..part.label..' LOD=0 槽='..slot
            ..' 玩家可见='..tostring(wanted)..' 分身可见读回='..tostring(observed))
    end
    local function syncSection(group,part,b,cache,now)
        if b.sectionDetached or not part.asset or part.asset~=part.sourceAsset then return end
        local current=shown(part.dest,b.slot,cache)
        if current==nil then return end
        if b.pendingSection~=nil then
            if current==b.pendingSection then b.sectionLast=current end
            b.pendingSection=nil
        end
        if b.sectionLast~=nil and current~=b.sectionLast then
            b.sectionDetached=true
            return
        end
        local wanted=shown(part.source,b.slot,cache)
        if wanted==nil then return end
        b.sectionLast=current
        if current==wanted or not ownsSection(group,part) then return end
        -- We read the resolved material ID. A real section index can map back to a
        -- different material through the mesh's LODMaterialMap.
        local called,result=call(part.dest,'ShowMaterialSection',b.slot,-1,wanted,0)
        if not called or result==false or not ownsSection(group,part) then return end
        cache[U.key(part.dest)]=nil
        local observed=shown(part.dest,b.slot,cache)
        reportSection(group,part,b.slot,wanted,observed,now)
        if observed~=nil and observed~=wanted then return end
        if b.sectionBefore==nil then b.sectionBefore=current end
        if observed==nil then b.pendingSection=wanted else b.sectionLast=observed end
        if part.body then
            group.bodySections=group.bodySections or {}
            group.bodySections[b.slot]=b
        end
    end
    function self:restoreSections(group,mesh,newAsset)
        local entries=group.bodySections
        if not entries then return end
        group.bodySections=nil
        local actor,dest=U.key(group.actor),U.key(mesh)
        if newAsset or not actor or not dest or ownerKey(mesh)~=actor or (group.still and not group.still()) then return end
        local cache={}
        for slot,b in pairs(entries) do
            local part=b.part
            if not b.detached and not b.sectionDetached and actor~=part.sourceOwner and dest==U.key(part.dest)
                and U.key(o.asset(mesh))==part.asset and ownerKey(mesh)==actor and (not group.still or group.still()) then
                local found,material=call(mesh,'GetMaterial',slot)
                local current=shown(mesh,slot,cache)
                if found and U.key(material)==b.installed and current~=nil and current~=b.sectionBefore
                    and (current==b.sectionLast or current==b.pendingSection) then
                    call(mesh,'ShowMaterialSection',slot,-1,b.sectionBefore,0)
                    cache[dest]=nil
                    if shown(mesh,slot,cache)~=b.sectionBefore then
                        o.say('还原身体部位显隐未读回 实例='..group.name..' 槽='..slot)
                    end
                end
            end
        end
    end
    local function stamp(material,cache)
        local key=U.key(material)
        if not key then return end
        if cache[key]==nil then cache[key]=fingerprint(material,o.text) or false end
        return cache[key] or nil
    end
    local function write(group,part,b,mine,theirs,base,now,cache)
        local target,createdKey=base,nil
        local baseKey,sourceKey=U.key(base),U.key(theirs)
        local dynamic=baseKey~=sourceKey
        local function attached()
            return U.valid(group.actor) and ownerKey(part.dest)==U.key(group.actor) and ownerKey(part.source)==part.sourceOwner
                and U.key(o.asset(part.dest))==part.asset and (not group.still or group.still())
        end
        if dynamic then
            if now and b.retrySource==sourceKey and b.retryAt and now<b.retryAt and b.retryAt-now<=32 then return end
            local _,outer=call(mine,'GetOuter')
            local reuse=b.owned and U.key(mine)==b.owned and b.base==baseKey and U.key(outer)==U.key(part.dest)
            local materialStamp=now and stamp(theirs,cache)
            if reuse and b.source==sourceKey and now then
                if materialStamp and materialStamp.key==b.sourceStamp and b.destStamp then
                    local observed=stamp(mine,cache)
                    if observed and observed.key==b.destStamp then return end
                elseif (not materialStamp or not b.destStamp) and b.copiedAt and now>=b.copiedAt and now-b.copiedAt<8 then return end
            end
            local mid=mine
            if not reuse then
                local _,made=call(part.dest,'CreateDynamicMaterialInstance',b.slot,base,o.fname('None'))
                mid=made
            end
            local key=U.key(mid)
            local _,parent=call(mid,'GetOuter')
            if not attached() then return false end
            local visible,assigned=call(part.dest,'GetMaterial',b.slot)
            if not visible or (key and U.key(assigned)~=U.key(mine) and U.key(assigned)~=key and U.key(assigned)~=baseKey) then return false end
            if key and key~=sourceKey and U.key(parent)==U.key(part.dest) and (reuse or key~=U.key(mine)) then createdKey=key end
            if key and not createdKey and U.key(assigned)==key and U.key(mine)~=key then return false end
            if createdKey and call(mid,'K2_CopyMaterialInstanceParameters',theirs,true) then
                target=mid
                b.retrySource,b.retryAt,b.retryDelay=nil,nil,nil
                b.owned,b.base,b.source,b.copiedAt=key,baseKey,sourceKey,now
                if cache then cache[key]=nil end
                local observed=materialStamp and stamp(mid,cache)
                b.sourceStamp=materialStamp and materialStamp.key
                b.destStamp=copiedOverrides(materialStamp,observed) and observed.key or nil
            else
                if now then
                    local delay=b.retrySource==sourceKey and math.min(32,(b.retryDelay or 1)*2) or 2
                    b.retrySource,b.retryDelay,b.retryAt=sourceKey,delay,now+delay
                end
                if reuse then return false end
                b.owned=nil
            end
        else b.owned=nil end
        if not dynamic and U.key(mine)==baseKey then return end
        if not attached() then return false end
        local received,current=call(part.dest,'GetMaterial',b.slot)
        if not received then return false end
        if U.key(current)~=U.key(target) then
            if now and U.key(current)~=b.installed and U.key(current)~=baseKey and U.key(current)~=createdKey then return false end
            call(part.dest,'SetMaterial',b.slot,target)
        end
        local _,actual=call(part.dest,'GetMaterial',b.slot)
        if U.key(actual)~=U.key(target) then return false end
        b.installed=U.key(actual)
        if part.body and group.bodyOverrides then group.bodyOverrides.written[b.slot]=target end
        return true
    end
    function self:bind(group,dest,source,label)
        if not U.valid(source) or not U.valid(dest) then return end
        local got,count=call(source,'GetNumMaterials')
        if not got or type(count)~='number' then return end
        local ok,destCount=call(dest,'GetNumMaterials')
        count=math.min(count,ok and type(destCount)=='number' and destCount or count,32)
        if count<=0 then return end
        local actorKey=U.key(group.actor)
        local sourceOwner=ownerKey(source)
        if not actorKey or not sourceOwner or sourceOwner==actorKey or ownerKey(dest)~=actorKey then return end
        local part={dest=dest,source=source,asset=U.key(o.asset(dest)),sourceAsset=U.key(o.asset(source)),
            sourceOwner=sourceOwner,body=label=='身体',label=label}
        local entries
        if not group.snapshotLook then
            entries=group.materialSlots or {}
            group.materialSlots=entries
        end
        local wrote,failed=0,0
        local sectionCache={}
        for i=0,count-1 do
            local read,theirs=call(source,'GetMaterial',i)
            local found,mine=call(dest,'GetMaterial',i)
            local b={part=part,slot=i,installed=U.key(mine)}
            if found and entries then entries[#entries+1]=b end
            if found and read then syncSection(group,part,b,sectionCache) end
            local base=read and o.base(theirs)
            if found and base and (U.key(base)~=b.installed or U.key(theirs)~=U.key(base)) and not o.phantom(base) then
                if wrote+failed==0 then o.say('即将 抄材质 实例='..group.name..' '..label..' SetMaterial（槽 '..i..' 起，玩家只读）') end
                if write(group,part,b,mine,theirs,base) then wrote=wrote+1 else failed=failed+1 end
            end
        end
        if wrote+failed>0 then o.say('抄材质 读回 实例='..group.name..' '..label..' 写入='..wrote..' 没读回='..failed) end
    end
    local function refresh(job,now,limit,cache,sectionCache)
        local r,group=job.r,job.group
        if r.dead or not r.appearance or not r.still or not r.still() or (r.activeRig or r)~=group then return 0 end
        local list=group.materialSlots
        local actorKey=U.key(r.actor)
        if not list or not actorKey then return 0 end
        local start=group.materialCursor or 1
        local stop=math.min(#list,start+limit-1)
        local previous,mayWrite
        for i=start,stop do
            local b=list[i];local part=b.part
            if previous~=part then
                previous=part
                mayWrite=job.player==part.sourceOwner and ownerKey(part.source)==job.player
                    and ownerKey(part.dest)==actorKey and U.key(o.asset(part.dest))==part.asset and U.key(o.asset(part.source))==part.sourceAsset
            end
            if mayWrite and not b.detached then
                local found,mine=call(part.dest,'GetMaterial',b.slot)
                local currentKey=found and U.key(mine)
                if currentKey and currentKey~=b.installed then
                    -- Another material has taken the slot. An unreadable slot alone proves no change of owner.
                    b.detached=true
                elseif found and (currentKey or not b.installed) then
                    syncSection(group,part,b,sectionCache,now)
                    local read,theirs=call(part.source,'GetMaterial',b.slot)
                    local base=read and o.base(theirs)
                    if base and not o.phantom(base) then
                        local written=write(group,part,b,mine,theirs,base,now,cache)
                        if written~=nil and (not group.materialReport or now-group.materialReport>=60) then
                            group.materialReport=now
                            o.say('复查跟随材质 实例='..r.name..' 槽='..b.slot..' 材质槽读回='..tostring(written)
                                ..' 参数读回='..(b.destStamp and '已核对' or '未核实'))
                        end
                    end
                end
            end
        end
        group.materialCheck=now
        if stop<#list then
            group.materialCursor=stop+1
            r.appearance.nextCheck=math.min(r.appearance.nextCheck,now+.5)
        else group.materialCursor=1 end
        return stop-start+1
    end
    function self:offer(r,group,now,player,sweep)
        if not group.materialSlots or #group.materialSlots==0 or not player then return end
        local job={r=r,group=group,player=player}
        if sweep and sweep.materialJobs then
            local jobs=sweep.materialJobs;jobs[#jobs+1]=job
        else refresh(job,now,SLOT_BUDGET,{},{}) end
    end
    function self:flush(jobs,now)
        if #jobs==0 then return end
        -- Oldest first so a large simultaneous batch cannot starve the last clone.
        if #jobs>1 then table.sort(jobs,function(a,b)return (a.group.materialCheck or -math.huge)<(b.group.materialCheck or -math.huge) end) end
        local left,cache,sectionCache=SLOT_BUDGET,{},{}
        for i,job in ipairs(jobs) do
            if left>0 then
                local share=math.max(1,math.floor(left/(#jobs-i+1)))
                left=left-refresh(job,now,share,cache,sectionCache)
            elseif job.r.appearance then
                job.r.appearance.nextCheck=math.min(job.r.appearance.nextCheck,now+.5)
            end
        end
    end
    return self
end
return Materials
