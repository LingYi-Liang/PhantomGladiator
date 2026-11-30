package.path='Mods/PhantomGladiator/Scripts/?.lua;'..package.path
local args=arg;arg={'fixture'};local make=dofile('tools/test_arena_executions.lua');arg=args
local path='/PBZCombatAsset/ActorData/Mobs/067_MoTian/GameplayEffects/GE_MoYuan_LockHealth.GE_MoYuan_LockHealth_C'
local function run(opts)
    local h=make();local name=opts.name or 'BP_Monster_MoTian'
    local a=h.boss(name,opts.hp or 30,30);local asc=a.AbilitySystemComponent
    local effect=a['Actor Config']['Passive GameplayEffects'][2]
    h.found[path]=effect;local active=opts.active or 1
    function asc:GetGameplayEffectCount(ge)return ge==effect and active or 0 end
    local removed=0;local attempts=0
    function asc:RemoveActiveGameplayEffectBySourceEffect(ge)
        if ge==effect then removed=removed+1;active=0;h.attrs[a].Health_Min=opts.residual or 0 end
    end
    function asc:BP_ApplyGameplayEffectToSelf()
        attempts=attempts+1;if not opts.denied or attempts>1 then h.attrs[a].Health=0 end
    end
    h.attrs[a].Health_Max=1000;h.attrs[a].Shachi_Max=opts.shachi or 3000
    local read=h.stats.read
    function h.stats:read(obj,field)
        local v=read(self,obj,field)
        if v and field=='Health_Min' then v.base=opts.base or 0 end
        return v
    end
    h.members={{actor=a,team='red'}}
    local exec=h.new({killOnLock=function()return opts.card~=false end,phaseBusy=function()return opts.phase==true end})
    exec:tick();h.run(exec,3)
    return h.attrs[a].Health,removed,attempts,exec:status().kills
end
local hp,removed,attempts,kills=run({denied=true})
assert(hp==0 and removed==1 and attempts==2 and kills==1,'verified Shachi_Max floor must release and retry a refused lethal effect')
for _,v in ipairs({{name='BP_Monster_MoTian_LongZhu_04'},{active=0},{shachi=2000},{base=30},{hp=30.7},{card=false},{phase=true}})do
    hp,removed,attempts=run(v);assert(hp>0 and removed==0 and attempts==0,'foreign floor, mode or phase must remain intact')
end
hp,removed,attempts=run({residual=8});assert(hp==30 and removed==1 and attempts==0,'a second floor after native removal must be preserved')
print('PASS exact native Moyuan floor, native effect ownership, residual floor and bounded retry')
