-- The original pole passive listens for this exact event on its avatar. The arena's
-- DeactivateAllPoles broadcasts it to every overlap; an NPC duel must address only its boss.
local U=require('ue_observe')
local Wave=require('lion_challenge')
local DuelExit={}
local HEAD='CharacterState.HasTempWeapon.HouHouHouHead'
local EXIT='Ability.SpecialMove.Pole.ForceExit'
local ABILITY='/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary'
local REASONS={support_lost=true,guard_break=true,challenger_dead=true,challenger_left=true,returned_ground=true}

local function same(a,b)
    local key=U.key(a)
    return key~=nil and key==U.key(b)
end
local function fullName(actor)
    if not U.valid(actor) then return nil end
    local ok,value=pcall(function()return actor:GetFullName()end)
    return ok and type(value)=='string' and value or nil
end

function DuelExit.new(o)
    local self={}
    local pending={}
    local find=o.find or StaticFindObject
    local fname=o.fname or FName
    local function say(p,result)
        if o.log then o.log('[LionDuelExit] 烈焰='..p.name..' 挑战者='..p.challengerName
            ..' 原因='..p.reason..' 事件次数='..p.attempts..' '..result) end
    end
    local function stillOwns(p)
        if U.valid(p.seat.actor) and (U.key(p.seat.actor)~=p.challengerKey or fullName(p.seat.actor)~=p.challengerName) then return false end
        if U.valid(p.seat.carrier) and (U.key(p.seat.carrier)~=p.carrierKey or fullName(p.seat.carrier)~=p.carrierName) then return false end
        return same(o.world(),p.world) and U.inWorld(p.boss,p.world) and fullName(p.boss)==p.name
            and same(U.field(p.boss,'AbilitySystemComponent'),p.asc) and U.inWorld(p.area,p.world)
            and same(p.source.area,p.area) and same(p.source.actor,p.boss)
    end
    local function safeTarget(p,sources,seats)
        for _,other in pairs(sources)do
            if other~=p.source and same(other.area,p.area) then return false end
        end
        -- An unregistered map boss can still be in the native area at the same time.
        local inside=U.array(U.field(p.area,'InTriggerActors'))
        if not inside then return nil end
        local present=false
        for _,actor in ipairs(inside)do
            if same(actor,p.boss) then present=true
            elseif U.inWorld(actor,p.world) and U.npcPath(actor)==Wave.BOSS then return false end
        end
        if not present then return nil end
        for _,other in pairs(seats) do
            if other~=p.seat and other.source and same(other.source.actor,p.boss) then return false end
        end
        local player=o.player()
        if not U.inWorld(player,p.world) then return nil end
        if same(player,p.boss) or same(player,p.seat.actor) or same(player,p.seat.carrier) then return false end
        local head,pole=o.tag(player,HEAD),o.tag(player,Wave.ON_POLE)
        if type(head)~='number' or type(pole)~='number' then return nil end
        if head~=0 or pole~=0 then return false end
        local target,read=o.opponent(p.boss)
        if U.valid(target) then
            return not same(target,player) and U.inWorld(target,p.world)
                and (same(target,p.seat.actor) or same(target,p.seat.carrier))
        end
        if read==true then return true end
    end
    local function advance(p,now,sources,seats)
        if not stillOwns(p) then say(p,'对象或世界已变，结束观察');return true end
        if now>=p.deadline or now<p.started then say(p,'窗口结束，烈焰退出未确认');return true end
        if sources[p.key] and sources[p.key]~=p.source then say(p,'已进入另一波，结束观察');return true end
        local count=o.tag(p.boss,Wave.ON_POLE)
        if count==0 then say(p,'烈焰桩标签读回=0');return true end
        if sources[p.key]~=p.source then
            if sources[p.key] or count~=nil then say(p,'原波次来源已离开');return true end
            return false
        end
        if type(count)~='number' or count<=0 or now<p.sendAt or p.attempts>=3 then return false end
        local hp=o.hp(p.boss)
        if type(hp)~='number' or hp<=0 then return false end
        local safe=safeTarget(p,sources,seats)
        if safe==false then say(p,'检测到其他参与者，结束请求');return true end
        if not safe then return false end
        local ok,library=pcall(find,ABILITY)
        if not ok or not U.valid(library) then return false end
        p.attempts=p.attempts+1
        p.sendAt=now+p.attempts
        local sent=pcall(function()library:SendGameplayEventToActor(p.boss,{TagName=fname(EXIT)},{})end)
        local after=stillOwns(p) and o.tag(p.boss,Wave.ON_POLE)
        say(p,'定向退桩调用='..tostring(sent)..' 烈焰桩标签读回='..tostring(after))
        return after==0
    end
    function self:request(seat,reason,sources,seats)
        local pickup=seat and seat.pickup
        if not REASONS[reason] or not pickup or not pickup.ended or not pickup.headSeen or not pickup.planned
            or pickup.cancelled or not seat.confirmed or not seat.duelHadSupport or seat.duelExitRequested then return false end
        if (reason=='support_lost' or reason=='guard_break') and not seat.knockedOff then return false end
        if reason=='returned_ground' and not seat.returnedGround then return false end
        if reason=='challenger_left' and U.valid(seat.actor) then return false end
        local proof=pickup.ticket
        local wave=proof and proof.wave
        local source=seat.source
        local boss=source and source.actor
        local key=U.key(boss)
        local now=o.now()
        if not key or pending[key] or sources[key]~=source or not wave or not wave.claimed or proof.key~=pickup.key
            or type(proof.name)~='string' or type(now)~='number' or now~=now or math.abs(now)==math.huge
            or not same(wave.actor,boss) or wave.name~=fullName(boss) or not same(pickup.source,boss)
            or not same(pickup.area,seat.area) or not same(pickup.world,seat.world) or U.npcPath(boss)~=Wave.BOSS then return false end
        if U.valid(seat.actor) then
            if U.key(seat.actor)~=proof.key or fullName(seat.actor)~=proof.name or not same(seat.actor,pickup.actor) then return false end
        elseif reason~='challenger_left' or seat.actor~=pickup.actor then return false end
        if reason=='challenger_dead' then
            local health=o.hp(seat.actor)
            local mountHP=not same(seat.carrier,seat.actor) and o.hp(seat.carrier)
            if not (type(health)=='number' and health<=0 or type(mountHP)=='number' and mountHP<=0) then return false end
        end
        local p={seat=seat,key=key,boss=boss,source=source,asc=U.field(boss,'AbilitySystemComponent'),name=wave.name,
            challengerName=proof.name,challengerKey=proof.key,carrierKey=U.key(seat.carrier),carrierName=fullName(seat.carrier),
            world=seat.world,area=seat.area,reason=reason,started=now,deadline=now+6,
            sendAt=now,pollAt=now+.25,attempts=0}
        if not stillOwns(p) then return false end
        seat.duelExitRequested=true
        if not advance(p,now,sources,seats) then pending[key]=p end
        return true
    end
    function self:tick(sources,seats)
        if not next(pending) then return end
        local now=o.now()
        if type(now)~='number' or now~=now then return end
        for key,p in pairs(pending)do
            if now>=p.pollAt or now<p.started then
                p.pollAt=now+.25
                if advance(p,now,sources,seats) then pending[key]=nil end
            end
        end
    end
    function self:clear(arenaOnly)
        for key,p in pairs(pending)do if not arenaOnly or not p.source.field then pending[key]=nil end end
    end
    return self
end
return DuelExit
