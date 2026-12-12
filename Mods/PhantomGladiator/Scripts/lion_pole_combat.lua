-- Scoped NPC control for a verified pole seat. The original projectile owns damage and hit reactions.
local U=require('ue_observe')
local Combat={}
local AI='/Script/SGameAI.Default__SGameAIFunctionLibrary'
local MESH='/Script/Engine.SkeletalMeshComponent'
local HEAD='/HuaShira/Characters/Monster/DaTouWaWa/HouHouHou/HouHouHou_Head.HouHouHou_Head'
local FIRE='/PBZCombatAsset/ActorData/Players/Hun/Abilities/LionHeadHouHouHou/BulletData_Hun_LionDanceHead_FireBall.BulletData_Hun_LionDanceHead_FireBall'
local BULLET_PACKAGE='/PBZCombatAsset/ActorData/Mobs/LionDancer/BP_Bullet_LionDancer_FlameBall_Small'
local BULLET=BULLET_PACKAGE..'.BP_Bullet_LionDancer_FlameBall_Small_C'
local POSE_DIR='/HuaShira/Characters/EliteBoss/LionDancer_P2/Hun_Anim/B/'
local SHOOT=POSE_DIR..'Hun_LionHead_B_Attack_R.Hun_LionHead_B_Attack_R'
local FIRST_HOP=POSE_DIR..'Hun_LionHead_B_Dodge_F_R.Hun_LionHead_B_Dodge_F_R'
local HOP=POSE_DIR..'Hun_LionHead_B_Battle_Walk_Fwd_R.Hun_LionHead_B_Battle_Walk_Fwd_R'
local IDLE=POSE_DIR..'Hun_LionHead_B_Battle_Idle_R.Hun_LionHead_B_Battle_Idle_R'
local HEAD_TAG='CharacterState.HasTempWeapon.HouHouHouHead'
local POLE_TAG='CharacterState.AbilityState.LionDancer.OnPole'
local ABILITY_UTILS='/Script/SGameUtils.Default__AbilityUtils'
local ABILITY='/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary'
local SWITCH='GameplayEvent.Ability.Action.TempWeapon.ForceSwitch'
-- GA_StandingOnPole's two shot timelines share the release, combo and idle transitions.
local LAUNCH_FRAME,COMBO_FRAME,IDLE_FRAME=0.990279,1.2846,2.1763
-- Native Dodge_F_01, Dodge_L_01 and Dodge_R_02 combine pole movement and firing.
-- Only SecondTime enables the extra release on the forward and left variants.
local POLE_OPENERS={
    LionDancer_P2_Pole_Walk_Fwd_01_Montage={first=.908,extra=1.740,length=2.886636},
    LionDancer_P2_Pole_Walk_Left_Montage={first=.836,extra=1.497,length=2.166667},
    LionDancer_P2_Pole_Walk_Right_B_Montage={first=.662,length=1.90},
}
local HOP_LEFT=POSE_DIR..'Hun_LionHead_B_Battle_Walk_Fwd_L.Hun_LionHead_B_Battle_Walk_Fwd_L'
local IDLE_LEFT=POSE_DIR..'Hun_LionHead_B_Battle_Idle_L.Hun_LionHead_B_Battle_Idle_L'
local SHOOT_LEFT=POSE_DIR..'Hun_LionHead_B_Attack_L.Hun_LionHead_B_Attack_L'
local PAUSE_REASON='PhantomGladiator lion pole'

local function call(object,method,...)
    if not U.valid(object) then return false end
    local ok,value=pcall(function(target,key,...)return target[key](target,...)end,object,method,...)
    return ok,U.unwrap(value)
end
local function same(a,b)
    local key=U.key(a)
    return key~=nil and key==U.key(b)
end
local function transform(at,pitch,yaw)
    local cp,sp,cy,sy=math.cos(pitch/2),math.sin(pitch/2),math.cos(yaw/2),math.sin(yaw/2)
    return {Translation=at,Rotation={X=sp*sy,Y=-sp*cy,Z=cp*sy,W=cp*cy},Scale3D={X=1,Y=1,Z=1}}
end

function Combat.new(options)
    local self={}
    local reaction=require('lion_pole_reaction').new(options)
    local find=options.find or StaticFindObject
    local load=options.load or LoadAsset
    local name=options.fname or FName
    local function say(text)options.log('[LionPoleCombat] '..text)end
    local function live(actor,world)
        return U.inWorld(actor,world) and not options.isDestroying(actor)
    end
    local function object(path)
        local ok,value=pcall(find,path)
        if not ok or not U.valid(value) then ok,value=pcall(load,path) end
        if not ok or not U.valid(value) then ok,value=pcall(find,path) end
        return ok and U.valid(value) and value or nil
    end
    local function brainOf(actor)
        return U.field(U.field(actor,'Controller'),'BrainComponent')
    end
    local function paused(brain)
        local ok,value=call(brain,'IsPaused')
        if ok and type(value)=='boolean' then return value end
    end
    local function matches(bullet,seat,control)
        return live(bullet,seat.world) and same(U.field(bullet,'BulletOwnerAvatar'),seat.actor)
            and same(U.field(bullet,'BulletData'),control.data)
    end
    local function stopPose(control)
        if not control.pose then return true end
        if not control.pose:stop() then return false end
        control.pose=nil
        control.clip=nil
        return true
    end
    local function headCount(actor)
        local ok,count=call(U.field(actor,'AbilitySystemComponent'),'GetGameplayTagCount',{TagName=name(HEAD_TAG)})
        return ok and type(count)=='number' and count or nil
    end
    local function poleCount(asc)
        local ok,count=call(asc,'GetGameplayTagCount',{TagName=name(POLE_TAG)})
        return ok and type(count)=='number' and count>=0 and count or nil
    end
    local function arenaDuel(seat)
        local source=seat.source
        return source and source.field==false and (source.team=='red' or source.team=='blue')
            and seat.confirmed==true and seat.duelHadSupport==true
    end
    local function enablePoseHits(seat)
        local c=seat.combat
        local pose=c and c.pose
        if not arenaDuel(seat) or not c.tagReady or not same(seat.actor,seat.carrier) or not pose
            or c.hitPose==pose or type(pose.enablePoleHits)~='function' then return end
        c.hitPose=pose
        pcall(pose.enablePoleHits,pose)
    end
    -- The challenger is armed before takeoff. The boss checks the actual opponent's
    -- tag when its pole cluster resumes, so offer it only after the floor is confirmed.
    function self:confirmLanding(seat,now)
        local control=seat.combat
        if not seat.confirmed then return false end
        if not seat.pickup or not seat.pickup.planned or not control or not control.nativeHead then return true end
        if control.checkAt and now<control.checkAt then return control.tagReady end
        control.checkAt=now+1
        control.tagReady=false
        if (headCount(seat.actor) or 0)<=0 then return false end
        local asc=U.field(seat.actor,'AbilitySystemComponent')
        local count=poleCount(asc)
        if count==nil then return false end
        if count>0 then control.tagReady=true;enablePoseHits(seat);return true end
        control.poleTag=nil
        local utils=object(ABILITY_UTILS)
        local added=call(utils,'AddLooseGameplayTag',seat.actor,{TagName=name(POLE_TAG)},false)
        local after=poleCount(asc)
        if added and (after==nil or after>0) then control.poleTag={asc=asc,utils=utils} end
        if not control.reportAt or now>=control.reportAt or (after and after>0) then
            say('已落桩挑战者通知原版舞狮选招 actor='..seat.key..' 桩标签读回='..tostring(after))
            control.reportAt=now+10
        end
        control.tagReady=after~=nil and after>0
        if control.tagReady then enablePoseHits(seat) end
        return control.tagReady
    end
    local function restorePoleTarget(seat,control)
        local record=control.poleTag
        if not record or not live(seat.actor,seat.world) then return true end
        local asc=U.field(seat.actor,'AbilitySystemComponent')
        if not U.valid(asc) then
            local hp=options.hp(seat.actor)
            return not U.valid(record.asc) or type(hp)=='number' and hp<=0
        end
        if not same(asc,record.asc) then return true end
        local before=poleCount(record.asc)
        if before==nil then return false end
        if before==0 or record.expected and before<=record.expected then control.poleTag=nil;return true end
        if record.expected then return false end
        local removed=call(record.utils,'RemoveLooseGameplayTag',seat.actor,{TagName=name(POLE_TAG)},false)
        local after=poleCount(record.asc)
        if after and after<before then control.poleTag=nil;return true end
        if removed and after==nil then record.expected=before-1 end
        return false
    end
    local function weaponsOf(actor)
        return U.field(actor,'Character Weapons Component')
    end
    local function currentWeapon(weapons,slot)
        local ok,index=call(weapons,'GetCurrentWeaponIndex',slot,false)
        return ok and type(index)=='number' and index or nil
    end
    local function weaponConfig(weapons,slot,index)
        local out={}
        if type(index)~='number' or index<0 or not call(weapons,'GetSlotWeapon',slot,index,out) then return nil end
        return U.key(out.WeaponConfig)
    end
    function self:captureWeapon(actor,world)
        if not live(actor,world) or headCount(actor)~=0 then return nil end
        local weapons=weaponsOf(actor)
        local slot={TagName=name('Weapon.Slot.Main')}
        local index=currentWeapon(weapons,slot)
        return {actor=actor,world=world,weapons=weapons,weaponKey=U.key(weapons),asc=U.field(actor,'AbilitySystemComponent'),
            slot=slot,index=index,config=weaponConfig(weapons,slot,index),attempts=0}
    end
    local function sameEquipment(record)
        local asc=U.field(record.actor,'AbilitySystemComponent')
        if not U.valid(asc) then return nil end
        if not same(asc,record.asc) then return false end
        local key=U.key(weaponsOf(record.actor))
        if record.weaponKey and not key then return nil end
        return key==record.weaponKey
    end
    function self:observeWeapon(record)
        if not record or record.tempConfig or not live(record.actor,record.world) or not sameEquipment(record)
            or (headCount(record.actor) or 0)<=0 then return end
        local index=currentWeapon(record.weapons,record.slot)
        local config=weaponConfig(record.weapons,record.slot,index)
        if index and (index~=record.index or record.config and config and record.config~=config) then
            -- Native equipment can arrive a tick after its tag. Once a different slot was
            -- observed, a subsequent switch is not evidence for replacing that observation.
            if not record.tempIndex then record.tempIndex=index end
            if index==record.tempIndex then record.tempConfig=config end
        end
    end
    local function weaponState(record)
        local index=currentWeapon(record.weapons,record.slot)
        local config=weaponConfig(record.weapons,record.slot,index)
        if record.config and index==record.index and config==record.config then return 'original',index end
        if index==nil then return (record.index~=nil or record.tempIndex~=nil) and 'unreadable' or 'native',index end
        if record.config and index==record.index and not config then return 'unreadable',index end
        if record.tempIndex and index~=record.tempIndex and index~=record.index then return 'foreign',index end
        if record.tempConfig then
            if not config then return 'unreadable',index end
            if index==record.tempIndex and config==record.tempConfig then return 'head',index end
            return 'foreign',index
        end
        if config and record.config and not record.tempIndex then return 'foreign',index end
        return 'native',index
    end
    function self:restoreWeapon(record)
        if not record then return true end
        local now=(options.now or os.clock)()
        if type(now)~='number' or now~=now then return false end
        -- Stop/clear and the support loop may ask again in the same frame. During backoff,
        -- still notice a native exit or another mod's equipment change within half a second.
        if record.retryAt and now<record.retryAt and record.checkedAt and now>=record.checkedAt and now-record.checkedAt<0.5 then return false end
        record.checkedAt=now
        if not live(record.actor,record.world) then return true end
        local actor=record.actor
        local hp=options.hp(actor)
        if type(hp)=='number' and hp<=0 then return true end
        local equipment=sameEquipment(record)
        if equipment~=true then return equipment==false end
        local count=headCount(actor)
        local state,index=weaponState(record)
        if state=='foreign' then return true end
        if not count or state=='unreadable' then return false end
        local canRestore=state=='head' and index~=record.index and record.config~=nil
        if canRestore then
            local originalConfig=weaponConfig(record.weapons,record.slot,record.index)
            if not originalConfig then return false end
            if originalConfig~=record.config then return true end
        end
        if count==0 and not canRestore then return true end
        if now<(record.retryAt or 0) then return false end
        record.attempts=record.attempts+1
        record.retryAt=now+0.5*2^math.min(record.attempts-1,5)
        if canRestore then call(record.weapons,'SetCurrentWeapon',record.slot,record.index) end
        equipment=sameEquipment(record)
        if equipment~=true then return equipment==false end
        state,index=weaponState(record)
        if state=='foreign' then return true end
        if state=='unreadable' then return false end
        local after=headCount(actor)
        -- The native temporary-weapon ability can own the head without exposing a main-slot item.
        if after and after>0 then
            call(object(ABILITY),'SendGameplayEventToActor',actor,{TagName=name(SWITCH)},{})
            equipment=sameEquipment(record)
            if equipment~=true then return equipment==false end
            after=headCount(actor)
            state,index=weaponState(record)
        end
        say('狮头退出读回 actor='..tostring(U.key(actor))..' 尝试='..record.attempts
            ..' 武器槽='..tostring(index)..' 狮头标签='..tostring(after))
        return state=='foreign' or after==0 and (state=='original' or state=='native' or not canRestore and state=='head')
    end
    function self:release(seat)
        local control=seat.combat
        if not control then return true end
        local restored=stopPose(control)
        restored=restorePoleTarget(seat,control) and restored
        control.volley=nil
        for _,bullet in ipairs(control.inFlight or {}) do
            if matches(bullet,seat,control) then
                local state=U.field(bullet,'BulletStatus')
                if state==1 or state==2 then call(bullet,'Deactivate',0.0) end
                if matches(bullet,seat,control) and U.field(bullet,'BulletStatus')~=3 then restored=false end
            end
        end
        if U.valid(control.head) then
            local _,destroying=call(control.head,'IsBeingDestroyed')
            if destroying~=true then call(control.head,'K2_DestroyComponent',control.head) end
            local _,after=call(control.head,'IsBeingDestroyed')
            restored=(not U.valid(control.head) or after==true) and restored
        end
        for _,record in ipairs(control.brains)do
            if record.changed and live(record.actor,seat.world) and same(brainOf(record.actor),record.brain) then
                if paused(record.brain)==true then call(control.ai,'ResumeLogic',record.brain,PAUSE_REASON) end
                if paused(record.brain)~=false then restored=false else record.changed=false end
            end
        end
        if restored then seat.combat=nil end
        say('退出狮头模式 actor='..seat.key..' 动画、狮头及AI恢复读回='..tostring(restored))
        return restored
    end
    local function createHead(seat,control,headAsset,meshClass)
        local mesh=U.field(seat.actor,'Mesh')
        local root=U.field(seat.actor,'RootComponent')
        if not U.valid(root) then return false end
        local _,hand=call(mesh,'DoesSocketExist',name('weapon_r_Socket'))
        local _,headBone=call(mesh,'DoesSocketExist',name('head'))
        local parent,socket=root,'None'
        if hand==true then parent,socket=mesh,'weapon_r_Socket'
        elseif headBone==true then parent,socket=mesh,'head' end
        local ok,head=call(seat.actor,'AddComponentByClass',meshClass,true,transform({X=0,Y=0,Z=0},0,0),false)
        if not ok or not U.valid(head) then return false end
        control.head=head
        if not U.valid(parent) or not U.valid(headAsset) then return false end
        call(head,'SetCollisionEnabled',0)
        call(head,'SetSkeletalMeshAsset',headAsset)
        local attached,result=call(head,'K2_AttachToComponent',parent,name(socket),2,2,2,false)
        if socket=='None' then call(head,'K2_SetRelativeLocation',{X=0,Y=0,Z=seat.body.half*0.75},false,{},false) end
        local _,asset=call(head,'GetSkeletalMeshAsset')
        return attached and result==true and same(asset,headAsset) and same(U.field(head,'AttachParent'),parent)
    end
    function self:arm(seat,now)
        local data,ai=object(FIRE),object(AI)
        local _,class=call(data,'GetBulletClass')
        local _,full=call(class,'GetFullName')
        if full~='BlueprintGeneratedClass '..BULLET or not U.valid(ai) then
            say('原版火焰弹或狮头资源未读回 actor='..seat.key)
            return false
        end
        local actors={seat.actor}
        if not same(seat.actor,seat.carrier) then actors[#actors+1]=seat.carrier end
        local control={brains={},data=data,class=class,ai=ai,nextAt=now,moveAt=now+1.3,shots=0,
            nativeHead=(headCount(seat.actor) or 0)>0}
        for _,actor in ipairs(actors)do
            local brain=brainOf(actor)
            if not live(actor,seat.world) or paused(brain)~=false then return false end
            control.brains[#control.brains+1]={brain=brain,actor=actor}
        end
        seat.combat=control
        reaction:prime(seat)
        if not control.nativeHead then
            local headAsset,meshClass=object(HEAD),object(MESH)
            if not U.valid(headAsset) or not U.valid(meshClass) or not createHead(seat,control,headAsset,meshClass) then return false end
        end
        for _,record in ipairs(control.brains)do
            if not U.valid(record.brain) or not U.valid(ai) then return false end
            record.changed=true
            local ok=call(ai,'PauseLogic',record.brain,PAUSE_REASON)
            local read=paused(record.brain)
            say('上桩改用狮头 actor='..seat.key..' 暂停原招调用='..tostring(ok)..' 读回='..tostring(read))
            if not ok or read~=true then return false end
        end
        return true
    end
    function self:held(seat)
        local control=seat.combat
        if not control then return false end
        if control.nativeHead then
            if (headCount(seat.actor) or 0)<=0 then return false end
        elseif not U.valid(control.head) then return false end
        for _,record in ipairs(control.brains)do
            if not live(record.actor,seat.world) or not same(brainOf(record.actor),record.brain) or paused(record.brain)~=true then
                return false
            end
        end
        return true
    end
    local function aim(seat)
        local target=seat.source.actor
        local from=options.location(seat.actor)
        local there=options.location(target)
        if not from or not there then return nil end
        local dx,dy=there.X-from.X,there.Y-from.Y
        local distance=math.sqrt(dx*dx+dy*dy)
        if distance<seat.body.radius+65 or distance>4200 then return nil end
        local yaw=math.atan(dy,dx)
        local muzzle={X=from.X+math.cos(yaw)*(seat.body.radius+45),Y=from.Y+math.sin(yaw)*(seat.body.radius+45),Z=from.Z+math.min(120,seat.body.half*0.45)}
        local pitch=math.atan(there.Z-muzzle.Z,distance-seat.body.radius-45)
        return transform(muzzle,pitch,yaw),yaw
    end
    local function room(seat,control)
        local shots=control.inFlight or {}
        for i=#shots,1,-1 do
            local b=shots[i]
            if not matches(b,seat,control) or U.field(b,'BulletStatus')==3 then table.remove(shots,i) end
        end
        control.inFlight=shots
        return #shots<4
    end
    local function launch(seat,control)
        if not room(seat,control) then return false end
        local target=seat.source.actor
        if not live(target,seat.world) or not U.valid(control.data) or not U.valid(control.class) then return false end
        local shot=aim(seat)
        local component=U.field(target,'CapsuleComponent')
        if not shot or not U.valid(component) then return false end
        local ok,bullet=call(control.data,'CreateBullet',shot,seat.actor)
        if not ok or not live(bullet,seat.world) then
            say('火焰弹创建未读回 actor='..seat.key)
            return false
        end
        local _,class=call(bullet,'GetClass')
        if not same(class,control.class) then return false end
        local initialized=U.valid(seat.actor) and U.valid(control.data) and call(bullet,'Initialize',nil,seat.actor,nil,control.data,false)
        local owner=matches(bullet,seat,control)
        if not initialized or not owner or U.field(bullet,'BulletStatus')~=1 then
            local state=U.field(bullet,'BulletStatus')
            if state==0 then call(bullet,'K2_DestroyActor')
            elseif owner and (state==1 or state==2) then call(bullet,'Deactivate',0.0) end
            say('火焰弹初始化 actor='..seat.key..' 所有者/资源读回='..tostring(owner))
            return false
        end
        control.bullet=bullet
        control.inFlight[#control.inFlight+1]=bullet
        call(bullet,'K2_DetachFromActor',1,1,1)
        local aimed=U.valid(component) and call(bullet,'InitializePreSelectedTarget',{Component=component,SocketName=name('None')})
        local assigned=same(U.struct(U.field(bullet,'CurrentTarget'),'Component'),component)
        local placed=call(bullet,'SetBulletTransform',shot)
        local started=aimed and assigned and placed and call(bullet,'Start')
        local state=U.field(bullet,'BulletStatus')
        local targetRead=U.valid(component) and same(U.struct(U.field(bullet,'CurrentTarget'),'Component'),component)
        say('原版火焰弹 actor='..seat.key..' 归属读回='..tostring(owner)..' 目标读回='..tostring(targetRead)..' 启动状态='..tostring(state))
        if not started or state~=2 or not targetRead then call(bullet,'Deactivate',0.0);return false end
        control.shots=control.shots+1
        control.owesShot=false
        return true
    end
    local function playPose(seat,clip,looping)
        local control=seat.combat
        if control.clip==clip then return true end
        if control.pose and control.pose.play and control.pose:play(clip,looping) then
            control.clip=clip
            return true
        end
        if not stopPose(control) then return false end
        if options.pose and same(seat.actor,seat.carrier) then
            control.pose=options.pose(seat.actor,clip,looping)
            enablePoseHits(seat)
        end
        control.clip=clip
        return true
    end
    -- The challenger uses its own lion head and shot data. Never grant the boss
    -- ability or mirror its target. Only the cadence is shared within this duel.
    function self:travel(seat,now)
        local c=seat.combat
        local v=c and c.volley
        if not v or not v.at or now<v.at or not arenaDuel(seat) then return end
        local due=v.at
        v.at=nil
        local boss=seat.source.actor
        local asc=U.field(boss,'AbilitySystemComponent')
        if now-due>.55 or now>v.finish or seat.releasing or seat.failed or not seat.confirmed
            or not live(boss,seat.world) or not same(v.boss,boss) or (poleCount(asc) or 0)<1
            or not self:held(seat) or not aim(seat) or not room(seat,c) then return end
        local lock=options.opponent(boss)
        if not same(lock,seat.actor) and not same(lock,seat.carrier) then return end
        local hp=options.hp(seat.actor)
        if not hp or hp<=0 or (options.hp(boss) or 0)<=0 then return end
        if v.extra then
            local _,count=call(asc,'GetGameplayTagCount',{TagName=name(POLE_TAG..'.SecondTime')})
            if type(count)~='number' or count<=0 then return end
        end
        if not launch(seat,c) then return end
        say('换桩发弹 actor='..seat.key..' 节奏='..v.clip..' 发次='..(v.extra and 2 or 1)
            ..' 实际时点='..string.format('%.3f',now-v.start))
        if not v.extra and v.pattern.extra then
            v.extra=true
            v.at=v.start+v.pattern.extra
        end
    end
    function self:beginHop(seat,first,mode,now)
        local control=seat.combat
        if not control then return false end
        if first or not arenaDuel(seat) then return playPose(seat,first and FIRST_HOP or HOP,false) end
        local dash=first or mode=='dash'
        local clip=dash and FIRST_HOP or (control.poleIdle==IDLE_LEFT and HOP or HOP_LEFT)
        if not playPose(seat,clip,false) then return false end
        control.started,control.fired=nil,false
        control.poleIdle=clip==HOP_LEFT and IDLE_LEFT or IDLE
        control.poleShoot=clip==HOP_LEFT and SHOOT_LEFT or SHOOT
        control.volley=nil
        control.owesShot=control.shots==(control.landedShots or 0)
        local plan=control.cadence
        if not first and plan and type(now)=='number' and now>=plan.seen and now-plan.seen<=plan.pattern.length+1 then
            control.volley={boss=seat.source.actor,pattern=plan.pattern,clip=plan.clip,start=now,
                at=now+plan.pattern.first,finish=now+plan.pattern.length}
            control.cadence=nil
        end
        return true
    end
    function self:endHop(seat,now)
        local control=seat.combat
        if not control or not playPose(seat,control.poleIdle or IDLE,true) then return false end
        control.started,control.fired=nil,false
        control.landedShots=control.shots
        local v=control.volley
        control.nextAt=v and v.finish or now+0.25
        control.moveAt=v and v.finish or now+1.3
        return true
    end
    function self:jumpPosition(seat)
        local control=seat.combat
        return control and control.pose and control.pose:position() or nil
    end
    function self:react(seat,now)
        local control=seat.combat
        if not control or not arenaDuel(seat) then return end
        local state=reaction:tick(seat,now,playPose)
        if state then
            control.volley,control.cadence=nil,nil
            control.started,control.fired=nil,false
            if state=='exit' then
                seat.failed,seat.knockedOff,seat.knockReason=true,true,'guard_break'
            elseif state=='done' then
                control.nextAt=now+0.25
                control.moveAt=now
            end
        end
        return state
    end
    local function incoming(seat,control,now)
        if not seat.confirmed or not options.opponent then return false end
        local boss=seat.source.actor
        local _,anim=call(U.field(boss,'Mesh'),'GetAnimInstance')
        local _,clip=call(anim,'GetCurrentActiveMontage')
        local _,path=call(clip,'GetFullName')
        local leaf=type(path)=='string' and path:match('%.([^.]+)$')
        local pattern=POLE_OPENERS[leaf]
        if not pattern then control.opener=nil;return false end
        local _,position=call(anim,'Montage_GetPosition',clip)
        if type(position)~='number' or position<0 or position>=pattern.length then return false end
        local montage=U.field(U.field(boss,'AbilitySystemComponent'),'LocalAnimMontageInfo')
        local id=same(U.struct(montage,'AnimMontage'),clip) and U.struct(montage,'PlayInstanceId')
        local previous=control.opener
        if previous and previous.clip==leaf and previous.id==id and position>=previous.position-.05 then
            previous.position=position
            return false
        end
        local target=options.opponent(boss)
        if not same(target,seat.actor) and not same(target,seat.carrier) then return false end
        control.opener={clip=leaf,id=id,position=position}
        control.cadence={clip=leaf,pattern=pattern,seen=now}
        say('烈焰桩上来招 actor='..seat.key..' 动作='..leaf..' 进度='..string.format('%.3f',position))
        return position<pattern.first
    end
    -- Field companions and seats without verified physical support retain the original
    -- stand-and-fire timing: two confirmed releases before requesting another post.
    local function fieldTick(seat,control,now,canAct)
        if control.started and not control.fired then
            local hp=options.hp(seat.actor)
            if not canAct or type(hp)~='number' or hp<control.hp then
                control.started=nil;control.nextAt=now+.5
                return stopPose(control)
            end
            local at=now-control.started
            if control.pose then at=control.pose:position() end
            if type(at)~='number' then return false end
            if at>=LAUNCH_FRAME then
                if not launch(seat,control) then return false end
                control.fired=true
            end
            return true
        end
        if control.started and now-control.started>=2.766667 then
            control.started=nil;control.fired=false
            if not playPose(seat,IDLE,true) then return false end
            if control.shots-(control.landedShots or 0)>=2 then return true,true end
        end
        if control.started then return true end
        if not canAct then return stopPose(control) end
        if not playPose(seat,IDLE,true) then return false end
        local running=matches(control.bullet,seat,control) and U.field(control.bullet,'BulletStatus')==2
        if now>=control.nextAt and not running then
            local _,yaw=aim(seat)
            local hp=options.hp(seat.actor)
            if yaw and type(hp)=='number' and hp>0 then
                call(seat.carrier,'K2_SetActorRotation',{Pitch=0,Yaw=math.deg(yaw),Roll=0},false)
                if not playPose(seat,SHOOT,false) then return false end
                control.started=now;control.hp=hp;control.fired=false
            end
        end
        return true
    end
    function self:tick(seat,now,canAct)
        local control=seat.combat
        if not control then return false end
        local state=self:react(seat,now)
        if state then return state~='exit' end
        if not self:held(seat) then return false end
        if not arenaDuel(seat) then return fieldTick(seat,control,now,canAct) end
        local hp=options.hp(seat.actor)
        if not canAct or type(hp)~='number' or hp<=0 then
            control.volley,control.cadence=nil,nil
            control.started,control.fired=nil,false
            control.nextAt=now+0.5
            return stopPose(control)
        end
        if now<control.nextAt and not control.pose then return true end
        local opener=incoming(seat,control,now)
        if control.volley then
            self:travel(seat,now)
            if now<control.volley.finish then return true end
            control.volley=nil
        end
        local at
        if control.started then
            if control.pose then at=control.pose:position() else at=now-control.started end
            if type(at)~='number' then return false end
            if not control.fired and at>=LAUNCH_FRAME then
                if not launch(seat,control) then return false end
                control.fired=true
            end
        end
        -- A controller can move from idle or cancel a shot at its combo window.
        -- Keep an attack already committed. Dodging every aimed opener would
        -- cancel firing and make the challenger react before every real shot.
        local movable=not at or at>=COMBO_FRAME
        if movable and opener and not control.owesShot then return true,true,'dash' end
        if at and not movable then return true end
        local paid=control.shots>(control.landedShots or 0)
        local plan=control.cadence
        local inWindow=plan and now>=plan.seen and now-plan.seen<=plan.pattern.length+1
        if movable and now>=control.moveAt and (paid or inWindow and not control.owesShot) then
            control.moveAt=now+1.3
            return true,true,'move'
        end
        if at and at<IDLE_FRAME then return true end
        if at then control.started,control.fired=nil,false end
        if not playPose(seat,control.poleIdle or IDLE,true) then return false end
        if now>=control.nextAt and room(seat,control) then
            local _,yaw=aim(seat)
            if yaw then
                call(seat.carrier,'K2_SetActorRotation',{Pitch=0,Yaw=math.deg(yaw),Roll=0},false)
                if not playPose(seat,control.poleShoot or SHOOT,false) then return false end
                control.started=now;control.fired=false
            end
        end
        return true
    end
    return self
end

return Combat
