-- Cool down the attacker's grab abilities on its own granted instances only.
local U=require('ue_observe')
local Profile=require('companion_profile')
local Guard=require('hun_action_guard')
local BASE='/SGameExecution/GA/GA_ExecutionAbilityBase_Grab.GA_ExecutionAbilityBase_Grab_C'
local START=BASE..':K2_ActivateAbility'
local function full(o)
    if not U.valid(o) then return end
    local ok,v=pcall(function()return o:GetFullName()end)
    if ok then return v end
end
local function grab(cdo)
    if not U.valid(cdo) then return nil end
    local ok,cls=pcall(function()return cdo:GetClass()end)
    local complete=true
    for _=1,48 do
        if not ok or not U.valid(cls) then return nil end
        local name=full(cls)
        local path=type(name)=='string' and name:match('^%S+ (/.+)$')
        if path==BASE then return true end
        if not path then complete=false end
        if complete and (path=='/Script/GameplayAbilities.GameplayAbility' or path=='/Script/CoreUObject.Object') then return false end
        ok,cls=pcall(function()return cls:GetSuperStruct()end)
    end
end
local M={}
function M.new(o)
    local file=o.path..'/companion-grabs.tsv'
    local saved=Profile.read(file)
    if saved~='CompanionGrabBlockV1\t0\n' and saved~='CompanionGrabBlockV1\t1\n' then saved=Profile.read(file..'.bak') end
    local self={on=saved=='CompanionGrabBlockV1\t1\n'}
    local rows,classes={},{}
    local serial=0
    local hook,nextHook,alive=nil,0,true
    local function onStart(context)
        if not alive or not self.on or not IsInGameThread() then return end
        local ability=U.unwrap(context)
        if not U.valid(ability) or not grab(ability) then return end
        local ok,actor=pcall(function()return ability:GetAvatarActorFromActorInfo()end)
        local key=ok and U.key(actor)
        local playerKey=U.key(o.player())
        if not key or not playerKey or key==playerKey or not U.inWorld(actor,o.world()) then return end
        for _,m in ipairs(o.members() or {})do
            if m.team=='companion' and U.key(m.actor)==key then
                pcall(function()ability:K2_CancelAbility()end)
                return
            end
        end
    end
    local function unhook()
        if hook then
            local ok,v=pcall(UnregisterHook,START,hook[1],hook[2])
            if ok and v~=false then hook=nil end
        end
    end
    -- A newly summoned follower can start its first move before the next support tick.
    function self:prepare()
        if not self.on or hook or not alive then return end
        if U.valid(StaticFindObject(START)) then
            local ok,pre,post=pcall(RegisterHook,START,onStart,function()end)
            if ok and type(pre)=='number' and type(post)=='number' then hook={pre,post} end
        end
    end
    local guard=Guard.new({world=o.world,now=o.now,log=o.log,recoveryKey='PhantomGladiator.companion_grab_recovery.v1',
        current=function(r)return rows[r.key]==r and full(r.actor)==r.name end})
    local function choose(cdo)
        local name=full(cdo)
        if not name then return false end
        if classes[name]==nil then classes[name]=grab(cdo) end
        return classes[name]
    end
    local function earlier(a,b)return not b or a.due<b.due or (a.due==b.due and a.serial<b.serial) end
    function self:tick(members,enabling)
        guard:tick()
        if not self.on then unhook() end
        if not self.on and not next(rows) then return end
        local current={}
        local first,second
        local now=o.now() or 0
        local world,player=self.on and o.world(),self.on and U.key(o.player())
        for _,m in ipairs(self.on and members or {})do
            local actor=m.actor
            if m.team=='companion' and U.inWorld(actor,world) then
                local key,name=U.key(actor),full(actor)
                if key and name and player and key~=player and (o.hp(actor) or 0)>0 then
                    local r=rows[key]
                    if r and r.name~=name then guard:stop(r);r=nil end
                    local fresh=not r
                    if fresh then serial=serial+1;r={actor=actor,key=key,name=name,due=now,serial=serial} end
                    rows[key]=r;current[key]=true
                    local immediate=fresh and not enabling
                    guard:gateSelected(r,choose,immediate) -- Renew existing cooldowns regardless of scan budget.
                    if immediate then r.due=now+2
                    elseif r.due<=now then
                        if earlier(r,first) then second,first=first,r elseif earlier(r,second) then second=r end
                    end
                end
            end
        end
        for key,r in pairs(rows)do if not current[key] then guard:stop(r);rows[key]=nil end end
        for _,r in ipairs({first,second})do guard:gateSelected(r,choose,true);r.due=now+2 end
        if self.on and not hook and os.clock()>=nextHook then
            nextHook=os.clock()+3
            self:prepare()
        end
    end
    function self:set(v)
        if v~='ON' and v~='OFF' then return {ok=false,message='开关无效'} end
        if not Profile.write(file,'CompanionGrabBlockV1\t'..(v=='ON' and '1' or '0')..'\n') then return {ok=false,message='设置未保存'} end
        self.on=v=='ON';self:tick(o.members(),true)
        return {ok=true,message=self.on and '已禁用随从投技' or '已允许随从投技',spawned_count=0}
    end
    function self:silence(onThread)alive=false;if onThread then unhook() end;guard:silence(onThread);rows={}end
    return self
end
return M
