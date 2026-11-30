-- Physical queries for a companion that has already stopped making progress.
local U=require('ue_observe')
local Rescue={}
local function call(o,method,...)
    if not U.valid(o) then return nil end
    local args={...}
    local ok,v=pcall(function()return o[method](o,table.unpack(args))end)
    if ok then return U.unwrap(v) end
end
function Rescue.walking(actor)
    local mode=U.field(U.field(actor,'CharacterMovement'),'MovementMode')
    return mode==1 or mode==2
end
-- true = solid scenery that actually blocks this capsule; false = unobstructed.
-- Ignore pawns, including a crowd between the player and the companion. An
-- unreadable hit or overlap-only component cannot prove either result.
function Rescue.trace(world,actor,player,target)
    if not Rescue.walking(actor) or not Rescue.walking(player) or not U.inWorld(actor,world) or not U.inWorld(player,world)
        or target and not U.inWorld(target,world) then return end
    local capsule=U.field(actor,'CapsuleComponent')
    local channel=call(capsule,'GetCollisionObjectType')
    if type(channel)~='number' then return end
    local lib=StaticFindObject('/Script/Engine.Default__KismetSystemLibrary')
    if not U.valid(lib) then return end
    local ignored={actor,player,target}
    local color={R=0,G=0,B=0,A=0}
    local function segment(a,b)
        if not a or not b or not U.valid(world) or not U.valid(actor) or not U.valid(player)
            or target and not U.valid(target) then return nil end
        local hit={}
        local blocked=call(lib,'LineTraceSingleForObjects',world,a,b,{0,1},false,ignored,0,hit,true,color,color,0)
        if blocked==false then return false end
        if blocked~=true then return nil end
        local component=U.struct(hit,'Component')
        if U.kind(component)=='FWeakObjectPtr' then
            local ok,value=pcall(function()return component:Get()end)
            component=ok and U.unwrap(value) or nil
        end
        local kind=call(component,'GetCollisionObjectType')
        if (kind==0 or kind==1) and call(component,'GetCollisionResponseToChannel',channel)==2
            and call(capsule,'GetCollisionResponseToChannel',kind)==2 then return true end
    end
    -- A low rail can block walking while the line between capsule centers clears it.
    -- Keep the second line above the follower's own walkable step height.
    local step=U.field(U.field(actor,'CharacterMovement'),'MaxStepHeight')
    local half=call(capsule,'GetScaledCapsuleHalfHeight')
    for _,person in ipairs({player,target})do
        local h=call(U.field(person,'CapsuleComponent'),'GetScaledCapsuleHalfHeight')
        if type(half)=='number' and type(h)=='number' then half=math.min(half,h) else half=nil end
    end
    local drop=type(step)=='number' and step>=0 and type(half)=='number' and half-step-10 or 0
    return function(a,b)
        local hit=segment(a,b)
        if hit~=false or drop<10 then return hit end
        return segment({X=a.X,Y=a.Y,Z=a.Z-drop},{X=b.X,Y=b.Y,Z=b.Z-drop})
    end
end
local function floorDistance(movement,point)
    if not U.valid(movement) then return end
    local floor={}
    local ok=pcall(function()movement:K2_FindFloor(point,floor)end)
    local function flag(key)local v=U.struct(floor,key);return v==true or v==1 end
    if ok and flag('bWalkableFloor') and flag('bBlockingHit') then
        local d=U.struct(floor,flag('bLineTrace') and 'LineDist' or 'FloorDist')
        if type(d)=='number' and d>=0 and d<=45 then return d end
    end
end
local directions={{1,0},{-1,0},{0,1},{0,-1}}
function Rescue.landing(actor,player,here,there,blocked,attempt)
    local cap,pcap=U.field(actor,'CapsuleComponent'),U.field(player,'CapsuleComponent')
    local h,ph=call(cap,'GetScaledCapsuleHalfHeight'),call(pcap,'GetScaledCapsuleHalfHeight')
    local r,pr=call(cap,'GetScaledCapsuleRadius'),call(pcap,'GetScaledCapsuleRadius')
    if type(h)~='number' or type(ph)~='number' or type(r)~='number' or type(pr)~='number'
        or h<=0 or ph<=0 or r<=0 or pr<=0 then return end
    local radius=math.max(250,r+pr+25)
    if radius>550 then return end
    local dx,dy=here.X-there.X,here.Y-there.Y
    local len=math.sqrt(dx*dx+dy*dy)
    if len<1 then dx,dy=1,0 else dx,dy=dx/len,dy/len end
    local move=U.field(actor,'CharacterMovement')
    for i=0,3 do
        local v=directions[(i+attempt)%4+1]
        local p={X=there.X+radius*(dx*v[1]-dy*v[2]),Y=there.Y+radius*(dy*v[1]+dx*v[2]),Z=there.Z-ph+h+5}
        local d=floorDistance(move,p)
        if d then
            p.Z=p.Z-d+3
            local between={X=(there.X+p.X)/2,Y=(there.Y+p.Y)/2,Z=there.Z-ph+h+5}
            if blocked(there,p)==false and floorDistance(move,between) then return p end
        end
    end
end
function Rescue.arrived(actor,player,actual,there,wanted,blocked)
    if not Rescue.walking(player) or not actual or not there or (actual.X-wanted.X)^2+(actual.Y-wanted.Y)^2>75^2
        or math.abs(actual.Z-wanted.Z)>45 then return false end
    return floorDistance(U.field(actor,'CharacterMovement'),actual)~=nil and blocked(there,actual)==false
end
return Rescue
