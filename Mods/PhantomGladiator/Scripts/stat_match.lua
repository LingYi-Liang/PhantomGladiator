-- Spawn stats, chosen in the app's 数值设定 card and saved in Runtime/stat-match-settings.tsv:
--   game    units keep the numbers the game gives them (summon level and difficulty);
--   match   the first unit summoned becomes the baseline and later ones copy its spawn values (v0.27);
--   custom  any of the 223 attributes the player filled in are written at spawn (v0.37); empty fields keep
--           the unit's own value. The values come from Runtime/stat-custom-request.tsv, written by the backend
--           under the revision named in the command, and are kept in the settings file once read back.
-- One write per field at spawn, read back. Matching is all or nothing: any failure rolls the unit back to
-- its own numbers. Custom goes field by field: a field the game does not take is rolled back and named, the
-- rest stay. Never follows damage or heals on a tick.
-- A second set (options.settings, options.request, options.tag, options.customOnly) holds the companions' own
-- numbers in files of its own: only game or custom, since they never copy a first unit.
-- What a unit brings in (its summons, its escorts) takes custom values too, through onSummon: they stay out of the counts and
-- warnings the app shows, and out of matching, which is between the units the player summons.
-- Damage comes from the level-1 values (character_stats.lua Stats.levelOne), so matching copies those too,
-- and a custom HP, Sha-Chi, attack or Sha-Chi damage scales its level-1 value by the same ratio unless the
-- player set that one as well.
local Attributes=require('character_stats')
local Match={}
local RESOURCES={{'Health','Health_Max'},{'Shachi','Shachi_Max'}}
local resources={Health='Health_Max',Shachi='Shachi_Max'}
local positive={Health=true,Shachi=true,Health_Max=true,Shachi_Max=true,Attack=true,ShachiAttack=true}
local strictlyPositive={Health=true,Health_Max=true,Shachi_Max=true,Attack=true}
-- Current values and the maximum that bounds each: custom writes maxima first and currents last, and a
-- maximum rolled back restores its current too.
local BOUND={Health='Health_Max',Shachi='Shachi_Max',Shield='Shield_Max',UltimateCharge='UltimateCharge_Max',
    UltimateChargeCount='UltimateChargeCount_Max',SpiritShadow='SpiritShadow_Max',Awakening='Awakening_Max'}
local CORE={'Health_Max','Shachi_Max','Attack','ShachiAttack'}
local MODES={GAME='game',MATCH='match',CUSTOM='custom'}
local LABEL={Health_Max='血量上限',Shachi_Max='杀气上限',Attack='攻击',ShachiAttack='削杀气'}
local SUMMON_LINES=30  -- log lines per setting; a unit that keeps summoning leaves the rest of the log readable
Match.core=CORE

function Match.new(options)
    local adapter=options.adapter or Attributes.new()
    local fields=options.fields or Attributes.fields
    local customFields=options.customFields or Attributes.allFields
    local levelOne=options.levelOne or Attributes.levelOne
    local levelOneFields=options.levelOneFields or Attributes.levelOneFields
    local isLevelOne={};for _,field in pairs(levelOne)do isLevelOne[field]=true end
    local log=options.log or function()end
    local fs=options.io or io
    local settings=options.path..'/'..(options.settings or 'stat-match-settings.tsv')
    local request=options.path..'/'..(options.request or 'stat-custom-request.tsv')
    local tag=options.tag or '[StatMatch]'
    local customOnly=options.customOnly==true
    local allowed={};for _,field in ipairs(customFields)do allowed[field]=true end
    local bound,bounded={},{}
    for current,max in pairs(BOUND)do bound[current]=max;bounded[max]=current end
    for _,field in ipairs(customFields)do if field:match('_Accumulation$') then bound[field]='Infliction_Max' end end
    local function phase(field)
        if isLevelOne[field] then return 1 end
        if bounded[field] or field=='Infliction_Max' then return 2 end
        if field=='Health_Min' or field=='Shachi_Min' then return 4 end
        return bound[field] and 5 or 3
    end
    local rank,clamps={},{}
    for i,field in ipairs(customFields)do
        rank[field]=phase(field)*(#customFields+1)+i
    end
    for field,limit in pairs(bound)do
        clamps[limit]=clamps[limit] or {}
        table.insert(clamps[limit],field)
    end
    for i,pair in ipairs(RESOURCES)do
        if not rank[pair[1]] then rank[pair[1]]=6*(#customFields+1)+i end
    end
    clamps.Health_Min={'Health'};clamps.Shachi_Min={'Shachi'}
    local self={mode='game',custom={},enabled=false,baseline=nil,matched=0,customized=0,failures=0,summons=0,owned=0,
        rejected={},message='按游戏数值'}
    local function readFile(path)
        local f=fs.open(path,'r');if not f then return nil end
        local text=f:read('*a');f:close();return text
    end
    -- "field\tvalue" lines; only known fields, finite values within the attribute's valid range.
    local function parse(body)
        local values,count={},0
        for line in (body or ''):gmatch('[^\n]+')do
            local field,raw=line:match('^([%w_]+)\t([^\t]+)$')
            local value=tonumber(raw)
            if not field or not allowed[field] then return nil,'未知属性 '..tostring(field or line) end
            if not Attributes.finite(value) then return nil,field..' 不是有效数字' end
            if (strictlyPositive[field] and value<=0) or (positive[field] and value<0) then return nil,field..' 必须大于 0' end
            if values[field]==nil then count=count+1 end
            values[field]=value
        end
        return values,count
    end
    local function encode(mode,custom)
        local lines={'StatMatchV2\t'..mode}
        for _,field in ipairs(customFields)do
            if custom[field]~=nil then lines[#lines+1]=field..'\t'..string.format('%.10g',custom[field]) end
        end
        return table.concat(lines,'\n')..'\n'
    end
    do
        local text=readFile(settings)
        if text=='StatMatchV1\t1\n' then self.mode='match'
        elseif type(text)=='string' then
            local mode,body=text:match('^StatMatchV2\t(%l+)\n(.*)$')
            local values=body and parse(body)
            if mode and values and (mode=='game' or (mode=='match' and not customOnly) or mode=='custom') then self.mode,self.custom=mode,values end
        end
        self.enabled=self.mode~='game'
        self.message=self.mode=='match' and '已开启，等待第一只可用战斗单位作为基准' or self.mode=='custom' and '自定义数值：之后召唤的单位按设定写入' or '按游戏数值'
    end
    local function count(custom)local n=0;for _ in pairs(custom)do n=n+1 end;return n end
    local function describe(custom)
        local parts={}
        for _,field in ipairs(CORE)do if custom[field] then parts[#parts+1]=LABEL[field]..'='..string.format('%.10g',custom[field]) end end
        local n=count(custom)
        if n>#parts then parts[#parts+1]='其他 '..(n-#parts)..' 项' end
        return #parts>0 and table.concat(parts,'、') or '无'
    end
    local function reset(reason)
        self.baseline=nil;self.matched=0;self.customized=0;self.failures=0;self.summons=0;self.rejected={}
        self.message=self.mode=='match' and ('等待首只可用战斗单位作为基准；'..reason)
            or self.mode=='custom' and ('自定义数值：'..describe(self.custom)..'；只影响之后的召唤')
            or '按游戏数值；只影响之后的召唤'
        log(tag..' 设定重置：'..reason..' 模式='..self.mode)
    end
    local function save(mode,custom)
        local text=encode(mode,custom)
        local file=fs.open(settings,'w')
        if not file then return false end
        local wrote=file:write(text);local closed=file:close()
        return wrote~=nil and wrote~=false and closed==true and readFile(settings)==text
    end
    local function switch(mode,custom,reason)
        if not save(mode,custom) then return {ok=false,message='数值设定保存未读回，未修改',spawned_count=0} end
        self.mode,self.custom=mode,custom;self.enabled=mode~='game'
        reset(reason)
        log(tag..' 设定读回 模式='..mode..' 自定义='..describe(custom))
        return {ok=true,message=self.message,spawned_count=0}
    end
    -- Old switch (toggle_stat_match): between the game's numbers and the first unit's.
    function self:toggle()
        return switch(self.mode=='game' and 'match' or 'game',self.custom,self.mode=='game' and '开关已开启' or '开关已关闭；场上单位保持当前数值')
    end
    -- GAME, MATCH or CUSTOM; CUSTOM reads the backend's request file written under `revision`.
    function self:setMode(token,revision)
        local mode=MODES[token]
        if customOnly and mode=='match' then mode=nil end
        if not mode then return {ok=false,message='数值设定只接受 '..(customOnly and 'GAME 或 CUSTOM' or 'GAME、MATCH 或 CUSTOM'),spawned_count=0} end
        local custom=self.custom
        if mode=='custom' then
            local rev,body=(readFile(request) or ''):match('^StatCustomV1\t(%S+)\n(.*)$')
            if not rev or rev~=revision then return {ok=false,message='没读到这次的自定义数值（可能已被更新的设定替换），未修改',spawned_count=0} end
            local values,n=parse(body)
            if not values then return {ok=false,message='自定义数值无效：'..tostring(n)..'，未修改',spawned_count=0} end
            if n==0 then return {ok=false,message='自定义数值是空的，未修改',spawned_count=0} end
            custom=values
        end
        return switch(mode,custom,mode=='custom' and '自定义数值已更新' or mode=='match' and '改为统一成第一只' or '改为按游戏数值')
    end
    function self:roster(units)
        self.owned=#units
        if not self.baseline then return end
        for _,unit in ipairs(units)do if unit.team~='companion' then return end end
        reset('擂台单位已全部清空')
    end
    local function writeAndRead(actor,field,base)
        if not Attributes.finite(base) or (positive[field] and base<0) or (strictlyPositive[field] and base<=0) then return nil,'无法在有效基础值范围内对齐 '..field end
        local ok,why=adapter:writeBase(actor,field,base)
        if not ok then return nil,why end
        return adapter:read(actor,field)
    end
    local function matchValue(actor,field,wanted)
        local before,why=adapter:read(actor,field);if not before then return false,why end
        if Attributes.close(before.current,wanted) then return true end
        local after;after,why=writeAndRead(actor,field,wanted)
        if not after then return false,why end
        if Attributes.close(after.current,wanted) then return true end
        -- Native ongoing modifiers can scale the base. Calibrate at most twice,
        -- with positive probes; never install a permanent override/health lock.
        local delta=after.base-before.base
        if math.abs(delta)<1e-6 then
            before=after
            after,why=writeAndRead(actor,field,after.base+math.max(0.01,math.abs(after.base)*0.01))
            if not after then return false,why end
            delta=after.base-before.base
        end
        local slope=math.abs(delta)>1e-6 and (after.current-before.current)/delta or 0
        if not Attributes.finite(slope) or slope<=1e-6 then return false,'原生覆盖/限值使属性无法对齐: '..field end
        local base=after.base+(wanted-after.current)/slope
        local final;final,why=writeAndRead(actor,field,base)
        if not final or not Attributes.close(final.current,wanted) then return false,why or ('最终属性未对齐: '..field) end
        return true
    end
    local function rollback(actor,original,touched)
        local ok=true
        local function restore(field)
            local before=adapter:read(actor,field)
            if before and Attributes.close(before.base,original[field].base) and Attributes.close(before.current,original[field].current) then return end
            local called=adapter:writeBase(actor,field,original[field].base)
            if not called then ok=false end
        end
        for i=#touched,1,-1 do
            local field=touched[i]
            if not resources[field] then restore(field) end
        end
        -- Restore the bounds first, otherwise the old health/shachi may be clamped
        -- against the temporary smaller maximum and never return to its snapshot.
        for _,field in ipairs({'Health','Shachi'})do restore(field) end
        for _,field in ipairs(touched)do
            local actual=adapter:read(actor,field)
            if not actual or not Attributes.close(actual.base,original[field].base) or not Attributes.close(actual.current,original[field].current) then ok=false end
        end
        return ok
    end
    -- Writes every target in order, reads all of them back and the core ones through the native
    -- getter too; on any failure the unit returns to its snapshot.
    local function apply(actor,unitPath,original,targets,ordered,label)
        local touched={};local failure
        for _,field in ipairs(ordered)do
            touched[#touched+1]=field
            local ok,reason=matchValue(actor,field,targets[field])
            if not ok then failure=reason;break end
        end
        if not failure then
            for _,field in ipairs(ordered)do
                local actual=adapter:read(actor,field)
                if not actual or not Attributes.close(actual.current,targets[field]) then failure='批次读回不一致: '..field;break end
            end
        end
        if not failure then
            for _,field in ipairs(CORE)do
                if targets[field]~=nil then
                    local actual=adapter:nativeValue(actor,field)
                    if not Attributes.close(actual,targets[field]) then failure='原生函数独立读回不一致: '..field;break end
                end
            end
        end
        if failure then
            -- Resource values may also change when a maximum is adjusted.
            for _,field in ipairs({'Health','Shachi'})do
                local found=false;for _,name in ipairs(touched)do if name==field then found=true end end
                if not found then touched[#touched+1]=field end
            end
            local restored=rollback(actor,original,touched)
            self.failures=self.failures+1;self.message=label..'失败：'..tostring(failure)..'；回滚读回='..tostring(restored)
            log(tag..' '..self.message..' unit='..tostring(unitPath))
            return {ok=false,message=self.message,rollback_verified=restored}
        end
        return nil
    end
    local function restoreField(actor,original,field)
        local entry=original[field]
        local now=adapter:read(actor,field)
        if now and Attributes.close(now.base,entry.base) and Attributes.close(now.current,entry.current) then return true end
        adapter:writeBase(actor,field,entry.base)
        now=adapter:read(actor,field)
        return now~=nil and Attributes.close(now.base,entry.base) and Attributes.close(now.current,entry.current)
    end
    -- Maxima, then the other fields, then the minimums, then current values. Each field is written, read back
    -- (field and native getter), and rolled back on its own if the game does not take it; a rolled-back
    -- maximum restores its current value as well.
    local function applyCustom(actor,unitPath,summon,values)
        values=values or self.custom
        local quiet=summon and self.summons>SUMMON_LINES
        local targets,ordered,derived,linked={},{},{},{}
        local original,failed,rejected,touched={},{},{},{}
        local function snapshot(field)
            if original[field]==nil then original[field]=adapter:read(actor,field) or false end
            return original[field]
        end
        local function add(field,value,parent)
            targets[field]=value;derived[field]=parent;ordered[#ordered+1]=field
        end
        local function reject(field,reason)
            local root=derived[field] or field
            if failed[root] then return end
            failed[root]=true
            rejected[#rejected+1]={field=root,reason=(root~=field and (field..' ') or '')..tostring(reason)}
        end
        -- A custom value moves its level-1 value by the same ratio, so the unit takes and deals hits to match.
        for field,value in pairs(values)do
            if allowed[field] then
                add(field,value)
                local lv1=levelOne[field]
                if lv1 and allowed[lv1] and values[lv1]==nil then
                    local own,base=snapshot(field),snapshot(lv1)
                    if not own or not base then reject(field,'联动属性不可读 '..lv1)
                    elseif own.current>0 or value==0 then
                        add(lv1,value==0 and 0 or base.current*value/own.current,field)
                        linked[lv1]=lv1..' '..string.format('%.6g',base.current)..'→'..string.format('%.6g',targets[lv1])
                    end
                end
            end
        end
        -- A new HP or Sha-Chi maximum comes with a full bar.
        for _,pair in ipairs(RESOURCES)do
            if targets[pair[2]]~=nil and targets[pair[1]]==nil then add(pair[1],targets[pair[2]],pair[2]) end
        end
        table.sort(ordered,function(a,b)return rank[a]<rank[b] end)
        for _,field in ipairs(ordered)do
            if not snapshot(field) then reject(field,'属性不可读') end
            for _,current in ipairs(clamps[field] or {})do
                if not snapshot(current) then reject(field,'受限当前值不可读 '..current) end
            end
        end
        for _,field in ipairs(ordered)do
            if not failed[derived[field] or field] then
                touched[field]=true
                local ok,reason=matchValue(actor,field,targets[field])
                if not ok then reject(field,reason) end
            end
        end
        local verified,restored={},true
        -- Rejection retires a requested value together with the fields derived only from it.
        -- Bounds can clamp other currents; restore them after the bounds, respecting any independent request.
        repeat
            local currents={}
            for _,field in ipairs(ordered)do
                if touched[field] and failed[derived[field] or field] then
                    touched[field]=nil
                    if bound[field] then currents[field]=true
                    elseif not restoreField(actor,original,field) then restored=false end
                    for _,current in ipairs(clamps[field] or {})do currents[current]=true end
                end
            end
            for field in pairs(currents)do
                if not touched[field] then
                    if not restoreField(actor,original,field) then restored=false end
                else
                    local ok,why=matchValue(actor,field,targets[field])
                    if not ok then reject(field,why) end
                end
            end
            verified={}
            local again=false
            for _,field in ipairs(ordered)do
                if touched[field] then
                    if not failed[derived[field] or field] then
                        local actual=adapter:read(actor,field)
                        local native=adapter:nativeValue(actor,field)
                        if actual and Attributes.close(actual.current,targets[field]) and Attributes.close(native,targets[field]) then
                            verified[#verified+1]=field
                        else reject(field,'写入后读回='..tostring(actual and actual.current)..' 原生='..tostring(native)) end
                    end
                    if failed[derived[field] or field] then again=true end
                end
            end
        until not again
        local appliedLinks={}
        for _,field in ipairs(verified)do if linked[field] then appliedLinks[#appliedLinks+1]=linked[field] end end
        if not summon then self.rejected={};for _,item in ipairs(rejected)do self.rejected[#self.rejected+1]=item.field end end
        for _,item in ipairs(quiet and {} or rejected)do
            log(tag..' 自定义未生效 '..item.field..' 目标='..string.format('%.10g',targets[item.field])
                ..' 方式='..(adapter.via and adapter:via(item.field) or '?')..' 原因='..item.reason..' unit='..tostring(unitPath))
        end
        if not restored then
            self.failures=self.failures+1
            local message='自定义数值失败：部分属性回滚未确认，单位保留供清理'
            if not summon then self.message=message end
            log(tag..' '..message..' unit='..tostring(unitPath)..' verified='..#verified..' rejected='..#rejected..' 回滚读回=false')
            return {ok=false,applied=#verified>0,message=message,rollback_verified=false,rejected=summon and rejected or self.rejected}
        end
        if summon then
            if not quiet then
                log(tag..' 召唤物或随行单位 自定义应用并读回 unit='..tostring(unitPath)..' verified='..#verified..'/'..#ordered..' rejected='..#rejected
                    ..' 回滚读回='..tostring(restored)..' '..describe(values)..(#appliedLinks>0 and (' 联动1级值：'..table.concat(appliedLinks,'、')) or '')
                    ..(self.summons==SUMMON_LINES and '；这个设定下之后的不再逐条记录' or ''))
            end
            return {ok=#verified>0,applied=#verified>0,rejected=rejected,rollback_verified=restored,
                message=#verified>0 and '自定义数值已应用并读回' or '自定义数值未生效，已恢复原值'}
        end
        if #verified==0 then
            self.failures=self.failures+1
            self.message='自定义数值失败：'..(rejected[1] and (rejected[1].field..' '..rejected[1].reason) or '没有可写入的属性')..'；回滚读回='..tostring(restored)
            log(tag..' '..self.message..' unit='..tostring(unitPath))
            return {ok=false,message=self.message,rollback_verified=restored}
        end
        self.customized=self.customized+1
        self.message='自定义数值已写入并读回 '..#verified..'/'..#ordered..' 项'..(#rejected>0 and ('；'..#rejected..' 项游戏没接受，已恢复原值') or '')
            ..'；已写入 '..self.customized..' 只'
        log(tag..' 自定义应用并读回 unit='..tostring(unitPath)..' verified='..#verified..'/'..#ordered
            ..' rejected='..#rejected..' 回滚读回='..tostring(restored)..' '..describe(values)
            ..(#appliedLinks>0 and (' 联动1级值：'..table.concat(appliedLinks,'、')) or ''))
        return {ok=true,applied=true,message=self.message,rejected=self.rejected}
    end
    function self:captureCustom()
        local values={}
        if self.mode=='custom' then for field,value in pairs(self.custom)do values[field]=value end end
        return values
    end
    function self:applyCaptured(actor,path,values)
        if not next(values) then return {ok=true} end
        return applyCustom(actor,path,false,values)
    end
    function self:onSpawn(actor,unitPath)
        if self.mode=='game' then return {ok=true,message='按游戏数值'} end
        if self.mode=='custom' then
            if next(self.custom)==nil then return {ok=true,message='自定义数值为空'} end
            return applyCustom(actor,unitPath)
        end
        local original,why=adapter:snapshot(actor)
        if not original then
            self.message='未写入数值：'..tostring(why)
            log(tag..' '..self.message..' unit='..tostring(unitPath))
            return {ok=false,message=self.message,rollback_verified=true}
        end
        local targets,ordered={},{}
        if not self.baseline then
            local snapshot={}
            for _,field in ipairs(fields)do snapshot[field]=original[field].current end
            for _,field in ipairs(levelOneFields)do snapshot[field]=original[field].current end
            self.baseline={unit=unitPath,values=snapshot}
            self.message='已读取首只单位的出生属性，后续召唤按此对齐'
            log(tag..' 基准已捕获 unit='..tostring(unitPath)..' HPmax='..snapshot.Health_Max..' ShachiMax='..snapshot.Shachi_Max
                ..' Attack='..snapshot.Attack..' ShachiAttack='..snapshot.ShachiAttack..' fields='..#fields
                ..' 1级值 HP='..tostring(snapshot.Health_Max_Lv1)..' Attack='..tostring(snapshot.Attack_Lv1))
            return {ok=true,baseline=true,message=self.message}
        end
        for _,field in ipairs(levelOneFields)do targets[field]=self.baseline.values[field];ordered[#ordered+1]=field end
        for _,field in ipairs(fields)do targets[field]=self.baseline.values[field];ordered[#ordered+1]=field end
        for _,pair in ipairs(RESOURCES)do targets[pair[1]]=targets[pair[2]];ordered[#ordered+1]=pair[1] end
        local failed=apply(actor,unitPath,original,targets,ordered,'数值统一')
        if failed then return failed end
        self.matched=self.matched+1
        self.message='后续单位出生属性已读回一致；已有单位不会跟随基准的残血变化'
        log(tag..' 应用并读回 unit='..tostring(unitPath)..' baseline='..self.baseline.unit..' verified='..#ordered..'/'..#ordered
            ..' HP='..targets.Health..' Shachi='..targets.Shachi..' Attack='..targets.Attack..' ShachiAttack='..targets.ShachiAttack
            ..' 1级值 HP='..tostring(targets.Health_Max_Lv1)..' Attack='..tostring(targets.Attack_Lv1))
        return {ok=true,applied=true,message=self.message}
    end
    -- A unit that comes with another or that one summons: the custom values if there are any, nothing else.
    function self:onSummon(actor,unitPath)
        if self.mode~='custom' or next(self.custom)==nil then return {ok=true,message='不写入'} end
        self.summons=self.summons+1
        return applyCustom(actor,unitPath,true)
    end
    function self:status()
        local values=self.baseline and self.baseline.values or {}
        return {enabled=self.enabled,mode=self.mode,baseline_unit=self.baseline and self.baseline.unit or '',matched=self.matched,
            customized=self.customized,failures=self.failures,message=self.message,
            health=values.Health_Max,shachi=values.Shachi_Max,attack=values.Attack,shachi_attack=values.ShachiAttack,field_count=#fields,
            custom_count=count(self.custom),custom=self.custom,custom_fields=#customFields,rejected=self.rejected}
    end
    return self
end
return Match
