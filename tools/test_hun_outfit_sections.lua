-- The outfit widget changes section visibility without replacing the mesh or material.
package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local Materials=require('hun_outfit_materials')
local U=require('ue_observe')
local seq=0
local function obj(t)
    seq=seq+1
    local key=seq;t=t or {}
    function t:IsValid()return not self.gone end
    function t:GetAddress()return key end
    return t
end
local function call(o,method,...)
    if not U.valid(o) or type(o[method])~='function' then return false end
    return pcall(o[method],o,...)
end
-- Slots from different outfit variants are placed in a deliberately arbitrary order.
local names={'SoulVerR_Skin_Bare','SoulVerR_Cloth_Gaunt_03_b','SoulVerR_Mask','SoulVerR_Cloth_Arm_01_b','SoulVerR_Cloth_Arm_02_b'}
local function fixture()
    local h={player=obj(),asset=obj(),material=obj(),writes=0,slots={},groups={}}
    local function component(owner)
        local c=obj({owner=owner,asset=h.asset,LODInfo={{HiddenMaterials={}}}})
        function c:GetOwner()return self.owner end
        function c:GetNumMaterials()return #names end
        function c:GetMaterial()return h.material end
        function c:GetSkeletalMeshAsset()return self.asset end
        function c:IsMaterialSectionShown()return nil end -- no reliable native boolean on this binding
        function c:ShowMaterialSection(slot,section,show,lod)
            assert(lod==0 and type(show)=='boolean' and names[slot+1])
            -- A valid SectionIndex can remap MaterialID. A clone is copying the final physical slot.
            if section==0 then slot=0 else assert(section==-1) end
            assert(self.owner~=h.player,'the source player was modified')
            h.writes=h.writes+1
            if self.reject then return end
            if not self.LODInfo[1] then self.LODInfo[1]={HiddenMaterials={}} end
            local bits=self.LODInfo[1].HiddenMaterials
            for i=#bits+1,#names do bits[i]=false end
            bits[slot+1]=not show
        end
        return c
    end
    h.source=component(h.player)
    h.api=Materials.new({call=call,asset=function(c)return c.asset end,base=function(m)return m end,
        phantom=function()return false end,text=tostring,fname=tostring,say=function()end})
    function h:set(slot,on)
        local bits=self.source.LODInfo[1].HiddenMaterials
        for i=#bits+1,#names do bits[i]=false end
        bits[slot+1]=not on
    end
    function h:add(snapshot)
        local r={actor=obj(),name='Hun',snapshotLook=snapshot,appearance={nextCheck=0},bodyOverrides={original={},written={}}}
        r.dest=component(r.actor);r.still=function()return not r.actor.gone end
        self.api:bind(r,r.dest,self.source,'身体');self.groups[#self.groups+1]=r
        return r
    end
    function h:step(t)
        local sweep={materialJobs={}}
        for _,r in ipairs(self.groups) do
            if t>=r.appearance.nextCheck then
                r.appearance.nextCheck=t+4
                self.api:offer(r,r,t,U.key(self.player),sweep)
            end
        end
        self.api:flush(sweep.materialJobs,t)
    end
    function h:shown(r,slot)return not r.dest.LODInfo[1].HiddenMaterials[slot+1] end
    return h
end
do
    local h=fixture()
    h:set(2,false);h:set(1,false)
    local live,snapshot=h:add(false),h:add(true)
    print('MEASURE unchanged mesh/material, hidden mask copied='..tostring(not h:shown(live,2))
        ..', snapshot='..tostring(not h:shown(snapshot,2)))
    assert(not h:shown(live,2) and not h:shown(snapshot,2) and not h:shown(live,1))
    assert(h:shown(live,3) and h.writes==4)
    h:set(2,true);h:set(3,false);h:step(1)
    assert(h:shown(live,2) and not h:shown(live,3),'linked appearance must follow a new selection')
    assert(not h:shown(snapshot,2) and h:shown(snapshot,3),'snapshot keeps the selection at birth')
    local before=h.writes;h:step(6);assert(h.writes==before,'stable slots should not be rewritten')
    -- Unreadable LOD data must not undo a real choice. A positively empty array restores defaults.
    h.source.LODInfo=nil;h:step(11);assert(h.writes==before)
    h.source.LODInfo={{HiddenMaterials={}}};h:step(16)
    assert(h:shown(live,1) and h:shown(live,3))
    h.api:restoreSections(snapshot,snapshot.dest)
    assert(h:shown(snapshot,1) and h:shown(snapshot,2))
end
do
    local h=fixture();local r=h:add(false)
    h:set(1,false);r.dest.reject=true;h:step(1)
    assert(h:shown(r,1));r.dest.reject=nil;h:step(6);assert(not h:shown(r,1))
    -- A different owner/mesh can reuse the same slot numbers.
    h:set(1,true);r.dest.asset=obj();local before=h.writes
    h:step(11);h.api:restoreSections(r,r.dest,true)
    assert(h.writes==before and not h:shown(r,1))
end
do
    local h=fixture();local r=h:add(false)
    h:set(1,false);r.dest.owner=obj();h:step(1);assert(h.writes==0)
    r.dest.owner=r.actor;h.source.owner=obj();h:step(6);assert(h.writes==0)
    h.source.owner=h.player;r.dead=true;h:step(11);assert(h.writes==0)
end
do
    local h=fixture();local reads=0
    h.source.LODInfo=setmetatable({type=function()return 'TArray' end},{
        __index=function(_,key)
            if type(key)=='number' then reads=reads+1;return {HiddenMaterials={true,true,true,true,true}} end
        end})
    h:add(false);h:step(1)
    print('MEASURE opaque source LOD, indexed reads='..reads..', writes='..h.writes)
    assert(reads==0 and h.writes==0,'do not probe positive indices on a native array of unknown size')
end
do
    local h=fixture();local r=h:add(false)
    h:set(3,false);r.dest.LODInfo={}
    h:step(1);assert(r.dest.LODInfo[1] and not h:shown(r,3),'a new skinned component has no LOD info until its first override')
    h.source.LODInfo={};h:step(6)
    assert(h:shown(r,3),'a returned-to-default player LOD should release its former mask')
end
do
    local h=fixture()
    -- When reflection omits the underlying array, the native getter still returns a boolean.
    h.source.LODInfo=nil
    function h.source:IsMaterialSectionShown(slot,lod)
        assert(lod==0);return slot~=2
    end
    local r=h:add(false);assert(not h:shown(r,2))
    -- Another owner can change the same section on the destination without replacing its material.
    r.dest.LODInfo[1].HiddenMaterials[3]=false
    local before=h.writes
    h:step(1);h.api:restoreSections(r,r.dest)
    assert(h:shown(r,2) and before==h.writes)
end
do
    local h=fixture()
    for i=1,24 do h:add(false) end
    for i=1,#names do h:set(i-1,false) end
    for i=1,150 do
        local before=h.writes;h:step(i*.5);assert(h.writes-before<=12)
    end
    for _,r in ipairs(h.groups) do for i=1,#names do assert(not h:shown(r,i-1)) end end
    assert(h.writes==24*#names)
end
print('PASS linked/snapshot outfit sections, restoration, ownership, readback and shared budget')
