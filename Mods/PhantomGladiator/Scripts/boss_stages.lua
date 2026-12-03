-- Bosses whose abilities look up the actors of their own arena by class (GameplayStatics.GetActorOfClass): a spot
-- to warp to for a special move, where a round of summons comes out, a centre their AI walks to. Those actors
-- stand only in the boss's own map; summoned anywhere else nothing was found and the ability took the world
-- origin instead: 冷荼's first round came out there and died at once and her fight stopped, and a warp aimed there sends the boss off toward it. The abilities and maps were read
-- offline from the game files.
-- Before such a boss starts, the mod puts the same actors around it as they stand around its spawner in its own
-- map: x forward and y right of it in cm, z over the ground found by a trace at that spot. They are markers only
-- (arrows, and a sphere or a text hidden in game; 献祭之蛇's centre also registers itself as her targeting spot;
-- 左殇's house is a building, placed with its mesh hidden); their collision goes off so nothing stands in the arena. The set faces the player, the way a boss waits for
-- whoever comes into its arena.
-- 冷荼 (BP_Monster_LengTu) also fights in phases: five rounds of summons, then herself. While she carries the
-- game's own "cannot be hated" marks she is out of reach by design: the arena sends nobody at her (untargetable).
-- Her phase marks are read every second and their changes logged.
local U=require('ue_observe')
local Stages={}
local MOBS='/PBZCombatAsset/ActorData/Mobs/'
local LENGTU='CharacterState.AbilityState.LengTu.'
local PERFORM_UNSELECTABLE='CharacterState.Unselectable.Force.Perform'
local ZUOSHANG_ABILITIES=MOBS..'054_ZuoShang/Ability/Abilities/'
local ZUOSHANG_TAG='CharacterState.AbilityState.ZuoShang.'
local ZUOSHANG_LOCK80=MOBS..'054_ZuoShang/AIConfig/GE_ZuoShang_MinHealth_80.GE_ZuoShang_MinHealth_80_C'
local ZUOSHANG_TRANSITIONS={
    {name='Phase1',ability='GA_ZuoShang_CA_01_C',floor=ZUOSHANG_LOCK80,
        path=ZUOSHANG_ABILITIES..'GA_ZuoShang_CA_01.GA_ZuoShang_CA_01_C:',
        unlock='Added_C04B104040EC81809D3C0AB11E2ED1C0'},
    {name='Phase2',ability='GA_ZuoShang_CA_02_C',
        path=ZUOSHANG_ABILITIES..'GA_ZuoShang_CA_02.GA_ZuoShang_CA_02_C:',
        unlock='Added_284246B1411E4F95F9C50FB89CB71ABF'},
}
-- Per boss: each marker's package and where it stands from the boss's spawner (yaw relative to the spawner's).
local STAGES={
    -- The pole ability adds this tag, and OnSummonsDead clears it after the last summon dies.
    BP_Monster_LionDancer_P2={label='最后一舞',props={},untargetable={PERFORM_UNSELECTABLE},
        tags={'CharacterState.AbilityState.LionDancer.OnPole',PERFORM_UNSELECTABLE}},
    BP_Monster_LengTu={label='冷荼',base=MOBS..'077_LengTu/',
        props={
            {name='BP_LengTu_SummonSlot_01',x=-163,y=-252,z=0,yaw=10},           -- round 1 (清道夫)
            {name='BP_LengTu_SummonSlot_02',x=149,y=411,z=0,yaw=-10},            -- round 2 on
            {name='BP_LengTu_SummonSlot_03',x=289,y=-965,z=0,yaw=25},
            {name='BP_LengTu_FriendlySummonSlot_01',x=1216,y=-63,z=0,yaw=-172.6},
            {name='BP_LengTu_ToBattle_SnapPoint',x=-338,y=-316,z=95,yaw=5},      -- 95 cm over her spawner
            {name='BP_LengTu_SwitchPhase_SnapPoint',x=-2213,y=-871,z=95,yaw=12.7}, -- on a ledge 3.3 m up there; its own floor here
        },
        tags={LENGTU..'Phase.P1',LENGTU..'Phase.P2',LENGTU..'Phase.P3',LENGTU..'Phase.P4',LENGTU..'Phase.P5',
            LENGTU..'Phase.Final',LENGTU..'IsInvulnerable',LENGTU..'OffCombat',LENGTU..'EnableMetaAI',LENGTU..'LeiDang',
            LENGTU..'FinishedQuest',LENGTU..'FirstTimeSummon','AI.Hatred.CanNotBeHatred','AI.Hatred.IgnoreByNPC',
            'CharacterState.Unselectable.Force.Perform'},
        -- From P4 (dolls, 舞狮) until P5 she has neither of the first two, only IsInvulnerable and
        -- AI.Hatred.IgnoreByNPC, the mark the game's NPCs leave her alone by (read in a fight: 225.9 s to 283.1 s).
        untargetable={'AI.Hatred.CanNotBeHatred','CharacterState.Unselectable.Force.Perform','AI.Hatred.IgnoreByNPC'},
        -- Her checkpoints (Save.P2..P4, written by BP_Monster_LengTu.UnlockTag, read in InitTags at BeginPlay) are kept
        -- in the save under her "Actor ID". The class default LengTu_Combat is the one her own fight in 断魂山 uses (its
        -- spawner sets none): a summoned 冷荼 moved the player's checkpoint (to P4). She gets the
        -- mod's own ID instead, cleared before she reads it so every fight starts at P1.
        -- When the save-repair button asks for it (options.checkpoint), the old ID's checkpoint is cleared first with
        -- her own ResetTags; she keeps that ID through BeginPlay, so what InitTags reads into UnLockTags is the read-back,
        -- and moves to the mod's ID right after (finished).
        saveId='PhantomGladiator_LengTu'},
    -- Warp targets of special moves (MotionWarping, the marker's Arrow): 玉瓒 GA_YuZan_CA_P1/P2 and her black hole,
    -- 独眼弓客 GA_DuYan_Skill_02_Snap, 献祭之蛇 GA_ChiLian_P2_CA_03, 烟千岁 GA_YanQianSui_Skill_01, 左殇 GA_ZuoShang_CA_02,
    -- CA_03 (up to the snap point, down to the landing point) and CA_GEd_01 (domain centre).
    BP_Monster_FemaleVessel_YuZan={label='玉瓒',base=MOBS..'068_YuZan/',
        props={{name='BP_YuZan_CA_Snap_Center',x=37,y=-232,z=1,yaw=14.7}}},
    -- His ground-eye bullets (BP_Bullet_EyeActor_02..04) start at the eye of their number; eye 01 has no position in his map.
    BP_Monster_DuYanBoss={label='独眼弓客',base=MOBS..'059_DuYan/',
        props={{name='BP_DuYan_CA_Snap_Center',x=464,y=-207,z=114,yaw=78.5},
            {name='BP_GroundEye_02',dir='WeaponData/Burst/Ground/',x=-1073,y=-2312,z=115,yaw=78.5},
            {name='BP_GroundEye_03',dir='WeaponData/Burst/Ground/',x=-345,y=9,z=75,yaw=78.5},
            {name='BP_GroundEye_04',dir='WeaponData/Burst/Ground/',x=2290,y=524,z=115,yaw=78.5}}},
    BP_Monster_ChiLian_P2={label='献祭之蛇',base=MOBS..'065_ChiLian_P2/',
        props={{name='BP_ChiLian_P2_Center',x=38,y=-1224,z=9,yaw=-119.6}}},
    BP_Monster_YanQianSui={label='烟千岁',base=MOBS..'073_YanQianSui/',
        props={{name='BP_YanQianSui_SnapPoint',x=732,y=203,z=182,yaw=15}}},
    -- His grab GA_ZuoShang_CA_GEx_01 calls the house's PlayAnim: the house plays its collapse and a roof-cut effect
    -- comes out at its Arrow (24 m ahead of it, 10 m up). In his map it is a whole building; here its mesh is hidden
    -- and it does not collide, so only the effect shows. It leaves with him.
    BP_Monster_ZuoShang={label='左殇',base=MOBS..'054_ZuoShang/',
        props={{name='BP_ZuoShang_CA_02_SnapPoint',x=-1104,y=79,z=743,yaw=-0.5},
            {name='BP_ZuoShang_CA_03_SnapPoint',x=-1683,y=77,z=1392,yaw=0.4},
            {name='BP_ZuoShang_CA_03_DomainCenter',x=463,y=202,z=-2,yaw=-175},
            {name='BP_ZuoShang_House',dir='House/',x=594,y=134,z=0,yaw=-175,hide={'ZhuLinGuWu_Break'}}},
        groups={weapons={label='地面武器',tag='Targeting.Target.ZuoshangSword',reveal='StaticMesh',
            revealOn=MOBS..'054_ZuoShang/Bullet/BP_ZuoShang_GroundWeapon_Base.BP_ZuoShang_GroundWeapon_Base_C:FlyUp'}}},
    -- His ability pool (AbilityPool_ZuoShang_Ending) has GA_ZuoShang_CA_03 too. Without its two markers he warped to the
    -- world origin and fell through the floor (FightWatch: 495 m in one second to (-11,-6,1977), then down to
    -- Z=-17510). In 断魂山 they stand with 龙体左殇's, in cell 802NKFODLXIOJ3T67PDWNPKPN; these are from his own spawner.
    BP_Monster_ZuoShang_Ending={label='左殇（银发）',base=MOBS..'054_ZuoShang/',
        props={{name='BP_ZuoShang_House',dir='House/',x=55,y=102,z=0,yaw=-175,hide={'ZhuLinGuWu_Break'}},
            {name='BP_ZuoShang_CA_03_LandingPoint',x=-494,y=-18,z=0,yaw=0},
            {name='BP_ZuoShang_CA_03_SnapPoint',x=-2227,y=-18,z=1402,yaw=0}}},
    BP_Monster_ZuoShang_P2={label='龙体左殇',base=MOBS..'054_ZuoShang/',
        props={{name='BP_ZuoShang_CA_03_LandingPoint',x=275,y=-18,z=0,yaw=0},
            {name='BP_ZuoShang_CA_03_SnapPoint',x=-1459,y=-18,z=1402,yaw=0}}},
    -- 火流星 GA_GuiChai_Red_Passive_Summon: his twin blades come out at the two summon points, warp in to the snap
    -- points (GA_GuiChai_Black_TwinBlade_Summon_Intro_01_New) and his AI's base is the summon base.
    BP_Monster_GuiChai_Red={label='火流星',private=true,base=MOBS..'069_GuiChai_Red/Setup/',
        props={{name='BP_Monster_GuiChai_Red_SnapPoint_01',x=579,y=-29,z=0,yaw=85.6},
            {name='BP_Monster_GuiChai_Red_SnapPoint_02',x=974,y=10,z=0,yaw=-90.7},
            {name='BP_Monster_GuiChai_Red_SummonBase',x=721,y=-27,z=0,yaw=-6.3},
            {name='BP_Monster_GuiChai_Red_SummonPoint_01',x=504,y=-281,z=0,yaw=87},
            {name='BP_Monster_GuiChai_Red_SummonPoint_02',x=925,y=248,z=3,yaw=-94.2}}},
    -- The centre their AI is given as its base (blackboard AssignBaseActor) for a special move.
    BP_Monster_CanQu_BiHai={label='碧海大师残躯',base=MOBS..'CanQu_BiHai/Ability/Passive/',
        props={{name='BP_Monster_CanQu_BiHai_ToCenter',x=631,y=202,z=23,yaw=-5.7}}},
    BP_Monster_Danghui={label='荡秽',base=MOBS..'DangHui/Ability/Passive/',
        props={{name='BP_Monster_DangHui_ToCenter',x=-600,y=95,z=116,yaw=-2}}},
    BP_Monster_WuXuan={label='武轩',base=MOBS..'JiangJun/Ability/WuXuan/Passive/',
        props={{name='BP_Monster_WuXuan_CAToCenter',x=1078,y=-59,z=26,yaw=10.9}}},
}
-- 左殇's ground weapons: 42 swords, hammers and clubs stuck in the ground around his spawner in 竹林古屋
-- (/Game/Maps/B01/PBZ_WP_ZhuLinGuWu). Each registers itself on BeginPlay as a Targeting.Target.ZuoshangSword target;
-- his phase move GA_ZuoShang_CA_02 takes every one of those, and each rises, turns to the player and fires a sword
-- bullet as 左殇 (BulletData.CreateBullet with his avatar), then destroys itself. Without them the move only
-- played its show. Placed at x/y from his spawner, on the ground (their height differences there are
-- the slope of his arena), with their full tilt as a quaternion in his spawner's frame, registered but unseen: the
-- arena is not his and they do not collide, so standing there they were walked through. Each one shows as the move
-- picks it up (a hook on FlyUp shows its StaticMesh and the effect under it). Their Owner
-- is 左殇, so their turn to "the player" finds him and gets his opponent (player_aim.lua).
local WEAPON='BP_ZuoShang_GroundWeapon_Base'
for i,w in ipairs({
        {'Club',-563,555,0.8339,-0.057,-0.5222,0.1694},
        {'Club',-460,-795,0.0351,-0.0609,-0.5673,-0.8205},
        {'Club',-436,-420,0.7486,-0.0858,-0.6364,0.1649},
        {'Club',-372,886,-0.0634,0.0149,-0.9714,-0.2285},
        {'Club',-72,787,-0.1351,0.444,-0.1999,0.8629},
        {'Club',7,1290,0.1491,0.1057,-0.8022,0.5685},
        {'Club',189,288,0.094,-0.0339,-0.9361,-0.3374},
        {'Club',191,-1291,0.5008,0.126,-0.856,-0.0243},
        {'Club',457,1487,0.7609,-0.1159,-0.6223,0.1429},
        {'Club',664,-1371,0.7989,0.2516,-0.5298,-0.1336},
        {'Hammer',-617,-775,-0.8311,-0.1216,0.5357,-0.0868},
        {'Hammer',-607,958,0.8404,0.0738,-0.5342,-0.0533},
        {'Hammer',-606,1216,0.7897,0.0142,-0.6116,0.0462},
        {'Hammer',-592,603,0.7823,0.0074,-0.6198,0.0607},
        {'Hammer',-575,-1219,-0.9422,-0.2373,0.199,-0.1279},
        {'Hammer',-491,-422,0.4767,0.5999,-0.5243,-0.3715},
        {'Hammer',-341,793,-0.0238,0.7455,-0.666,-0.005},
        {'Hammer',-297,287,0.2282,0.7102,-0.6256,-0.2286},
        {'Hammer',-213,1413,0.6618,0.0187,-0.7402,0.1171},
        {'Hammer',-181,1051,0.4694,0.5807,-0.5103,-0.4266},
        {'Hammer',-19,628,-0.4426,0.6256,-0.5276,0.3667},
        {'Hammer',1,-1313,-0.2654,0.9285,-0.2577,0.0319},
        {'Hammer',85,-566,0.0597,0.7667,-0.6378,-0.0431},
        {'Hammer',255,1588,-0.3702,0.5847,0.1477,0.7066},
        {'Knife',-596,634,0.7838,0.0209,-0.6091,0.1196},
        {'Knife',-586,1263,-0.016,-0.554,-0.1079,-0.8253},
        {'Knife',-583,941,0.7838,0.0209,-0.6091,0.1196},
        {'Knife',-577,-874,-0.5788,-0.4675,0.3601,-0.5628},
        {'Knife',-576,-843,0.7401,0.0829,-0.6608,0.0934},
        {'Knife',-532,-171,-0.5864,-0.5068,0.3932,-0.4947},
        {'Knife',-494,-596,-0.727,-0.1612,0.6471,-0.1632},
        {'Knife',-381,-28,-0.0911,-0.9958,-0.0122,0.0012},
        {'Knife',-205,392,0.0458,0.5855,-0.1682,0.7917},
        {'Knife',-154,-1353,-0.7097,-0.4848,0.2384,-0.4521},
        {'Knife',-131,-221,-0.1383,0.72,-0.0898,0.6741},
        {'Knife',-57,1471,0.7521,-0.1155,-0.6187,0.1955},
        {'Knife',-15,984,0.6888,0.3287,-0.6292,0.1472},
        {'Knife',139,553,-0.8296,-0.5583,-0.0086,-0.0087},
        {'Knife',259,-815,-0.8296,-0.5583,-0.0086,-0.0087},
        {'Knife',389,890,-0.1361,-0.9906,-0.0122,0.0006},
        {'Knife',466,-1267,-0.3915,-0.7652,-0.0068,-0.5111},
        {'Knife',597,428,0.7038,-0.3455,-0.5949,-0.177},
})do
    local props=STAGES.BP_Monster_ZuoShang.props
    props[#props+1]={name=WEAPON..(w[1]~='' and '_'..w[1] or ''),dir='Bullet/',key='weapon'..i,group='weapons',
        x=w[2],y=w[3],z=0,yaw=0,q={X=w[4],Y=w[5],Z=w[6],W=w[7]}}
end
-- The summon transform stands 50 cm over the player's capsule centre (arena_controller.lua): about 140 cm
-- over the ground, used when the trace finds none.
local GROUND_BELOW=140
-- A marker of her own map within this (cm, flat) of where the mod's would stand is used where it is.
local NEAR=5000
-- These single markers are read as AssignBaseActor by the native passives.
local MOVING_CENTER={BP_Monster_CanQu_BiHai=true,BP_Monster_Danghui=true,BP_Monster_WuXuan=true}
local CENTER_STEP,CENTER_SAMPLE=1200,1.5
-- Classes that only get the save ID (no markers): BP_Monster_LengTu_Preview is a BP_Monster_LengTu with the same default ID.
local SAVE_ONLY={BP_Monster_LengTu_Preview={label='冷荼（预览）',saveId='PhantomGladiator_LengTu'}}

local function short(text)return (text:gsub('^'..LENGTU:gsub('%.','%%.'),'')) end

function Stages.isStaged(className)
    return type(className)=='string' and STAGES[(className:gsub('_C$',''))]~=nil
end

function Stages.new(options)
    local log=options.log or function()end
    local now=options.now or os.clock
    local self={records={},placed=0,failures=0,borrowed=0}
    local shared={}   -- Shared markers belong to one world; Fire Meteor's markers belong to one caster.
    local fireCleanup={}
    local find=options.staticFind or function(path)return StaticFindObject(path)end
    local register=options.registerHook or function(...)return RegisterHook(...)end
    local unregister=options.unregisterHook or function(...)return UnregisterHook(...)end
    local unseen={}     -- actor address -> {actor=, component=, label=}: placed hidden, shown when used
    local stageHooks={}   -- function path -> {pre=, post=, purpose=}
    local nextTransitionCheck,reportedTransitionWait=0,{}
    local revealed,revealedLogged,revealLines=0,0,0
    local function say(text)log('[BossStage] '..text)end
    local function className(actor)
        if not U.valid(actor) then return '?' end
        local got,cls=pcall(function()return actor:GetClass()end)
        if not got or not U.valid(cls) then return '?' end
        local ok,name=pcall(function()return cls:GetFName():ToString()end)
        return ok and type(name)=='string' and name or '?'
    end
    local function gone(actor)
        if not U.valid(actor) then return true end
        local ok,destroying=pcall(options.isDestroying,actor)
        return ok and destroying==true
    end
    local function where(actor)
        local at=not gone(actor) and options.location and options.location(actor) or nil
        return at and type(at.X)=='number' and at or nil
    end
    local fname=options.fname or function(text)return FName(text)end
    local function idOf(actor)
        local id=U.field(actor,'Actor ID')
        local ok,text=pcall(function()return id:ToString()end)
        return ok and type(text)=='string' and text or nil
    end
    local function count(actor,tag)
        local ok,n=pcall(options.tagCount,actor,tag)
        return ok and type(n)=='number' and n or nil
    end
    local function quat(degrees)
        local half=math.rad(degrees)/2
        return {X=0,Y=0,Z=math.sin(half),W=math.cos(half)}
    end
    -- A placed-hidden actor the game now uses (FlyUp): show the component and what hangs under it. Runs after the
    -- function, in the game's call.
    local function reveal(context)
        local actor=U.unwrap(context)
        if options.onUsed then pcall(options.onUsed,actor) end
        local key=U.key(actor)
        local entry=key and unseen[key]
        if not entry then return nil end
        unseen[key]=nil
        local part=U.field(actor,entry.component)
        local called,okSeen,visible=false,false,nil
        if U.valid(part) then
            called=pcall(function()part:SetVisibility(true,true)end)
            okSeen,visible=pcall(function()return part:IsVisible()end)
        end
        revealed=revealed+1
        if revealLines<3 or visible~=true then
            revealLines=revealLines+1
            say(string.format('%s被招式取用，显现 %s 调用=%s 读回可见=%s 累计显现=%d',entry.label,className(actor),tostring(called),
                okSeen and tostring(visible) or '?',revealed))
        end
        return nil
    end
    local function stageHook(path,callback,purpose)
        if stageHooks[path] then return true end
        local okFind,found=pcall(find,path)
        if not okFind or not U.valid(found) then return false end
        local ok,pre,post=pcall(register,path,callback)
        if ok and type(pre)=='number' and type(post)=='number' then
            stageHooks[path]={pre=pre,post=post,purpose=purpose}
            say(purpose..'挂钩注册ID读回 pre='..pre..' post='..post)
            return true
        end
        return false
    end
    local function floorOf(actor,field)
        return U.struct(U.field(U.field(actor,'AttributeSetBase'),field),'CurrentValue')
    end
    local function confirmFirstFloor(actor,path)
        local world=options.world and options.world()
        local hp,max=floorOf(actor,'Health_Min'),floorOf(actor,'Health_Max')
        if not U.inWorld(actor,world) or type(hp)~='number' or type(max)~='number' or not (max>0)
            or not (math.abs(hp-max*.8)<=math.max(.1,max*.000001)) then return false end
        local ok,effect=pcall(find,path)
        if not ok or not U.valid(effect) then return false end
        local asc=U.field(actor,'AbilitySystemComponent')
        if not U.valid(asc) then return false end
        local checked,n=pcall(function()
            return effect:IsAnyClass()==true and effect:GetFullName():match('^%S+ (/.+)$')==path
                and U.key(asc:GetOwner())==U.key(actor) and asc:GetGameplayEffectCount(effect,nil,true)
        end)
        return checked and type(n)=='number' and n>0
    end
    -- In both transitions, End can run without the native UnlockHealth event.
    local function finishTransition(phase,context,cancelled)
        local ability=U.unwrap(context)
        if not U.valid(ability) or className(ability)~=phase.ability then return end
        local got,avatar=pcall(function()return ability:GetAvatarActorFromActorInfo()end)
        local key=got and U.key(U.unwrap(avatar))
        local record=key and self.records[key]
        if not record or record.stage~=STAGES.BP_Monster_ZuoShang or gone(record.actor) then return end
        local actor=record.actor
        local ok,hp=pcall(options.hp,actor)
        if not ok or type(hp)~='number' or not (hp>0) then return end
        local tag=ZUOSHANG_TAG..phase.name
        local before=count(actor,tag)
        if not before or before<=0 or phase.floor and not confirmFirstFloor(actor,phase.floor) then return end
        local found,callback=pcall(find,phase.path..phase.unlock)
        if not found or not U.valid(callback) or not U.valid(ability) then
            say('左殇 '..phase.name..' 结束后标签='..before..'，原版解锁回调不可用')
            return
        end
        local health,shachi=floorOf(actor,'Health_Min'),floorOf(actor,'Shachi_Min')
        local called=pcall(function()ability[phase.unlock](ability)end)
        local after=count(actor,tag)
        say(string.format('左殇补走原版解锁 %s=%s -> %s 取消=%s 调用=%s Health_Min=%s -> %s Shachi_Min=%s -> %s 读回=%s',
            phase.name,tostring(before),tostring(after),tostring(U.unwrap(cancelled)),tostring(called),
            tostring(health),tostring((floorOf(actor,'Health_Min'))),tostring(shachi),tostring((floorOf(actor,'Shachi_Min'))),
            tostring(called and after==0)))
    end
    local function watchTransition(t)
        if t<nextTransitionCheck then return end
        nextTransitionCheck=t+1
        for _,phase in ipairs(ZUOSHANG_TRANSITIONS)do
            local path=phase.path..'K2_OnEndAbility'
            if not stageHooks[path] then
                local function ended(context,cancelled)finishTransition(phase,context,cancelled)end
                if stageHook(path,ended,'左殇 '..phase.name..' 转阶段') then
                    reportedTransitionWait[path]=nil
                elseif not reportedTransitionWait[path] then
                    reportedTransitionWait[path]=true
                    say('左殇 '..phase.name..' 转阶段挂钩暂未读到，等待技能载入')
                end
            end
        end
    end
    local function releaseHook(path,hook)
        local ok,err=pcall(unregister,path,hook.pre,hook.post)
        say('摘除'..hook.purpose..'挂钩 调用='..tostring(ok)..(ok and '' or ' 错误='..tostring(err))..' 本场显现='..revealed)
        if ok then stageHooks[path]=nil end
    end
    local function qmul(a,b)
        return {X=a.W*b.X+a.X*b.W+a.Y*b.Z-a.Z*b.Y,Y=a.W*b.Y-a.X*b.Z+a.Y*b.W+a.Z*b.X,
            Z=a.W*b.Z+a.X*b.Y-a.Y*b.X+a.Z*b.W,W=a.W*b.W-a.X*b.X-a.Y*b.Y-a.Z*b.Z}
    end
    -- Toward the player from where she is summoned; 0 when the player cannot be read.
    local function facing(origin)
        local player=options.player and options.player()
        local at=player and where(player)
        if not at then return 0 end
        local dx,dy=at.X-origin.X,at.Y-origin.Y
        if dx*dx+dy*dy<1 then return 0 end
        return math.deg(math.atan(dy,dx))
    end

    -- One of her own map's markers, far from where the mod's would stand: moved there (made movable first), put back
    -- when the last boss using it leaves (release). Her abilities take the first actor of the class, so the mod's own
    -- placed beside it might not be the one found.
    local function borrow(id,prop,used,far,x,y,z,yaw,ground,world,cls,lib)
        local at=where(used)
        local okRot,rot=pcall(function()
            local r=U.unwrap(used:K2_GetActorRotation())
            return {Pitch=r.Pitch,Yaw=r.Yaw,Roll=r.Roll}
        end)
        local root=U.field(used,'RootComponent')
        local mobility=U.field(root,'Mobility')
        local was={location={X=at.X,Y=at.Y,Z=at.Z},rotation=okRot and rot or nil,mobility=type(mobility)=='number' and mobility or nil}
        local movable=U.valid(root) and pcall(function()root:SetMobility(2)end)
        local called=pcall(function()used:K2_SetActorLocationAndRotation({X=x,Y=y,Z=z},{Pitch=0,Yaw=yaw+prop.yaw,Roll=0},false,{},true)end)
        local now=where(used)
        local off=now and math.sqrt((now.X-x)^2+(now.Y-y)^2+(now.Z-z)^2)
        local okFound,found=pcall(function()return lib:GetActorOfClass(world,cls)end)
        local seen=okFound and U.key(U.unwrap(found))==U.key(used)
        shared[id]={actor=used,users=1,borrowed=was}
        local ok=called and off~=nil and off<100 and seen
        if ok then self.borrowed=self.borrowed+1 else self.failures=self.failures+1 end
        return string.format('%s=地图上那个在 %.0f 米外，借过来放到这里 可移动=%s 调用=%s 位置读回差=%s 地面=%s 她按类能找到=%s（她离场时放回原处）',
            prop.name,far/100,tostring(movable),tostring(called),off and string.format('%.0fcm',off) or '?',
            ground and string.format('%.0f',ground) or '没找到（按召唤高度估）',tostring(seen)),ok and 'borrowed' or 'failed'
    end

    -- One marker: reused when the mod already placed it. One of her own map's is used where it stands when that is
    -- near (she is in her own arena), and borrowed when it stands far: in 断魂山 her summons came out in her own arena
    -- some 380 m off and the fight there never ended.
    local function markerKey(stage,prop,ownerKey,worldKey)
        return stage.private and (ownerKey..'/'..prop.name) or worldKey..'/'..(prop.key or prop.name)
    end
    -- Group weapons register as soon as they spawn. Only native members count as a pre-existing map group.
    local function mapGroupPresent(scan,world,className)
        if scan.classes[className]~=nil then return scan.classes[className] end
        if not scan.owned then
            scan.owned={}
            for _,lease in pairs(shared)do
                if lease.group and U.inWorld(lease.actor,world) and not gone(lease.actor) then
                    local key=U.key(lease.actor)
                    if key then scan.owned[key]=true end
                end
            end
        end
        local ok,values=pcall(options.findAll,className)
        local list=ok and (values==nil and {} or U.array(values))
        if not list then return nil end
        for _,actor in ipairs(list)do
            local key=U.key(actor)
            if key and not scan.owned[key] and U.inWorld(actor,world) and not gone(actor) then
                local named,name=pcall(function()return actor:GetFName():ToString()end)
                if not named or type(name)~='string' then return nil end
                if not name:find('^Default__') then scan.classes[className]=true;return true end
            end
        end
        scan.classes[className]=false;return false
    end
    local function place(stage,prop,origin,yaw,world,owner,id,groupScan)
        local mine=shared[id]
        if mine and not gone(mine.actor) then
            mine.users=mine.users+1
            return prop.name..'=沿用已放的（共用 '..mine.users..' 个）','shared'
        end
        shared[id]=nil
        local turn=math.rad(yaw)
        local c,s=math.cos(turn),math.sin(turn)
        local x,y=origin.X+prop.x*c-prop.y*s,origin.Y+prop.x*s+prop.y*c
        local path=stage.base..(prop.dir or '')..prop.name..'.'..prop.name..'_C'
        local cls=options.findClass and options.findClass(path)
        local lib=options.statics and options.statics()
        local okAll,list=false,nil
        if prop.group then
            local present=mapGroupPresent(groupScan,world,prop.name..'_C')
            if present==true then return prop.name..'=沿用本地图原生物件','map' end
            if present==nil then self.failures=self.failures+1;return prop.name..'=本地图物件名单待读回','failed' end
        elseif not stage.private then okAll,list=pcall(options.findAll,prop.name..'_C') end
        for _,actor in ipairs(okAll and type(list)=='table' and list or {})do
            if not U.inWorld(actor,world) or gone(actor) then goto nextMapActor end
            local okName,own=pcall(function()return actor:GetFName():ToString()end)
            if okName and type(own)=='string' and not own:find('^Default__') then
                -- The one her abilities will find: the first of the class.
                local used=actor
                if U.valid(cls) and U.valid(lib) and U.valid(world) then
                    local okFound,found=pcall(function()return lib:GetActorOfClass(world,cls)end)
                    found=okFound and U.unwrap(found) or nil
                    if U.inWorld(found,world) and not gone(found) then used=found end
                end
                local at=where(used)
                local far=at and math.sqrt((at.X-x)^2+(at.Y-y)^2)
                if not far or far<=NEAR or prop.group or prop.q or not (U.valid(cls) and U.valid(lib) and U.valid(world)) then
                    return prop.name..'=地图上已有一个'..(far and string.format('（离这里 %.0f 米）',far/100) or '')..'，她会用地图上的','map'
                end
                local okGround,ground=pcall(options.ground,world,x,y,origin.Z)
                ground=okGround and type(ground)=='number' and ground or nil
                return borrow(id,prop,used,far,x,y,(ground or origin.Z-GROUND_BELOW)+prop.z,yaw,ground,world,cls,lib)
            end
            ::nextMapActor::
        end
        local loaded=false
        if not U.valid(cls) and options.loadClass then cls=options.loadClass(path);loaded=U.valid(cls) end
        if not U.valid(cls) or not U.valid(lib) or not U.valid(world) then
            self.failures=self.failures+1
            return string.format('%s=没放（类=%s 函数库=%s World=%s）',prop.name,tostring(U.valid(cls)),tostring(U.valid(lib)),tostring(U.valid(world))),'failed'
        end
        local okGround,ground=pcall(options.ground,world,x,y,origin.Z)
        ground=okGround and type(ground)=='number' and ground or nil
        local z=(ground or origin.Z-GROUND_BELOW)+prop.z
        local rotation=prop.q and qmul(quat(yaw),prop.q) or quat(yaw+prop.yaw)
        local t={Translation={X=x,Y=y,Z=z},Rotation=rotation,Scale3D={X=1,Y=1,Z=1}}
        local began,actor=pcall(function()return lib:BeginDeferredActorSpawnFromClass(world,cls,t,1,owner,1)end)
        actor=began and U.unwrap(actor) or nil
        if not U.valid(actor) then
            self.failures=self.failures+1
            return prop.name..'=生成没返回有效对象','failed'
        end
        local finished=pcall(function()lib:FinishSpawningActor(actor,t,1)end)
        shared[id]={actor=actor,users=1,class=cls,group=prop.group}
        if prop.group then
            local key=U.key(actor)
            if key then groupScan.owned[key]=true end
        end
        local quiet=pcall(function()actor:SetActorEnableCollision(false)end)
        local okCollision,collision=pcall(function()return actor:GetActorEnableCollision()end)
        -- Components that would show (左殇's house): hidden, the actor and its own effects stay.
        local hidden,shown={},false
        local def=prop.group and stage.groups and stage.groups[prop.group]
        local hide=prop.hide or (def and def.reveal and {def.reveal}) or {}
        for _,component in ipairs(hide)do
            local part=U.field(actor,component)
            local called,okSeen,visible=false,false,nil
            if U.valid(part) then
                called=pcall(function()part:SetVisibility(false,true)end)
                okSeen,visible=pcall(function()return part:IsVisible()end)
            end
            shown=shown or not okSeen or visible~=false
            hidden[#hidden+1]=string.format(' 隐藏 %s 调用=%s 读回可见=%s',component,tostring(called),okSeen and tostring(visible) or '?')
        end
        local at=where(actor)
        local off=at and math.sqrt((at.X-x)^2+(at.Y-y)^2+(at.Z-z)^2)
        -- One of many of a class (a group) is not looked up by class; the group's own readback counts them.
        local seen=true
        if not prop.group and not stage.private then
            local okFound,found=pcall(function()return lib:GetActorOfClass(world,cls)end)
            seen=okFound and U.key(U.unwrap(found))==U.key(actor)
        end
        local owned=owner==nil or U.key(U.field(actor,'Owner'))==U.key(owner)
        if stage.private then shared[id].ready=finished and owned and okCollision and collision==false and off and off<100 end
        if finished and seen and owned and not shown then self.placed=self.placed+1 else self.failures=self.failures+1 end
        if def and def.reveal and not shown then
            unseen[U.key(actor)]={actor=actor,component=def.reveal,label=def.label}
        end
        if prop.group then
            return string.format('%s#%s 完成生成=%s 主人读回=%s 地面=%s',prop.name,tostring(prop.key),tostring(finished),tostring(owned),
                ground and string.format('%.0f',ground) or '没找到'),(finished and owned) and 'placed' or 'failed'
        end
        return string.format('%s=%s 完成生成=%s 位置读回差=%s 地面=%s 碰撞关=%s 读回碰撞=%s 她按类能找到=%s%s',prop.name,
            loaded and '加载类后放好' or '放好',tostring(finished),off and string.format('%.0fcm',off) or '?',
            ground and string.format('%.0f',ground) or '没找到（按召唤高度估）',tostring(quiet),okCollision and tostring(collision) or '?',tostring(seen),
            table.concat(hidden)),'placed'
    end

    local pendingSave={}   -- actor address -> {stage=, id=, called=, error=}: an old ID cleared, the move waits for finished()
    local function tagNames(container)
        local list=U.array(U.struct(container,'GameplayTags'))
        if not list then return nil end
        local out={}
        for _,tag in ipairs(list)do
            local ok,t=pcall(function()return U.struct(tag,'TagName'):ToString()end)
            out[#out+1]=ok and type(t)=='string' and t or '?'
        end
        return out
    end
    -- Her checkpoint goes under the mod's own ID, cleared there (her own ResetTags).
    local function moveSave(actor,stage,note)
        local before=idOf(actor)
        local entry=before and options.saveData and select(2,pcall(options.saveData,before))
        local wrote,writeError=pcall(function()actor['Actor ID']=fname(stage.saveId)end)
        local after=idOf(actor)
        local moved=after==stage.saveId
        local reset,resetError=false,'没换成'
        if moved then reset,resetError=pcall(function()actor:ResetTags()end) end
        local ours=moved and options.saveData and select(2,pcall(options.saveData,stage.saveId))
        if not moved or not reset then self.failures=self.failures+1 end
        say(string.format('%s 存档 ID：原来=%s（原地图那场也用它，存档里有记录=%s）改成 %s 写入=%s 读回=%s；清空这条的阶段进度 调用=%s 存档里有记录=%s%s%s',
            stage.label,tostring(before),tostring(entry==nil and '读不到' or entry),stage.saveId,tostring(wrote),tostring(after),tostring(reset),
            tostring(ours==nil and '读不到' or ours),(wrote and '' or ' 写入错误='..tostring(writeError))..(reset and '' or ' 清空错误='..tostring(resetError)),
            note or ''))
    end
    -- Before FinishSpawn: the old ID's checkpoint cleared (the save-repair button asked) and the move left for after
    -- BeginPlay; otherwise the move now.
    local function saveId(actor,stage)
        local before=idOf(actor)
        local check=options.checkpoint
        if before and before~=stage.saveId and check and check.wants(before) then
            local called,err=pcall(function()actor:ResetTags()end)
            pendingSave[U.key(actor)]={actor=actor,stage=stage,id=before,called=called,error=err}
            say(string.format('%s：按"修复存档"清掉存档里 %s 的阶段进度（模组以前写的）：ResetTags 调用=%s%s；她先用这个 ID 出生，出生时读到的进度就是读回，之后换成 %s',
                stage.label,before,tostring(called),called and '' or '('..tostring(err)..')',stage.saveId))
            return
        end
        moveSave(actor,stage)
    end
    -- After FinishSpawn (BeginPlay ran InitTags): the read-back of a cleared checkpoint, then the move.
    function self:finished(actor)
        local key=U.key(actor)
        local record=key and self.records[key]
        if record and record.stage==STAGES.BP_Monster_ZuoShang then watchTransition(now()) end
        local pending=key and pendingSave[key]
        if not pending then return nil end
        pendingSave[key]=nil
        local read=U.valid(actor) and tagNames(U.field(actor,'UnLockTags')) or nil
        local ok=pending.called and read~=nil and #read==0
        if options.checkpoint and options.checkpoint.done then pcall(options.checkpoint.done,pending.id,ok,read) end
        if not U.valid(actor) then say(pending.stage.label..'：出生后对象失效，读不到清掉后的阶段进度');return {ok=false} end
        moveSave(actor,pending.stage,string.format('；%s 清掉后出生时读到的阶段进度=[%s] %s',pending.id,read and table.concat(read,',') or '读不到',
            ok and '已清空' or '没清空'))
        return {ok=ok}
    end

    -- Before FinishSpawn. Not a staged boss: nothing happens and nil comes back.
    local fireLookupPath='/Script/Engine.GameplayStatics:GetActorOfClass'
    local function fireWorld(record,actor,ability)
        local w=record.world
        if options.world then w=options.world() end
        if U.key(w)==record.worldKey and U.inWorld(actor,w) and U.inWorld(ability,w) then return w end
    end
    local function fireLookup(_,context,class)
        if options.inGameThread and not options.inGameThread() then return end
        local cls=U.unwrap(class)
        if not U.valid(cls) then return end
        local ok,name=pcall(function()return cls:GetFName():ToString()end)
        if not ok or type(name)~='string' or not name:match('^BP_Monster_GuiChai_Red_') then return end
        local ability=U.unwrap(context)
        if U.className(ability)~='GA_GuiChai_Red_Passive_Summon_C' then return end
        local got,actor=pcall(function()return ability:GetAvatarActorFromActorInfo()end)
        local key=got and U.key(U.unwrap(actor));local record=key and self.records[key]
        if not record or not record.stage.private or record.released or not U.valid(record.actor) then return end
        local world=fireWorld(record,U.unwrap(actor),ability)
        if not world then return end
        if record.solo then
            if options.firePassive then options.firePassive(ability) end
            return
        end
        local mine=record.markerClasses and record.markerClasses[U.key(cls)]
        if mine and U.key(mine.class)==U.key(cls) and not gone(mine.actor) and U.inWorld(mine.actor,world)
            and U.key(U.field(mine.actor,'Owner'))==key then
            if not record.lookups then record.lookups={} end
            if not record.lookups[name] then
                record.lookups[name]=true;say('火流星召援点归属读回 '..key..' '..name..' -> '..tostring(U.key(mine.actor)))
            end
            return mine.actor
        end
    end
    function self:firePoints(actor,ability)
        local key=U.key(actor);local r=key and self.records[key]
        if not r or r.solo or not r.stage.private or not r.markerClasses or not U.valid(ability) then return end
        local world=fireWorld(r,actor,ability)
        if not world then return end
        local abilityKey=U.key(ability)
        if r.abilityKey~=abilityKey then r.abilityKey=abilityKey;r.pointReads=0;r.readAfter=0;r.pointsReady=false end
        local t=now()
        if r.pointsReady or r.pointReads>=4 or t<r.readAfter or U.field(ability,'bIsActive')~=true then return end
        r.readAfter=t+1;r.pointReads=r.pointReads+1
        local matched=0
        for _,field in ipairs({'SummonPoint_01','SummonPoint_02','SnapPoint_01','SnapPoint_02'})do
            local lease=r.leases[key..'/BP_Monster_GuiChai_Red_'..field]
            if lease and not gone(lease.actor) and U.inWorld(lease.actor,world) and U.key(U.field(lease.actor,'Owner'))==key then
                local current,readable=U.field(ability,field)
                if readable and U.key(current)~=U.key(lease.actor) then pcall(function()ability[field]=lease.actor end) end
                if U.key(U.field(ability,field))==U.key(lease.actor) then matched=matched+1 end
            end
        end
        local base=r.leases[key..'/BP_Monster_GuiChai_Red_SummonBase']
        local bound=base and not gone(base.actor) and U.inWorld(base.actor,world) and U.key(U.field(base.actor,'Owner'))==key
            and options.fireBase and options.fireBase(actor,base.actor)==true
        r.pointsReady=matched==4 and bound==true
        say('火流星召援被动点位读回='..matched..'/4 黑板中心相符='..tostring(bound==true)..' 本体='..key)
    end
    function self:prepare(actor,transform,world,reinforcements)
        local name=className(actor):gsub('_C$','')
        local stage=STAGES[name]
        if not stage then
            if SAVE_ONLY[name] then saveId(actor,SAVE_ONLY[name]);return {ok=true} end
            return nil
        end
        local key=U.key(actor)
        if stage.private then
            if not key or not stageHook(fireLookupPath,fireLookup,'火流星召援点') then return {ok=false,required=true} end
            if reinforcements==false then
                self.records[key]={actor=actor,key=key,name=name,stage=stage,at=now(),solo=true,leases={},world=world,worldKey=U.key(world)}
                return {ok=true}
            end
        end
        if key and #stage.props==0 then
            self.records[key]={actor=actor,key=key,name=name,stage=stage,at=now()}
            return {ok=true}
        end
        local origin=transform and transform.Translation
        local worldKey=U.key(world)
        if not key or not worldKey or not origin or type(origin.X)~='number' then
            self.failures=self.failures+1
            say(stage.label..'：当前世界或召唤位置不可读，没放场地物件')
            return {ok=false}
        end
        local yaw=facing(origin)
        local named,identity=pcall(function()return actor:GetFullName()end)
        if not named or type(identity)~='string' then named,identity=pcall(function()return actor:GetFName():ToString()end) end
        identity=named and type(identity)=='string' and identity or nil
        local previous=self.records[key]
        if previous and (previous.stage~=stage or previous.worldKey~=worldKey or not identity or previous.identity~=identity) then
            self:release(previous,'演员身份已改变');previous=nil
        end
        local leases=previous and previous.leases or {}
        local parts,groups={},{}
        local groupScan=stage.groups and {classes={}}
        for _,prop in ipairs(stage.props)do
            local id=markerKey(stage,prop,key,worldKey)
            local mine=leases[id]
            local text,result
            if mine and shared[id]==mine and not gone(mine.actor) then
                text,result=prop.name..'=沿用本角色已登记的物件','shared'
            else
                local before=shared[id];local users=before and before.users or 0
                text,result=place(stage,prop,origin,yaw,world,actor,id,groupScan)
                local acquired=shared[id]
                if acquired and (acquired~=before or acquired.users>users) then leases[id]=acquired end
            end
            if prop.group then
                local g=groups[prop.group] or {total=0,placed=0,shared=0,map=0,failed=0,first={}}
                groups[prop.group]=g
                g.total=g.total+1;g[result]=(g[result] or 0)+1
                if result=='failed' and #g.first<3 then g.first[#g.first+1]=text end
            else parts[#parts+1]=text end
        end
        for name,g in pairs(groups)do
            local def=stage.groups and stage.groups[name] or {label=name}
            local hooked=def.revealOn and stageHook(def.revealOn,reveal,'用时显现')
            local registered=def.tag and options.targetsByTag and select(2,pcall(options.targetsByTag,def.tag))
            parts[#parts+1]=string.format('%s %d 个：放好=%d 沿用=%d 地图上已有=%d 失败=%d%s%s%s',def.label,g.total,g.placed,g.shared,g.map,g.failed,
                def.tag and string.format('；按 %s 登记的读回=%s',def.tag,tostring(registered)) or '',
                def.revealOn and string.format('；先隐藏，用时显现，挂钩=%s',tostring(hooked)) or '',
                #g.first>0 and '（'..table.concat(g.first,'；')..'）' or '')
        end
        local record=previous or {at=now()}
        if not previous and MOVING_CENTER[name] then
            record.anchor={X=origin.X,Y=origin.Y,Z=origin.Z}
            record.anchorYaw,record.anchorWorld=yaw,world
        end
        record.actor,record.key,record.name,record.stage=actor,key,name,stage
        record.identity,record.leases,record.worldKey=identity,leases,worldKey
        self.records[key]=record
        if stage.private then
            record.world=world
            record.markerClasses={}
            for _,prop in ipairs(stage.props)do
                local lease=leases[markerKey(stage,prop,key,worldKey)]
                if not lease or not lease.ready or gone(lease.actor) or U.key(U.field(lease.actor,'Owner'))~=key then
                    self:release(record,'召援点未齐');return {ok=false,required=true}
                end
                record.markerClasses[U.key(lease.class)]=lease
            end
        end
        say(string.format('%s：按原场地放场地物件，整体朝向玩家 %.0f°：%s',stage.label,yaw,table.concat(parts,'；')))
        if stage.saveId then saveId(actor,stage) end
        return {ok=true}
    end

    function self:release(record,why)
        if not record or record.released then return end
        record.released=true
        if self.records[record.key]==record then self.records[record.key]=nil end
        if #record.stage.props==0 then return end
        local parts={}
        local removedGroup={}
        for _,prop in ipairs(record.stage.props)do
            local id=markerKey(record.stage,prop,record.key,record.worldKey)
            local mine=record.leases and record.leases[id]
            if mine then
                mine.users=mine.users-1
                if mine.users<=0 then
                    if shared[id]==mine then shared[id]=nil end
                    local result
                    if gone(mine.actor) then result='已不在'
                    elseif mine.borrowed then
                        -- Her own map's marker goes back where it stood, as it was.
                        local b=mine.borrowed
                        local root=U.field(mine.actor,'RootComponent')
                        local rootReady=b.mobility==nil or U.valid(root)
                        local okBack=rootReady and pcall(function()
                            if b.rotation then mine.actor:K2_SetActorLocationAndRotation(b.location,b.rotation,false,{},true)
                            else mine.actor:K2_SetActorLocation(b.location,false,{},true) end
                        end)
                        local mobilityBack=true
                        if b.mobility and b.mobility~=2 then
                            local moved=U.valid(root) and pcall(function()root:SetMobility(b.mobility)end)
                            mobilityBack=moved and U.field(root,'Mobility')==b.mobility or false
                        end
                        local at=rootReady and where(mine.actor) or nil
                        local off=at and math.sqrt((at.X-b.location.X)^2+(at.Y-b.location.Y)^2+(at.Z-b.location.Z)^2)
                        if not (okBack and off and off<100 and mobilityBack) then self.failures=self.failures+1 end
                        result=string.format('放回地图原处 调用=%s 位置读回差=%s 可移动性恢复读回=%s',tostring(okBack),off and string.format('%.0fcm',off) or '?',tostring(mobilityBack))
                    else
                        local ok=pcall(options.destroy,mine.actor)
                        result=gone(mine.actor) and '已移除' or '仍在'
                        if result=='仍在' then
                            self.failures=self.failures+1
                            if record.stage.private then
                                local named,name=pcall(function()return mine.actor:GetFName():ToString()end)
                                local k=U.key(mine.actor)
                                if named and k then fireCleanup[k]={actor=mine.actor,owner=record.key,class=mine.class,
                                    name=name,world=record.worldKey,after=now()+1} end
                            end
                        end
                        if not prop.group then result='调用='..tostring(ok)..' 读回='..result end
                    end
                    if prop.group then
                        local g=removedGroup[prop.group] or {}
                        removedGroup[prop.group]=g
                        g[result]=(g[result] or 0)+1
                    else parts[#parts+1]=prop.name..(result=='已不在' and '=' or ' ')..result end
                end
            end
        end
        for name,g in pairs(removedGroup)do
            local def=record.stage.groups and record.stage.groups[name] or {label=name}
            parts[#parts+1]=string.format('%s 已移除=%d 已不在（飞出去了或被游戏清掉）=%d 仍在=%d',def.label,g['已移除'] or 0,g['已不在'] or 0,g['仍在'] or 0)
        end
        say(record.stage.label..' '..why..'，场地物件：'..(#parts>0 and table.concat(parts,'；') or '还有别的同名 BOSS 在用，保留'))
        for key,entry in pairs(unseen)do if gone(entry.actor) then unseen[key]=nil end end
        local still,fire=false,false
        for _,other in pairs(self.records)do
            if other.stage.private then fire=true end
            for _,def in pairs(other.stage.groups or {})do if def.revealOn then still=true end end
        end
        for path,hook in pairs(stageHooks)do
            if (path==fireLookupPath and not fire) or (path~=fireLookupPath and not still) then releaseHook(path,hook) end
        end
    end

    -- After the boss is destroyed (the arena's own clean-up).
    function self:releaseActor(actor,why)
        local key=U.key(actor)
        if key then self:release(self.records[key],why or '已清理') end
    end

    -- The arena suspends targeting while the boss carries a protected stage tag.
    function self:untargetable(actor)
        local key=U.key(actor)
        local record=key and self.records[key]
        if not record or not U.valid(record.actor) then return false end
        for _,tag in ipairs(record.stage.untargetable or {})do
            local n=count(actor,tag)
            if n and n>0 then return true end
        end
        return false
    end

    local function observeLengTu(record,t)
        if t<(record.nextMeshRead or 0) or (record.meshReports or 0)>=8 then return end
        record.nextMeshRead=t+1
        local actor=record.actor
        local mesh=U.field(actor,'Mesh')
        if not U.valid(mesh) then return end
        local ok,visible=pcall(function()return mesh:IsVisible()end)
        local actorHidden=U.field(actor,'bHidden')
        local meshHidden=U.field(mesh,'bHiddenInGame')
        if not ok or type(visible)~='boolean' or type(actorHidden)~='boolean' or type(meshHidden)~='boolean' then return end
        if actorHidden or meshHidden or not visible then
            record.hiddenSince=record.hiddenSince or t
            if record.hiddenReported or t-record.hiddenSince<2 then return end
            record.hiddenReported=true
        else
            record.hiddenSince=nil
            if not record.hiddenReported then return end
            record.hiddenReported=nil
        end
        record.meshReports=(record.meshReports or 0)+1
        local montage='?'
        pcall(function()
            if not U.valid(mesh) then return end
            local anim=mesh:GetAnimInstance()
            if not U.valid(anim) then return end
            local active=anim:GetCurrentActiveMontage()
            if U.valid(active) then montage=active:GetFName():ToString() else montage='无' end
        end)
        say(string.format('冷荼本体显隐 actor=%s 角色隐藏=%s 网格隐藏=%s 网格可见=%s 原生隐藏标签=%s 持续采样秒数=%.1f 动作=%s',
            record.key,tostring(actorHidden),tostring(meshHidden),tostring(visible),tostring(count(actor,'CharacterState.AbilityState.Common.Hidden')),
            record.hiddenSince and t-record.hiddenSince or 0,montage))
    end

    local function finite(v)return type(v)=='number' and v==v and math.abs(v)<math.huge end
    local function point(v)
        return v and finite(v.X) and finite(v.Y) and finite(v.Z)
    end
    local function rebaseCenter(record,actor,world)
        if U.key(record.anchorWorld)~=U.key(world) or not U.inWorld(actor,world)
            or options.idleCompanion(actor)~=true then return end
        local origin=where(actor)
        if not point(origin) or (origin.X-record.anchor.X)^2+(origin.Y-record.anchor.Y)^2<CENTER_STEP^2 then return end
        local prop=record.stage.props[1]
        local mine=record.leases[markerKey(record.stage,prop,record.key,record.worldKey)]
        if not mine or mine.users~=1 or mine.borrowed then return end
        local marker=mine.actor
        if not U.inWorld(marker,world) or U.key(U.field(marker,'Owner'))~=record.key then return end
        local before=where(marker)
        local cls=options.findClass(record.stage.base..prop.name..'.'..prop.name..'_C')
        local lib=options.statics()
        if not point(before) or not U.valid(cls) or not U.valid(lib) then return end
        local queried,found=pcall(function()return lib:GetActorOfClass(world,cls)end)
        if not queried or U.key(U.unwrap(found))~=U.key(marker) then return end
        local turn=math.rad(record.anchorYaw)
        local c,s=math.cos(turn),math.sin(turn)
        local x,y=origin.X+prop.x*c-prop.y*s,origin.Y+prop.x*s+prop.y*c
        local got,ground=pcall(options.ground,world,x,y,origin.Z,300,{actor,marker})
        if not got or not finite(ground) or math.abs(ground-origin.Z)>400 then return end
        local pos={X=x,Y=y,Z=ground+prop.z}
        local rot={Pitch=0,Yaw=record.anchorYaw+prop.yaw,Roll=0}
        local moved=pcall(function()marker:K2_SetActorLocationAndRotation(pos,rot,false,{},true)end)
        local at=where(marker)
        local confirmed=moved and point(at) and (at.X-pos.X)^2+(at.Y-pos.Y)^2+(at.Z-pos.Z)^2<=100
        if confirmed then
            record.anchor={X=origin.X,Y=origin.Y,Z=origin.Z}
        elseif point(at) and (at.X~=before.X or at.Y~=before.Y or at.Z~=before.Z) then
            pcall(function()marker:K2_SetActorLocationAndRotation(before,rot,false,{},true)end)
        end
        if confirmed or not record.rebaseFailure then
            say(record.stage.label..' 随从战斗中心迁移 调用='..tostring(moved)..' 位置读回='..tostring(confirmed==true))
        end
        record.rebaseFailure=not confirmed
    end
    local nextCenterSample=0
    local function rebaseCenters(roster,t)
        if not roster or not options.world or not options.idleCompanion or t<nextCenterSample then return end
        nextCenterSample=t+CENTER_SAMPLE
        local hasCenter=false
        for _,record in pairs(self.records)do
            if record.anchor then hasCenter=true;break end
        end
        if not hasCenter then return end
        local eligible,children={},{}
        for _,row in ipairs(roster)do
            local owner=U.key(row.summoner)
            if owner then
                local record=self.records[owner]
                if record and record.anchor and not gone(row.actor) then children[owner]=true end
            elseif row.team=='companion' and not row.stand and not row.reserve and not row.aid then
                local key=U.key(row.actor)
                local record=self.records[key]
                if record and record.anchor and not gone(row.actor) then eligible[key]=row.actor end
            end
        end
        if not next(eligible) then return end
        local world=options.world()
        if not U.valid(world) then return end
        for key,actor in pairs(eligible)do
            if not children[key] then rebaseCenter(self.records[key],actor,world) end
        end
    end

    function self:tick(roster)
        local t=now()
        for k,p in pairs(fireCleanup) do
            if gone(p.actor) or (options.world and U.key(options.world())~=p.world) then fireCleanup[k]=nil
            elseif t>=p.after then
                local ok,matches=pcall(function()return U.key(p.actor)==k and p.actor:GetFName():ToString()==p.name
                    and U.key(p.actor:GetClass())==U.key(p.class) end)
                local owner=U.key(U.field(p.actor,'Owner'))
                if not ok or not matches or (owner and owner~=p.owner) then fireCleanup[k]=nil
                else
                    p.after=t+3;pcall(options.destroy,p.actor)
                    if gone(p.actor) then fireCleanup[k]=nil;say('火流星召援点补清读回已移除 '..p.name) end
                end
            end
        end
        if next(self.records) then rebaseCenters(roster,t) end
        -- A move finished() did not get to (its caller failed): done here, so her checkpoints never go under the old ID.
        for key,pending in pairs(pendingSave)do
            if gone(pending.actor) then pendingSave[key]=nil else self:finished(pending.actor) end
        end
        if revealed>revealedLogged then
            say('用时显现：本场已显现 '..revealed..' 个（这次 +'..(revealed-revealedLogged)..'）')
            revealedLogged=revealed
        end
        for key,record in pairs(self.records)do
            if gone(record.actor) then self:release(record,'已不在场上')
            elseif record.stage==STAGES.BP_Monster_ZuoShang then watchTransition(t)
            elseif record.stage.tags then
                local on,unread={},0
                for _,tag in ipairs(record.stage.tags)do
                    local n=count(record.actor,tag)
                    if n==nil then unread=unread+1 elseif n>0 then on[tag]=true end
                end
                if unread<#record.stage.tags then
                    local added,removed,current={},{},{}
                    for _,tag in ipairs(record.stage.tags)do
                        local was=record.tags and record.tags[tag] or false
                        if on[tag] then current[#current+1]=short(tag) end
                        if on[tag] and not was then added[#added+1]=short(tag) end
                        if was and not on[tag] then removed[#removed+1]=short(tag) end
                    end
                    if not record.tags or #added>0 or #removed>0 then
                        say(string.format('%s 阶段标签 %.1f 秒：%s 现有=%s%s',record.stage.label,t-record.at,
                            record.tags and ('+['..table.concat(added,',')..'] -['..table.concat(removed,',')..']') or '首次读回',
                            #current>0 and table.concat(current,',') or '无',unread>0 and ' 读不到='..unread or ''))
                    end
                    record.tags=on
                    if record.stage==STAGES.BP_Monster_LengTu and (on[LENGTU..'Phase.P5'] or on[LENGTU..'Phase.Final']) then
                        observeLengTu(record,t)
                    else record.hiddenSince,record.hiddenReported=nil,nil end
                end
            end
        end
    end

    function self:count()
        local n=0
        for _ in pairs(self.records)do n=n+1 end
        return n
    end

    function self:status()
        local props=0
        for _,mine in pairs(shared)do if not gone(mine.actor) then props=props+1 end end
        return {stage_bosses=self:count(),stage_props=props,stage_placed=self.placed,stage_borrowed=self.borrowed,stage_failures=self.failures,stage_revealed=revealed}
    end
    return self
end
return Stages
