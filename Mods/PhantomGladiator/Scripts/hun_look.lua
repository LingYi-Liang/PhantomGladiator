-- Experimental look and main animation of the owned Hun body (BP_Monster_Hun). Only that instance is written: its
-- CharacterMesh0 mesh asset and anim class, components added to it, and its weapons component's default layer link.
-- Shared assets and CDOs are only referenced. Before each low-confidence native call a "即将" line goes to the log (a
-- native crash leaves it as the last line); after it the result is read back. A step that does not read back is
-- undone to the value recorded before it and read back again; the body is never held back from the arena by a failed
-- step.
-- PBZ_ABP_Base_MonsterHun is the class the game's own BP_Monster_Hun_Summon_Double uses; its BlueprintBeginPlay links
-- ABP_MM_Monster_C (LinkAnimClassLayers). BP_Renewal_Hun.RelinkAnimLayer relinks the default layers with
-- LinkDefaultAnimLayers after its anim instance is rebuilt; the same order is used here.
-- The full look copies the player class BP_Renewal_Hun's component tree (appearance/tree-BP_Renewal_Hun.txt): body
-- Hun_Body_Simple; skeletal parts driven by Hun_CopyPose_C from their attach parent; the hat static at hatSocket;
-- four ChaosClothComponents. The head goes first and the body is swapped only after the head reads back, since
-- Hun_Body_Simple has no head.
local U=require('ue_observe')
local Vitals=require('hun_vitals')
local VisualRig=require('hun_visual_rig')
local Look={}
-- Switches of this build's Hun body steps. hun_body, arena_executions and arena_grabs read the ones that concern them.
-- The weapon steps have their own table, hun_weapons.lua Weapons.STEPS.
Look.STEPS={
    probe=false,          -- optional, detailed development probes of both the body and the player
    look='full',          -- body look: 'full' = player component tree, 'clone' = Hun_Clone, false leaves Hun_Skin
    cloth=true,           -- Attach the four independent cloth components to each full body.
    anim=true,            -- main anim class PBZ_ABP_Base_MonsterHun_C and default layers
    deathHide='follow',   -- match the corpse's visibility; true is the one-second diagnostic
    directExecution=true, -- arena_executions: an executor whose mesh skeleton is its clip's plays on its own mesh
    weaponPairs=true,     -- arena_executions: the Hun weapon's generic pairs for targets with no pair of their own
    companionExecutions=true, -- arena_executions: a companion Hun finishes foes the player could finish, minions too
    companionWeaponFirst=true, -- arena_executions: a companion Hun finishes a minion with its held weapon's pair, then the generic one, before the minion's own
    companionAnyone=true, -- arena_executions: a companion Hun finishes a foe no pair was made for with a pair made for another skeleton
    guillotineSelf=true,  -- arena_executions: the 荒行子 C4 victim montages on the Hun's own anim instance
    qteGate=true,         -- arena_grabs: QTE grab families facing a Hun keep their NonPlayerGE
    deathWatch=true,      -- hun_body: read-only readback of death and cleanup
    follow=true,          -- full look: copy the parts the real player wears now (read only); else the default list
    materials=true,       -- followed parts take the player's materials where they differ (dynamic ones by their parent)
    physics=true,         -- a body mesh with no physics asset (Hun_Clone) gets the native body's, so hits land
}
local HERO='/HuaShira/Characters/Hero/Hero_Hun/'
local SKP=HERO..'SkinParts/'
Look.PATHS={
    clone=HERO..'Hun_Clone.Hun_Clone',
    anim='/HuaShira/Characters/TemplateBP/PBZ_ABP_Base_MonsterHun.PBZ_ABP_Base_MonsterHun_C',
    mm='/PBZCombatAsset/ActorData/Players/Hun/Animation/ABP_MM_Monster.ABP_MM_Monster_C',
    item=HERO..'Summon/ABP_Item_Hun_Summon.ABP_Item_Hun_Summon_C',
    body=SKP..'Hun_Body_Simple.Hun_Body_Simple',
    copyPose=HERO..'Hun_CopyPose.Hun_CopyPose_C',
    meshClass='/Script/Engine.SkeletalMeshComponent',
    clothClass='/Script/ChaosClothAssetEngine.ChaosClothComponent',
    physics=HERO..'Hero_Hun_PhysicsAsset.Hero_Hun_PhysicsAsset',
}
-- BP_Renewal_Hun's skeletal parts. parent: 'Mesh' = CharacterMesh0, otherwise the name of a part added before.
-- static: AnimationMode 2 (custom) with animation off, as the template's Hun_Hat.
Look.HEAD={name='meshhead',asset=SKP..'Hun_Head_New.Hun_Head_New',parent='Mesh',tags={'GhostTrailMesh','SlicedUpperBody'}}
Look.PARTS={
    {name='meshBrowLashCard',asset=SKP..'Hun_BrowLashCard.Hun_BrowLashCard',parent='meshhead'},
    {name='meshBand',asset=SKP..'Hun_Hair_Band.Hun_Hair_Band',parent='Mesh',tags={'PBZ.AllowLegacyClothLeaderPose'}},
    {name='meshScarf',asset=SKP..'Hun_Scarf.Hun_Scarf',parent='Mesh',tags={'PBZ.AllowLegacyClothLeaderPose'}},
    {name='Hun_Hat',asset=HERO..'Hats/Hun_Hat_00.Hun_Hat_00',parent='Mesh',socket='hatSocket',static=true},
}
Look.CLOTH={
    {name='CA_Hun_Hair',asset=SKP..'Cloth/CA_Hun_Hair01.CA_Hun_Hair01',parent='meshhead',hair=true},
    {name='CA_Hun_UpperCloth',asset=SKP..'Cloth/CA_Hun_UpperCloth.CA_Hun_UpperCloth',parent='Mesh'},
    {name='CA_Hun_Skirt',asset=SKP..'Cloth/CA_Hun_Skirt.CA_Hun_Skirt',parent='Mesh',tags={'SlicedLowerBody'}},
    {name='CA_Hun_Cape',asset=SKP..'Cloth/CA_Hun_Cape.CA_Hun_Cape',parent='Mesh'},
}
local ANIM_CLASS='PBZ_ABP_Base_MonsterHun_C'
local PHANTOM='MI_FX_PhantomMode'
local IDENTITY={Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}}
local SNAP=2               -- EAttachmentRule::SnapToTarget
local TICK_ALWAYS=0        -- EVisibilityBasedAnimTickOption::AlwaysTickPoseAndRefreshBones
local CUSTOM_MODE=2        -- EAnimationMode::AnimationCustomMode
local HEAD_FOLLOW_CM=1     -- largest distance between the head part's head socket and the body's that counts as following
-- Bodies in a row on which a step has to be undone before that step is off until the mods are restarted.
Look.LIMIT=2
local LABELS={look='换网格',anim='换动画类',head='完整外观（头和身体）',cloth='布料',follow='跟随玩家外观'}
-- The player's own components that are not part of an outfit (the back knife and its scabbard, the key prop).
Look.NOT_OUTFIT={Knife=true,KnifeScab=true,SwitchKey=true}
Look.MAX_FOLLOWED=24      -- parts copied from the player at most
local HEAD_NAME='meshhead'
local HAIR_NAME='CA_Hun_Hair'
-- Why the native PBZAppearanceComponent:RefreshClothComponents route is not taken (plan 2-2 alternative).
Look.CLOTH_ALTERNATIVE_SKIPPED='PBZAppearanceComponent 带 PreSaveGame、BeginSuppressAppearanceSave/EndSuppressAppearanceSave、'
    ..'ReconcileEntitlementOutfits、HandleOwnerControllerChanged、静态 GetPBZAppearanceComponent，原生 BeginPlay 读不到，'
    ..'离线无法确认新建的实例不会被存档或"取外观组件"的流程读到'

local function call(o,m,...)
    if not U.valid(o)then return false end
    local a,n={...},select('#',...);local ok,value=pcall(function()return o[m](o,table.unpack(a,1,n))end)
    return ok,U.unwrap(value)
end
local function short(o)
    if not U.valid(o)then return'无'end
    local ok,n=call(o,'GetFullName')
    if ok and type(n)=='string'then return n:match('[%.:]([^%.:]+)$')or n end
    return'?'
end
local function text(v)
    if type(v)=='string'then return v end
    local ok,s=pcall(function()return v:ToString()end)
    return ok and type(s)=='string'and s or nil
end
local function truthy(v)return v==true or v==1 end

function Look.new(o)
    local self={off={},streak={},skipped={}}
    local rig
    local steps=o.steps or Look.STEPS
    local find=o.find or StaticFindObject
    local load=o.load or LoadAsset
    local findAll=o.findAll or FindAllOf
    local fname=o.fname or FName
    local playerOf=o.player or function()end
    local function say(s)(o.log or function()end)('[HunLook] '..s)end
    local function object(path)
        local ok,found=pcall(find,path)
        if ok and U.valid(found)then return found end
        local loaded,value=pcall(load,path)
        if loaded and U.valid(value)then return value end
        ok,found=pcall(find,path)
        if ok and U.valid(found)then return found end
    end
    local function materials(mesh)
        local got,count=call(mesh,'GetNumMaterials')
        if not got or type(count)~='number'then return'?'end
        local names={}
        for i=0,math.min(count,16)-1 do local _,m=call(mesh,'GetMaterial',i);names[#names+1]=short(m)end
        return table.concat(names,'|')..(count>16 and'|…共'..count or'')
    end
    -- Every skinned mesh the body or its attached weapon actors own, other than its own Mesh and the parts this module
    -- added, with its socket. One text, so a change after a step shows as a different text.
    local function localMeshes(actor,mesh)
        local root=U.field(actor,'RootComponent')
        local children=U.array(U.field(actor,'Children'))
        if not U.valid(root) or not children or #children>256 then return end
        local cls=object(Look.PATHS.meshClass)
        if not U.valid(cls) then return end
        local queue,seen,result={},{},{}
        local function enqueue(comp)
            local key=U.key(comp)
            if key and not seen[key] then seen[key]=true;queue[#queue+1]=comp end
        end
        enqueue(root);enqueue(mesh)
        local actorKey=U.key(actor)
        for _,child in ipairs(children) do
            local _,owner=call(child,'GetOwner')
            if U.key(owner)==actorKey then enqueue(U.field(child,'RootComponent')) end
        end
        local i=1
        while i<=#queue do
            if #queue>1024 then return end
            local comp=queue[i];i=i+1
            local _,owner=call(comp,'GetOwner')
            local mine=U.key(owner)==actorKey
            if not mine then local _,parent=call(owner,'GetOwner');mine=U.key(parent)==actorKey end
            if mine then
                local ok,skinned=call(comp,'IsA',cls)
                if not ok or type(skinned)~='boolean' then return end
                if skinned then result[#result+1]=comp end
                local attached=U.array(U.field(comp,'AttachChildren'))
                if not attached then return end
                for _,nextComp in ipairs(attached)do enqueue(nextComp) end
            end
        end
        return result
    end
    local function weaponSockets(actor,mesh,skip)
        local key,meshKey,list=U.key(actor),U.key(mesh),{}
        local all=localMeshes(actor,mesh)
        if not all then
            local ok,found=pcall(findAll,'SkeletalMeshComponent')
            all=ok and type(found)=='table' and found or {}
        end
        for _,comp in ipairs(all)do
            local ck=U.key(comp)
            if ck and ck~=meshKey and not(skip and skip[ck])then
                local gotOwner,owner=call(comp,'GetOwner')
                local mine=gotOwner and U.key(owner)==key
                if not mine and gotOwner and U.valid(owner)then
                    local gotParent,parent=call(owner,'GetOwner');mine=gotParent and U.key(parent)==key
                end
                if mine then
                    local _,socket=call(comp,'GetAttachSocketName')
                    list[#list+1]=short(comp)..'@'..tostring(text(socket)or'?')
                end
            end
        end
        table.sort(list)
        return table.concat(list,','),list
    end
    local function socketsExist(mesh,list)
        for _,entry in ipairs(list)do
            local socket=entry:match('@(.+)$')
            if socket and socket~='None'and socket~='?'then
                local got,exists=call(mesh,'DoesSocketExist',fname(socket))
                if not got or exists~=true then return false,socket end
            end
        end
        return true
    end
    local function layer(mesh,cls)
        if not U.valid(cls)then return false end
        local got,instance=call(mesh,'GetLinkedAnimLayerInstanceByClass',cls)
        return got and U.valid(instance)
    end
    local function instanceClass(mesh)local _,instance=call(mesh,'GetAnimInstance');return U.className(instance)or'无',instance end
    local function skipSet(r)
        local set={}
        for _,part in ipairs(r.parts or{})do if part.key then set[part.key]=true end end
        return set
    end
    local function distance(a,b)
        if type(a)~='table'and type(a)~='userdata'then return nil end
        local ax,ay,az=U.struct(a,'X'),U.struct(a,'Y'),U.struct(a,'Z')
        local bx,by,bz=U.struct(b,'X'),U.struct(b,'Y'),U.struct(b,'Z')
        if type(ax)~='number' or type(ay)~='number' or type(az)~='number' or
            type(bx)~='number' or type(by)~='number' or type(bz)~='number' then return nil end
        return math.sqrt((ax-bx)^2+(ay-by)^2+(az-bz)^2)
    end
    local function socketPoint(comp,bone)
        local ok,v=call(comp,'GetSocketLocation',bone)
        if not ok then return end
        local point={}
        for _,axis in ipairs({'X','Y','Z'})do
            local n=U.struct(v,axis)
            if type(n)~='number' or n~=n or math.abs(n)==math.huge then return end
            point[axis]=n
        end
        return point
    end
    -- Copy returned vectors before querying another component.
    local function headGap(head,mesh)
        for _,comp in ipairs({head,mesh})do
            local ok,exists=call(comp,'DoesSocketExist',fname('head'))
            if ok and exists==false then return nil end
        end
        local bone=fname('head')
        return distance(socketPoint(head,bone),socketPoint(mesh,bone))
    end

    -- The source MID belongs to the player. Copy its overrides into a separate MID on the clone.
    local function baseMaterial(m)
        for _=1,4 do
            if not U.valid(m)then return nil end
            if U.className(m)~='MaterialInstanceDynamic'then return m end
            m=U.field(m,'Parent')
        end
    end
    local function assetOf(comp)
        local _,current=call(comp,'GetSkeletalMeshAsset')
        if U.valid(current) then return current end
        for _,property in ipairs({'SkinnedAsset','SkeletalMeshAsset','StaticMesh','ClothAsset','Asset'})do
            local value=U.field(comp,property)
            if U.valid(value)then return value end
        end
    end
    local outfitReports=0
    local function reportLook(r,label,source,dest)
        if not source or outfitReports>=36 or (r.outfitReports or 0)>=4 then return end
        local function view(comp)
            local ok,n=call(comp,'GetNumMaterials')
            local _,visible=call(comp,'IsVisible')
            local slots={}
            for i=0,(ok and type(n)=='number' and math.min(n,3) or 0)-1 do
                local _,mat=call(comp,'GetMaterial',i);slots[#slots+1]=short(mat)
            end
            local _,path=call(assetOf(comp),'GetFullName')
            return tostring(path or '?')..' 可见='..tostring(visible)..' 主渲染='..tostring((U.field(comp,'bRenderInMainPass')))
                ..' 槽数='..tostring(n)..' 前三槽=['..table.concat(slots,'|')..']'
        end
        outfitReports=outfitReports+1;r.outfitReports=(r.outfitReports or 0)+1
        say('外观组件读回 实例='..r.name..' 部位='..label..' 玩家=['..view(source)..'] 分身=['..view(dest)..']')
    end
    local materialsFollow=require('hun_outfit_materials').new({call=call,asset=assetOf,base=baseMaterial,text=text,fname=fname,say=say,
        phantom=function(material)return short(material):find(PHANTOM,1,true)~=nil end})
    local function copyMaterials(r,comp,source,label)
        if steps.materials~=false then materialsFollow:bind(r,comp,source,label) end
    end
    local function hiddenPart(comp)
        if truthy(U.field(comp,'bHiddenInGame'))then return true end
        local got,visible=call(comp,'IsVisible')
        return got and visible==false
    end
    local function disabledPass(comp,field)
        local value=U.field(comp,field)
        if field=='bVisibleInRayTracing' and type(value)~='boolean' and type(value)~='number' then value=U.struct(value,'Default') end
        return value==false or value==0
    end
    local function maskPass(comp,property,setter)
        if disabledPass(comp,property) then return true end
        return call(comp,setter,false) and disabledPass(comp,property)
    end
    local function declaredHead(player)
        local comp=U.field(player,HEAD_NAME)
        if not U.valid(comp) then return end
        local _,owner=call(comp,'GetOwner')
        local ownerKey=U.key(owner)
        if ownerKey and ownerKey==U.key(player) and assetOf(comp) then return comp end
    end
    local function transform(t)
        if not t then return end
        local result={}
        for _,part in ipairs({'Translation','Rotation','Scale3D'})do
            local source=U.struct(t,part);local v={}
            for _,axis in ipairs(part=='Rotation' and {'X','Y','Z','W'} or {'X','Y','Z'})do
                local n=U.struct(source,axis)
                if type(n)~='number' or n~=n or math.abs(n)==math.huge then return end
                v[axis]=n
            end
            result[part]=v
        end
        return result
    end
    local function relative(comp)
        local ok,t=call(comp,'GetRelativeTransform')
        if ok then return transform(t) end
    end
    local function sameTransform(a,b)
        if not a or not b then return false end
        for _,part in ipairs({'Translation','Scale3D'})do
            if distance(a[part],b[part])>.001 then return false end
        end
        local p,q=a.Rotation,b.Rotation
        return math.abs(math.abs(p.X*q.X+p.Y*q.Y+p.Z*q.Z+p.W*q.W)-1)<.001
    end
    local function placePart(comp,spec)
        if not spec.relative or sameTransform(spec.relative,IDENTITY) then return true end
        return call(comp,'K2_SetRelativeTransform',spec.relative,false,{},true) and sameTransform(relative(comp),spec.relative)
    end
    -- Some modular bodies are siblings of CharacterMesh0 under the capsule. Only admit
    -- a separate skeletal component when both its actor and native pose driver match.
    local function siblingFollowers(player,source,meshClass)
        local root=U.field(player,'RootComponent')
        local sourceKey,playerKey=U.key(source),U.key(player)
        if not root or not sourceKey or not playerKey or U.key(root)==sourceKey then return {} end
        local list,seen,queue={}, {[sourceKey]=true},{root}
        local i=1
        while i<=#queue do
            if #queue>512 then return nil end
            local comp=queue[i];i=i+1
            local key=U.key(comp)
            if key and not seen[key] then
                seen[key]=true
                local _,owner=call(comp,'GetOwner')
                if U.key(owner)==playerKey and not Look.NOT_OUTFIT[short(comp)] then
                    local leader=VisualRig.leader(comp)
                    local _,skeletal=call(comp,'IsA',meshClass)
                    if skeletal==true and U.key(leader)==sourceKey and not hiddenPart(comp) and assetOf(comp) then
                        list[#list+1]=comp
                    else
                        local children=U.array(U.field(comp,'AttachChildren'))
                        if not children or #queue+#children>512 then return nil end
                        for _,child in ipairs(children)do queue[#queue+1]=child end
                    end
                end
            end
        end
        return list
    end
    -- Read only. What the real player wears now, as the same kind of list the default look is: the body mesh, the
    -- head, skeletal parts and cloth parts, each with the asset object, attach parent and socket, how it is posed,
    -- its tags and the component it was read from. Walks the attach tree under the player's CharacterMesh0 and keeps
    -- the player's own skeletal and cloth components that have an asset and are shown. Returns nil and a reason when
    -- the player cannot be followed (unreadable, hidden, another skeleton).
    local function readOutfit(r,mesh,visual)
        local player=playerOf()
        if not U.valid(player)then return nil,'玩家不可读'end
        local source=U.field(player,'Mesh')
        local sourceKey=U.key(source)
        if not sourceKey or sourceKey==U.key(mesh)then return nil,'玩家没有可读的 Mesh'end
        if hiddenPart(source)then return nil,'玩家身体当前不可见'end
        local body=assetOf(source)
        if not body then return nil,'读不到玩家身体网格'end
        local _,mine=call(mesh,'GetSkeletalMeshAsset')
        local theirs,ours=U.field(body,'Skeleton'),U.field(mine,'Skeleton')
        local theirKey,ourKey=U.key(theirs),U.key(ours)
        if not theirKey or not ourKey or (not visual and theirKey~=ourKey)then
            return nil,'玩家身体 '..short(body)..' 的骨架（'..short(theirs)..'）和魂的（'..short(ours)..'）不同'
        end
        local meshClass,clothClass=object(Look.PATHS.meshClass),object(Look.PATHS.clothClass)
        if not meshClass then return nil,'SkeletalMeshComponent 类没载入'end
        local playerKey=U.key(player)
        if not playerKey then return nil,'玩家身份未读回' end
        local outfit={source='玩家当前',followed=true,body=body,bodySource=source,parts={},cloth={},separateBody=theirKey~=ourKey}
        local declaredKey=U.key(declaredHead(player))
        local namedHead,selectedHead,replacementFace,hasReplacementSlot
        local used,left,count={[HEAD_NAME]=false},{},0
        local queue,seen,i={{comp=source,name='Mesh',kept=source}},{[sourceKey]=true},1
        local siblings=siblingFollowers(player,source,meshClass)
        if not siblings then return nil,'玩家额外挂接分支没有读完' end
        if disabledPass(source,'bRenderInMainPass') then
            for _,comp in ipairs(siblings)do
                if not disabledPass(comp,'bRenderInMainPass') then
                    outfit.maskedDriver=true;outfit.separateBody=true
                    outfit.noDepthPass=disabledPass(source,'bRenderInDepthPass')
                    outfit.noShadow=disabledPass(source,'CastShadow')
                    outfit.noRay=disabledPass(source,'bVisibleInRayTracing')
                    break
                end
            end
        end
        if #siblings>0 then queue[#queue+1]={comp=U.field(player,'RootComponent'),name='Mesh',kept=source,children=siblings} end
        while i<=#queue do
            local node=queue[i];i=i+1
            if #queue>512 then return nil,'玩家身上的挂接太多，没读完'end
            local children=node.children or U.array(U.field(node.comp,'AttachChildren'))
            if not children then return nil,'外观挂接名单暂不可读 '..node.name end
            for _,child in ipairs(children)do
                local key=U.key(child)
                local _,owner=call(child,'GetOwner')
                if key and not seen[key]and U.key(owner)==playerKey then
                    seen[key]=true
                    local name=short(child)
                    local gotMesh,isMesh=call(child,'IsA',meshClass)
                    if not gotMesh or type(isMesh)~='boolean'then return nil,'部件 '..name..' 的类型读不出'end
                    local isCloth=false
                    if not isMesh and clothClass then local _,c=call(child,'IsA',clothClass);isCloth=c==true end
                    if Look.NOT_OUTFIT[name]then
                        -- the player's own props: neither copied nor walked
                    elseif not isMesh and not isCloth then
                        if (U.className(child)or''):find('Groom',1,true)then left[#left+1]=name..'（发丝，本版不抄）'
                        elseif U.field(child,'AttachChildren') then
                            queue[#queue+1]={comp=child,name=node.name,kept=node.kept}
                        end
                    else
                        local asset=assetOf(child)
                        local parentName=node.name
                        local kept=node.kept
                        local nativeHead=name==HEAD_NAME or key==declaredKey
                        local hidden=hiddenPart(child)
                        local tags={}
                        local faceSlot=false
                        for _,t in ipairs(U.array(U.field(child,'ComponentTags')) or {})do
                            local tag=text(t)
                            if tag then tags[#tags+1]=tag end
                            if tag=='VerRHead' and (short(node.comp)==HEAD_NAME or U.key(node.comp)==declaredKey) then
                                faceSlot=true;hasReplacementSlot=true
                            end
                        end
                        if not asset then left[#left+1]=name..'（空）'
                        elseif hidden and not nativeHead then
                            left[#left+1]=name..'（隐藏）'
                        elseif count>=Look.MAX_FOLLOWED then return nil,'外观超过 '..Look.MAX_FOLLOWED..' 件，无法完整复制'
                        else
                            count=count+1
                            local unique=name
                            if used[unique]then unique=name..'#'..count end
                            used[unique]=true
                            local spec={name=unique,object=asset,parent=parentName,source=child,tags=tags,relative=relative(child)}
                            if node.children then spec.sibling={player=playerKey,driver=source} end
                            local omitted=U.key(node.comp)~=U.key(kept)
                            if omitted then
                                local _,to=call(kept,'K2_GetComponentToWorld')
                                local _,from=call(child,'K2_GetComponentToWorld')
                                if not to or not from then return nil,'部件 '..name..' 的挂接偏移未读回' end
                                local _,localPose=call(object('/Script/Engine.Default__KismetMathLibrary'),'MakeRelativeTransform',from,to)
                                spec.relative=transform(localPose)
                                if not spec.relative then return nil,'部件 '..name..' 的相对变换未读回' end
                            end
                            if isCloth then
                                local _,socket=call(child,'GetAttachSocketName')
                                socket=text(socket)
                                if socket and socket~='None' then spec.socket=socket end
                                spec.hair=name==HAIR_NAME
                                outfit.cloth[#outfit.cloth+1]=spec
                            else
                                local _,socket=call(child,'GetAttachSocketName')
                                socket=text(socket)
                                if socket and socket~=''and socket~='None'then spec.socket=socket end
                                local _,instance=call(child,'GetAnimInstance')
                                if U.valid(instance)then
                                    local cls=U.field(child,'AnimClass')
                                    if U.valid(cls)then spec.animClass=cls end
                                else spec.static=true end
                                local leader=VisualRig.leader(child)
                                if leader then
                                    if U.key(leader)==U.key(source) then spec.poseParent='Mesh'
                                    elseif U.key(leader)==U.key(node.comp) then spec.poseParent=parentName end
                                end
                                spec.hiddenHead=hidden and nativeHead
                                spec.noMainPass=hidden or disabledPass(child,'bRenderInMainPass')
                                spec.noDepthPass=hidden or disabledPass(child,'bRenderInDepthPass')
                                spec.noShadow=hidden or disabledPass(child,'CastShadow')
                                spec.noRay=hidden or disabledPass(child,'bVisibleInRayTracing')
                                if faceSlot and not spec.noMainPass then replacementFace=spec end
                                if key==declaredKey then selectedHead=spec end
                                if name==HEAD_NAME and parentName=='Mesh' then namedHead=spec end
                                outfit.parts[#outfit.parts+1]=spec
                            end
                            if omitted then spec.socket=nil elseif spec.socket then spec.sourceParent=kept end
                            parentName,kept=unique,child
                        end
                        queue[#queue+1]={comp=child,name=parentName,kept=kept}
                    end
                end
            end
        end
        if declaredKey and not selectedHead then return nil,'当前头部未在玩家自己的外观树中读回' end
        if selectedHead and namedHead and selectedHead~=namedHead then
            -- Keep sockets and pose for attached parts, but never draw the superseded face.
            namedHead.noMainPass=true;namedHead.noDepthPass=true
        end
        outfit.head=(selectedHead and selectedHead.parent=='Mesh' and selectedHead) or namedHead
        -- A masked meshhead is a pose driver. SoulVerR installs its face on a separate
        -- tagged component, which can already exist before SetSkinnedAssetAndUpdate.
        if outfit.head and outfit.head.noMainPass then
            outfit.face=(selectedHead and selectedHead~=outfit.head and not selectedHead.noMainPass and selectedHead) or replacementFace
            if not outfit.face and (hasReplacementSlot or outfit.head.hiddenHead) then
                return nil,'玩家的头当前被隐藏，替换脸尚未就绪'
            end
        elseif outfit.head then
            outfit.face=selectedHead and not selectedHead.noMainPass and selectedHead or outfit.head
        end
        if outfit.face then outfit.face.requiredFace=true end
        local signaturePart=selectedHead or outfit.head
        outfit.signatureHead=signaturePart and signaturePart.source
        if outfit.head then
            outfit.head.head=true
            for index,spec in ipairs(outfit.parts)do if spec==outfit.head then table.remove(outfit.parts,index);break end end
        end
        local function names(list)local t={};for _,spec in ipairs(list)do t[#t+1]=spec.name..'='..short(spec.object)end;return table.concat(t,',')end
        say('跟随玩家外观 实例='..r.name..' 只读玩家：身体='..short(body)..' 头='..(outfit.head and short(outfit.head.object)or'无')
            ..' 部件=['..names(outfit.parts)..'] 布料=['..names(outfit.cloth)..']'..(#left>0 and' 没抄=['..table.concat(left,',')..']'or''))
        return outfit
    end
    -- Attacks sweep the bodies of CharacterMesh0's physics asset. Hun_Skin imports Hero_Hun_PhysicsAsset and
    -- Hun_Body_Simple imports PA_Hun, but Hun_Clone imports none: a body that fell back to it cannot be hit. A mesh
    -- with neither its own asset nor a component override gets the one the native body was born with (else the path).
    local function physicsOf(mesh)
        local override=U.field(mesh,'PhysicsAssetOverride')
        if U.valid(override)then return override,'组件覆盖'end
        local _,asset=call(mesh,'GetSkeletalMeshAsset')
        local own=U.field(asset,'PhysicsAsset')
        if U.valid(own)then return own,'网格自带'end
    end
    local function ensurePhysics(r,mesh,still,when)
        if steps.physics==false then return end
        local have=physicsOf(mesh)
        if have then return true end
        local _,asset=call(mesh,'GetSkeletalMeshAsset')
        local target=r.undo and r.undo.physics
        if not U.valid(target)then target=object(Look.PATHS.physics)end
        if not U.valid(target)then say('受击碰撞（'..when..'） 实例='..r.name..'；网格 '..short(asset)..' 没有物理资产，原生的也没载入，没补，可能打不中');return false end
        if not still()then say('受击碰撞（'..when..'） 实例='..r.name..'；实例已变化，不写');return false end
        say('即将 补受击碰撞（'..when..'） 实例='..r.name..' 网格 '..short(asset)..' 没有物理资产 '..short(mesh)..':SetPhysicsAsset('..short(target)..',false)')
        local called=call(mesh,'SetPhysicsAsset',target,false)
        local now=U.field(mesh,'PhysicsAssetOverride')
        local verified=called==true and U.key(now)~=nil and U.key(now)==U.key(target)
        say('补受击碰撞 读回 实例='..r.name..' 调用='..tostring(called==true)..' 组件覆盖='..short(now)..' verified='..tostring(verified)
            ..'；能否被打中以实战掉血为准')
        r.physicsPatched=verified
        return verified
    end
    -- 1-2: the body mesh becomes Hun_Clone (hair cards, hat, band) on the same skeleton.
    local destroyParts
    local function meshStep(r,mesh,still,before)
        local target=object(Look.PATHS.clone)
        if not target then say('换网格 实例='..r.name..'；Hun_Clone 没载入，不换');return false end
        local gotAsset,old=call(mesh,'GetSkeletalMeshAsset')
        if not gotAsset or not U.valid(old)then say('换网格 实例='..r.name..'；读不到原网格，不换');return false end
        local skeleton=U.key(U.field(old,'Skeleton'))
        if not skeleton or skeleton~=U.key(U.field(target,'Skeleton')) then
            say('保留原战斗网格 实例='..r.name..'；备用身体的骨架不匹配');return false
        end
        r.undo.mesh=r.undo.mesh or old
        if not still()then say('换网格 实例='..r.name..'；实例已变化，不换');return false end
        say('即将 换网格 实例='..r.name..' '..short(mesh)..':SetSkeletalMeshAsset('..short(target)..') 原网格='..short(old))
        local called=call(mesh,'SetSkeletalMeshAsset',target)
        local _,after=call(mesh,'GetSkeletalMeshAsset')
        local mats=materials(mesh)
        local _,hat=call(mesh,'DoesSocketExist',fname('hatSocket'))
        local sockets,list=weaponSockets(r.actor,mesh,skipSet(r))
        local exist,missing=socketsExist(mesh,list)
        local verified=called==true and U.key(after)==U.key(target)and not mats:find(PHANTOM,1,true)and sockets==before and exist
        say('换网格 读回 实例='..r.name..' 调用='..tostring(called==true)..' 网格='..short(after)..' 材质=['..mats..'] hatSocket='..tostring(hat)
            ..' 武器挂接=['..sockets..']'..(sockets==before and''or'（原=['..before..']）')..' 插槽都在='..tostring(exist)..(missing and'（缺 '..missing..'）'or'')
            ..' verified='..tostring(verified))
        if verified then
            if r.deferPartRemoval then
                destroyParts(r);r.deferPartRemoval=nil;r.full=nil;r.headName=nil;r.followed=nil
            end
            r.lookKind='clone';r.appliedMesh=target
            if r.lookDriver then r.lookAsset=U.key(target) end
            return true
        end
        if still()then
            local back=call(mesh,'SetSkeletalMeshAsset',old)
            local _,now=call(mesh,'GetSkeletalMeshAsset')
            say('还原网格 实例='..r.name..' 调用='..tostring(back==true)..' 读回='..short(now)..' 已还原='..tostring(U.key(now)==U.key(old)))
        else say('还原网格 实例='..r.name..'；实例已变化，不写')end
        return false
    end

    ---- 2-1 / 2-2: parts added to the body. Every one is registered in r.parts the moment it exists.
    local function register(r,comp,spec,kind)
        r.parts=r.parts or{}
        local _,fullName=call(comp,'GetFullName')
        local part={comp=comp,key=U.key(comp),fullName=fullName,owner=r.actor,name=spec.name,kind=kind}
        r.parts[#r.parts+1]=part
        return part
    end
    local function findPart(r,name)
        for _,part in ipairs(r.parts or{})do if part.name==name and not part.gone then return part end end
    end
    local function ownsPart(part)
        if part.gone then return false end
        local actual=U.key(part.comp)
        if actual and part.key and actual~=part.key then return false end
        if not actual then
            local ok,valid=pcall(function()return part.comp:IsValid()end)
            if ok and valid==false then return false end
        end
        if not actual or not part.key or type(part.fullName)~='string' then return nil end
        local _,now=call(part.comp,'GetFullName')
        local _,owner=call(part.comp,'GetOwner')
        local ownerKey=U.key(owner)
        local expected=U.key(part.owner)
        if (type(now)=='string' and now~=part.fullName) or (ownerKey and expected and ownerKey~=expected) then return false end
        if type(now)=='string' and ownerKey and expected then return true end
    end
    -- K2_DestroyComponent on one registered part, read back with IsBeingDestroyed. Returns a short text.
    local function destroyPart(part)
        if part.gone then return part.name..'=已销毁过'end
        if not U.valid(part.comp)then
            local read,valid=pcall(function()return part.comp:IsValid()end)
            if read and valid==false then part.gone=true;return part.name..'=已无效' end
            return part.name..'=有效性待读回'
        end
        local own=ownsPart(part)
        if own==nil then return part.name..'=归属待读回' end
        if not own then
            part.gone=true;return part.name..'=不再属于该实例'
        end
        local _,already=call(part.comp,'IsBeingDestroyed')
        local called=already==true
        if not called then called=call(part.comp,'K2_DestroyComponent',part.comp)==true end
        local valid=U.valid(part.comp)
        local _,after=call(part.comp,'IsBeingDestroyed')
        local done=not valid or after==true
        if done then part.gone=true end
        return part.name..'=调用'..tostring(called)..'/销毁中'..tostring(valid and after or'无效')..'/'..(done and'已销毁'or'未确认')
    end
    destroyParts=function(r,filter)
        local texts,all={},true
        for i=#(r.parts or{}),1,-1 do
            local part=r.parts[i]
            if not part.gone and(not filter or filter(part))then
                local line=destroyPart(part);texts[#texts+1]=line
                if not part.gone then all=false end
            end
        end
        return table.concat(texts,' '),all
    end
    local function setTags(comp,names)
        if not names or #names==0 then return'无'end
        local list={};for _,n in ipairs(names)do list[#list+1]=fname(n)end
        local wrote=pcall(function()comp.ComponentTags=list end)
        local back=U.array(U.field(comp,'ComponentTags'))
        return(wrote and'写入'or'写入失败')..'/读回'..(back and #back or'?')..'个'
    end
    local function newComponent(r,cls,spec,kind)
        say('即将 新建部件 实例='..r.name..' '..spec.name..' AddComponentByClass('..short(cls)..')')
        local ok,comp=call(r.actor,'AddComponentByClass',cls,true,IDENTITY,false)
        if not ok or not U.valid(comp)then return nil,'AddComponentByClass 调用='..tostring(ok)..' 返回无效'end
        local _,owner=call(comp,'GetOwner')
        if not U.key(owner) or U.key(owner)~=U.key(r.actor) then return nil,'新部件的归属未读回' end
        return register(r,comp,spec,kind)
    end
    local function parentOf(r,mesh,spec)
        if spec.parent=='Mesh'then return mesh end
        local part=findPart(r,spec.parent)
        return part and U.valid(part.comp)and part.comp or nil
    end
    -- One skeletal part: add, attach, asset, CopyPose class (or static mode), tick option, tags; then read back.
    local function meshPart(r,mesh,spec,still,assets)
        local parent=parentOf(r,mesh,spec)
        if spec.sibling then
            local _,owner=call(spec.source,'GetOwner')
            local driver=U.key(spec.sibling.driver)
            if not driver or U.key(owner)~=spec.sibling.player or U.key(VisualRig.leader(spec.source))~=driver
                or hiddenPart(spec.source) or U.key(assetOf(spec.source))~=U.key(spec.object) then return false end
        end
        if not parent then say('部件 '..spec.name..' 实例='..r.name..'；父部件 '..spec.parent..' 不在，不加');return false end
        local asset=spec.object or object(spec.asset)
        if not U.valid(asset)then say('部件 '..spec.name..' 实例='..r.name..'；资源没载入，不加');return false end
        local animClass=spec.animClass or assets.copyPose
        if spec.socket then
            local _,exists=call(parent,'DoesSocketExist',fname(spec.socket))
            if exists~=true then
                -- An attachment can retain a socket name that is absent from the asset:
                -- UE uses the component transform. Reproduce only the observed source attachment
                -- on the same parent mesh; a socket genuinely present on the player stays required.
                local _,sourceParent=call(spec.source,'GetAttachParent')
                local _,sourceSocket=call(spec.source,'GetAttachSocketName')
                local _,sourceExists=call(sourceParent,'DoesSocketExist',fname(spec.socket))
                local parentAsset=U.key(assetOf(parent))
                if exists~=false or not spec.relative or not U.key(sourceParent) or U.key(sourceParent)~=U.key(spec.sourceParent)
                    or not parentAsset or parentAsset~=U.key(assetOf(sourceParent))
                    or text(sourceSocket)~=spec.socket or sourceExists~=false then
                    say('部件 '..spec.name..' 实例='..r.name..'；父网格没有插槽 '..spec.socket..'，不加');return false
                end
            end
        end
        if not still()then say('部件 '..spec.name..' 实例='..r.name..'；实例已变化，不加');return false end
        local part,why=newComponent(r,assets.meshClass,spec,'mesh')
        if not part then say('部件 '..spec.name..' 实例='..r.name..'；'..why);return false end
        local comp=part.comp
        if spec.noMainPass and not maskPass(comp,'bRenderInMainPass','SetRenderInMainPass') then return false end
        if spec.noDepthPass and not maskPass(comp,'bRenderInDepthPass','SetRenderInDepthPass') then return false end
        if spec.noShadow then maskPass(comp,'CastShadow','SetCastShadow') end
        if spec.noRay then maskPass(comp,'bVisibleInRayTracing','SetVisibleInRayTracing') end
        local socket=spec.socket or'None'
        local attached=call(comp,'K2_AttachToComponent',parent,fname(socket),SNAP,SNAP,SNAP,false)
        local assigned=call(comp,'SetSkeletalMeshAsset',asset)
        local animated
        local poseParent=spec.poseParent
        if r.driver and spec.head and spec.static and not poseParent then
            local _,driverAsset=call(parent,'GetSkeletalMeshAsset')
            local skeleton=U.key(U.field(asset,'Skeleton'))
            if skeleton and skeleton==U.key(U.field(driverAsset,'Skeleton')) then poseParent=spec.parent end
        end
        if poseParent then
            animated=rig:bind(comp,parentOf(r,mesh,{parent=poseParent}))
        elseif spec.static then
            animated=call(comp,'SetAnimationMode',CUSTOM_MODE,false)
            call(comp,'SetEnableAnimation',false)
        else
            say('即将 部件 '..spec.name..' 实例='..r.name..' SetAnimInstanceClass('..short(animClass)..')')
            animated=call(comp,'SetAnimInstanceClass',animClass)
        end
        local ticked=pcall(function()comp.VisibilityBasedAnimTickOption=TICK_ALWAYS end)
        local tags=setTags(comp,spec.tags)
        local _,gotParent=call(comp,'GetAttachParent')
        local _,gotSocket=call(comp,'GetAttachSocketName')
        local _,gotAsset=call(comp,'GetSkeletalMeshAsset')
        local _,visible=call(comp,'IsVisible')
        if spec.requiredFace and disabledPass(comp,'bRenderInMainPass') then
            call(comp,'SetRenderInMainPass',true)
        end
        local classText,modeText,animOK
        if poseParent then
            animOK=animated;classText='本体姿势'
        elseif spec.static then
            local _,mode=call(comp,'GetAnimationMode')
            modeText='动画模式='..tostring(mode);animOK=mode==CUSTOM_MODE
        else
            classText=instanceClass(comp);animOK=classText==short(animClass)
            if not animOK and r.driver and spec.head then
                local _,driverAsset=call(parent,'GetSkeletalMeshAsset')
                local skeleton=U.key(U.field(asset,'Skeleton'))
                if skeleton and skeleton==U.key(U.field(driverAsset,'Skeleton')) then
                    animated=rig:bind(comp,parent);animOK=animated
                end
            end
        end
        local socketText=text(gotSocket)or'?'
        local verified=attached==true and assigned==true and animated==true and U.key(gotParent)==U.key(parent) and placePart(comp,spec)
            and socketText==socket and U.key(gotAsset)==U.key(asset)and animOK
            and (not spec.noMainPass or disabledPass(comp,'bRenderInMainPass'))
            and (not spec.noDepthPass or disabledPass(comp,'bRenderInDepthPass'))
            and (not spec.requiredFace or (visible==true and not truthy(U.field(comp,'bHiddenInGame')) and not disabledPass(comp,'bRenderInMainPass')))
        local gap=(spec==Look.HEAD or spec.head) and not spec.static and headGap(comp,mesh) or nil
        say('部件 读回 实例='..r.name..' '..spec.name..' 挂在='..short(gotParent)..'@'..socketText..'（应为 '..short(parent)..'@'..socket..'） 资源='..short(gotAsset)
            ..' '..(modeText or('动画实例='..tostring(classText)))..' 可见='..tostring(visible)..' 常驻姿势='..tostring(ticked)..' 标签='..tags
            ..((spec==Look.HEAD or spec.head)and(' 头骨距离='..(gap and string.format('%.2fcm',gap)or'不可读')..'（立即读，姿势下一帧才抄）')or'')
            ..' verified='..tostring(verified))
        if verified and spec.source then copyMaterials(r,comp,spec.source,spec.name)end
        if spec.sibling then reportLook(r,spec.name,spec.source,comp) end
        return verified
    end
    local function signature(source,body,head)
        local b=U.key(body)
        if not b then return end
        local pieces={U.key(source) or '',b,U.key(head) or '',U.key(assetOf(head)) or ''}
        pieces[#pieces+1]=disabledPass(source,'bRenderInMainPass') and 'no-color' or 'color'
        pieces[#pieces+1]=disabledPass(source,'bRenderInDepthPass') and 'no-depth' or 'depth'
        local _,owner=call(source,'GetOwner')
        local playerKey,sourceKey=U.key(owner),U.key(source)
        if not playerKey or not sourceKey then return end
        local ok,slots=call(source,'GetNumMaterials')
        pieces[#pieces+1]=ok and type(slots)=='number' and tostring(slots) or '?'
        local attached,seen,queue={},{[sourceKey]=true},{}
        local function enqueue(parent,children)
            if not children or #queue+#children>512 then return false end
            for _,comp in ipairs(children)do queue[#queue+1]={parent=parent,comp=comp} end
            return true
        end
        if not enqueue(sourceKey,U.array(U.field(source,'AttachChildren'))) then return end
        local meshClass,clothClass=object(Look.PATHS.meshClass),object(Look.PATHS.clothClass)
        if not U.valid(meshClass) then return end
        local siblings=siblingFollowers(owner,source,meshClass)
        if not siblings then return end
        if not enqueue('sibling',siblings) then return end
        local i=1
        while i<=#queue do
            if #queue>512 then return end
            local node=queue[i];i=i+1
            local comp=node.comp;local key=U.key(comp)
            if key and not seen[key] then
                seen[key]=true
                local _,childOwner=call(comp,'GetOwner')
                local name=short(comp)
                if U.key(childOwner)==playerKey and not Look.NOT_OUTFIT[name] then
                    local _,skeletal=call(comp,'IsA',meshClass)
                    local cloth=false
                    if skeletal~=true and clothClass then local _,isCloth=call(comp,'IsA',clothClass);cloth=isCloth==true end
                    local asset=(skeletal==true or cloth==true) and assetOf(comp)
                    local assetKey=asset and U.key(asset)
                    if assetKey and not hiddenPart(comp) then
                        local got,n=call(comp,'GetNumMaterials')
                        attached[#attached+1]=node.parent..'/'..name..'='..key..'/'..assetKey
                            ..'/'..(got and type(n)=='number' and tostring(n) or '?')..'/pose='..(U.key(VisualRig.leader(comp)) or '')
                            ..(disabledPass(comp,'bRenderInMainPass') and '/no-color' or '')
                            ..(disabledPass(comp,'bRenderInDepthPass') and '/no-depth' or '')
                            ..(disabledPass(comp,'CastShadow') and '/no-shadow' or '')
                            ..(disabledPass(comp,'bVisibleInRayTracing') and '/no-ray' or '')
                    end
                    if asset or not (U.className(comp) or ''):find('Groom',1,true) then
                        if not enqueue(key,U.array(U.field(comp,'AttachChildren'))) then return end
                    end
                end
            end
        end
        table.sort(attached);pieces[#pieces+1]=table.concat(attached,',')
        return table.concat(pieces,':')
    end
    -- Most outfits finish loading at spawn. A player replacement may install its meshes later, or replace
    -- them at a checkpoint. Share a cheap player-side observation across the clones in a support tick.
    local sampleAt,samplePlayer,sampleKey
    local function playerSignature(now)
        local player=playerOf()
        local pk=U.key(player)
        if not pk then return end
        if now and pk==samplePlayer and sampleAt and now>=sampleAt and now-sampleAt<.5 then return sampleKey end
        sampleAt,samplePlayer,sampleKey=now,pk,nil
        local source=U.field(player,'Mesh')
        if not U.valid(source) or hiddenPart(source) then return end
        local head=declaredHead(player)
        if not U.valid(head) then
            for _,child in ipairs(U.array(U.field(source,'AttachChildren')) or {})do
                if short(child)==HEAD_NAME then head=child;break end
            end
        end
        if not assetOf(head) then head=nil end
        sampleKey=signature(source,assetOf(source),head)
        return sampleKey
    end
    -- One cloth part: add, attach, asset (SetClothAsset, else SetAsset), pose from the attach parent, simulation on.
    local function clothPart(r,mesh,spec,still,assets)
        local parent=parentOf(r,mesh,spec)
        if not parent then say('布料 '..spec.name..' 实例='..r.name..'；父部件 '..spec.parent..' 不在，不加');return false end
        local asset=spec.object or object(spec.asset)
        if not U.valid(asset)then say('布料 '..spec.name..' 实例='..r.name..'；资源没载入，不加');return false end
        if not still()then say('布料 '..spec.name..' 实例='..r.name..'；实例已变化，不加');return false end
        local part,why=newComponent(r,assets.clothClass,spec,'cloth')
        if not part then say('布料 '..spec.name..' 实例='..r.name..'；'..why);return false end
        local comp=part.comp
        local attached=call(comp,'K2_AttachToComponent',parent,fname(spec.socket or 'None'),SNAP,SNAP,SNAP,false)
        if attached then attached=placePart(comp,spec) end
        say('即将 布料 '..spec.name..' 实例='..r.name..' SetClothAsset('..short(asset)..')')
        local set,how=call(comp,'SetClothAsset',asset),'SetClothAsset'
        local _,got=call(comp,'GetClothAsset')
        if U.key(got)~=U.key(asset)then
            say('即将 布料 '..spec.name..' 实例='..r.name..' SetAsset('..short(asset)..')（SetClothAsset 读回='..short(got)..'）')
            set,how=call(comp,'SetAsset',asset),'SetAsset'
            _,got=call(comp,'GetAsset')
        end
        local pose=U.field(comp,'bUseAttachedParentAsPoseComponent')
        local poseBefore=pose
        if not truthy(pose)then
            say('即将 布料 '..spec.name..' 实例='..r.name..' 写位域 bUseAttachedParentAsPoseComponent=true（读到 '..tostring(pose)..'）')
            pcall(function()comp.bUseAttachedParentAsPoseComponent=true end)
            pose=U.field(comp,'bUseAttachedParentAsPoseComponent')
        end
        local tags=setTags(comp,spec.tags)
        say('即将 布料 '..spec.name..' 实例='..r.name..' SetEnableSimulation(true)+RecreateClothSimulationProxy+ForceNextUpdateTeleportAndReset')
        local enabled=call(comp,'SetEnableSimulation',true)
        local recreated=call(comp,'RecreateClothSimulationProxy')
        local reset=call(comp,'ForceNextUpdateTeleportAndReset')
        local _,simulating=call(comp,'IsSimulationEnabled')
        local _,suspended=call(comp,'IsSimulationSuspended')
        local _,gotParent=call(comp,'GetAttachParent')
        local verified=attached==true and set==true and U.key(got)==U.key(asset)and truthy(pose)and simulating==true
            and U.key(gotParent)==U.key(parent)
        say('布料 读回 实例='..r.name..' '..spec.name..' 挂在='..short(gotParent)..'（应为 '..short(parent)..'） 资源='..short(got)..'（'..how..'）'
            ..' 抄父姿势='..tostring(poseBefore)..'→'..tostring(pose)..' 模拟开='..tostring(simulating)..' 暂停='..tostring(suspended)
            ..' 调用 开模拟/重建/重置='..tostring(enabled==true)..'/'..tostring(recreated==true)..'/'..tostring(reset==true)..' 标签='..tags
            ..' verified='..tostring(verified))
        if verified and spec.source then copyMaterials(r,comp,spec.source,spec.name)end
        return verified
    end
    local function visualAssets()
        return {meshClass=object(Look.PATHS.meshClass),clothClass=object(Look.PATHS.clothClass),copyPose=object(Look.PATHS.copyPose)}
    end
    rig=VisualRig.new({call=call,owns=ownsPart,find=findPart,destroy=destroyParts,fname=fname,distance=distance,position=socketPoint,headGap=headGap,
        newBody=function(group,driver,outfit)
            group.assets=visualAssets()
            if not group.assets.meshClass then return end
            local p=newComponent(group,group.assets.meshClass,{name='外观身体'},'mesh')
            if not p or not ownsPart(p) then return end
            local comp=p.comp
            call(comp,'SetCollisionEnabled',0)
            local _,collision=call(comp,'GetCollisionEnabled')
            if collision~=0 or not call(comp,'K2_AttachToComponent',driver,fname('None'),SNAP,SNAP,SNAP,false) then return end
            local _,parent=call(comp,'GetAttachParent')
            if U.key(parent)~=U.key(driver) or not call(comp,'SetSkeletalMeshAsset',outfit.body) then return end
            local _,asset=call(comp,'GetSkeletalMeshAsset')
            if U.key(asset)~=U.key(outfit.body) then return end
            if outfit.maskedDriver then
                if not maskPass(comp,'bRenderInMainPass','SetRenderInMainPass') then return end
                if outfit.noDepthPass and not maskPass(comp,'bRenderInDepthPass','SetRenderInDepthPass') then return end
                if outfit.noShadow then maskPass(comp,'CastShadow','SetCastShadow') end
                if outfit.noRay then maskPass(comp,'bVisibleInRayTracing','SetVisibleInRayTracing') end
            end
            comp.VisibilityBasedAnimTickOption=TICK_ALWAYS
            copyMaterials(group,comp,outfit.bodySource,'外观身体')
            reportLook(group,'外观身体',outfit.bodySource,comp)
            return comp
        end,
        addMesh=function(group,root,spec,still)return meshPart(group,root,spec,still,group.assets)end,
        addCloth=function(group,root,spec,still)return clothPart(group,root,spec,still,group.assets)end,
    })
    local function restoreMaterials(r,mesh,newAsset)
        materialsFollow:restoreSections(r,mesh,newAsset)
        local snapshot=r.bodyOverrides
        if not snapshot then return end
        for i,material in pairs(snapshot.written)do
            local _,current=call(mesh,'GetMaterial',i)
            if U.key(current) and U.key(current)==U.key(material)then
                local old=not newAsset and snapshot.original[i+1]
                call(mesh,'SetMaterial',i,U.valid(old) and old or nil)
            end
        end
        r.bodyOverrides=nil
    end
    local function externalDriver(r,mesh,leaving)
        if not r.lookDriver then return false end
        local key=U.key(mesh)
        local _,asset=call(mesh,'GetSkeletalMeshAsset')
        local assetKey=U.key(asset)
        if (not key or not assetKey) and not leaving then return true end
        if key==r.lookDriver and assetKey==r.lookAsset then return false end
        if not r.still or not r.still() then return not leaving end
        -- Another system took the actor's presentation. Release only our component/slot changes;
        -- neither the old costume nor its animation class belongs on the replacement mesh.
        if not rig:restore(r,mesh) then return true end
        if key==r.lookDriver then restoreMaterials(r,mesh,true) end
        local _,removed=destroyParts(r)
        if not removed then return true end
        r.appearance,r.motion,r.lookDriver,r.bodyOverrides,r.materialSlots=nil,nil,nil,nil,nil
        r.appliedMesh,r.appliedAnim,r.full,r.followed=nil,nil,nil,nil
        r.lookResult={}
        say('外部已更换身体，旧外观部件已回收 实例='..r.name..' 当前网格='..short(asset))
        return true
    end
    -- Undo of the full look: every added part destroyed and read back, the body mesh back to the one recorded before.
    local function undoFull(r,mesh,still,why)
        r.materialSlots,r.materialCursor=nil,nil
        if still() then restoreMaterials(r,mesh) end
        local _,asset=call(mesh,'GetSkeletalMeshAsset')
        if r.undo.mesh and U.key(asset)~=U.key(r.undo.mesh)then
            if still()then
                local back=call(mesh,'SetSkeletalMeshAsset',r.undo.mesh)
                local _,now=call(mesh,'GetSkeletalMeshAsset')
                say('还原身体网格 实例='..r.name..' 调用='..tostring(back==true)..' 读回='..short(now)..' 已还原='..tostring(U.key(now)==U.key(r.undo.mesh)))
                if U.key(now)~=U.key(r.undo.mesh) then r.deferPartRemoval=true;return false end
                if r.lookDriver then r.lookAsset=U.key(now) end
            else say('还原身体网格 实例='..r.name..'；实例已变化，不写')end
        end
        local destroyed,all=destroyParts(r)
        say('还原完整外观 实例='..r.name..' 原因='..why..' 销毁部件：'..(destroyed~=''and destroyed or'无')..' 全部确认='..tostring(all))
        r.full=nil;r.lookKind=nil;r.headName=nil;r.faceAsset=nil;r.followed=nil;r.baseSignature=nil
        return all
    end
    -- A step on one body; the breaker counts bodies in a row on which it failed.
    local function record(step,passed)
        if passed then self.streak[step]=0
        else
            self.streak[step]=(self.streak[step]or 0)+1
            if self.streak[step]>=Look.LIMIT and not self.off[step]then
                self.off[step]=true
                say('已停用 '..LABELS[step]..'：连续 '..self.streak[step]..' 只魂失败，下次 Restart All Mods 恢复')
            end
        end
    end
    local function run(step,r,fn)
        if self.off[step]then
            if not self.skipped[step]then self.skipped[step]=true;say(LABELS[step]..' 本次加载已停用，之后的魂都跳过（实例='..r.name..'）')end
            return nil
        end
        local ok,result=pcall(fn)
        local passed=ok and result==true
        if not ok then say(LABELS[step]..' 中断：实例='..r.name..' 原因='..tostring(result))end
        record(step,passed)
        return passed
    end
    -- A failed optional cloth part is removed independently.
    local function clothStep(r,mesh,still,assets,list)
        if not self.clothNoted then
            self.clothNoted=true
            say('布料备选 RefreshClothComponents 本版不做：'..Look.CLOTH_ALTERNATIVE_SKIPPED)
        end
        say('布料 实例='..r.name..' '..(list==Look.CLOTH and'四件全加'or #list..' 件，照玩家当前'))
        local passed,hair=true,true
        for _,spec in ipairs(list)do
            local ok,result=pcall(clothPart,r,mesh,spec,still,assets)
            if not ok then say('布料 '..spec.name..' 中断：实例='..r.name..' 原因='..tostring(result))end
            if not ok or result~=true then
                passed=false;if spec.hair then hair=false end
                local part=findPart(r,spec.name);if part then say('布料销毁 实例='..r.name..' '..destroyPart(part))end
            end
        end
        return passed,hair
    end
    -- 2-1 / 2-2: head on the current body; only when it reads back is the body swapped and the rest added.
    -- Returns true (full look stands), false (head or body did not read back) or 'cloth' (the hair cloth did not);
    -- the last two after undoing to the recorded mesh, and the caller then tries Hun_Clone.
    -- outfit: the default list, or what readOutfit read from the player (asset objects instead of paths; no head when
    -- the player has none, as with a whole-model replacement).
    local DEFAULT_OUTFIT={source='默认',head=Look.HEAD,parts=Look.PARTS,cloth=Look.CLOTH}
    local function fullStep(r,mesh,still,before,outfit)
        if r.deferPartRemoval then return false end
        outfit=outfit or DEFAULT_OUTFIT
        local assets={meshClass=object(Look.PATHS.meshClass),clothClass=object(Look.PATHS.clothClass),copyPose=object(Look.PATHS.copyPose),body=outfit.body or object(Look.PATHS.body)}
        local missing={}
        for _,k in ipairs({'meshClass','copyPose','body'})do if not assets[k]then missing[#missing+1]=k end end
        if #missing>0 then say('完整外观 实例='..r.name..'；没载入：'..table.concat(missing,'、')..'，不做');return false end
        local gotAsset,old=call(mesh,'GetSkeletalMeshAsset')
        if not gotAsset or not U.valid(old)then say('完整外观 实例='..r.name..'；读不到原网格，不做');return false end
        local skeleton=U.key(U.field(old,'Skeleton'))
        if not skeleton or skeleton~=U.key(U.field(assets.body,'Skeleton')) then
            say('保留原战斗网格 实例='..r.name..'；外观身体需要独立显示');return false
        end
        r.undo.mesh=old
        if outfit.bodySource then
            r.bodyOverrides={original=U.array(U.field(mesh,'OverrideMaterials')) or {},written={}}
        end
        if not still()then say('完整外观 实例='..r.name..'；实例已变化，不做');return false end
        if outfit.head then
            local headOK=meshPart(r,mesh,outfit.head,still,assets)
            if not headOK then undoFull(r,mesh,still,'头没读回');return false end
        end
        if not still()then undoFull(r,mesh,still,'实例已变化');return false end
        say('即将 换身体 实例='..r.name..' '..short(mesh)..':SetSkeletalMeshAsset('..short(assets.body)..') 原网格='..short(old))
        local called=call(mesh,'SetSkeletalMeshAsset',assets.body)
        local _,after=call(mesh,'GetSkeletalMeshAsset')
        local mats=materials(mesh)
        local _,hat=call(mesh,'DoesSocketExist',fname('hatSocket'))
        local sockets,list=weaponSockets(r.actor,mesh,skipSet(r))
        local exist,lack=socketsExist(mesh,list)
        local verified=called==true and U.key(after)==U.key(assets.body)and not mats:find(PHANTOM,1,true)and sockets==before and exist
        say('换身体 读回 实例='..r.name..' 调用='..tostring(called==true)..' 网格='..short(after)..' 材质=['..mats..'] hatSocket='..tostring(hat)
            ..' 武器挂接=['..sockets..']'..(sockets==before and''or'（原=['..before..']）')..' 插槽都在='..tostring(exist)..(lack and'（缺 '..lack..'）'or'')
            ..' verified='..tostring(verified))
        if not verified then undoFull(r,mesh,still,'身体没读回');return false end
        r.full=true;r.lookKind='full';r.appliedMesh=assets.body
        local face=outfit.face or outfit.head
        r.headName=face and face.name or nil;r.followed=outfit.followed
        r.faceAsset=outfit.face and U.key(outfit.face.object) or nil
        if outfit.followed then
            r.expectedGap=face and headGap(face.source,outfit.bodySource) or 0
            if not r.snapshotLook then r.baseSignature=signature(outfit.bodySource,outfit.body,outfit.signatureHead) end
        end
        if outfit.bodySource then copyMaterials(r,mesh,outfit.bodySource,'身体');reportLook(r,'身体',outfit.bodySource,mesh) end
        local extras={}
        for _,spec in ipairs(outfit.parts)do
            local ok,result=pcall(meshPart,r,mesh,spec,still,assets)
            if not ok then say('部件 '..spec.name..' 中断：实例='..r.name..' 原因='..tostring(result))end
            if ok and result==true then extras[#extras+1]=spec.name..'=true'
            else
                extras[#extras+1]=spec.name..'=false'
                local part=findPart(r,spec.name);if part then say('部件销毁 实例='..r.name..' '..destroyPart(part))end
                if spec.requiredFace then undoFull(r,mesh,still,'替换脸未确认 '..spec.name);return false end
                if spec.sibling then undoFull(r,mesh,still,'独立姿势部件未确认 '..spec.name);return false end
            end
        end
        say('完整外观（'..outfit.source..'） '..(outfit.head and'头和身体'or'身体（没有单独的头）')..'=true 其余部件：'..table.concat(extras,' '))
        if steps.cloth and #outfit.cloth>0 then
            if not assets.clothClass then say('布料 实例='..r.name..'；ChaosClothComponent 类没载入')end
            local ok,passed,hair=pcall(clothStep,r,mesh,still,assets,outfit.cloth)
            if not ok then say('布料 中断：实例='..r.name..' 原因='..tostring(passed));passed,hair=false,false end
            -- The cloth breaker counts the default list only: a followed outfit that fails falls back to that list.
            if not outfit.followed then record('cloth',passed==true)end
            if not hair then undoFull(r,mesh,still,'头发布料没读回，没有头发，改用'..(outfit.followed and'默认外观'or' Hun_Clone'));return'cloth'end
        end
        return true
    end
    -- 1-1: the main anim class becomes the NPC Hun class, then the weapons component relinks the default layers.
    local function animStep(r,actor,mesh,still,before)
        local cls=object(Look.PATHS.anim)
        if not cls then say('换动画类 实例='..r.name..'；'..ANIM_CLASS..' 没载入，不换');return false end
        local old=U.field(mesh,'AnimClass')
        if not U.valid(old)then say('换动画类 实例='..r.name..'；读不到原动画类，无法保证还原，不换');return false end
        r.undo.anim=old
        if not still()then say('换动画类 实例='..r.name..'；实例已变化，不换');return false end
        local wc=U.field(actor,'Character Weapons Component')
        say('即将 换动画类 实例='..r.name..' '..short(mesh)..':SetAnimInstanceClass('..short(cls)..') 原动画类='..short(old)..' 原动画实例='..instanceClass(mesh))
        local called=call(mesh,'SetAnimInstanceClass',cls)
        local current,instance=instanceClass(mesh)
        local classOK=current==ANIM_CLASS
        local mm,item=object(Look.PATHS.mm),object(Look.PATHS.item)
        local mmOK,mmHow=layer(mesh,mm),'动画类自己的 BlueprintBeginPlay'
        if classOK and U.valid(mm)and not mmOK and still()then
            say('即将 链接 '..short(mm)..' 实例='..r.name..' 动画实例:LinkAnimClassLayers（与原版 BlueprintBeginPlay 同一调用）')
            call(instance,'LinkAnimClassLayers',mm)
            mmOK,mmHow=layer(mesh,mm),'Lua 补链接'
        end
        local itemOK,itemHow=false,'没调用'
        if classOK and still()then
            say('即将 武器组件 LinkDefaultAnimLayers 实例='..r.name..' 组件有效='..tostring(U.valid(wc)))
            local linked=call(wc,'LinkDefaultAnimLayers')
            itemOK,itemHow=layer(mesh,item),'武器组件 LinkDefaultAnimLayers 调用='..tostring(linked==true)
            if not itemOK and U.valid(item)and still()then
                say('即将 链接 '..short(item)..' 实例='..r.name..' 网格:LinkAnimClassLayers（备选）')
                call(mesh,'LinkAnimClassLayers',item)
                itemOK,itemHow=layer(mesh,item),'网格 LinkAnimClassLayers'
            end
        end
        local sockets=weaponSockets(actor,mesh,skipSet(r))
        local verified=called==true and classOK and mmOK and itemOK and sockets==before
        say('换动画类 读回 实例='..r.name..' 调用='..tostring(called==true)..' 动画实例='..current..' ABP_MM_Monster='..tostring(mmOK)..'（'..mmHow..'）'
            ..' ABP_Item_Hun_Summon='..tostring(itemOK)..'（'..itemHow..'） 武器挂接=['..sockets..']'..(sockets==before and''or'（原=['..before..']）')
            ..' verified='..tostring(verified))
        if verified then
            r.appliedAnim=cls
            r.motion={class=mm,nextCheck=0,failures=0}
            return true
        end
        if still()then
            say('即将 还原动画类 实例='..r.name..' SetAnimInstanceClass('..short(old)..') + LinkDefaultAnimLayers')
            local back=call(mesh,'SetAnimInstanceClass',old)
            call(wc,'LinkDefaultAnimLayers')
            local now=instanceClass(mesh)
            say('还原动画类 实例='..r.name..' 调用='..tostring(back==true)..' 读回动画实例='..now..' 已还原='..tostring(now==short(old)))
        else say('还原动画类 实例='..r.name..'；实例已变化，不写')end
        return false
    end
    -- The native template can lose its locomotion layer while its item layer stays
    -- linked. Only replace the observed default layout on the same NPC main instance.
    local defaultLayers={ABP_Empty_C=true,ABP_RelayBlending_BPOnly_C=true,ABP_Item_Hun_Summon_C=true}
    local function horizontalSpeed(component)
        local velocity=U.field(component,'Velocity')
        local x,y=U.struct(velocity,'X'),U.struct(velocity,'Y')
        if type(x)=='number' and type(y)=='number' then return math.sqrt(x*x+y*y) end
    end
    function self:maintainMotion(r,now)
        local state=r.motion
        if not state or r.dead or type(now)~='number' or now<state.nextCheck then return end
        state.nextCheck=now+1
        local actor=r.actor
        local key=U.key(actor)
        local mesh=U.field(actor,'Mesh')
        local _,main=call(mesh,'GetAnimInstance')
        local _,cls=call(main,'GetClass')
        local _,pawn=call(main,'TryGetPawnOwner')
        local _,owner=call(mesh,'GetOwner')
        if not key or U.key(pawn)~=key or U.key(owner)~=key or not U.valid(state.class)
            or not U.valid(cls) or U.key(cls)~=U.key(r.appliedAnim) then return end
        local read,graph=call(mesh,'GetLinkedAnimLayerInstanceByClass',state.class)
        if not read then return end
        local _,move=call(actor,'GetMovementComponent')
        local _,moveOwner=call(move,'GetOwner')
        if U.key(moveOwner)~=key then return end
        local function ownGraph()
            local _,graphOwner=call(graph,'TryGetPawnOwner')
            local _,graphClass=call(graph,'GetClass')
            return U.key(graphOwner)==key and U.key(graphClass)==U.key(state.class)
        end
        local function ready()
            return U.key(U.field(graph,'RenewalHun'))==key and U.key(U.field(graph,'CharacterMovement'))==U.key(move)
        end
        if U.valid(graph) then
            if not ownGraph() then return end
            if ready() then
                state.failures=0
                if (state.movementSamples or 0)>0 then
                    state.movementSamples=state.movementSamples-1
                    local speed=horizontalSpeed(move)
                    if speed and speed>5 then
                        say('恢复后移动读回 实例='..r.name..' 水平速度='..math.floor(speed)..' 动画层速度='..tostring(horizontalSpeed(graph))
                            ..' HasVelocity='..tostring(U.field(graph,'HasVelocity')))
                        state.movementSamples=0
                    end
                end
                return
            end
        end
        if (r.intent and (r.intent.busy or (r.intent.busyUntil or 0)>now)) or r.supplyBusy
            or (r.shadowState and r.shadowState.running) or (r.wep and (r.wep.draw or r.wep.pendingSwitch))
            or Vitals.actionState(actor) or not r.still() then return end
        if not U.valid(graph) then
            local linked=U.array(U.field(mesh,'LinkedInstances'))
            if not linked or #linked==0 then return end
            for _,other in ipairs(linked) do
                if not defaultLayers[U.className(other) or ''] then return end
            end
            say('即将 补回本体缺失的原生走跑层 实例='..r.name)
            call(main,'LinkAnimClassLayers',state.class)
            _,graph=call(mesh,'GetLinkedAnimLayerInstanceByClass',state.class)
        end
        local own=ownGraph()
        if own and not ready() and r.still() then
            local movement,character=U.field(graph,'CharacterMovement'),U.field(graph,'RenewalHun')
            if (not U.valid(movement) or U.key(movement)==U.key(move)) and (not U.valid(character) or U.key(character)==key) then
                say('即将 通过原生走跑层初始化本体移动引用 实例='..r.name)
                call(graph,'SetReferences')
            end
        end
        local verified=own and ready()
        if verified then state.movementSamples=5 end
        state.failures=verified and 0 or math.min(state.failures+1,5)
        state.nextCheck=now+2^state.failures
        say('走跑层恢复读回 实例='..r.name..' 层归属='..tostring(own)..' 本体和移动组件一致='..tostring(verified))
    end
    -- Copy assets and material values during this NPC's spawn. If a separate visual body is needed,
    -- all its parts are built now; only pose verification can run on a later tick.
    local function captureLook(r,mesh,still,before)
        local outfit,why=readOutfit(r,mesh,true)
        if not outfit then say('定格读取失败 实例='..r.name..' '..tostring(why));return false,false end
        if outfit.separateBody then return false,rig:stage(r,mesh,outfit,'snapshot') end
        return fullStep(r,mesh,still,before,outfit)==true,false
    end
    -- Look first (full, falling back to Hun_Clone), then anim class. still(): the body's identity is unchanged.
    function self:apply(r,still)
        if r.snapshotLook then return r.lookResult or {} end
        local actor=r.actor
        local source=r.loadout and r.loadout.appearance or 'player'
        local style=steps.look
        if source=='native' then style=false
        elseif source=='clone' and style=='full' then style='clone' end
        local follow=style=='full' and steps.follow==true and source=='player'
        local snapshot=style=='full' and steps.follow==true and source=='snapshot'
        r.snapshotLook=snapshot or nil
        local mesh=U.field(actor,'Mesh')
        if not U.valid(mesh)then say('实例='..r.name..'；没有 Mesh，不改外观和动画');return {}end
        if not style and not steps.anim then return {}end
        r.undo={};r.parts=r.parts or{};r.still=still
        local before=weaponSockets(actor,mesh)
        local _,asset=call(mesh,'GetSkeletalMeshAsset')
        say('改前 实例='..r.name..' 网格='..short(asset)..' 动画实例='..instanceClass(mesh)..' 武器挂接=['..before..'] 外观开关='..tostring(style)..' 外观来源='..source)
        r.socketsBefore=before
        r.undo.physics=physicsOf(mesh)
        local result={}
        local staged=false
        if snapshot then
            local ok,full,pending=pcall(captureLook,r,mesh,still,before)
            if ok then
                result.full=full;result.snapshot=full;staged=pending==true
            else
                say('定格装配中断 实例='..r.name..' '..tostring(full))
                if r.pendingRig then pcall(rig.discard,rig,r,'pendingRig') end
                if r.undo.mesh or #r.parts>0 then pcall(undoFull,r,mesh,still,'定格装配中断') end
            end
            say('召唤时定格 实例='..r.name..' 外观读回='..(staged and '已装配，等待姿势' or result.full and '已复制' or '使用备用外观'))
        elseif follow then
            local key=playerSignature()
            if key and key~=self.lastOutfit then
                self.lastOutfit=key;self.off.follow=nil;self.streak.follow=0;self.skipped.follow=nil
            end
            if self.off.follow then
                if not self.skipped.follow then
                    self.skipped.follow=true
                    say(LABELS.follow..' 本次加载已停用，之后的魂都用默认外观（实例='..r.name..'）')
                end
            else
                local read,outfit,why=pcall(readOutfit,r,mesh)
                if not read then say(LABELS.follow..' 读玩家中断：实例='..r.name..' 原因='..tostring(outfit));outfit,why=nil,'读玩家中断'end
                if not outfit then say(LABELS.follow..' 实例='..r.name..'；'..tostring(why)..'，改用默认外观')
                elseif outfit.maskedDriver then
                    if key then staged=rig:stage(r,mesh,outfit,key) end
                else
                    local ok,outcome=pcall(fullStep,r,mesh,still,before,outfit)
                    if not ok then
                        say(LABELS.follow..' 中断：实例='..r.name..' 原因='..tostring(outcome))
                        pcall(undoFull,r,mesh,still,'中断');outcome=false
                    end
                    record('follow',outcome==true)
                    result.full=outcome==true;result.follow=outcome==true
                    if outcome~=true then say(LABELS.follow..' 没成 实例='..r.name..'，改用默认外观')end
                end
            end
        end
        if style=='full'and not staged and result.full~=true then
            if self.off.head or(steps.cloth and self.off.cloth)then
                local step=self.off.head and'head'or'cloth'
                if not self.skipped[step]then
                    self.skipped[step]=true
                    say(LABELS[step]..' 本次加载已停用，之后的魂都改用 Hun_Clone（实例='..r.name..'）')
                end
            else
                local ok,outcome=pcall(fullStep,r,mesh,still,before)
                if not ok then
                    say(LABELS.head..' 中断：实例='..r.name..' 原因='..tostring(outcome))
                    pcall(undoFull,r,mesh,still,'中断');outcome=false
                end
                -- A hair cloth that did not read back is the cloth step's failure, not the head's.
                record('head',outcome==true or outcome=='cloth')
                result.full=outcome==true
            end
        end
        if style=='full'then
            if not staged and result.full~=true then result.look=run('look',r,function()return meshStep(r,mesh,still,before)end)end
        elseif style=='clone'then result.look=run('look',r,function()return meshStep(r,mesh,still,before)end)end
        local patched,why=pcall(ensurePhysics,r,mesh,still,'换外观后')
        if not patched then say('受击碰撞 中断：实例='..r.name..' 原因='..tostring(why))end
        if steps.anim then result.anim=run('anim',r,function()return animStep(r,actor,mesh,still,before)end)end
        r.lookResult=result
        if staged and snapshot then r.appearance={nextCheck=0,snapshotRig=true,candidate='snapshot'}
        elseif staged then r.appearance={nextCheck=0,candidate=r.pendingRig.signature}
        elseif follow then r.appearance={nextCheck=0}
        elseif (snapshot or source=='default_outfit') and (r.pendingRig or (r.full and (r.headName or #r.parts>0))) then
            r.appearance={nextCheck=0,fixed=true}
        end
        if r.appearance or result.full or result.look or result.anim then
            local _,installed=call(mesh,'GetSkeletalMeshAsset')
            if U.key(installed) then r.lookDriver,r.lookAsset=U.key(mesh),U.key(installed)end
        end
        return result
    end
    -- The parts still present on a body, with their visibility. One text.
    function self:partsText(r)
        local list={}
        for _,part in ipairs(r.parts or{})do
            if not part.gone then
                if U.valid(part.comp)then local _,v=call(part.comp,'IsVisible');list[#list+1]=part.name..':'..tostring(v)
                else list[#list+1]=part.name..':无效'end
            end
        end
        return table.concat(list,',')
    end
    -- A second readback one support cycle later: what the body shows now. A head that does not follow the body by then
    -- undoes the full look (and the body takes Hun_Clone).
    local function confirmedHead(r,head)
        if not head or not ownsPart(head) then return false end
        if not r.faceAsset or r.rigBaseline or r.dead then return true end
        return U.key(assetOf(head.comp))==r.faceAsset and not hiddenPart(head.comp) and not disabledPass(head.comp,'bRenderInMainPass')
    end
    function self:recheck(r,persistent)
        if not r.lookResult then return end
        local mesh=U.field(r.actor,'Mesh')
        if externalDriver(r,mesh) then return end
        local _,asset=call(mesh,'GetSkeletalMeshAsset')
        local mm,item=object(Look.PATHS.mm),object(Look.PATHS.item)
        say('复读 实例='..r.name..' 网格='..short(asset)..' 动画实例='..instanceClass(mesh)..' ABP_MM_Monster='..tostring(layer(mesh,mm))
            ..' ABP_Item_Hun_Summon='..tostring(layer(mesh,item))..' 完整外观='..tostring(r.lookResult.full)..' 换网格='..tostring(r.lookResult.look)
            ..' 换动画类='..tostring(r.lookResult.anim)..((r.parts and #r.parts>0)and(' 部件可见=['..self:partsText(r)..']')or''))
        if not r.full then return end
        if not r.headName then
            say('复读 实例='..r.name..' 这套外观没有单独的头，不查头部跟随')
            return
        end
        local head=findPart(r,r.headName)
        local gap=head and U.valid(head.comp)and headGap(head.comp,mesh)or nil
        local cloth={}
        for _,part in ipairs(r.parts or{})do
            if part.kind=='cloth'and not part.gone and U.valid(part.comp)then
                local _,sim=call(part.comp,'IsSimulationEnabled');local _,sus=call(part.comp,'IsSimulationSuspended')
                cloth[#cloth+1]=part.name..' 模拟='..tostring(sim)..' 暂停='..tostring(sus)
            end
        end
        local follows=confirmedHead(r,head) and (gap==nil or math.abs(gap-(r.expectedGap or 0))<HEAD_FOLLOW_CM)
        say('复读 头部跟随 实例='..r.name..' 头骨距离='..(gap and string.format('%.2fcm',gap)or'不可读')..' 跟随='..tostring(follows)
            ..(#cloth>0 and(' 布料：'..table.concat(cloth,'；'))or''))
        if not follows then
            if (r.followed or (r.appearance and r.appearance.fixed)) and not persistent and head and ownsPart(head) then
                r.headFailures=1
                return
            end
            local still=r.still or function()return true end
            local step=r.followed and'follow'or'head'
            undoFull(r,mesh,still,'复读时头没跟随身体（>'..HEAD_FOLLOW_CM..'cm 或头已无效）')
            if not r.snapshotLook then record(step,false) end
            r.baseSignature=nil;r.lookResult.full=false;r.lookResult.snapshot=nil
            if not self.off.look then r.lookResult.look=run('look',r,function()return meshStep(r,mesh,still,r.socketsBefore or'')end)end
            r.lookResult.full=r.full==true
            local patched,why=pcall(ensurePhysics,r,mesh,still,'复读退回后')
            if not patched then say('受击碰撞 中断：实例='..r.name..' 原因='..tostring(why))end
        end
    end
    local function maintainHead(r,mesh,w,occupied,now)
        local head=findPart(r,r.headName)
        local present=confirmedHead(r,head)
        local gap=present and headGap(head.comp,mesh)
        if gap and math.abs(gap-(r.expectedGap or 0))>=HEAD_FOLLOW_CM then
            if occupied() then return end
            w.nextCheck=now+.5;r.headFailures=(r.headFailures or 0)+1
            if r.headFailures==2 and U.key(U.field(assetOf(head.comp),'Skeleton')) and
                U.key(U.field(assetOf(head.comp),'Skeleton'))==U.key(U.field(assetOf(mesh),'Skeleton')) then
                local linked=rig:bind(head.comp,mesh)
                say('头部姿势重新绑定 实例='..r.name..' 头骨距离='..string.format('%.2fcm',gap)..' 读回='..tostring(linked))
            elseif r.headFailures>=3 then self:recheck(r,true) end
        elseif present then r.headFailures=0
        elseif not occupied() then self:recheck(r,true) end
    end
    local function retireSnapshot(r,mesh,w)
        w.retiring=true
        if rig:restore(r,mesh) then
            r.appearance=nil;r.lookResult.snapshot=false
            say('定格姿势未能保持，已恢复原战斗网格 实例='..r.name)
        end
    end
    local nextRigAssemblyAt
    function self:maintainAppearance(r,now,sweep)
        local w=r.appearance
        if not w or r.dead or type(now)~='number' or now<w.nextCheck or not r.still or not r.still() then return end
        w.nextCheck=now+4
        local mesh=U.field(r.actor,'Mesh')
        if not U.valid(mesh) or externalDriver(r,mesh) then return end
        local function occupied()return U.valid(VisualRig.leader(mesh)) or Vitals.actionState(r.actor)end
        if w.fixed then
            if r.pendingRig and not rig:discard(r,'pendingRig') then return end
            if r.full and r.headName then maintainHead(r,mesh,w,occupied,now)
            elseif not r.full or #r.parts==0 then r.appearance=nil end
            return
        end
        if w.retiring then
            if not occupied() then retireSnapshot(r,mesh,w) end
            return
        end
        local key
        if w.snapshotRig then key=w.candidate
        elseif sweep then
            if not sweep.sampled then sweep.key=playerSignature(now);sweep.player=samplePlayer;sweep.sampled=true end
            key=sweep.key
        else key=playerSignature(now) end
        if not key then return end
        if w.candidate~=key then
            w.candidate,w.failures,w.retryAt,w.badPose=key,0,nil,0;w.nextCheck=now+.75
            if r.pendingRig then rig:discard(r,'pendingRig') end
            return
        end
        if key==r.baseSignature then
            if r.activeRig or r.pendingRig or r.retiredRig or r.rigBaseline then
                if occupied() or (sweep and playerSignature()~=key) or not rig:restore(r,mesh) then return end
            end
            if r.followed and r.full then
                if r.headName then maintainHead(r,mesh,w,occupied,now) end
                if r.full then materialsFollow:offer(r,r,now,sweep and sweep.player or samplePlayer,sweep) end
            end
            return
        end
        if r.retiredRig then rig:discard(r,'retiredRig') end
        if r.pendingRig then
            if occupied() then return end
            if not w.snapshotRig and playerSignature()~=key then rig:discard(r,'pendingRig');w.candidate=nil;return end
            w.nextCheck=now+.75
            if rig:commit(r,mesh) then
                if w.snapshotRig then r.lookResult.snapshot=true end
                if not w.snapshotRig then r.lookResult.follow=true;r.lookResult.full=true end
                w.failures,w.retryAt=0,nil
                w.poseAt=now+4
                say('已换上整套外观 实例='..r.name..' 本体网格='..short(assetOf(mesh))..' 外观网格='..short(assetOf(r.activeRig.root))..' 骨骼及头部已对齐')
                return
            end
            local pending=r.pendingRig
            pending.checks=(pending.checks or 0)+1
            if pending.checks<3 then return end
            if w.snapshotRig then retireSnapshot(r,mesh,w);return end
            rig:discard(r,'pendingRig')
        elseif r.activeRig and r.activeRig.signature==key then
            if rig:driverReady(r,mesh) and (now<(w.poseAt or 0) or rig:aligned(r.activeRig,false)) then
                if now>=(w.poseAt or 0) then w.poseAt=now+6 end
                w.badPose=0
                if not w.snapshotRig then materialsFollow:offer(r,r.activeRig,now,sweep and sweep.player or samplePlayer,sweep) end
                return
            end
            if occupied() then return end
            w.nextCheck=now+.75
            w.badPose=(w.badPose or 0)+1
            if w.badPose<2 then return end
            if w.snapshotRig then retireSnapshot(r,mesh,w);return end
            rig:restore(r,mesh);w.badPose=0
        else
            if w.snapshotRig then retireSnapshot(r,mesh,w);return end
            if now<(w.retryAt or 0) or occupied() then return end
            w.nextCheck=now+.75
            if nextRigAssemblyAt and now<nextRigAssemblyAt and nextRigAssemblyAt-now<=.25 then return end
            nextRigAssemblyAt=now+.25
            local outfit=readOutfit(r,mesh,true)
            if outfit and signature(outfit.bodySource,outfit.body,outfit.signatureHead)==key
                and rig:stage(r,mesh,outfit,key) then
                say('复查玩家换装，等待整套外观姿势 实例='..r.name..' 外观网格='..short(outfit.body))
                return
            end
        end
        w.failures=math.min(6,(w.failures or 0)+1);w.retryAt=now+math.min(120,6*2^(w.failures-1))
        if w.failures<=2 or now>=(w.reportAt or 0) then
            say('整套外观未确认，保留已验证外观 实例='..r.name..' 下次复查间隔='..(w.retryAt-now))
            w.reportAt=now+120
        end
    end
    function self:flushMaterials(jobs,now)materialsFollow:flush(jobs,now) end
    local function partVisible(comp)
        local localFlag=U.field(comp,'bVisible')
        if type(localFlag)=='boolean' then return localFlag end
        if localFlag==0 or localFlag==1 then return localFlag==1 end
        local read,visible=call(comp,'IsVisible')
        if read and type(visible)=='boolean' then return visible end
    end
    function self:hideParts(r)
        rig:death(r,true)
        local list={}
        for _,part in ipairs(r.parts or{})do
            if not part.gone and ownsPart(part) and partVisible(part.comp)==true then
                local called=call(part.comp,'SetVisibility',false,false)
                local v=partVisible(part.comp)
                if called and v==false then part.hiddenOnDeath=true end
                list[#list+1]=part.name..'=调用'..tostring(called==true)..'/可见'..tostring(v)
            end
        end
        if #list>0 then say('死亡隐藏部件 实例='..r.name..' '..table.concat(list,' '))end
    end
    function self:restoreDeathVisibility(r)
        rig:death(r,false)
        local restored={}
        for _,part in ipairs(r.parts or {}) do
            if part.hiddenOnDeath then
                part.hiddenOnDeath=nil
                if not part.gone and ownsPart(part) and partVisible(part.comp)==false then
                    call(part.comp,'SetVisibility',true,false)
                    restored[#restored+1]=part.name..'='..tostring(partVisible(part.comp))
                end
            end
        end
        if #restored>0 then say('重生部件可见读回 实例='..r.name..' '..table.concat(restored,' ')) end
        if r.activeRig then rig:driverReady(r,r.activeRig.driver) end
    end
    -- The body left the arena or its death readback ended: every part still registered is destroyed and read back.
    function self:cleanup(r,why)
        r.appearance,r.materialSlots,r.materialCursor=nil,nil,nil
        local mesh=U.field(r.actor,'Mesh')
        if U.valid(mesh) and externalDriver(r,mesh,true) then return end
        if r.activeRig or r.pendingRig or r.retiredRig or r.rigBaseline then
            if U.valid(mesh) and r.still and r.still() then
                if not rig:restore(r,mesh) then say('整套外观还原未确认，保留配套部件 '..r.name);return end
            else rig:discard(r,'pendingRig');rig:discard(r,'activeRig');rig:discard(r,'retiredRig') end
        end
        if r.undo and r.still and r.still() and U.valid(mesh) then
            local _,now=call(mesh,'GetSkeletalMeshAsset')
            if U.key(now)==U.key(r.appliedMesh) then restoreMaterials(r,mesh) end
            if U.valid(r.appliedMesh) and U.key(now)==U.key(r.appliedMesh) and U.valid(r.undo.mesh) and U.key(now)~=U.key(r.undo.mesh) then
                say('即将还原离场魂的原始身体 '..r.name)
                call(mesh,'SetSkeletalMeshAsset',r.undo.mesh)
                local _,back=call(mesh,'GetSkeletalMeshAsset')
                if U.key(back)~=U.key(r.undo.mesh) then say('原始身体未读回，保留配套头部 '..r.name);return end
                if r.lookDriver then r.lookAsset=U.key(back) end
                say('原始身体已读回 '..r.name)
            end
            if U.valid(r.appliedAnim) and U.key(U.field(mesh,'AnimClass'))==U.key(r.appliedAnim) and U.valid(r.undo.anim)
                and U.key(r.appliedAnim)~=U.key(r.undo.anim) then
                say('即将还原离场魂的动画类 '..r.name)
                call(mesh,'SetAnimInstanceClass',r.undo.anim)
                call(U.field(r.actor,'Character Weapons Component'),'LinkDefaultAnimLayers')
                say('原始动画类读回='..tostring(U.key(U.field(mesh,'AnimClass'))==U.key(r.undo.anim)))
            end
        end
        if not r.parts or #r.parts==0 then return end
        local destroyed,all=destroyParts(r)
        if destroyed~=''then say('清理部件 实例='..r.name..' 原因='..tostring(why)..' '..destroyed..' 全部确认='..tostring(all))end
    end
    return self
end
return Look
