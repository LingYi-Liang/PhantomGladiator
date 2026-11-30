-- Install the placed healer's native AIScript on one fully activated, mod-owned party.
-- The six tagged offering spawners and three combat guards come from the original encounter.
local U=require('ue_observe')
local Ritual={}
local SCRIPT='/PBZCombatAsset/Prototypes/AI/AIScript_Sacrifice.AIScript_Sacrifice_C'
local OFFER='CharacterState.AIState.Sacrifice.Offering'
local HOLD='CharacterState.AIState.CanNotMove'
local OVERRIDE='GameplayEvent.AI.OverrideCombatStateMachineConfig'
local UTILS='/Script/SGameUtils.Default__AbilityUtils'
local GAS='/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary'
local SYSTEM='/Script/Engine.Default__KismetSystemLibrary'
local ANIMATION='/PBZCombatAsset/Prototypes/Abilities/GA_RitualistPassive.GA_RitualistPassive_C'
local MONTAGES='/HuaShira/Characters/Monster/MadDocter/Anim/Montage/'

local function same(a,b)local k=U.key(a);return k~=nil and k==U.key(b) end
local function offerings(script)
    local map=U.field(script,'Offerings');local result={}
    if U.kind(map)=='TMap' then
        local ok=pcall(function()map:ForEach(function(k)local key=U.key(U.unwrap(k));if key then result[key]=true end end)end)
        if ok then return result end
    elseif type(map)=='table' then
        for actor in pairs(map)do local key=U.key(actor);if key then result[key]=true end end
        return result
    end
end
local function writeScripts(o,ai,rows)
    if not U.valid(ai) or not o.writeScripts(ai,rows) then return false end
    local current=U.array(U.field(ai,'SpawnedAIScripts'))
    if not current or #current~=#rows then return false end
    for i,v in ipairs(rows)do if not same(v,current[i])then return false end end
    return true
end
function Ritual.new(r,config,o)
    local self={};local leader=r.rows[1].actor
    local script,ai,initialized,ready,nextCheck,rollbackScripts,timerStarted
    local marked,armed,byKey={}, {},{}
    local controls,controlTags={},{}
    local recovered=0
    local poseTries,nextPose,poseState,landAt=0,nil,nil,nil
    local disable='AI.DisableCombatAI'
    local ignoreHits='CharacterState.Stand.IgnoreAllHits'
    local get,call,asset,tag=o.get,o.call,o.asset,o.tag
    local function own(row)return o.owned(row.actor,row.name,r) and same(U.field(row.actor,'MobGroup'),r.group) end
    local function count(actor,name)return get(U.field(actor,'AbilitySystemComponent'),'GetGameplayTagCount',tag(name)) end
    local function poseLog(state,montage)
        if poseState==state then return end
        poseState=state
        local mesh=U.field(leader,'Mesh');local lowest
        if o.ground and own(r.rows[1]) then
            local ignored={}
            for _,row in ipairs(r.rows)do if U.valid(row.actor) then ignored[#ignored+1]=row.actor end end
            for _,bone in ipairs({'foot_l','foot_r'})do
                local socket=o.fname(bone)
                if get(mesh,'DoesSocketExist',socket)==true then
                    local p=get(mesh,'GetSocketLocation',socket)
                    if p and type(p.X)=='number' and type(p.Y)=='number' and type(p.Z)=='number' then
                        local ground=o.ground(r.world,p.X,p.Y,p.Z+30,0,ignored)
                        if type(ground)=='number' then lowest=math.min(lowest or math.huge,p.Z-ground) end
                    end
                end
            end
        end
        o.log('[HealerRitual] '..state..' 本体='..r.rows[1].name..' 动作='..(o.pathOf(montage) or '未读到')
            ..' 脚骨至地面='..(lowest and string.format('%.1fcm',lowest) or '未读到'))
    end
    local function watchPose(now)
        if not nextPose then nextPose=now+.75;return end
        if now<nextPose then return end
        nextPose=now+2
        local anim=get(U.field(leader,'Mesh'),'GetAnimInstance')
        local readable,montage=call(anim,'GetCurrentActiveMontage')
        if not readable then return end
        if U.valid(montage) then
            local path=o.pathOf(montage) or ''
            local clip=path:sub(#MONTAGES+1):match('^([^%.]+)%.')
            if path:sub(1,#MONTAGES)==MONTAGES and clip and (clip=='MadDoctors_Show_Loop_Montage' or clip:match('^MadDoctors_Show_[LR]+_')) then
                poseLog(path:find('_Loop_Montage',1,true) and '原版悬空循环播放中' or '原版祭阵起落动作播放中',montage)
            end
            return
        end
        if (count(leader,HOLD) or 0)<=0 or (count(leader,'Ability.Action') or 0)>0
            or ((count(leader,'CharacterState.AIState.Sacrifice.HasOffering.L') or 0)<=0
            and (count(leader,'CharacterState.AIState.Sacrifice.HasOffering.R') or 0)<=0) then return end
        poseLog('有祭品，悬空动作尚未读回',nil)
        if poseTries>=2 then return end
        local cls=U.field(script,'RitualistAnimation')
        local asc=U.field(leader,'AbilitySystemComponent')
        local specs=U.array(U.struct(U.field(asc,'ActivatableAbilities'),'Items'))
        if o.pathOf(cls)~=ANIMATION or not specs then return end
        for _,spec in ipairs(specs)do
            if same(get(U.struct(spec,'Ability'),'GetClass'),cls) then
                local active=U.struct(spec,'ActiveCount')
                if active==0 then
                    poseTries=poseTries+1;call(asc,'TryActivateAbilityByClass',cls,false)
                elseif type(active)=='number' and active>0 then
                    for _,field in ipairs({'NonReplicatedInstances','ReplicatedInstances'})do
                        for _,inst in ipairs(U.array(U.struct(spec,field)) or {})do
                            if same(get(inst,'GetClass'),cls) and same(get(inst,'GetAvatarActorFromActorInfo'),leader)
                                and U.field(inst,'bIsActive')==true then
                                poseTries=poseTries+1;call(inst,'Try Update Sacrifice Animation');return
                            end
                        end
                    end
                end
                return
            end
        end
        poseTries=poseTries+1;call(asc,'K2_GiveAbilityAndActivateOnce',cls,0,-1)
    end
    local function disarm()
        local ok=true
        for row in pairs(armed)do
            if not U.valid(row.helper) or (o.owned(row.helper,row.helperName,r) and o.set(row.helper,'ShouldSpawn',false)) then armed[row]=nil else ok=false end
        end
        return ok
    end
    local function prepareOffering(row)
        local sp=row.helper
        if not own(row) or not o.owned(sp,row.helperName,r) or not same(get(sp,'GetPawn'),row.actor)
            or U.field(sp,'InitialSpawn')~=false or U.field(sp,'AutoRespawnOnDead')~=false
            or U.field(sp,'ShouldSpawn')~=false then return false end
        if not o.setSpawnTag(sp,OFFER) then return false end
        local control={base={},asc=U.field(row.actor,'AbilitySystemComponent')}
        for _,name in ipairs(controlTags) do
            local n=count(row.actor,name)
            if type(n)~='number' then return false end
            control.base[name]=n
        end
        controls[row]=control
        local before=count(row.actor,OFFER)
        if type(before)~='number' then return false end
        if before==0 then
            marked[row]=true
            if not call(asset(UTILS),'AddLooseGameplayTag',row.actor,tag(OFFER),false) or count(row.actor,OFFER)~=1 then return false end
        end
        armed[row]=true
        return o.set(sp,'ShouldSpawn',true)
    end
    function self:start()
        if script or not own(r.rows[1]) then return false,'神医本体或重复初始化未通过' end
        ai=o.aiOf(leader)
        local controller=U.field(ai,'AIController')
        if not same(U.field(ai,'Pawn'),leader) or not same(U.field(controller,'Pawn'),leader) then return false,'神医控制器尚未就绪' end
        local cls=asset(SCRIPT,true);local scripts=U.array(U.field(ai,'SpawnedAIScripts'))
        if not scripts or get(cls,'IsAnyClass')~=true or o.pathOf(cls)~=SCRIPT then return false,'原版祭祀脚本未就绪' end
        for _,other in ipairs(scripts)do
            if not U.valid(other) or same(get(other,'GetClass'),cls) then return false,'已有祭祀脚本或脚本名单不完整' end
        end
        local made,value=pcall(o.construct,cls,ai,o.fname('PG_HealerRitual_'..r.rows[1].key),0x40)
        if not made or not same(get(value,'GetOuter'),ai) or not same(get(value,'GetClass'),cls) then return false,'未能创建角色自己的祭祀脚本' end
        script=value
        local tags=U.array(U.struct(U.field(script,'OfferingTags'),'GameplayTags')) or {}
        local seen={}
        for _,entry in ipairs(tags) do
            local name=o.text(U.struct(entry,'TagName'))
            if not name or seen[name] then return false,'未读到完整的祭品状态名单' end
            seen[name]=true;controlTags[#controlTags+1]=name
        end
        if not seen[disable] or not seen[ignoreHits] then return false,'未确认原版祭品的战斗保护标记' end
        for i,row in ipairs(r.rows)do
            if config.offerings[i] then
                byKey[row.key]=row
                if not prepareOffering(row) then return false,'祭品出生器或角色标记未读回' end
            end
        end
        rollbackScripts={table.unpack(scripts)}
        scripts[#scripts+1]=script
        if not writeScripts(o,ai,scripts) then return false,'原生 AI 脚本登记失败' end
        rollbackScripts=nil
        initialized=true
        local started=call(script,'Init',ai)
        timerStarted=get(asset(SYSTEM),'K2_IsTimerActiveHandle',script,U.field(script,'RitualTimer'))==true
        if started then started=call(script,'PostInitialize') end
        timerStarted=timerStarted or get(asset(SYSTEM),'K2_IsTimerActiveHandle',script,U.field(script,'RitualTimer'))==true
        local closed=disarm()
        if not started or not closed or not same(U.field(script,'Pawn'),leader) then return false,'原版仪式初始化未确认' end
        local bound=offerings(script)
        if not bound then return false,'原版祭品名单未读回' end
        for k in pairs(bound)do
            local row=byKey[k]
            if not row then return false,'原版仪式选中了组外角色' end
            controls[row].accepted=true
        end
        for k in pairs(byKey)do if not bound[k] then return false,'原版仪式未接收本组六名祭品' end end
        local timer=U.field(script,'RitualTimer')
        if (count(leader,HOLD) or 0)<=0 or get(asset(SYSTEM),'K2_IsTimerActiveHandle',script,timer)~=true then
            return false,'原版仪式状态或吸血计时器未读回'
        end
        ready=true;o.log('[HealerRitual] 祭品=6 护卫=3 原生治疗计时器=true 本体='..r.rows[1].name)
        return true
    end
    local function resume(row)
        if (o.hp(row.actor) or 0)>0 then
            local event=tag(OVERRIDE)
            call(asset(GAS),'SendGameplayEventToActor',row.actor,event,{EventTag=event,Instigator=row.actor})
        end
    end
    -- Native Deinitialize Sacrifice clears its actor map without calling RemoveOffering.
    -- Both original suppression tags must still be present on the very same owned ASC.
    local function releaseOrphan(row,control)
        if not control.accepted or not own(row) or not same(U.field(row.actor,'AbilitySystemComponent'),control.asc) then return true end
        if not control.releasing then
            for _,name in ipairs({disable,ignoreHits}) do
                local before=control.base[name]
                local current=count(row.actor,name)
                if not before or type(current)~='number' or current<=before then return true end
            end
            control.releasing=true
        end
        for name,before in pairs(control.base) do
            local n=count(row.actor,name)
            if type(n)~='number' then return false end
            if n>before then
                if not call(asset(UTILS),'RemoveLooseGameplayTag',row.actor,tag(name),false) then return false end
                control.base[name]=nil
                if count(row.actor,name)~=n-1 then return false end
            else control.base[name]=nil end
        end
        resume(row);recovered=recovered+1
        return true
    end
    function self:hiddenLeader(actor)
        return ready and same(actor,leader) and own(r.rows[1]) and (count(leader,'AI.Hatred.CanNotBeHatred') or 0)>0
            and (count(leader,'CharacterState.Unselectable.Force.Hide') or 0)>0
    end
    function self:holds(actor)
        if not ready then return false end
        if same(actor,leader) then return (count(leader,HOLD) or 0)>0 end
        local row=byKey[U.key(actor)]
        return row~=nil and own(row) and (count(actor,'AI.DisableCombatAI') or 0)>0
    end
    function self:stop()
        ready=false
        if not disarm() then return false end
        if rollbackScripts and U.valid(ai) then
            if not writeScripts(o,ai,rollbackScripts) then return false end
            rollbackScripts=nil
        end
        local registered=false
        if initialized and U.valid(script) and U.valid(ai) and same(get(script,'GetOuter'),ai) then
            local entries=U.array(U.field(ai,'SpawnedAIScripts'))
            if not entries then return false end
            for _,entry in ipairs(entries) do
                if same(entry,script) then registered=true;break end
            end
        end
        local ours=registered and same(U.field(script,'Pawn'),leader) and same(U.field(ai,'Pawn'),leader) and own(r.rows[1])
        if ours then
            local bound=offerings(script)
            for k,row in pairs(byKey)do
                if bound and bound[k] and own(row) then
                    if not call(script,'RemoveOffering',row.actor) then return false end
                    controls[row]=nil
                    resume(row)
                end
            end
            if (o.hp(leader) or 0)>0 and (count(leader,HOLD) or 0)>0 then call(script,'FinishSacrifice') end
        end
        if registered and (ours or not U.valid(U.field(script,'Pawn'))) and not call(script,'Deinit') then return false end
        initialized=false
        if timerStarted and U.valid(script) then
            local handle=U.field(script,'RitualTimer');local system=asset(SYSTEM)
            local active=get(system,'K2_IsTimerActiveHandle',script,handle)
            if active==true then
                call(system,'K2_ClearAndInvalidateTimerHandle',script,handle)
                active=get(system,'K2_IsTimerActiveHandle',script,handle)
            end
            if active~=false then return false end
            timerStarted=false
        end
        if U.valid(ai) and U.valid(script) then
            local current=U.array(U.field(ai,'SpawnedAIScripts'))
            if not current then return false end
            local keep={};for _,s in ipairs(current)do if not same(s,script) then keep[#keep+1]=s end end
            if #keep~=#current and not writeScripts(o,ai,keep) then return false end
        end
        for row,control in pairs(controls) do
            if not releaseOrphan(row,control) then return false end
            controls[row]=nil
        end
        for row in pairs(marked)do
            if own(row) then
                local before=count(row.actor,OFFER)
                if type(before)~='number' then return false end
                if before>0 and (not call(asset(UTILS),'RemoveLooseGameplayTag',row.actor,tag(OFFER),false)
                    or count(row.actor,OFFER)~=before-1) then return false end
            end
            marked[row]=nil
        end
        if recovered>0 then
            o.log('[HealerRitual] 原生名单已释放，读回并解除本次祭阵残留状态的队员='..recovered)
            recovered=0
        end
        script=nil;return true
    end
    function self:tick(now)
        if landAt and now>=landAt then
            landAt=nil
            if own(r.rows[1]) and (o.hp(leader) or 0)>0 then
                poseLog('祭品耗尽后复核',get(get(U.field(leader,'Mesh'),'GetAnimInstance'),'GetCurrentActiveMontage'))
            end
        end
        if not ready or now<(nextCheck or 0) then return end
        nextCheck=now+1
        local bound=offerings(script)
        if not own(r.rows[1]) or (count(leader,'CharacterState.Dead') or 0)>0 or not same(U.field(script,'Pawn'),leader)
            or (bound and not next(bound)) then
            local last=bound and not next(bound) and own(r.rows[1]) and (o.hp(leader) or 0)>0
            if not self:stop() then ready=true elseif last then landAt=now+4 end
            return
        end
        if bound and next(bound) then watchPose(now) end
        for k,row in pairs(byKey)do
            if bound and bound[k] and own(row) and (o.hp(row.actor) or 1)<=0 and (count(row.actor,'CharacterState.Dead') or 0)>0 then
                if row.deadAt and now-row.deadAt>=1 and (row.deathRequests or 0)<2 and same(get(row.helper,'GetPawn'),row.actor) then
                    row.deathRequests=(row.deathRequests or 0)+1
                    call(script,'OnOfferingDead',row.helper)
                end
                row.deadAt=row.deadAt or now
            else row.deadAt=nil end
        end
    end
    return self
end
return Ritual
