package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local Combat=require('lion_pole_combat')
local address=0
local function object(values)
    address=address+1
    values.address=address
    values.IsValid=function(self)return not self.gone end
    values.GetAddress=function(self)assert(not self.gone);return self.address end
    values.GetOuter=function(self)assert(not self.gone);return self.outer end
    return values
end
local function fixture()
    local h={time=0,world=object({}),bullets={},poses={},logs={}}
    local class=object({GetFullName=function()
        return 'BlueprintGeneratedClass /PBZCombatAsset/ActorData/Mobs/LionDancer/BP_Bullet_LionDancer_FlameBall_Small.BP_Bullet_LionDancer_FlameBall_Small_C'
    end})
    local data=object({GetBulletClass=function()return class end})
    local asset,meshClass=object({}),object({})
    local ai=object({PauseLogic=function(_,brain)brain.paused=true end,ResumeLogic=function(_,brain)brain.paused=false end})
    function h:makeActor(x)
        local actor=object({outer=self.world,at={X=x,Y=0,Z=700},hp=100})
        actor.CapsuleComponent=object({outer=actor})
        actor.RootComponent=actor.CapsuleComponent
        actor.Mesh=object({outer=actor,DoesSocketExist=function(_,name)return name=='weapon_r_Socket' end})
        actor.brain=object({outer=actor,paused=false,IsPaused=function(self)return self.paused end})
        actor.Controller=object({outer=self.world,BrainComponent=actor.brain})
        actor.K2_SetActorRotation=function(self,rotation)self.rotation=rotation;return true end
        actor.AddComponentByClass=function(self,cls,manual,t,deferred)
            assert(cls==meshClass and manual and not deferred)
            local head=object({outer=self,SetCollisionEnabled=function(_,mode)assert(mode==0)end,
                SetSkeletalMeshAsset=function(self,value)self.asset=value end,GetSkeletalMeshAsset=function(self)return self.asset end,
                K2_AttachToComponent=function(self,parent,socket)
                    assert(parent==actor.Mesh and socket=='weapon_r_Socket')
                    self.AttachParent=parent
                    return true
                end,
                K2_DestroyComponent=function(self,other)assert(self==other);self.gone=true end})
            h.head=head
            return head
        end
        return actor
    end
    h.actor,h.boss=h:makeActor(0),h:makeActor(500)
    h.seat={key='test',world=h.world,actor=h.actor,carrier=h.actor,body={radius=35,half=90},
        source={actor=h.boss,field=false,team='red'},confirmed=true,duelHadSupport=true}
    data.CreateBullet=function(self,t,context)
        assert(context==h.actor and t.Translation.X>35 and t.Rotation.W>0)
        if h.failCreate then return nil end
        local bullet=object({outer=h.world,BulletStatus=0,GetClass=function()return class end})
        bullet.Initialize=function(b,parent,owner,ability,resource,debug)
            assert(parent==nil and owner==h.actor and ability==nil and resource==data and not debug)
            b.BulletOwnerAvatar=owner;b.BulletData=resource;b.BulletStatus=1
        end
        bullet.K2_DetachFromActor=function()end
        bullet.InitializePreSelectedTarget=function(b,target)
            assert(target.Component==h.boss.CapsuleComponent and target.SocketName=='None')
            b.CurrentTarget=target
        end
        bullet.SetBulletTransform=function(b,tf)assert(tf==t);b.placed=true end
        bullet.Start=function(b)
            assert(b.placed and b.CurrentTarget.Component==h.boss.CapsuleComponent and h.actor.brain.paused)
            if h.wrongTarget then b.CurrentTarget={Component=h.actor.CapsuleComponent} end
            b.BulletStatus=2
        end
        bullet.Deactivate=function(b,time)assert(time==0.0);b.BulletStatus=3 end
        h.bullets[#h.bullets+1]=bullet
        return bullet
    end
    h.combat=Combat.new({
        opponent=function(actor)assert(actor==h.boss);return h.target or h.actor,true end,
        log=function(s)h.logs[#h.logs+1]=s end,location=function(actor)return actor.at end,hp=function(actor)return actor.hp end,
        isDestroying=function(actor)return actor.gone==true end,fname=function(s)return s end,
        find=function(path)
            if path:find('FireBall',1,true) then return data end
            if path:find('HouHouHou_Head',1,true) then return asset end
            if path:find('SkeletalMeshComponent',1,true) then return meshClass end
            if path:find('SGameAIFunctionLibrary',1,true) then return ai end
            if path:find('Default__AbilityUtils',1,true) then return h.utils end
        end,
        pose=function(_,clip,looping)
            if h.noPose then return nil end
            local pose={clip=clip,started=h.time,looping=looping}
            function pose:position()if not h.lostPose then return h.time-self.started end end
            function pose:stop()self.stopped=true;return true end
            function pose:enablePoleHits()h.hitPoseCalls=(h.hitPoseCalls or 0)+1;return not h.rejectHitPose end
            function pose:play(nextClip,loop)
                self.clip,self.started,self.looping=nextClip,h.time,loop
                return true
            end
            h.poses[#h.poses+1]=pose
            return pose
        end})
    function h:tick(time,ready)
        self.time=time
        return self.combat:tick(self.seat,time,ready~=false)
    end
    return h
end
if arg and arg[1]=='combat-fixture' then return fixture end
local function test(name,fn)fn();print('ok - '..name)end

test('first boarding uses the native entry dash clip',function()
    local h=fixture()
    assert(h.combat:arm(h.seat,0))
    assert(h.combat:beginHop(h.seat,true))
    assert(h.poses[1].clip:find('Hun_LionHead_B_Dodge_F_R',1,true))
    assert(h.combat:endHop(h.seat,1.2) and h.combat:release(h.seat))
end)

test('the first shot can move at the native combo frame, with one pose driver through the jump',function()
    local h=fixture()
    assert(h.combat:arm(h.seat,0) and h.actor.brain.paused and h.head.AttachParent==h.actor.Mesh)
    assert(h:tick(0) and #h.poses==1 and h.poses[1].clip:find('Attack_R',1,true))
    assert(h:tick(0.98) and #h.bullets==0)
    assert(h:tick(1.0) and #h.bullets==1 and h.bullets[1].BulletStatus==2)
    assert(h.bullets[1].BulletOwnerAvatar==h.actor and h.bullets[1].CurrentTarget.Component==h.boss.CapsuleComponent)
    local ok,hop=h:tick(1.25)
    assert(ok and not hop and #h.bullets==1)
    local mode
    ok,hop,mode=h:tick(1.30)
    print('MEASURE first shot at combo: shots='..#h.bullets..' move='..tostring(mode))
    assert(ok and hop and mode=='move' and #h.poses==1 and h.boss.hp==100)
    assert(h.combat:beginHop(h.seat,false,mode) and h.poses[1].clip:find('Battle_Walk_Fwd_L',1,true))
    assert(h.combat:endHop(h.seat,7.3) and h.poses[1].looping and not h.poses[1].stopped)
    assert(h.combat:release(h.seat) and not h.actor.brain.paused and h.head.gone and h.bullets[1].BulletStatus==3)
end)

test('continuous HP loss alone cannot suppress every shot and jump',function()
    local h=fixture()
    assert(h.combat:arm(h.seat,0) and h:tick(0))
    for frame=1,10 do
        h.actor.hp=100-frame
        assert(h:tick(frame*.1))
    end
    local ok,hop,mode=h:tick(1.4)
    print('MEASURE continuous damage: shots='..#h.bullets..' move='..tostring(mode))
    assert(ok and hop and mode=='move' and #h.bullets==1 and not h.poses[1].stopped)
    assert(h.combat:release(h.seat) and not h.actor.brain.paused)
end)

local function bossWindup(h)
    local montage=object({GetFullName=function()return 'AnimMontage /Game/Mock.LionDancer_P2_Pole_Walk_'..(h.pattern or 'Left')..'_Montage' end})
    local anim=object({GetCurrentActiveMontage=function()return montage end,
        Montage_GetPosition=function()return h.position or .1 end})
    function h.boss.Mesh:GetAnimInstance()return anim end
    h.boss.AbilitySystemComponent=object({LocalAnimMontageInfo={AnimMontage=montage,PlayInstanceId=4}})
end

test('a targeted pole opener can trigger a dash before any shot and only once per cast',function()
    local h=fixture();bossWindup(h)
    h.seat.confirmed=true
    assert(h.combat:arm(h.seat,0))
    local ok,hop,mode=h:tick(0)
    print('MEASURE targeted opening: shots='..#h.bullets..' move='..tostring(mode))
    assert(ok and hop and mode=='dash' and #h.bullets==0)
    assert(h.combat:beginHop(h.seat,false,mode))
    assert(h.poses[1].clip:find('Dodge_F_R',1,true))
    assert(h.combat:endHop(h.seat,1.25))
    ok,hop=h:tick(1.6)
    assert(ok and not hop and #h.bullets==0)
    assert(h.combat:release(h.seat))
end)

test('the same pole cast controls the movement window and the SecondTime follow-up only',function()
    for _,row in ipairs({{'Left',.836,1.497,2.166667},{'Right_B',.662,nil,1.9},{'Fwd_01',.908,1.740,2.886636}})do
        for _,second in ipairs({false,true})do
            local h=fixture();h.pattern=row[1];bossWindup(h)
            h.seat.confirmed=true
            function h.boss.AbilitySystemComponent:GetGameplayTagCount(tag)
                if tag.TagName:find('SecondTime',1,true) then return second and 1 or 0 end
                return 1
            end
            assert(h.combat:arm(h.seat,0))
            local ok,hop,mode=h:tick(0)
            assert(ok and hop and h.combat:beginHop(h.seat,false,mode,0))
            h.combat:travel(h.seat,row[2]-.01);assert(#h.bullets==0)
            h.combat:travel(h.seat,row[2]);h.combat:travel(h.seat,row[2]+.01)
            assert(#h.bullets==1)
            assert(h.combat:endHop(h.seat,1.3))
            ok,hop=h:tick(row[3] or 1.7)
            assert(ok and not hop and #h.bullets==(second and row[3] and 2 or 1))
            ok,hop=h:tick(row[4]+.01)
            assert(ok and (not not hop)==(second and row[3]~=nil),'only a release after landing pays for an unscheduled hop')
            assert(h.combat:release(h.seat))
            for _,shot in ipairs(h.bullets)do assert(shot.BulletStatus==3) end
        end
    end
end)

test('a target handoff or exit cannot release a queued cross-pole shot',function()
    for _,cause in ipairs({'retarget','exit','late'})do
        local h=fixture();bossWindup(h);h.seat.confirmed=true
        function h.boss.AbilitySystemComponent:GetGameplayTagCount()return 1 end
        assert(h.combat:arm(h.seat,0) and h:tick(0))
        assert(h.combat:beginHop(h.seat,false,'dash',0))
        if cause=='retarget' then h.target=h:makeActor(800) elseif cause=='exit' then h.seat.releasing=true end
        h.combat:travel(h.seat,cause=='late' and 2.4 or .88)
        assert(#h.bullets==0 and h.combat:release(h.seat))
    end
end)

test('a sparse native montage never creates a series of unpaid hops',function()
    local h=fixture()
    assert(h.combat:arm(h.seat,0))
    local t=0
    for i=1,3 do
        local ok,hop=h:tick(t);assert(ok and not hop and #h.bullets==i-1)
        ok,hop=h:tick(t+1.01);assert(ok and not hop and #h.bullets==i)
        ok,hop=h:tick(t+1.33);assert(ok and hop)
        assert(h.combat:beginHop(h.seat,false,'move',t+1.33))
        h.time=t+2.6;assert(h.combat:endHop(h.seat,h.time))
        -- Leave the last projectile running. Each standing shot has a free slot in the bounded native pool.
        t=h.time+1.5
    end
    print('MEASURE three BVB hops without a new boss montage: verified fighter shots='..#h.bullets)
end)
test('a missed airborne release cannot be paid with another unconfirmed dodge',function()
    local h=fixture();bossWindup(h)
    function h.boss.AbilitySystemComponent:GetGameplayTagCount()return 1 end
    assert(h.combat:arm(h.seat,0))
    local _,hop,mode=h:tick(0);assert(hop and h.combat:beginHop(h.seat,false,mode,0))
    h.time=1.4;assert(h.combat:endHop(h.seat,h.time))
    h.boss.AbilitySystemComponent.LocalAnimMontageInfo.PlayInstanceId=8
    local ok;ok,hop=h:tick(2.6)
    assert(ok and not hop and #h.bullets==0)
    assert(h:tick(3.61) and #h.bullets==1)
    ok,hop=h:tick(3.92);assert(ok and hop)
end)
test('field companions and unsupported BVB seats retain two-shot timing',function()
    for _,field in ipairs({false,true}) do
        local h=fixture();h.seat.source.field=field;h.seat.duelHadSupport=false
        if field then h.seat.source.team='map';h.seat.duelHadSupport=true end
        bossWindup(h);assert(h.combat:arm(h.seat,0))
        local ok,hop=h:tick(0);assert(ok and not hop)
        assert(h:tick(1.01) and #h.bullets==1)
        h.bullets[1].BulletStatus=3
        ok,hop=h:tick(1.4);assert(ok and not hop)
        ok,hop=h:tick(2.8);assert(ok and not hop)
        ok,hop=h:tick(3.81);assert(ok and not hop and #h.bullets==2)
        ok,hop=h:tick(5.60);assert(ok and hop)
        assert(not h.hitPoseCalls)
    end
end)

test('an attack aimed at someone else or already past launch cannot trigger a dash',function()
    for _,reason in ipairs({'other','late'})do
        local h=fixture();bossWindup(h)
        h.seat.confirmed=true
        if reason=='other' then h.target=h:makeActor(800) else h.position=1.6 end
        assert(h.combat:arm(h.seat,0))
        local ok,hop=h:tick(0)
        assert(ok and not hop and h.poses[1].clip:find('Attack_R',1,true))
        assert(h.combat:release(h.seat))
    end
end)

test('loss of pose readback and native target replacement fail closed',function()
    local h=fixture()
    assert(h.combat:arm(h.seat,0) and h:tick(0))
    h.lostPose=true
    assert(not h:tick(1.1) and #h.bullets==0 and h.combat:release(h.seat))
    h.lostPose=false;h.wrongTarget=true
    assert(h.combat:arm(h.seat,2) and h:tick(2))
    assert(not h:tick(3.1) and h.bullets[1].BulletStatus==3 and h.combat:release(h.seat))
end)

test('mounted NPC uses the same projectile without replacing either skeleton',function()
    local h=fixture()
    local mount=h:makeActor(0)
    h.seat.carrier=mount
    assert(h.combat:arm(h.seat,0) and h.actor.brain.paused and mount.brain.paused)
    assert(h:tick(0) and h:tick(1.1) and #h.bullets==1 and #h.poses==0)
    assert(h.combat:release(h.seat) and not h.actor.brain.paused and not mount.brain.paused)
end)

test('a deflected or recycled projectile is left to its new owner',function()
    local h=fixture()
    assert(h.combat:arm(h.seat,0) and h:tick(0) and h:tick(1.1))
    h.bullets[1].BulletOwnerAvatar=h.boss
    assert(h.combat:release(h.seat) and h.bullets[1].BulletStatus==2)
end)

test('existing AI pause and native spawn failure preserve a recoverable actor',function()
    local h=fixture()
    h.actor.brain.paused=true
    assert(not h.combat:arm(h.seat,0) and h.combat:release(h.seat) and h.actor.brain.paused)
    h.actor.brain.paused=false;h.failCreate=true
    assert(h.combat:arm(h.seat,0) and h:tick(0) and not h:tick(1.1))
    assert(h.combat:release(h.seat) and not h.actor.brain.paused and #h.bullets==0)
end)

test('native pickup uses its equipped lion head and restores the original main weapon on exit',function()
    local h=fixture()
    local actor=h.actor
    local original,temporary=object({}),object({})
    local weapons=object({current=0})
    actor['Character Weapons Component']=weapons
    actor.AbilitySystemComponent=object({GetGameplayTagCount=function(_,tag)
        assert(tag.TagName=='CharacterState.HasTempWeapon.HouHouHouHead')
        return weapons.current==1 and 1 or 0
    end})
    function weapons:GetCurrentWeaponIndex(slot,pending)
        assert(slot.TagName=='Weapon.Slot.Main' and pending==false)
        return self.current
    end
    function weapons:GetSlotWeapon(_,index,out)
        if index==0 then out.WeaponConfig=original elseif index==1 then out.WeaponConfig=temporary end
    end
    function weapons:SetCurrentWeapon(_,index)
        assert(index==0)
        self.current=index
    end
    local record=assert(h.combat:captureWeapon(actor,h.world))
    weapons.current=1
    h.combat:observeWeapon(record)
    assert(h.combat:arm(h.seat,0) and not h.head and h.combat:held(h.seat))
    assert(h.combat:release(h.seat) and h.combat:restoreWeapon(record))
    assert(weapons.current==0 and not actor.brain.paused and not h.head)
end)

test('a physically supported fighter presents the pole tag to the original boss and restores it',function()
    local h=fixture()
    h.seat.confirmed=false
    local tag='CharacterState.AbilityState.LionDancer.OnPole'
    local head='CharacterState.HasTempWeapon.HouHouHouHead'
    local tags={[head]=1}
    h.actor.AbilitySystemComponent=object({GetGameplayTagCount=function(_,value)return tags[value.TagName] or 0 end})
    h.utils=object({
        AddLooseGameplayTag=function(_,actor,value,replicate)
            assert(actor==h.actor and value.TagName==tag and not replicate)
            tags[tag]=(tags[tag] or 0)+1
        end,
        RemoveLooseGameplayTag=function(_,actor,value,replicate)
            assert(actor==h.actor and value.TagName==tag and not replicate)
            tags[tag]=tags[tag]-1
        end})
    h.seat.pickup={planned=true}
    assert(h.combat:arm(h.seat,0) and not tags[tag],'booking a pole cannot grant the tag')
    assert(h.combat:beginHop(h.seat,true))
    h.combat:confirmLanding(h.seat,0)
    assert(not tags[tag] and not h.hitPoseCalls)
    h.seat.confirmed=true
    h.rejectHitPose=true
    h.combat:confirmLanding(h.seat,1)
    h.combat:confirmLanding(h.seat,2)
    assert(tags[tag]==1 and h.hitPoseCalls==1,'an unsupported hit-body API must not stop the fight or run every tick')
    h.seat.combat.pose=nil;h.seat.combat.clip=nil
    assert(h.combat:beginHop(h.seat,false,'move',2) and h.hitPoseCalls==2,'new borrowed pose must be enabled once')
    assert(h.combat:release(h.seat) and tags[tag]==0)
    tags[tag]=1
    assert(h.combat:arm(h.seat,2))
    h.combat:confirmLanding(h.seat,3)
    assert(tags[tag]==1,'an original tag does not get a duplicate')
    assert(h.combat:release(h.seat) and tags[tag]==1,'preserve an original tag')
end)

-- Native pickup and removal may update the loose tag and main slot in different frames.
local function weaponReadbacks(opaque)
    local h=fixture()
    local actor=h.actor
    local configs={[0]=object({}),[1]=object({}),[2]=object({})}
    local w={index=0,head=0,sets=0,events=0,now=0}
    local weapons=object({})
    actor['Character Weapons Component']=weapons
    actor.AbilitySystemComponent=object({GetGameplayTagCount=function()return w.head end})
    function weapons:GetCurrentWeaponIndex()
        w.indexReads=(w.indexReads or 0)+1
        if not opaque then return w.index end
    end
    function weapons:GetSlotWeapon(_,idx,out)out.WeaponConfig=configs[idx] end
    function weapons:SetCurrentWeapon(_,idx)
        w.sets=w.sets+1
        if w.accept then w.index=idx;w.head=0 end
    end
    local library=object({SendGameplayEventToActor=function(_,a)
        assert(a==actor);w.events=w.events+1
        if w.nativeExit then w.head=0 end
    end})
    local combat=Combat.new({hp=function(a)return a.hp end,isDestroying=function()return false end,
        fname=function(s)return s end,now=function()return w.now end,log=function()end,
        find=function(path)if path:find('AbilitySystemBlueprintLibrary',1,true) then return library end end})
    local record=assert(combat:captureWeapon(actor,h.world))
    w.head=1;combat:observeWeapon(record)
    w.index=1;combat:observeWeapon(record)
    return combat,record,w,actor,configs
end

test('weapon restoration retries a rejected native switch and waits between attempts',function()
    local c,r,w=weaponReadbacks()
    assert(not c:restoreWeapon(r) and w.index==1 and w.sets==1 and w.events==1)
    w.accept=true
    for _=1,50 do assert(not c:restoreWeapon(r)) end
    assert(w.sets==1 and w.events==1)
    w.now=1
    assert(c:restoreWeapon(r) and w.index==0 and w.head==0 and w.sets==2)
end)
test('a long blocked weapon exit can still recover with bounded native calls',function()
    local c,r,w=weaponReadbacks()
    for frame=0,7200 do w.now=frame/60;assert(not c:restoreWeapon(r)) end
    assert(w.sets>6 and w.sets<=13 and w.events==w.sets)
    assert(w.indexReads<300,'repeated clear calls should not inspect the slot every frame')
    w.accept=true
    for frame=7201,8280 do
        w.now=frame/60
        if c:restoreWeapon(r) then break end
    end
    assert(w.index==0 and w.head==0 and w.sets<=14)
end)
test('expiry of the native head tag does not strand a confirmed main-slot head',function()
    local c,r,w=weaponReadbacks()
    w.head=0;w.accept=true
    assert(c:restoreWeapon(r) and w.index==0 and w.sets==1 and w.events==0)
end)
test('a new main-slot item, weapons component or ASC is left untouched',function()
    for _,replacement in ipairs({'index','config','original','weapons','asc'})do
        local c,r,w,a,configs=weaponReadbacks()
        w.accept=true
        if replacement=='index' then w.index=2
        elseif replacement=='config' then configs[1]=object({})
        elseif replacement=='original' then configs[0]=object({})
        elseif replacement=='weapons' then a['Character Weapons Component']=object({})
        else a.AbilitySystemComponent=object({GetGameplayTagCount=function()return 1 end}) end
        c:observeWeapon(r)
        assert(c:restoreWeapon(r) and w.sets==0 and w.events==0,replacement)
    end
end)
test('opaque native temporary equipment can exit by its original event',function()
    local c,r,w=weaponReadbacks(true)
    w.nativeExit=true
    assert(c:restoreWeapon(r) and w.head==0 and w.events==1 and w.sets==0)
end)

test('temporarily unreadable ASC, weapons component or active slot pauses restoration',function()
    for _,missing in ipairs({'asc','weapons','slot'})do
        local c,r,w,a=weaponReadbacks()
        w.accept=true
        local asc,wc=a.AbilitySystemComponent,a['Character Weapons Component']
        local getter=wc.GetCurrentWeaponIndex
        if missing=='asc' then a.AbilitySystemComponent=nil
        elseif missing=='weapons' then a['Character Weapons Component']=nil
        else wc.GetCurrentWeaponIndex=function()return nil end end
        assert(not c:restoreWeapon(r) and w.events==0 and w.sets==0,missing)
        a.AbilitySystemComponent=asc;a['Character Weapons Component']=wc;wc.GetCurrentWeaponIndex=getter
        assert(c:restoreWeapon(r) and w.index==0 and w.sets==1,missing)
    end
end)

test('a dead challenger cannot block cleanup after its ability component has gone',function()
    local c,r,w,a=weaponReadbacks()
    a.hp=0;a.AbilitySystemComponent=nil
    assert(c:restoreWeapon(r) and w.sets==0 and w.events==0)
end)

test('unavailable actions release the pose without duplicating a launched fireball',function()
    local h=fixture()
    assert(h.combat:arm(h.seat,0) and h:tick(0) and h:tick(1.1))
    assert(h:tick(1.2,false) and h.poses[1].stopped and not h.seat.combat.pose)
    assert(#h.bullets==1 and h.bullets[1].BulletStatus==2)
    assert(h:tick(1.3) and #h.bullets==1)
    assert(h.combat:release(h.seat))
end)
