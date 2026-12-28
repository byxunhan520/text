-- ===== SA combat core embedded in extension (no separate core file needed) =====
local __saCoreOk = pcall(function()
-- SA feature core for combat port (all feature sections except actions/UI).
local __G=(getgenv and getgenv()) or _G
if __G.SA and type(__G.SA.cleanup)=="function" then pcall(__G.SA.cleanup) end
__G.SA=nil
local function __SA_OPEN_0_00_runtime()
-- SA7 Runtime: services, scheduler, event bus, features, config, whitelist
local G=(getgenv and getgenv()) or _G
if G.SA and type(G.SA.cleanup)=="function" then pcall(G.SA.cleanup) end
G.SA=nil

local function clonerefSafe(x)
    local cr=cloneref
    if type(cr)=="function" then
        local ok,r=pcall(cr,x)
        if ok then return r end
    end
    return x
end
local function svc(name)
    local ok,s=pcall(function() return game:GetService(name) end)
    if ok and s then return clonerefSafe(s) end
    return nil
end

local SA={}
G.SA=SA
SA.version="8.0"
SA.dead=false
SA.cleanups={}
SA.trails={}
SA.state={shots=0,dropped=0,kills=0,hitAt=0,target=nil}
SA.svc={
    Players=svc("Players"),
    Workspace=svc("Workspace"),
    RunService=svc("RunService"),
    UIS=svc("UserInputService"),
    RS=svc("ReplicatedStorage"),
    CS=svc("CollectionService"),
    SoundService=svc("SoundService"),
    HttpService=svc("HttpService"),
    TweenService=svc("TweenService"),
}
SA.Players=SA.svc.Players
SA.Workspace=SA.svc.Workspace
SA.RunService=SA.svc.RunService
SA.LP=SA.Players.LocalPlayer
SA.RS=SA.svc.RS
SA.CS=SA.svc.CS
SA.state=SA.state

-- ===== logging =====
local logPaths={"/sdcard/Delta/Workspace/sa.log","sa.log","/sdcard/Delta/Scripts/sa.log"}
local logPath=nil
local logBuf={}
local function log(s)
    local line=tostring(s)
    pcall(print,"[SA] "..line)
    local c=SA.CFG
    if c and c.LogFile==false then return end
    local ap=appendfile
    local w=ap or writefile
    if not w then return end
    if not logPath then
        for _,p in ipairs(logPaths) do
            if pcall(w,p,"") then logPath=p break end
        end
    end
    if not logPath then return end
    if ap then
        pcall(ap,logPath,line.."\n") -- single append: no O(n^2) buffer rewrite
    else
        logBuf[#logBuf+1]=line
        if #logBuf>200 then
            pcall(w,logPath,table.concat(logBuf,"\n").."\n")
            logBuf={}
        end
    end
end
SA.log=log

-- ===== event bus =====
local listeners={}
function SA.on(ev,fn)
    local l=listeners[ev]
    if not l then l={} listeners[ev]=l end
    l[#l+1]=fn
    return fn
end
function SA.emit(ev,...)
    local l=listeners[ev]
    if not l then return end
    for i=1,#l do pcall(l[i],...) end
end

-- ===== single scheduler (one Heartbeat dispatcher) =====
local tasks={}
local function scheduleLoop(iv,fn)
    tasks[#tasks+1]={iv=math.max(0,tonumber(iv) or 0.05),fn=fn,next=0}
end
SA.loop=scheduleLoop
local hbConn=SA.RunService.Heartbeat:Connect(function()
    if SA.dead then return end
    local now=os.clock()
    for i=1,#tasks do
        local t=tasks[i]
        if now>=t.next then
            local iv=t.iv
            t.next=now+(iv>0 and iv or 0)
            local ok,err=pcall(t.fn)
            if not ok then log("task err: "..tostring(err)) end
        end
    end
end)
SA.cleanups[#SA.cleanups+1]=function() pcall(function() hbConn:Disconnect() end) end

-- render-step hooks with stable priority slots
function SA.onRender(id,prio,fn)
    if not (SA.RunService and SA.RunService.BindToRenderStep) then return end
    pcall(function()
        SA.RunService:BindToRenderStep(id,prio,function(dt)
            if SA.dead then return end
            local ok,err=pcall(fn,dt)
            if not ok then log("render err "..tostring(id)..": "..tostring(err)) end
        end)
    end)
    SA.cleanups[#SA.cleanups+1]=function()
        pcall(function() if SA.RunService.UnbindFromRenderStep then SA.RunService:UnbindFromRenderStep(id) end end)
    end
end

-- ===== feature registry =====
local SPEC=[=[c|toggle|Enabled|总开关|true;c|toggle|Silent|纯静默|true;c|toggle|AutoAim|自动瞄准|true;c|toggle|AutoFire|自动开火|true;c|toggle|WallCheck|掩体检测|true;c|toggle|RangeCheck|射程检测|true;c|toggle|TeamCheck|队伍判定|true;c|toggle|IgnoreDowned|忽略倒地|false;c|toggle|PreFire|掩体预开火|false;c|slider|PreFireRange|预开火半径|90|10,300,5;c|slider|PreFireWindow|预开火时效|1.2|0.2,3,0.1;c|toggle|AntiCarGod|反制车内开镜无敌|true;c|toggle|CarGodHold|无敌时停火|true;c|toggle|AntiAim|反自瞄·遁地|false;c|slider|AntiAimDepth|遁地深度|6|2,20,0.5;c|toggle|IgnoreSafeZone|忽略安全区|false;c|toggle|IgnoreVehicle|忽略车内|false;c|toggle|StickTarget|锁定目标|true;c|toggle|Prediction|提前量|false;c|slider|BulletSpeed|弹速|1500|800,3000,50;
c|slider|FOV|视野角度|360|30,360,5;c|slider|MaxDist|最大距离|0|0,2000,50;c|cycle|Part|瞄准部位|Head|Head,UpperTorso,LowerTorso,LeftUpperArm,RightUpperArm,LeftUpperLeg,RightUpperLeg;c|cycle|TargetMode|选敌模式|smart|smart,nearest,lowest,far;c|toggle|FinishDowned|补枪倒地|true;c|toggle|FinishBody|补枪允许打身体|true;c|toggle|FinishGraceWait|补枪等待保护结束|true;c|toggle|SilentNoAim|静默不瞄准|true;c|toggle|Whitelist|白名单视为队友|true;c|toggle|AutoSwitch|自动切枪(空弹换枪)|true;c|toggle|SilentReload|静默换弹(空枪自动补)|true;c|toggle|ForceLegal|强制合法化(篡改服务端判定数据)|true;c|toggle|BlockPullback|拦截移动拉回/服务端指令|true;c|toggle|ShotSound|射击音效|true;c|toggle|HitSound|命中音效|true;c|slider|RepressInterval|重按间隔|0.12|0.05,1,0.05;c|toggle|DropMissShots|空包丢弃|false;c|toggle|FireGuard|射速保护(防丢伤)|false;c|slider|FireGuardRate|射速保护上限|2|1,5,0.25;c|toggle|LatencyLead|延迟提前量|false;c|slider|LeadFactor|提前量系数|0.7|0,2,0.05;c|toggle|SilentSwitch|静默切枪(自动装背包枪)|true;c|toggle|NoGunFire|空手也能开火|true;c|toggle|OriginJitter|随机偏移起点弹道|false;c|toggle|ForgeHit|伪造命中数据(必中)|true;
c|slider|OriginJitterRadius|随机偏移半径|1.2|0,4,0.1;c|toggle|OnlyHead|只打头·枪枪爆头|true;c|toggle|HeadFallback|头被挡时改打身体|true;c|toggle|CharDesync|人物乱闪(他人视角)|true;c|slider|CharJitterRadius|人物乱闪半径|12|0,40,1;c|slider|CharJitterRate|人物乱闪频率|30|5,60,1;c|toggle|IgnoreShield|跳过无敌目标|true;c|toggle|IgnoreCarGodTarget|跳过车载无敌目标|true;c|slider|FireRateMult|射速倍率|5|1,10,0.5;c|toggle|InstantReload|秒换弹夹|true;c|slider|ReloadTimeValue|换弹时间|0.05|0.01,1,0.01;c|toggle|SpoofAimState|伪造视角上报|true;c|toggle|DisableGameAimAssist|禁用内置辅助|true;c|toggle|AutoReload|空闲自动换弹|false;c|toggle|Tracer|射击轨迹|true;c|slider|TracerLife|轨迹时长|0.6|0.1,2,0.05;c|slider|TracerWidth|轨迹粗细|2|1,5,0.5;c|toggle|KillNotify|击杀提示|true;c|toggle|HitFx|命中反馈|true;v|toggle|ESP|透视总开关|true;v|toggle|ESP_Corner|角标|true;v|toggle|ESP_Name|名字|true;v|toggle|ESP_Dist|距离|true;
v|toggle|ESP_Health|血条|true;v|toggle|ESP_HealthText|血量数字|false;v|toggle|ESP_Team|队伍标记|true;v|toggle|ESP_Skeleton|骨骼|false;v|toggle|ESP_Weapon|手持武器|true;v|toggle|ESP_Armor|护甲|false;v|toggle|ESP_HeadDot|头部圆点|true;v|toggle|ESP_Line|人物射线|true;v|toggle|ESP_Vehicle|载具透视|false;v|toggle|ESP_VehHealth|载具血量|false;v|toggle|ESP_Radar|雷达|false;v|toggle|ESP_FOVCircle|FOV圈|false;v|toggle|ESP_Crosshair|准星|false;v|toggle|ESP_Highlight|目标高亮|true;v|slider|ESP_MaxDist|透视距离|800|100,3000,50;v|slider|ESP_TextSize|文字大小|13|8,24,1;h|toggle|HUD_FPS|显示帧率|true;h|toggle|HUD_Ping|显示延迟|false;h|toggle|HUD_Clock|显示时间|false;h|toggle|HUD_Money|显示金钱|false;
h|toggle|HUD_Ammo|显示弹药|false;h|toggle|HUD_SafeZone|显示安全区|false;h|toggle|HUD_Players|显示人数|false;h|toggle|HUD_Kills|显示击杀|true;h|toggle|HUD_Watermark|显示水印|true;ve|toggle|AutoRepair|自动修车|true;ve|toggle|RepairCheckMoney|修车查钱|true;ve|toggle|ClearFireAngle|清除射角限制|true;ve|toggle|VehDesync|载具乱闪(他人视角)|true;ve|slider|VehJitterRadius|乱闪半径|6|0,20,1;ve|slider|VehSpinPower|乱转角速度|25|0,100,1;ve|toggle|VehHalfGod|载具半无敌(他人视角侧翻旋转闪现)|false;ve|toggle|TrueGod|真无敌(载具/人物·稳定出伤)|false;ve|slider|VehHalfRadius|半无敌闪现半径|24|5,80,1;ve|slider|VehHalfRate|半无敌闪现频率|8|1,30,1;ve|slider|VehHalfSpin|半无敌旋转速度|720|90,2880,30;ve|toggle|BigLuck|大运模式(撞飞/持续拆车)|false;ve|slider|BigLuckRange|大运范围|800|50,2000,50;ve|slider|BigLuckRate|大运撞击频率|12|1,20,1;fx|toggle|Matrix|暴力矩阵化(世界矩阵)|false;fx|slider|MatrixDensity|矩阵描边数量|700|100,1200,50;fx|slider|MatrixSpeed|描边脉冲速度|1|0.2,3,0.1;fx|toggle|MatrixPerf|矩阵性能优化|false;fx|toggle|MatrixGrid|部件网格描边|true;fx|toggle|MatrixRain|建筑轮廓高亮|true;fx|cycle|MatrixTone|矩阵配色|pink|pink,rose,ice;fx|toggle|MatrixAccent|粉色霓虹结构件|true;fx|slider|MatrixLine|部件描边粗细|0.22|0.06,0.35,0.01;fx|slider|MatrixDist|矩阵渲染距离|600|150,1200,25;fx|toggle|MatrixNodes|网格交点光点|true;fx|toggle|MatrixScan|地面扫描脉冲|true;m|toggle|AntiAFK|防掉线|true;m|toggle|AutoSprint|自动疾跑|false;
m|toggle|LogFile|写日志文件|true;m|toggle|HalfGod|半无敌动画|false;s|toggle|SpeedHack|移速加速|false;s|slider|SpeedMult|速度倍率|1.15|1,3,0.05;s|toggle|PingComp|延迟补偿|true;s|slider|PingGain|延迟增益|1|0,2,0.05;s|toggle|SpeedAdapt|回拉自适应|true;s|slider|SpeedSmooth|速度平滑|0.12|0.02,0.5,0.02;s|toggle|SpeedLog|移速日志|true;s|toggle|JumpBoost|高跳|false;s|slider|JumpMul|跳跃倍率|1.2|1,2.5,0.05;x|action|WhitelistPanel|白名单管理|;x|action|BrutalMode|狂暴输出(满射速爆头)|;x|action|StableMode|稳伤模式(纯净自瞄)|;x|action|RageMode|一键狂暴|;x|action|LegitMode|一键稳打|;x|action|MaxViolence|最强暴力配置(一键)|;x|action|SaveConfig|保存配置|;x|action|LoadConfig|读取配置|;x|action|ResetConfig|重置默认|;x|action|ResetStats|清零统计|;x|action|ClearTrails|清除轨迹|;x|cycle|Theme|界面主题|cyan|cyan,purple,amber,rose;x|slider|UIScale|界面缩放|1|0.6,1.4,0.05;
x|slider|AnimSpeed|动画速度|1|0.4,2,0.1;x|cycle|UIKey|面板按键|RightShift|RightShift,RightControl,F2,F3,F9;c|toggle|MultiAim|多目标静默锁头(同时打多人)|false;c|slider|MultiAimRate|多目标单目标射速|12|2,30,1;c|slider|MultiAimMax|多目标数量|6|2,12,1;c|toggle|MultiAimDownedOnly|多目标只补倒地|false;c|toggle|MultiAimNoWall|多目标无视掩体|false;ve|toggle|BigLuckAll|大运·万车连撞|false;ve|toggle|BigLuckFlingAll|大运·全车甩飞|true;ve|slider|BigLuckFlingRate|全车甩飞频率|8|1,20,1;ve|toggle|BigLuckGhost|大运幽灵车绘制|true;ve|toggle|BigLuckChase|大运本地追击(可撞击)|true;ve|toggle|BigLuckPath|大运自动绕障寻路|true;ve|toggle|BigLuckPathVis|大运3D寻路射线可见|true;ve|slider|BigLuckSpeed|大运追击速度|180|60,400,10;ve|toggle|BigLuckSilentChase|大运·静默追击(本地视角正常)|false;ve|toggle|BigLuckImpactGhost|大运·撞击己车模型特效|true;ve|toggle|VehFlingAll|万车起飞(恶心)|false;ve|slider|VehFlingRate|万车起飞频率|6|1,20,1;ve|toggle|VehStackAll|万车叠罗汉|false;ve|toggle|VehFreezeAll|全体冻车|false;ve|toggle|VehMagnet|吸车到面前|false;ve|slider|VehTrollRange|恶心半径|320|50,1000,50;ve|toggle|VehShootAll|载具静默拆车(所有敌车)|true;ve|slider|VehShootRate|拆车单车轮射速|8|1,25,1;ve|slider|VehShootMax|拆车目标数|4|1,10,1;ve|toggle|VehShootNoWall|拆车无视掩体|false;c|toggle|RocketNuke|全图火箭地毯轰炸|false;c|slider|RocketNukeRate|火箭单目标射速|4|1,20,1;c|slider|RocketNukeMax|火箭目标数量|8|1,20,1;c|slider|RocketNukeRadius|火箭搜索半径|600|100,3000,50;c|toggle|RocketAutoEquip|自动切火箭筒|true;c|toggle|RocketForce|无火箭筒也强发火箭包|false;c|toggle|InfiniteAmmo|无限弹药属性|true;ve|toggle|HornSpam|连环喇叭骚扰|false;ve|slider|HornRate|喇叭频率|6|1,30,1;c|toggle|FistStorm|全图拳击幽灵(无需武器)|false;c|slider|FistStormRate|拳击单目标射速|4|1,20,1;c|slider|FistStormMax|拳击目标数|8|1,16,1;c|slider|FistStormRadius|拳击搜索半径|15|5,3000,5;c|toggle|FistStormGlobal|拳击允许全图远打|false;ve|toggle|CarJackAll|远程劫车(直接Enter)|false;ve|toggle|CarJackExit|劫车时自动下自己的车|true;ve|slider|CarJackRate|劫车频率|3|1,10,1;ve|slider|CarJackRange|劫车半径|500|50,2000,50;v|toggle|LaserFX|高级镭射特效|true;v|cycle|LaserMode|镭射模式|rainbow|rainbow,neon,lightning,dual,prism,classic;v|cycle|LaserTone|镭射颜色|auto|auto,cyan,pink,red,green,purple;v|toggle|LaserGlow|镭射外发光|true;v|toggle|LaserMuzzle|枪口镭射闪光|true;v|toggle|LaserImpact|命中镭射爆点|true;v|toggle|LaserPulse|镭射脉冲|true;v|toggle|KillBurst|击杀霓虹爆裂|true]=]
local function split(s,sep)
    local out={}
    local st=1
    while true do
        local i=string.find(s,sep,st,true)
        if not i then out[#out+1]=string.sub(s,st) break end
        out[#out+1]=string.sub(s,st,i-1)
        st=i+#sep
    end
    return out
end
local FEATS={}
local CFG={}
for line in string.gmatch(SPEC,"[^;]+") do
    line=string.gsub(line,"^%s+",""):gsub("%s+$","")
    local p=split(line,"|")
    if #p>=5 then
        local f={cat=p[1],kind=p[2],id=p[3],name=p[4],def=p[5],extra=p[6] or ""}
        FEATS[#FEATS+1]=f
        if f.kind=="toggle" then CFG[f.id]=(f.def=="true")
        elseif f.kind=="slider" then CFG[f.id]=tonumber(f.def) or 0
        elseif f.kind=="cycle" then CFG[f.id]=f.def end
    end
end
CFG.KeyToggle=Enum.KeyCode.RightControl
SA.FEATS=FEATS
SA.CFG=CFG

local function defaultOf(f)
    if f.kind=="toggle" then return f.def=="true"
    elseif f.kind=="slider" then return tonumber(f.def) or 0
    elseif f.kind=="cycle" then return f.def end
end
function SA.sanitizeConfig()
    for _,f in ipairs(FEATS) do
        if f.kind=="slider" then
            local p=split(f.extra,",")
            local mn=tonumber(p[1]); local mx=tonumber(p[2]); local st=tonumber(p[3]) or 1
            local v=tonumber(CFG[f.id])
            if v==nil then v=tonumber(f.def) or 0 end
            if mn and v<mn then v=mn end
            if mx and v>mx then v=mx end
            if mn and st and st>0 then
                v=math.floor((v-mn)/st+0.5)*st+mn
                if mx and v>mx then v=mx end
            end
            CFG[f.id]=v
        elseif f.kind=="cycle" then
            local opts=split(f.extra,",")
            local ok=false
            for _,o in ipairs(opts) do if tostring(CFG[f.id])==o then ok=true break end end
            if not ok then CFG[f.id]=f.def end
        elseif f.kind=="toggle" then
            CFG[f.id]=CFG[f.id] and true or false
        end
    end
    CFG.KeyToggle=Enum.KeyCode.RightControl
end
function SA.setDefaults()
    for _,f in ipairs(FEATS) do
        if f.kind~="action" then CFG[f.id]=defaultOf(f) end
    end
    if SA.sanitizeConfig then SA.sanitizeConfig() end
end

-- ===== config persistence =====
local CFG_FILES={"SA-Config.json","/sdcard/Delta/Workspace/SA-Config.json"}
local HS=SA.svc.HttpService
function SA.saveConfig(quiet)
    local data={}
    for _,f in ipairs(FEATS) do
        if f.kind~="action" then data[f.id]=CFG[f.id] end
    end
    local ok,enc=pcall(function() return HS:JSONEncode(data) end)
    if not ok then SA.notify("配置","编码失败") return false end
    local w=writefile or appendfile
    local saved=false
    if w then
        for _,p in ipairs(CFG_FILES) do
            if pcall(w,p,enc) then saved=true break end
        end
    end
    if not quiet then SA.notify("配置",saved and "已保存" or "保存失败") end
    return saved
end
function SA.loadConfig()
    local src=nil
    for _,p in ipairs(CFG_FILES) do
        local ok,s=pcall(readfile,p)
        if ok and type(s)=="string" and #s>0 then src=s break end
    end
    if not src then SA.notify("配置","无存档") return false end
    local ok,d=pcall(function() return HS:JSONDecode(src) end)
    if not ok or type(d)~="table" then SA.notify("配置","存档损坏") return false end
    for _,f in ipairs(FEATS) do
        if f.kind~="action" and d[f.id]~=nil then
            if f.kind=="toggle" then CFG[f.id]=d[f.id] and true or false
            elseif f.kind=="slider" then CFG[f.id]=tonumber(d[f.id]) or CFG[f.id]
            elseif f.kind=="cycle" then CFG[f.id]=tostring(d[f.id]) end
        end
    end
    if SA.sanitizeConfig then SA.sanitizeConfig() end
    SA.emit("configChanged")
    if SA.UI then pcall(SA.UI.refresh) end
    SA.notify("配置","已读取")
    return true
end

-- ===== whitelist =====
local WL_FILES={"SA-Whitelist.json","/sdcard/Delta/Workspace/SA-Whitelist.json"}
local wlNames={}
local wlIds={}
local function wlLower(x) return string.lower(string.gsub(tostring(x or ""),"^%s+",""):gsub("%s+$","")) end
local function wlLookupPlayer(x)
    if typeof(x)=="Instance" and x:IsA("Player") then return x end
    for _,pl in ipairs(SA.Players:GetPlayers()) do
        if pl.Name==tostring(x) or tostring(pl.UserId)==tostring(x) then return pl end
    end
    return nil
end
local function wlSave()
    local names,ids={},{}
    for _,v in pairs(wlNames) do names[#names+1]=v end
    table.sort(names)
    for _,v in pairs(wlIds) do ids[#ids+1]=v end
    table.sort(ids)
    local ok,enc=pcall(function() return HS:JSONEncode({names=names,ids=ids}) end)
    if not ok then return end
    local w=writefile or appendfile
    if w then for _,f in ipairs(WL_FILES) do if pcall(w,f,enc) then break end end end
end
local function wlAddInternal(x)
    if not x or tostring(x)=="" then return false end
    local pl=wlLookupPlayer(x)
    local display=pl and pl.Name or tostring(x)
    local key=wlLower(display)
    if key=="" then return false end
    wlNames[key]=display
    if pl then wlIds[tostring(pl.UserId)]=display
    elseif string.match(display,"^%d+$") then wlIds[display]=display end
    return true
end
local function wlLoad()
    for _,f in ipairs(WL_FILES) do
        local ok,s=pcall(readfile,f)
        if ok and type(s)=="string" and #s>0 then
            local okd,d=pcall(function() return HS:JSONDecode(s) end)
            if okd and type(d)=="table" then
                if type(d.names)=="table" then for _,n in ipairs(d.names) do wlAddInternal(n) end end
                if type(d.ids)=="table" then for _,n in ipairs(d.ids) do local pl=wlLookupPlayer(n); wlIds[tostring(n)]=pl and pl.Name or tostring(n) end end
                break
            end
        end
    end
end
wlLoad()
SA.isWhitelisted=function(pl)
    if not pl then return false end
    if wlNames[wlLower(pl.Name)] then return true end
    local id=tostring(pl.UserId or "")
    return id~="" and wlIds[id]~=nil
end
SA.addWhitelist=function(x) local ok=wlAddInternal(x); if ok then wlSave() end; return ok end
SA.removeWhitelist=function(x)
    local pl=wlLookupPlayer(x)
    local display=pl and pl.Name or tostring(x or "")
    local key=wlLower(display)
    wlNames[key]=nil
    if pl then wlIds[tostring(pl.UserId)]=nil end
    for id,name in pairs(wlIds) do if wlLower(name)==key or tostring(id)==tostring(x) then wlIds[id]=nil end end
    wlSave(); return true
end
SA.getWhitelist=function()
    local out={}
    for _,name in pairs(wlNames) do out[#out+1]=name end
    table.sort(out); return out
end

-- ===== sound cues / notify =====
local cueSound=nil
function SA.playCue(pitch,vol)
    local ss=SA.svc.SoundService
    if not ss then return end
    if not (cueSound and cueSound.Parent) then
        local srcId="rbxassetid://2743868563"
        local pre=ss:FindFirstChild("GunAudioPreload")
        if pre then
            for _,c in ipairs(pre:GetChildren()) do
                if c:IsA("Sound") and c.SoundId~="" then srcId=c.SoundId break end
            end
        end
        local s=Instance.new("Sound")
        s.SoundId=srcId; s.Parent=ss; cueSound=s
    end
    pcall(function()
        cueSound.PlaybackSpeed=pitch or 1
        cueSound.Volume=vol or 0.5
        cueSound.TimePosition=0
        cueSound:Play()
    end)
end
function SA.notify(title,text)
    if SA.UI and SA.UI.toast then pcall(SA.UI.toast,title,text) end
    log(tostring(title)..": "..tostring(text))
end

-- ===== shared cleanup =====
function SA.addCleanup(fn)
    if type(fn)=="function" then SA.cleanups[#SA.cleanups+1]=fn end
end
function SA.cleanup()
    if SA.dead then return end
    SA.dead=true
    for i=#SA.cleanups,1,-1 do pcall(SA.cleanups[i]) end
    if SA.UI and SA.UI.destroy then pcall(SA.UI.destroy) end
    if SA.ESP and SA.ESP.destroy then pcall(SA.ESP.destroy) end
    SA.cleanups={}
    SA.trails={}
    if G.SA==SA then G.SA=nil end
end

-- module/remote loading stays in the runtime for all feature modules
local RS=SA.RS
local remotes={}
local function req(name,parent)
    local ok,v=pcall(function() return (parent or RS):WaitForChild(name,10) end)
    if ok and v then return require(v) end
    return nil
end
remotes.Controls=req("Controls")
remotes.NetLag=req("NetLag")
remotes.CrewShared=req("CrewShared")
remotes.SafeZone=req("SafeZone")
remotes.SpawnShield=req("SpawnShield")
local okW,weapons=pcall(function() return RS:WaitForChild("Weapons",10) end)
if okW and weapons then
    remotes.ClientState=req("ClientState",weapons)
    remotes.RepairPrices=req("RepairPrices",weapons)
    remotes.WeaponData=req("WeaponData",weapons)
end
local okVS,vs=pcall(function() return RS:WaitForChild("VehicleSystem",10) end)
if okVS and vs then
    remotes.VehicleAction=vs:FindFirstChild("VehicleAction")
    local okS,s=pcall(function() return vs:WaitForChild("SyncState",5) end)
    if okS then remotes.SyncState=s end
end
local okR,R=pcall(function() return RS:WaitForChild("Remotes",20) end)
if okR and R then
    remotes.Fire=R:WaitForChild("Fire",10)
    remotes.AimState=R:WaitForChild("AimState",10)
    remotes.AimFlag=R:WaitForChild("AimFlag",10)
    remotes.AntiCheatNotice=R:FindFirstChild("AntiCheatNotice")
    remotes.ServerMove=R:FindFirstChild("ServerMove")
    remotes.Hit=R:FindFirstChild("Hit")
    remotes.Fists=R:FindFirstChild("Fists")
    remotes.CarHit=R:FindFirstChild("CarHit")
end
SA.remotes=remotes
SA.Controls=remotes.Controls
SA.NetLag=remotes.NetLag
SA.ClientState=remotes.ClientState
SA.CrewShared=remotes.CrewShared
SA.RepairPrices=remotes.RepairPrices
SA.WeaponData=remotes.WeaponData
SA.SafeZone=remotes.SafeZone
SA.SpawnShield=remotes.SpawnShield
SA.VehicleAction=remotes.VehicleAction
SA.SyncState=remotes.SyncState
SA.Fire=remotes.Fire
SA.AimState=remotes.AimState
SA.AimFlag=remotes.AimFlag
SA.AntiCheatNotice=remotes.AntiCheatNotice
SA.ServerMove=remotes.ServerMove
SA.Hit=remotes.Hit
SA.Fists=remotes.Fists
SA.CarHit=remotes.CarHit
log("SA7 runtime modules Fire="..tostring(SA.Fire~=nil).." NetLag="..tostring(SA.NetLag~=nil).." Controls="..tostring(SA.Controls~=nil).." ClientState="..tostring(SA.ClientState~=nil))

-- server hit confirmation
if SA.Hit and SA.Hit.OnClientEvent then
    local conn=SA.Hit.OnClientEvent:Connect(function(data)
        if type(data)~="table" then return end
        local dmg=tonumber(data.Damage) or 0
        if dmg<=0 then return end
        SA.state.srvHits=(SA.state.srvHits or 0)+1
        SA.state.srvDmg=(SA.state.srvDmg or 0)+dmg
        local tgt=data.Target
        local tname=(typeof(tgt)=="Instance" and tgt.Name) or tostring(tgt)
        local isVeh=false
        if typeof(tgt)=="Instance" then
            local cur=tgt
            for _=1,5 do
                if cur and cur:IsA("Model") and SA.CS:HasTag(cur,"Vehicle") then isVeh=true; break end
                cur=cur and cur.Parent
            end
        end
        if isVeh then
            SA.state.srvVehHits=(SA.state.srvVehHits or 0)+1
            SA.state.srvVehDmg=(SA.state.srvVehDmg or 0)+dmg
            if SA.state.srvVehHits<=5 or SA.state.srvVehHits%20==0 then
                log("srvVehHit#"..SA.state.srvVehHits.." dmg="..tostring(dmg).." tgt="..tname.." totalVeh="..tostring(SA.state.srvVehDmg))
            end
        end
        if SA.state.srvHits<=5 or SA.state.srvHits%20==0 then
            log("srvHit#"..SA.state.srvHits.." dmg="..tostring(dmg).." head="..tostring(data.Headshot==true).." tgt="..tname.." total="..tostring(SA.state.srvDmg))
        end
    end)
    SA.addCleanup(function() pcall(function() conn:Disconnect() end) end)
end

log("runtime ready features="..#FEATS)

end
__SA_OPEN_0_00_runtime()

local function __SA_OPEN_1_10_target()
-- SA7 Target: cached entity/visibility/targeting service shared by combat, ESP and BigLuck
local SA=((getgenv and getgenv()) or _G).SA
if not SA then return end
local CFG=SA.CFG
local state=SA.state
local Players,Workspace,CS=SA.Players,SA.Workspace,SA.CS
local LP=SA.LP
local ClientState=SA.ClientState
local SafeZone=SA.SafeZone
local CrewShared=SA.CrewShared
local SpawnShield=SA.SpawnShield
local WeaponData=SA.WeaponData

local BOX_NAMES={Head=true,UpperTorso=true,LowerTorso=true,LeftUpperLeg=true,LeftLowerLeg=true,LeftFoot=true,RightUpperLeg=true,RightLowerLeg=true,RightFoot=true,LeftUpperArm=true,LeftLowerArm=true,LeftHand=true,RightUpperArm=true,RightLowerArm=true,RightHand=true}
SA.BOX_NAMES=BOX_NAMES

local function getPart(char,name)
    local p=char and char:FindFirstChild(name)
    if p and p:IsA("BasePart") then return p end
    return nil
end
local function hitboxPart(char,name)
    local f=Workspace:FindFirstChild("ClientHitboxes")
    if not f then return nil end
    local d=f:FindFirstChild(char.Name)
    if not d then return nil end
    local p=d:FindFirstChild(name)
    if p and p:IsA("BasePart") then return p end
    return nil
end
SA.getPart=getPart
SA.hitboxPart=hitboxPart

local function isAlly(pl)
    if pl and CFG.Whitelist and SA.isWhitelisted(pl) then return true end
    if not CFG.TeamCheck then return false end
    if CrewShared and CrewShared.Same then
        local ok,same=pcall(CrewShared.Same,pl,LP)
        if ok and same then return true end
    end
    local a=pl:GetAttribute("RankedTeam")
    if a~=nil and a==LP:GetAttribute("RankedTeam") then return true end
    return false
end
SA.isAlly=isAlly

-- ===== anti car-god / shield / downed grace =====
local carGodLog=setmetatable({},{__mode="k"})
local carGodRecent=setmetatable({},{__mode="k"})
local function detectCarGod(pl,char,hum)
    if not CFG.AntiCarGod or not char or not hum then return false end
    local seat=hum.SeatPart
    if not seat then return false end
    local gs=char:GetAttribute("GunStance")
    if gs==1 or gs==4 or char:GetAttribute("Scoped")==true then return true end
    return false
end
local function isCarGod(pl)
    if not CFG.AntiCarGod or not pl then return false end
    local char=pl.Character
    local hum=char and char:FindFirstChildOfClass("Humanoid")
    return detectCarGod(pl,char,hum)
end
SA.isCarGod=isCarGod

local function isShielded(char,pl)
    if not char then return false end
    pl=pl or Players:GetPlayerFromCharacter(char)
    local now=nil
    pcall(function() now=Workspace:GetServerTimeNow() end)
    local function active(v)
        if v==true then return true end
        return type(v)=="number" and now~=nil and now<v
    end
    if active(char:GetAttribute("SpawnShield")) then return true end
    if pl and active(pl:GetAttribute("SpawnShield")) then return true end
    if SpawnShield and type(SpawnShield.Active)=="function" then
        local ok,act=pcall(SpawnShield.Active,char)
        if ok and act then return true end
        if pl then
            local ok2,act2=pcall(SpawnShield.Active,pl)
            if ok2 and act2 then return true end
        end
    end
    if char:GetAttribute("InSafeZone")==true then return true end
    if char:GetAttribute("InFarmZone")==true and char:GetAttribute("PvPSafe")==true then return true end
    if SafeZone and type(SafeZone.IsIn)=="function" then
        local ok,inZone=pcall(SafeZone.IsIn,char)
        if ok and inZone then return true end
    end
    return false
end
SA.isShielded=isShielded

local downedSeen=setmetatable({},{__mode="k"})
local function downedGraceRemaining(char)
    if not char then return 0 end
    if char:GetAttribute("Downed")~=true then downedSeen[char]=nil; return 0 end
    local grace=tonumber(char:GetAttribute("DownedGrace")) or 0.7
    local at=char:GetAttribute("DownedAt")
    local now=nil
    pcall(function() now=Workspace:GetServerTimeNow() end)
    if type(at)=="number" and type(now)=="number" then
        local rem=(at+grace)-now
        return rem>0 and rem or 0
    end
    local t=downedSeen[char]
    if not t then t=os.clock(); downedSeen[char]=t end
    local rem=(t+grace)-os.clock()
    return rem>0 and rem or 0
end
SA.downedGraceRemaining=downedGraceRemaining

local function vehicleAimPoint(pl)
    local char=pl and pl.Character
    local hum=char and char:FindFirstChildOfClass("Humanoid")
    local seat=hum and hum.SeatPart
    if not seat then return nil end
    local model=seat:FindFirstAncestorWhichIsA("Model")
    if not model then return nil end
    local ok,piv=pcall(function() return model:GetPivot().Position end)
    if ok and piv then return piv+Vector3.new(0,0.8,0) end
    return nil
end
SA.vehicleAimPoint=vehicleAimPoint

local function weaponIsRocket()
    local ch=LP.Character
    local tool=ch and ch:FindFirstChildOfClass("Tool")
    if not tool then return false end
    local wn=tool:GetAttribute("Weapon")
    local wd=wn and WeaponData and WeaponData[wn]
    return wd and wd.Fire and wd.Fire.Mode=="Rocket" or false
end
SA.weaponIsRocket=weaponIsRocket

local function currentWeaponRange()
    local ch=LP.Character
    local tool=ch and ch:FindFirstChildOfClass("Tool")
    if not tool then return nil end
    local wn=tool:GetAttribute("Weapon")
    local wd=wn and WeaponData and WeaponData[wn]
    local r=wd and wd.Damage and wd.Damage.Range
    if type(r)=="number" and r>0 then return r end
    return nil
end
SA.currentWeaponRange=currentWeaponRange

-- ===== visibility =====
local rayParams=RaycastParams.new()
rayParams.FilterType=Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater=true
local function buildFilter(ignore)
    local f={}
    local function add(x) if x then f[#f+1]=x end end
    add(LP.Character)
    add(Workspace:FindFirstChild("FX"))
    add(Workspace:FindFirstChild("ClientHitboxes"))
    add(Workspace:FindFirstChild("SA_Tracers"))
    if ClientState and ClientState.Vehicle then add(ClientState.Vehicle.Model) end
    add(ignore)
    return f
end
local function visible(from,to,ignore)
    rayParams.FilterDescendantsInstances=buildFilter(ignore)
    local d=to-from
    local dist=d.Magnitude
    if dist<1 then return true end
    local dir=d/dist
    local travelled=0
    while travelled<dist do
        local step=math.min(512,dist-travelled)
        local hit=Workspace:Raycast(from+dir*travelled,dir*step,rayParams)
        if hit then return false end
        travelled=travelled+step
    end
    return true
end
SA.isVisible=visible

local function partSurfacePoint(origin,dir,part,maxDist)
    if not part then return nil end
    local cf=part.CFrame
    local lo=cf:PointToObjectSpace(origin)
    local ld=cf:VectorToObjectSpace(dir)
    local hs=part.Size*0.5
    local tmin,tmax=-math.huge,math.huge
    local function ax(o,d,h)
        if math.abs(d)<1e-6 then return (o>=-h and o<=h) end
        local t1=(-h-o)/d
        local t2=(h-o)/d
        if t1>t2 then t1,t2=t2,t1 end
        if t1>tmin then tmin=t1 end
        if t2<tmax then tmax=t2 end
        return tmin<=tmax
    end
    if not ax(lo.X,ld.X,hs.X) then return nil end
    if not ax(lo.Y,ld.Y,hs.Y) then return nil end
    if not ax(lo.Z,ld.Z,hs.Z) then return nil end
    if tmax<0 then return nil end
    local t=math.max(tmin,0)
    if t>(maxDist or 1e9) then return nil end
    return origin+dir*t
end
SA.partSurfacePoint=partSurfacePoint

local function surfaceHitPos(origin,dir,targetChar,maxDist)
    local fs=Workspace:FindFirstChild("ClientHitboxes")
    local folder=fs and targetChar and fs:FindFirstChild(targetChar.Name)
    if not folder then return nil,nil end
    local maxD=math.max(1,maxDist or 100)
    local bestT,bestPart=nil,nil
    for _,part in ipairs(folder:GetChildren()) do
        if part:IsA("BasePart") then
            local sp=partSurfacePoint(origin,dir,part,maxD)
            if sp then
                local t=(sp-origin).Magnitude
                if not bestT or t<bestT then bestT=t; bestPart=part end
            end
        end
    end
    if bestPart then return origin+dir*bestT,bestPart end
    return nil,nil
end
SA.surfaceHitPos=surfaceHitPos

-- ===== aim point resolution =====
local AIM_ORDER={"Head","UpperTorso","LowerTorso","LeftUpperArm","RightUpperArm","LeftUpperLeg","RightUpperLeg","LeftLowerArm","RightLowerArm","LeftLowerLeg","RightLowerLeg","LeftHand","RightHand","LeftFoot","RightFoot"}
local function resolveAim(char,origin,origin2)
    local downedFallback=char:GetAttribute("Downed")==true and CFG.FinishDowned and CFG.FinishBody
    if CFG.OnlyHead and (not CFG.HeadFallback) and not downedFallback then
        local head=getPart(char,"Head") or hitboxPart(char,"Head")
        if head then
            if not CFG.WallCheck then return head,head.Position end
            if visible(origin,head.Position,char) then return head,head.Position end
            if origin2 and visible(origin2,head.Position,char) then return head,head.Position end
        end
        return nil,nil
    end
    local seenParts={}
    local order={}
    local function addOrder(n)
        if n and not seenParts[n] then seenParts[n]=true; order[#order+1]=n end
    end
    if CFG.OnlyHead then addOrder("Head") end
    addOrder(CFG.Part)
    for i=1,#AIM_ORDER do addOrder(AIM_ORDER[i]) end
    for i=1,#order do
        local name=order[i]
        local p=getPart(char,name) or hitboxPart(char,name)
        if p then
            if not CFG.WallCheck then return p,p.Position end
            if visible(origin,p.Position,char) then return p,p.Position end
            if origin2 and visible(origin2,p.Position,char) then return p,p.Position end
        end
    end
    local ok,pivot=pcall(function() return char:GetPivot() end)
    if ok and pivot then
        local pos=pivot.Position+Vector3.new(0,1.5,0)
        if (not CFG.WallCheck) or visible(origin,pos,char) or (origin2 and visible(origin2,pos,char)) then return nil,pos end
    end
    return nil,nil
end
SA.resolveAim=resolveAim

local function cheapPos(char)
    local p=getPart(char,CFG.Part) or hitboxPart(char,CFG.Part)
    if p then return p,p.Position end
    p=getPart(char,"UpperTorso") or hitboxPart(char,"UpperTorso")
    if p then return p,p.Position end
    p=getPart(char,"HumanoidRootPart") or hitboxPart(char,"HumanoidRootPart")
    if p then return p,p.Position end
    local ok,pivot=pcall(function() return char:GetPivot() end)
    if ok and pivot then return nil,pivot.Position+Vector3.new(0,1.5,0) end
    return nil,nil
end

local pingCache,pingAt=60,0
local function readPingMs()
    local now=os.clock()
    if now-pingAt>0.25 then
        pingAt=now
        local ms=nil
        pcall(function()
            local Stats=game:GetService("Stats")
            ms=Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
        end)
        if type(ms)~="number" then pcall(function() ms=LP:GetNetworkPing()*1000 end) end
        if type(ms)=="number" and ms>0 then pingCache=ms end
    end
    return pingCache
end
local function predict(origin,part,pos)
    if not part then return pos end
    local v=part.AssemblyLinearVelocity
    if v.Magnitude<0.5 then return pos end
    local t=0
    if CFG.Prediction then t=t+(pos-origin).Magnitude/math.max(1,tonumber(CFG.BulletSpeed) or 1500) end
    if CFG.LatencyLead then t=t+(readPingMs()/1000)*(tonumber(CFG.LeadFactor) or 0.7) end
    if t<=0 then return pos end
    local aim=pos+v*t
    local d=aim-pos
    if d.Magnitude>8 then aim=pos+d.Unit*8 end
    return aim
end
SA.predict=predict

-- ===== target cache + scoring (shared) =====
local cache={time=0,pl=nil,part=nil,pos=nil,origin=nil}
local lockPl=nil
local seen={}
local function pickTarget(origin)
    local now=os.clock()
    if cache.origin and (now-cache.time)<0.02 and (cache.origin-origin).Magnitude<0.75 then
        return cache.pl,cache.part,cache.pos
    end
    local rangeLimit=CFG.RangeCheck and currentWeaponRange() or nil
    local rangeSq=(rangeLimit and rangeLimit*rangeLimit) or math.huge
    local maxD=tonumber(CFG.MaxDist) or 0
    local maxSq=(maxD>0 and maxD*maxD) or math.huge
    local cam=Workspace.CurrentCamera
    local camPos=cam and cam.CFrame.Position
    local camLook=cam and cam.CFrame.LookVector
    local fov=tonumber(CFG.FOV) or 360
    local cosHalf=math.cos(math.rad(fov*0.5))
    local cands={}
    local players=Players:GetPlayers()
    for i=1,#players do
        local pl=players[i]
        if pl~=LP and not isAlly(pl) then
            local char=pl.Character
            if char and char.Parent then
                local hum=char:FindFirstChildOfClass("Humanoid")
                local hrp=char:FindFirstChild("HumanoidRootPart")
                if hrp then seen[pl]={pos=hrp.Position,vel=hrp.AssemblyLinearVelocity,t=now,char=char} end
                local ok=true
                if hum and hum.Health<=0 then ok=false end
                if ok and CFG.IgnoreShield and isShielded(char,pl) then ok=false end
                if ok and char:GetAttribute("Downed") and CFG.IgnoreDowned and not CFG.FinishDowned then ok=false end
                if ok and CFG.IgnoreVehicle and hum and hum.SeatPart then ok=false end
                if ok and CFG.IgnoreSafeZone and SafeZone and SafeZone.IsIn then
                    local okz,inz=pcall(SafeZone.IsIn,char)
                    if okz and inz then ok=false end
                end
                if ok then
                    local p,pos=cheapPos(char)
                    if pos then
                        local dx,dy,dz=pos.X-origin.X,pos.Y-origin.Y,pos.Z-origin.Z
                        local sq=dx*dx+dy*dy+dz*dz
                        if sq<=rangeSq and sq<=maxSq then
                            if fov<360 and camPos and camLook then
                                local vx,vy,vz=pos.X-camPos.X,pos.Y-camPos.Y,pos.Z-camPos.Z
                                local vl=math.sqrt(vx*vx+vy*vy+vz*vz)
                                if vl>1e-3 then
                                    local dot=(vx*camLook.X+vy*camLook.Y+vz*camLook.Z)/vl
                                    if dot<cosHalf then ok=false end
                                end
                            end
                            if ok then
                                local hp=(hum and hum.Health) or 1e9
                                local cg=detectCarGod(pl,char,hum)
                                if cg then
                                    local last=carGodLog[pl]
                                    if not last or (now-last)>5 then carGodLog[pl]=now; SA.log("carGod detected: "..tostring(pl.Name).." (seat+aim)") end
                                    carGodRecent[pl]=now
                                end
                                local recent=carGodRecent[pl] and (now-carGodRecent[pl])<1.0 or false
                                cands[#cands+1]={pl=pl,char=char,hum=hum,part=p,pos=pos,sq=sq,hp=hp,cg=cg,recent=recent}
                            end
                        end
                    end
                end
            end
        end
    end
    if #cands>1 then
        local mode=CFG.TargetMode
        local function smart(c)
            local d=math.sqrt(c.sq)
            local hp=c.hp or 100
            local s=d+math.min(hp,300)*0.08
            if hp<=35 then s=s-12 end
            if c.cg then s=s+500 end
            return s
        end
        table.sort(cands,function(a,b)
            if mode=="lowest" then
                if a.hp==b.hp then return a.sq<b.sq end
                return a.hp<b.hp
            elseif mode=="far" then return a.sq>b.sq
            elseif mode=="smart" then return smart(a)<smart(b)
            else return a.sq<b.sq end
        end)
    end
    local best,bestPart,bestPos=nil,nil,nil
    local skipCG=CFG.IgnoreCarGodTarget and (not CFG.TrueGod) and true or false
    if CFG.StickTarget and lockPl then
        for i=1,#cands do
            if cands[i].pl==lockPl then
                local c=cands[i]
                if not (skipCG and c.cg) then
                    if not CFG.WallCheck then
                        best,bestPart,bestPos=c.pl,c.part,c.pos
                    else
                        local p,pos=resolveAim(c.char,origin,camPos)
                        if pos then best,bestPart,bestPos=c.pl,p or c.part,pos end
                    end
                end
                break
            end
        end
    end
    local function pickPass(skip)
        for i=1,#cands do
            local c=cands[i]
            if not (skip and c.cg) then
                if not CFG.WallCheck then return c.pl,c.part,c.pos end
                local p,pos=resolveAim(c.char,origin,camPos)
                if pos then return c.pl,p or c.part,pos end
            end
        end
        return nil,nil,nil
    end
    if not best then
        if skipCG then best,bestPart,bestPos=pickPass(true) end
        if not best then best,bestPart,bestPos=pickPass(false) end
    end
    if not best and CFG.PreFire then
        local pRange=tonumber(CFG.PreFireRange) or 90
        local pRangeSq=pRange*pRange
        local pWin=tonumber(CFG.PreFireWindow) or 1.2
        local pfD,pfPl,pfPart,pfPos=math.huge,nil,nil,nil
        for pl,info in pairs(seen) do
            if pl~=LP and not isAlly(pl) and (now-info.t)<=pWin then
                local char=pl.Character
                if char and char.Parent then
                    local hum=char:FindFirstChildOfClass("Humanoid")
                    if (not hum) or hum.Health>0 then
                        local skip=false
                        if CFG.IgnoreShield and isShielded(char,pl) then skip=true end
                        if skipCG and detectCarGod(pl,char,hum) then skip=true end
                        local dx,dy,dz=info.pos.X-origin.X,info.pos.Y-origin.Y,info.pos.Z-origin.Z
                        local sq=dx*dx+dy*dy+dz*dz
                        if (not skip) and sq<=pRangeSq and sq<=rangeSq and sq<=maxSq then
                            local part
                            local downedFallback=char:GetAttribute("Downed")==true and CFG.FinishDowned and CFG.FinishBody
                            if CFG.OnlyHead and (not CFG.HeadFallback) and not downedFallback then
                                part=getPart(char,"Head") or hitboxPart(char,"Head")
                            else
                                part=getPart(char,"UpperTorso") or hitboxPart(char,"UpperTorso") or getPart(char,"Head") or getPart(char,"HumanoidRootPart")
                            end
                            if part then
                                local v=info.vel or Vector3.new(0,0,0)
                                local pred=part.Position
                                if v.Magnitude>1 then pred=pred+Vector3.new(v.X,0,v.Z)*0.1 end
                                if sq<pfD then pfD,pfPl,pfPart,pfPos=sq,pl,part,pred end
                            end
                        end
                    end
                end
            end
        end
        if pfPl then
            best,bestPart,bestPos=pfPl,pfPart,pfPos
            state.prefire=(state.prefire or 0)+1
            if state.prefire<=3 or state.prefire%50==0 then SA.log("prefire#"..state.prefire.." -> "..tostring(pfPl.Name)) end
        end
    end
    lockPl=best
    state.target=best
    cache.time,cache.pl,cache.part,cache.pos,cache.origin=now,best,bestPart,bestPos,origin
    return best,bestPart,bestPos
end
SA.pickTarget=pickTarget
SA.target={pick=pickTarget,current=function() return state.target end}

local function targetAimPoint()
    local tp=state.target
    if not tp then return nil,nil end
    local ch=tp.Character
    if not ch then return nil,nil end
    local p=getPart(ch,"Head") or getPart(ch,"UpperTorso") or getPart(ch,"HumanoidRootPart")
    return p and p.Position,ch
end
SA.targetAimPoint=targetAimPoint

-- ===== vehicle helpers (used by BigLuck, vehicle visuals and targeting) =====
local function vehicleRoot(model)
    local r=model:FindFirstChild("VehicleRoot") or model:FindFirstChild("Root") or model.PrimaryPart
    if r and r:IsA("BasePart") then return r end
    for _,d in ipairs(model:GetDescendants()) do
        if d:IsA("BasePart") and (d.Name=="VehicleRoot" or d.Name=="VehicleHitbox") then return d end
    end
    return nil
end
local function vehicleAimPart(model)
    local p=model:FindFirstChild("VehicleHitbox")
    if p and p:IsA("BasePart") then return p end
    return vehicleRoot(model)
end
local function vehicleOccupants(model)
    local out={}
    for _,d in ipairs(model:GetDescendants()) do
        if (d:IsA("VehicleSeat") or d:IsA("Seat")) and d.Occupant then
            local pl=Players:GetPlayerFromCharacter(d.Occupant.Parent)
            if pl and pl~=LP then out[#out+1]=pl end
        end
    end
    return out
end
local function vehicleIsFriendly(model)
    if ClientState and ClientState.Vehicle and ClientState.Vehicle.Model==model then return true end
    local ownerId=model:GetAttribute("OwnerId")
    if ownerId~=nil then
        if tonumber(ownerId)==LP.UserId then return true end
        local owner=Players:GetPlayerByUserId(tonumber(ownerId) or 0)
        if owner and isAlly(owner) then return true end
    end
    for _,d in ipairs(model:GetDescendants()) do
        if (d:IsA("VehicleSeat") or d:IsA("Seat")) and d.Occupant then
            local pl=Players:GetPlayerFromCharacter(d.Occupant.Parent)
            if pl and (pl==LP or isAlly(pl)) then return true end
        end
    end
    return false
end
local function vehicleList(origin,rangeOverride,requireVisible)
    local out={}
    local maxR=tonumber(rangeOverride) or tonumber(CFG.BigLuckRange) or 400
    for _,m in ipairs(CS:GetTagged("Vehicle")) do
        if m:IsA("Model") and m.Parent and not vehicleIsFriendly(m) then
            local occ=vehicleOccupants(m)
            local dead=m:GetAttribute("Destroyed")==true
            local hp=tonumber(m:GetAttribute("Health"))
            if #occ>0 and (not dead) and (hp==nil or hp>0) then
                local hit=vehicleAimPart(m)
                local root=vehicleRoot(m)
                if hit and root then
                    local pos=hit.Position
                    local d=(pos-origin).Magnitude
                    if d<=maxR and ((not requireVisible) or (not CFG.WallCheck) or visible(origin,pos,m)) then
                        out[#out+1]={model=m,root=root,hit=hit,d=d,occupants=occ}
                    end
                end
            end
        end
    end
    table.sort(out,function(a,b) return a.d<b.d end)
    return out
end
SA.vehicleRoot=vehicleRoot
SA.vehicleAimPart=vehicleAimPart
SA.vehicleOccupants=vehicleOccupants
SA.vehicleIsFriendly=vehicleIsFriendly
SA.vehicleList=vehicleList

SA.log("target ready features="..#SA.FEATS)

end
__SA_OPEN_1_10_target()

local function __SA_OPEN_2_20_net()
-- SA7 Net: one NetLag.Out pipeline; Fire rewrite, aim spoof, packet builders
local SA=((getgenv and getgenv()) or _G).SA
if not SA then return end
local CFG=SA.CFG
local state=SA.state
local LP=SA.LP
local Workspace=SA.Workspace
local UIS=SA.svc.UIS
local NetLag=SA.NetLag
local Fire,AimState,AimFlag=SA.Fire,SA.AimState,SA.AimFlag
local ClientState=SA.ClientState
local WeaponData=SA.WeaponData
local BOX_NAMES=SA.BOX_NAMES

local net={handlers={},lastAimPitch=nil,lastAimAt=0}
SA.net=net
function net.setAimPitch(pitch)
    if type(pitch)=="number" then
        net.lastAimPitch=math.floor(pitch+0.5)
        net.lastAimAt=os.clock()
    end
end
function net.setAimFromDir(dir)
    if typeof(dir)~="Vector3" or dir.Magnitude<0.01 then return end
    local y=math.clamp(dir.Unit.Y,-1,1)
    net.setAimPitch(math.deg(math.asin(y)))
end

-- ordered handlers: high priority first; handler(a,ctx) may mutate a, set ctx.drop
function net.addHandler(id,prio,fn)
    net.handlers[#net.handlers+1]={id=id,prio=prio,fn=fn}
    table.sort(net.handlers,function(x,y) return x.prio>y.prio end)
end

local function currentBaseRPM()
    local ch=LP.Character
    local tool=ch and ch:FindFirstChildOfClass("Tool")
    if not tool then return nil end
    local wn=tool:GetAttribute("Weapon")
    local wd=wn and WeaponData and WeaponData[wn]
    local f=wd and wd.Fire
    if not f then return nil end
    local r=f.__origRPM or f.RPM
    if type(r)=="number" and r>0 then return r end
    return nil
end

local function traceImpact(origin,dir,range)
    local p=RaycastParams.new()
    p.FilterType=Enum.RaycastFilterType.Exclude
    p.FilterDescendantsInstances={LP.Character,Workspace:FindFirstChild("FX"),Workspace:FindFirstChild("ClientHitboxes"),Workspace:FindFirstChild("SA_Tracers"),ClientState and ClientState.Vehicle and ClientState.Vehicle.Model}
    p.IgnoreWater=true
    local hit=Workspace:Raycast(origin,dir*range,p)
    return hit and hit.Position or nil
end

local function jitterOrigin(origin,aim,targetChar)
    if not CFG.OriginJitter then return origin end
    local r=tonumber(CFG.OriginJitterRadius) or 0
    if r<=0 then return origin end
    for _=1,3 do
        local v=Vector3.new(math.random()*2-1,math.random()*2-1,math.random()*2-1)
        if v.Magnitude>0.001 then
            v=v.Unit*(r*math.sqrt(math.random()))
            local cand=origin+v
            if (not CFG.WallCheck) or SA.isVisible(cand,aim,targetChar) then return cand end
        end
    end
    return origin
end

local function forceShift()
    if not (CFG.ForceLegal or CFG.TrueGod) then return Vector3.zero end
    if SA.motion and type(SA.motion.getShift)=="function" then
        local ok,s=pcall(SA.motion.getShift)
        if ok and typeof(s)=="Vector3" then return s end
    end
    return Vector3.zero
end

-- rocket Fire uses a[4] as rocket id string and carries no hitbox; keep that protocol
local function rewriteRocketArgs(a)
    local origin=a[2]
    if typeof(origin)~="Vector3" then return false end
    local tp,part,pos=SA.pickTarget(origin)
    if not tp or not pos then return false end
    local aim=SA.predict(origin,part,pos)
    local shift=forceShift()
    if shift.Magnitude>0.05 then origin=origin+shift end
    a[2]=origin
    local d=aim-origin
    if d.Magnitude<0.01 then return false end
    a[3]=d.Unit
    if typeof(a[12])=="Vector3" then
        local co=a[12]+shift
        a[12]=co
        local cd=aim-co
        if cd.Magnitude>0.01 and typeof(a[13])=="Vector3" then a[13]=cd.Unit end
    end
    if typeof(a[14])=="Vector3" then a[14]=aim end
    if CFG.SpoofAimState then
        local co=(typeof(a[12])=="Vector3" and a[12]) or origin
        local dv=aim-co
        if dv.Magnitude>0.01 then net.setAimFromDir(dv) end
    end
    return true
end

-- rewrite player-target Fire packet
local function rewriteArgs(a)
    local origin=a[2]
    if typeof(origin)~="Vector3" then return false end
    if CFG.AntiAim and SA.antiState and SA.antiState.active and typeof(a[12])=="Vector3" then
        origin=a[12]; a[2]=origin
    end
    local tp,part,pos=SA.pickTarget(origin)
    if not tp or not pos then return false end
    local aim=SA.predict(origin,part,pos)
    if typeof(a[4])=="string" and CFG.AntiCarGod and SA.isCarGod(tp) then
        local vp=SA.vehicleAimPoint(tp)
        if vp then aim=vp end
    end
    origin=jitterOrigin(origin,aim,tp.Character)
    local shift=forceShift()
    if shift.Magnitude>0.05 then
        local shifted=origin+shift
        if CFG.TrueGod or (not CFG.WallCheck) or SA.isVisible(shifted,aim,tp.Character) then
            origin=shifted
            if CFG.TrueGod then
                local newAim=SA.predict(origin,part,pos)
                if newAim then aim=newAim end
                if typeof(a[4])=="string" and CFG.AntiCarGod and SA.isCarGod(tp) then
                    local vp=SA.vehicleAimPoint(tp)
                    if vp then aim=vp end
                end
            end
            if typeof(a[12])=="Vector3" then a[12]=a[12]+shift end
            state.shiftUsed=(state.shiftUsed or 0)+1
            if CFG.TrueGod then
                state.trueGodShifts=(state.trueGodShifts or 0)+1
                if state.trueGodShifts<=3 or state.trueGodShifts%100==0 then
                    SA.log("truegod shift#"..state.trueGodShifts.." mag="..string.format("%.1f",shift.Magnitude))
                end
            elseif state.shiftUsed<=3 or state.shiftUsed%100==0 then
                SA.log("forcelegal shift#"..state.shiftUsed.." mag="..string.format("%.1f",shift.Magnitude))
            end
        end
    end
    a[2]=origin
    local d=aim-origin
    if d.Magnitude<0.01 then return false end
    local dir=d.Unit
    a[3]=dir
    local impact=traceImpact(origin,dir,SA.currentWeaponRange() or 1500) or aim
    local reportPos=aim
    local surfPart=nil
    if CFG.ForgeHit and typeof(a[4])~="string" then
        local sp,si=SA.surfaceHitPos(origin,dir,tp.Character,d.Magnitude+3)
        if sp then reportPos=sp; surfPart=si end
    end
    if typeof(a[4])=="string" then
        if typeof(a[12])=="Vector3" and typeof(a[13])=="Vector3" then
            local cd=aim-a[12]
            if cd.Magnitude>0.01 then a[13]=cd.Unit end
        end
        if typeof(a[14])=="Vector3" then a[14]=aim end
        if SA.onShot then SA.onShot(tp,origin,aim,impact) end
        return true
    end
    a[4]=tp.Character
    local box
    local downedFallback=tp.Character and tp.Character:GetAttribute("Downed")==true and CFG.FinishDowned and CFG.FinishBody
    local strictHead=CFG.OnlyHead and (not CFG.HeadFallback) and not downedFallback
    if surfPart and BOX_NAMES[surfPart.Name] then box=surfPart.Name
    elseif strictHead then box="Head"
    else
        box=(part and part.Name) or CFG.Part
        if not BOX_NAMES[box] then box="Head" end
    end
    a[5]=box
    a[6]=reportPos
    if CFG.ForgeHit then a[7]=nil; a[8]={}; a[9]=nil end
    if typeof(a[12])=="Vector3" and typeof(a[13])=="Vector3" then
        local cd=aim-a[12]
        if cd.Magnitude>0.01 then a[13]=cd.Unit end
    end
    if typeof(a[14])=="Vector3" or CFG.ForgeHit then a[14]=reportPos end
    if CFG.SpoofAimState then
        local co=(typeof(a[12])=="Vector3" and a[12]) or origin
        local dv=aim-co
        if dv.Magnitude>0.01 then net.setAimFromDir(dv) end
    end
    if SA.onShot then SA.onShot(tp,origin,aim,impact) end
    if state.shots<=3 or state.shots%50==0 then
        SA.log("shot#"..state.shots.." -> "..tostring(tp.Name).." box="..box.." surf="..tostring(surfPart~=nil))
    end
    return true
end
net.rewriteArgs=rewriteArgs

-- server-side silent vehicle packet builder (bypasses the game fire loop)
function net.buildVehicleArgs(hit,origin,shotIndex,shift,ignoreWall)
    if not (Fire and hit and hit.Parent) then return nil end
    local aim=hit.Position
    local o=origin
    if shift and shift.Magnitude>0.05 then
        local so=o+shift
        if ignoreWall or CFG.TrueGod or (not CFG.WallCheck) or SA.isVisible(so,aim,hit.Parent) then o=so end
    end
    if (not ignoreWall) and CFG.WallCheck and (not CFG.TrueGod) and not SA.isVisible(o,aim,hit.Parent) then return nil end
    local d=aim-o
    if d.Magnitude<0.01 then return nil end
    local dir=d.Unit
    local hitPos=SA.partSurfacePoint(o,dir,hit,d.Magnitude+4) or aim
    local cam=Workspace.CurrentCamera
    local camPos=(cam and cam.CFrame.Position or o)+(shift or Vector3.zero)
    local cd=aim-camPos
    local camDir=cd.Magnitude>0.01 and cd.Unit or dir
    -- direct Fire args: origin,dir,char,box,hitPos,carInst,partsTable,collateral,pellet,shot,camOrigin,camDir,finalPos
    return {o,dir,nil,nil,hitPos,hit,{hit},nil,nil,shotIndex,camPos,camDir,hitPos}
end
function net.sendVehicleShot(args)
    if not (Fire and args) then return false end
    local ok=pcall(function() Fire:FireServer(table.unpack(args,1,13)) end)
    return ok
end
function net.sendAim(pitch)
    if AimState and AimState.FireServer then
        pcall(function() NetLag.Out(AimState.FireServer,AimState,1,pitch,nil) end)
    end
    if AimFlag and AimFlag.FireServer then
        pcall(function() NetLag.Out(AimFlag.FireServer,AimFlag,true) end)
    end
end

-- ===== hook installation =====
local installed=false
local origOut=nil
local fireGuardLast=0
local function dispatch(a,ctx)
    if CFG.Enabled and (CFG.SilentNoAim or CFG.ForceLegal or CFG.TrueGod) then
        if a[1]==AimState then a[2]=1
        elseif AimFlag and a[1]==AimFlag then a[2]=true end
    end
    if CFG.Enabled and CFG.SpoofAimState and AimState and a[1]==AimState and net.lastAimPitch and (os.clock()-net.lastAimAt)<1.5 then
        a[3]=net.lastAimPitch
    end
    if CFG.Enabled and a[1]==Fire then
        if CFG.TrueGod and SA.motion then SA.motion.godLastFireAt=os.clock() end
        local bl=SA.bigluck and SA.bigluck.target
        if CFG.FinishDowned and CFG.FinishGraceWait and not bl and not CFG.TrueGod then
            local originG=a[2]
            if typeof(originG)=="Vector3" then
                local tpG=SA.pickTarget(originG)
                if tpG and tpG.Character and SA.downedGraceRemaining(tpG.Character)>0.02 then
                    state.graceDropped=(state.graceDropped or 0)+1
                    if state.graceDropped<=3 or state.graceDropped%50==0 then SA.log("grace hold#"..state.graceDropped.." (downed grace)") end
                    ctx.drop=true; return
                end
            end
        end
        if CFG.AntiCarGod and CFG.CarGodHold and (not CFG.TrueGod) and not SA.weaponIsRocket() and not bl then
            local origin0=a[2]
            if typeof(origin0)=="Vector3" then
                local tp0=SA.pickTarget(origin0)
                if tp0 and SA.isCarGod(tp0) then
                    state.carGodDropped=(state.carGodDropped or 0)+1
                    if state.carGodDropped<=3 or state.carGodDropped%50==0 then SA.log("hold fire on carGod target#"..state.carGodDropped) end
                    ctx.drop=true; return
                end
            end
        end
        if CFG.FireGuard and not bl then
            local baseRPM=currentBaseRPM()
            if baseRPM then
                local cap=(tonumber(CFG.FireGuardRate) or 2)*baseRPM
                local interval=60/math.max(1,cap)
                local t=os.clock()
                if t-fireGuardLast<interval*0.92 then
                    state.rateDropped=(state.rateDropped or 0)+1
                    if state.rateDropped<=3 or state.rateDropped%50==0 then SA.log("fireguard drop#"..state.rateDropped.." baseRPM="..tostring(baseRPM)) end
                    ctx.drop=true; return
                end
                fireGuardLast=t
            end
        end
        if CFG.Silent or CFG.TrueGod then
            local ok2,rewritten
            if SA.weaponIsRocket and SA.weaponIsRocket() then
                ok2,rewritten=pcall(rewriteRocketArgs,a)
            else
                ok2,rewritten=pcall(rewriteArgs,a)
            end
            if ok2 and rewritten then
                ctx.rewritten=true
            elseif CFG.DropMissShots and SA.combat and SA.combat.pressingFire then
                state.dropped=state.dropped+1
                if state.dropped<=3 or state.dropped%50==0 then SA.log("drop#"..state.dropped) end
                ctx.drop=true; return
            else
                state.orig=(state.orig or 0)+1
                if state.orig<=3 or state.orig%50==0 then SA.log("orig shot#"..state.orig.." (no silent target -> original packet sent)") end
            end
        end
    end
    for i=1,#net.handlers do
        local h=net.handlers[i]
        if not ctx.drop then
            local ok=pcall(h.fn,a,ctx)
            if not ok then SA.log("net handler err "..h.id) end
        end
    end
end

function net.install()
    if installed then return true end
    if not (NetLag and type(NetLag.Out)=="function" and Fire) then
        SA.log("NetLag.Out hook FAILED")
        return false
    end
    origOut=NetLag.Out
    NetLag.Out=function(fn,...)
        if SA.dead then return origOut(fn,...) end
        local argc=select('#',...)
        local a={...}
        if a[1]==Fire and type(a[11])=="number" then state.lastShotIndex=a[11] end
        local ctx={argc=argc,drop=false,rewritten=false}
        local ok,err=pcall(dispatch,a,ctx)
        if not ok then SA.log("net dispatch err: "..tostring(err)) end
        if ctx.drop then return end
        return origOut(fn,table.unpack(a,1,math.max(argc,ctx.argc or argc)))
    end
    installed=true
    SA.addCleanup(function()
        if NetLag and origOut then NetLag.Out=origOut end
    end)
    SA.log("NetLag.Out hook ON (pipeline)")
    return true
end
net.install()

end
__SA_OPEN_2_20_net()

local function __SA_OPEN_3_30_motion()
-- SA7 Motion: one position-authority pipeline for desync, pullback, vertical lock, speed, anti-aim, vehicle sync
local SA=((getgenv and getgenv()) or _G).SA
if not SA then return end
local CFG=SA.CFG
local state=SA.state
local LP=SA.LP
local Workspace=SA.Workspace
local RunService=SA.RunService
local Players=SA.Players
local ClientState=SA.ClientState
local Net=SA.net

local motion={pullShift=Vector3.zero,pullShiftAt=0,godLastFireAt=0}
SA.motion=motion
local function notePullShift(actual,saved)
    if not (actual and saved) then return end
    local d=actual-saved
    if d.Magnitude>0.05 then
        motion.pullShift=d
        motion.pullShiftAt=os.clock()
        state.pullShiftMag=d.Magnitude
    end
end

-- ===== char desync (outbound offset, local restored before render) =====
local charDesync={saved=nil,off=CFrame.identity,lastRand=0,haveOff=false,frames=0,lastOffset=Vector3.zero}
motion.charDesync=charDesync
local function restoreCharDesync()
    if charDesync.saved then
        local ch=LP.Character
        local hrp=ch and ch:FindFirstChild("HumanoidRootPart")
        if hrp then pcall(function() hrp.CFrame=charDesync.saved end) end
        charDesync.saved=nil
    end
end
local charHB=RunService.Heartbeat:Connect(function()
    if not (CFG.Enabled and (CFG.CharDesync or CFG.TrueGod)) then
        charDesync.lastOffset=Vector3.zero
        charDesync.godOff=nil
        if charDesync.saved then restoreCharDesync() end
        return
    end
    local ch=LP.Character
    local hum=ch and ch:FindFirstChildOfClass("Humanoid")
    local hrp=ch and ch:FindFirstChild("HumanoidRootPart")
    if not (ch and hum and hrp) or hum.Health<=0 or hum.SeatPart or ch:GetAttribute("Downed") or ch:GetAttribute("CarriedBy") then
        charDesync.lastOffset=Vector3.zero
        if charDesync.saved then restoreCharDesync() end
        return
    end
    local now=os.clock()
    local rate=math.max(1,tonumber(CFG.CharJitterRate) or 30)
    local needNew=(not charDesync.haveOff)
    if CFG.TrueGod then
        if charDesync.godOff then
            charDesync.off=charDesync.godOff
            needNew=false
        else
            needNew=true
        end
    else
        charDesync.godOff=nil
        if (now-charDesync.lastRand)>=1/rate then needNew=true end
    end
    if needNew then
        charDesync.lastRand=now
        charDesync.haveOff=true
        local r=tonumber(CFG.CharJitterRadius) or 12
        if CFG.TrueGod then r=math.max(r,12) end
        local basePos=hrp.CFrame.Position
        local aimPos,targetChar=SA.targetAimPoint and SA.targetAimPoint()
        local tries=((CFG.ForceLegal or CFG.TrueGod) and aimPos) and 8 or 1
        local chosen=nil
        for _=1,tries do
            local ang=math.random()*math.pi*2
            local dist=r*math.sqrt(math.random())
            local cand=CFrame.new(math.cos(ang)*dist,(math.random()*2-1)*math.min(1.5,r*0.1),math.sin(ang)*dist)*CFrame.Angles(0,math.random()*math.pi*2,0)
            charDesync.off=cand
            if (not (CFG.ForceLegal or CFG.TrueGod)) or (not aimPos) or SA.isVisible(basePos+cand.Position,aimPos,targetChar) then
                chosen=cand; break
            end
        end
        if chosen then charDesync.off=chosen end
        if CFG.TrueGod then charDesync.godOff=charDesync.off end
    end
    if not charDesync.saved then
        charDesync.saved=hrp.CFrame
        charDesync.lastOffset=charDesync.off.Position
        pcall(function() hrp.CFrame=charDesync.saved*charDesync.off end)
        charDesync.frames=charDesync.frames+1
        state.charChaos=charDesync.frames
        if charDesync.frames<=3 or charDesync.frames%600==0 then
            SA.log("char chaos#"..charDesync.frames.." legal="..tostring(CFG.ForceLegal))
        end
    end
end)
local steppedConn=RunService.Stepped and RunService.Stepped:Connect(function()
    if charDesync.saved then restoreCharDesync() end
end) or nil
SA.onRender("SA7_CharRestore",195,function()
    if charDesync.saved then restoreCharDesync() end
end)
SA.addCleanup(function()
    pcall(function() charHB:Disconnect() end)
    if steppedConn then pcall(function() steppedConn:Disconnect() end) end
    restoreCharDesync()
    charDesync.lastOffset=Vector3.zero
end)

-- ===== vehicle half-god (outbound only; local car stays normal) =====
local VEH_FOUR={Vector3.new(1,0,0),Vector3.new(-1,0,0),Vector3.new(0,0,1),Vector3.new(0,0,-1)}
local vehHalf={active=false,model=nil,root=nil,offset=Vector3.zero,sentOffset=Vector3.zero,lastFlash=0,flashCount=0}
SA.vehHalf=vehHalf
local function restoreVehHalf()
    if vehHalf.active then SA.log("veh half OFF") end
    vehHalf.active=false; vehHalf.model=nil; vehHalf.root=nil
    vehHalf.offset=Vector3.zero; vehHalf.sentOffset=Vector3.zero
end
local function startVehHalf(veh)
    local model=veh.Model
    local root=veh.Root or (model and model:FindFirstChild("Root"))
    if not (model and root and root:IsA("BasePart")) then return false end
    vehHalf.active=true; vehHalf.model=model; vehHalf.root=root
    vehHalf.lastFlash=0; vehHalf.flashCount=0
    vehHalf.offset=Vector3.zero; vehHalf.sentOffset=Vector3.zero
    return true
end
SA.restoreVehHalf=restoreVehHalf
SA.loop(0.05,function()
    if not (CFG.Enabled and (CFG.VehHalfGod or CFG.TrueGod)) then
        if vehHalf.active then restoreVehHalf() end
        return
    end
    local veh=ClientState and ClientState.Vehicle
    if not (veh and veh.Driver and veh.Model and veh.Root and veh.Root.Parent) then
        if vehHalf.active then restoreVehHalf() end
        return
    end
    if (not vehHalf.active) or vehHalf.model~=veh.Model or vehHalf.root~=veh.Root then
        if vehHalf.active then restoreVehHalf() end
        if startVehHalf(veh) then SA.log("veh half ON -> "..tostring(veh.Model.Name)) end
    end
    if not vehHalf.active then return end
    local now=os.clock()
    local rate=math.max(1,tonumber(CFG.VehHalfRate) or 8)
    local godFreeze=CFG.TrueGod and (now-(motion.godLastFireAt or 0)<0.35)
    if (vehHalf.lastFlash==0 or (now-vehHalf.lastFlash)>=1/rate) and not godFreeze then
        vehHalf.lastFlash=now
        local r=tonumber(CFG.VehHalfRadius) or 24
        local head=LP.Character and LP.Character:FindFirstChild("Head")
        local aimPos,targetChar=SA.targetAimPoint and SA.targetAimPoint()
        local start=math.random(1,4)
        local dirs={}
        for k=1,4 do dirs[k]=VEH_FOUR[((start+k-2)%4)+1] end
        local dists={r*(0.6+math.random()*0.4),r*0.8,r*0.5}
        local chosenDir,chosenDist=nil,nil
        for _,d in ipairs(dirs) do
            for _,dist in ipairs(dists) do
                local off=d*dist
                if not ((CFG.ForceLegal or CFG.TrueGod) and CFG.WallCheck and head and aimPos) then
                    chosenDir=d; chosenDist=dist; break
                elseif SA.isVisible(head.Position+off,aimPos,targetChar) then
                    chosenDir=d; chosenDist=dist; break
                end
            end
            if chosenDir then break end
        end
        if not chosenDir then chosenDir=dirs[1]; chosenDist=dists[1] end
        vehHalf.offset=chosenDir*chosenDist
        vehHalf.flashCount=vehHalf.flashCount+1
        if vehHalf.flashCount<=3 or vehHalf.flashCount%50==0 then
            SA.log("veh half flash#"..vehHalf.flashCount.." r="..string.format("%.1f",chosenDist).." legal="..tostring(CFG.ForceLegal))
        end
    end
end)
SA.addCleanup(restoreVehHalf)
local godLogged=false
SA.loop(0.1,function()
    local on=CFG.Enabled and CFG.TrueGod or false
    if on~=godLogged then
        godLogged=on
        SA.log(on and "truegod ON" or "truegod OFF")
    end
end)

-- ===== command interception + pullback guard =====
local pb={charCF=nil,charPos=nil,charVel=nil,charAng=nil,vehCF=nil,vehPos=nil,vehVel=nil,vehAng=nil,charFight=0,charFightAt=0,vehFight=0,vehFightAt=0,t=0}
local blockedConns={}
local blockedActive=false
local onAntiNotice,onServerMove
local function clearServerMoveBlock()
    if ClientState and ClientState.ServerMove then ClientState.ServerMove=nil end
    pcall(function()
        local CAS=game:GetService("ContextActionService")
        if CAS and CAS.UnbindAction then CAS:UnbindAction("ServerMoveBlock") end
    end)
    local pg=LP:FindFirstChild("PlayerGui")
    local ec=pg and pg:FindFirstChild("EcranDepart")
    if ec then pcall(function() ec:Destroy() end) end
end
local function blockServerCommands()
    if blockedActive then return end
    blockedActive=true
    local gc=getconnections
    if type(gc)=="function" then
        for _,rem in ipairs({SA.AntiCheatNotice,SA.ServerMove}) do
            if rem then
                local ok,list=pcall(gc,rem.OnClientEvent)
                if ok and type(list)=="table" then
                    for _,c in ipairs(list) do
                        local skip=false
                        pcall(function() if c.Function==onAntiNotice or c.Function==onServerMove then skip=true end end)
                        if not skip then
                            local okd=pcall(function() c:Disable() end)
                            if not okd then okd=pcall(function() c.Disable(c) end) end
                            if okd then blockedConns[#blockedConns+1]=c end
                        end
                    end
                end
            end
        end
    end
    SA.log("cmd intercept ON conns="..#blockedConns)
end
local function unblockServerCommands()
    if not blockedActive then return end
    for _,c in ipairs(blockedConns) do
        local oke=pcall(function() c:Enable() end)
        if not oke then pcall(function() c.Enable(c) end) end
    end
    blockedConns={}; blockedActive=false
    SA.log("cmd intercept OFF")
end
local function restoreChar()
    local ch=LP.Character
    local hrp=ch and ch:FindFirstChild("HumanoidRootPart")
    if hrp and pb.charCF then
        pcall(function()
            hrp.CFrame=pb.charCF
            if pb.charVel then hrp.AssemblyLinearVelocity=pb.charVel end
            if pb.charAng then hrp.AssemblyAngularVelocity=pb.charAng end
        end)
    end
end
local function restoreVeh()
    local veh=ClientState and ClientState.Vehicle
    if veh and veh.Root and pb.vehCF then
        pcall(function()
            veh.Root.CFrame=pb.vehCF
            if pb.vehVel then veh.Root.AssemblyLinearVelocity=pb.vehVel end
            if pb.vehAng then veh.Root.AssemblyAngularVelocity=pb.vehAng end
        end)
    end
end
onAntiNotice=function(kind)
    if CFG.Enabled and CFG.BlockPullback then
        state.cmdIntercept=(state.cmdIntercept or 0)+1
        SA.log("intercept AntiCheat "..tostring(kind).."#"..state.cmdIntercept)
        if kind=="sync" then clearServerMoveBlock(); restoreChar(); restoreVeh() end
    end
end
onServerMove=function(cmd)
    if CFG.Enabled and CFG.BlockPullback then
        state.cmdIntercept=(state.cmdIntercept or 0)+1
        SA.log("intercept ServerMove "..tostring(cmd).."#"..state.cmdIntercept)
        clearServerMoveBlock()
    end
end
local connAnti,connServerMove
if SA.AntiCheatNotice and SA.AntiCheatNotice.OnClientEvent then
    pcall(function() connAnti=SA.AntiCheatNotice.OnClientEvent:Connect(onAntiNotice) end)
end
if SA.ServerMove and SA.ServerMove.OnClientEvent then
    pcall(function() connServerMove=SA.ServerMove.OnClientEvent:Connect(onServerMove) end)
end
SA.loop(0.02,function()
    if not (CFG.Enabled and CFG.BlockPullback) then
        if blockedActive then unblockServerCommands() end
        pb.charCF=nil; pb.charPos=nil; pb.charVel=nil; pb.charAng=nil
        pb.vehCF=nil; pb.vehPos=nil; pb.vehVel=nil; pb.vehAng=nil; pb.t=0
        return
    end
    if not blockedActive then blockServerCommands() end
    clearServerMoveBlock()
    local now=os.clock()
    local dt=now-(pb.t or now)
    if dt<=0 then dt=0.02 end
    pb.t=now
    local ch=LP.Character
    local hum=ch and ch:FindFirstChildOfClass("Humanoid")
    local hrp=ch and ch:FindFirstChild("HumanoidRootPart")
    if hrp and hum and not hum.SeatPart and not charDesync.saved and hum.Health>0 then
        local pos=hrp.Position
        if pb.charPos then
            local jump=(pos-pb.charPos).Magnitude
            local vel=hrp.AssemblyLinearVelocity
            local allowed=math.max(3,(vel.Magnitude+15)*dt*2+2)
            if jump>allowed and jump<150 then
                notePullShift(pos,pb.charPos)
                if now-(pb.charFightAt or 0)<0.5 then pb.charFight=(pb.charFight or 0)+1 else pb.charFight=1 end
                pb.charFightAt=now
                if pb.charFight>=12 then
                    -- server keeps overriding: stop the tug-of-war stall, adopt current as new snapshot once
                    pb.charPos=pos; pb.charCF=hrp.CFrame; pb.charVel=vel; pb.charAng=hrp.AssemblyAngularVelocity
                    pb.charFight=0
                    state.pullbackAdapt=(state.pullbackAdapt or 0)+1
                    motion.pullShift=Vector3.zero; motion.pullShiftAt=0
                    SA.log("pullback adapt char#"..state.pullbackAdapt.." jump="..string.format("%.1f",jump))
                else
                    restoreChar()
                    state.pullbackBlocked=(state.pullbackBlocked or 0)+1
                    if state.pullbackBlocked<=3 or state.pullbackBlocked%20==0 then
                        SA.log("pullback blocked char#"..state.pullbackBlocked.." jump="..string.format("%.1f",jump))
                    end
                end
            else
                pb.charPos=pos; pb.charCF=hrp.CFrame; pb.charVel=vel; pb.charAng=hrp.AssemblyAngularVelocity
                pb.charFight=0
            end
        else
            pb.charPos=pos; pb.charCF=hrp.CFrame; pb.charVel=hrp.AssemblyLinearVelocity; pb.charAng=hrp.AssemblyAngularVelocity
        end
    else
        pb.charPos=nil; pb.charCF=nil; pb.charVel=nil; pb.charAng=nil
    end
    local veh=ClientState and ClientState.Vehicle
    local bl=SA.bigluck
    local chasing=CFG.BigLuck and CFG.BigLuckChase and not CFG.BigLuckSilentChase and bl and bl.ramming and bl.target
    if veh and veh.Driver and veh.Root and veh.Root.Parent and not chasing then
        local rpos=veh.Root.Position
        if pb.vehPos then
            local jump=(rpos-pb.vehPos).Magnitude
            local vel=veh.Root.AssemblyLinearVelocity
            local allowed=math.max(4,(vel.Magnitude+30)*dt*2.5+3)
            if jump>allowed and jump<150 then
                notePullShift(rpos,pb.vehPos)
                if now-(pb.vehFightAt or 0)<0.5 then pb.vehFight=(pb.vehFight or 0)+1 else pb.vehFight=1 end
                pb.vehFightAt=now
                if pb.vehFight>=12 then
                    pb.vehPos=rpos; pb.vehCF=veh.Root.CFrame; pb.vehVel=vel; pb.vehAng=veh.Root.AssemblyAngularVelocity
                    pb.vehFight=0
                    state.pullbackAdaptVeh=(state.pullbackAdaptVeh or 0)+1
                    motion.pullShift=Vector3.zero; motion.pullShiftAt=0
                    SA.log("pullback adapt veh#"..state.pullbackAdaptVeh.." jump="..string.format("%.1f",jump))
                else
                    restoreVeh()
                    state.pullbackBlockedVeh=(state.pullbackBlockedVeh or 0)+1
                    if state.pullbackBlockedVeh<=3 or state.pullbackBlockedVeh%20==0 then
                        SA.log("pullback blocked veh#"..state.pullbackBlockedVeh.." jump="..string.format("%.1f",jump))
                    end
                end
            else
                pb.vehPos=rpos; pb.vehCF=veh.Root.CFrame; pb.vehVel=vel; pb.vehAng=veh.Root.AssemblyAngularVelocity
                pb.vehFight=0
            end
        else
            pb.vehPos=rpos; pb.vehCF=veh.Root.CFrame; pb.vehVel=veh.Root.AssemblyLinearVelocity; pb.vehAng=veh.Root.AssemblyAngularVelocity
        end
    else
        pb.vehPos=nil; pb.vehCF=nil; pb.vehVel=nil; pb.vehAng=nil
    end
end)
-- per-render restore: kills visible snap before camera/render
SA.onRender("SA7_Pullback",190,function()
    if not (CFG.Enabled and CFG.BlockPullback) then return end
    local ch=LP.Character
    local hum=ch and ch:FindFirstChildOfClass("Humanoid")
    local hrp=ch and ch:FindFirstChild("HumanoidRootPart")
    if hrp and hum and not hum.SeatPart and not charDesync.saved and hum.Health>0 and pb.charPos and pb.charCF then
        local d=(hrp.Position-pb.charPos).Magnitude
        local vel=hrp.AssemblyLinearVelocity
        local allowed=math.max(1.5,vel.Magnitude*0.045+1.2)
        if d>allowed and d<150 then
            notePullShift(hrp.Position,pb.charPos)
            pb.charRenderFight=(pb.charRenderFight or 0)+1
            if pb.charRenderFight>=18 then
                pb.charPos=hrp.Position; pb.charCF=hrp.CFrame
                pb.charVel=vel; pb.charAng=hrp.AssemblyAngularVelocity
                pb.charRenderFight=0
                motion.pullShift=Vector3.zero; motion.pullShiftAt=0
                state.pullbackAdaptRenderChar=(state.pullbackAdaptRenderChar or 0)+1
                SA.log("pullback adapt render char#"..state.pullbackAdaptRenderChar.." jump="..string.format("%.1f",d))
            else
                restoreChar()
                state.pullbackBlockedFrame=(state.pullbackBlockedFrame or 0)+1
                if state.pullbackBlockedFrame<=3 or state.pullbackBlockedFrame%40==0 then
                    SA.log("pullback blocked render#"..state.pullbackBlockedFrame.." jump="..string.format("%.1f",d))
                end
            end
        else
            pb.charRenderFight=0
        end
    end
    local veh=ClientState and ClientState.Vehicle
    local bl=SA.bigluck
    local chasing=CFG.BigLuck and CFG.BigLuckChase and not CFG.BigLuckSilentChase and bl and bl.ramming and bl.target
    if veh and veh.Driver and veh.Root and veh.Root.Parent and pb.vehPos and pb.vehCF and not chasing then
        local d=(veh.Root.Position-pb.vehPos).Magnitude
        local vel=veh.Root.AssemblyLinearVelocity
        local allowed=math.max(2,vel.Magnitude*0.05+1.5)
        if d>allowed and d<150 then
            notePullShift(veh.Root.Position,pb.vehPos)
            pb.vehRenderFight=(pb.vehRenderFight or 0)+1
            if pb.vehRenderFight>=18 then
                pb.vehPos=veh.Root.Position; pb.vehCF=veh.Root.CFrame
                pb.vehVel=vel; pb.vehAng=veh.Root.AssemblyAngularVelocity
                pb.vehRenderFight=0
                motion.pullShift=Vector3.zero; motion.pullShiftAt=0
                state.pullbackAdaptRenderVeh=(state.pullbackAdaptRenderVeh or 0)+1
                SA.log("pullback adapt render veh#"..state.pullbackAdaptRenderVeh.." jump="..string.format("%.1f",d))
            else
                restoreVeh()
                state.pullbackBlockedVehFrame=(state.pullbackBlockedVehFrame or 0)+1
                if state.pullbackBlockedVehFrame<=3 or state.pullbackBlockedVehFrame%40==0 then
                    SA.log("pullback blocked veh render#"..state.pullbackBlockedVehFrame.." jump="..string.format("%.1f",d))
                end
            end
        else
            pb.vehRenderFight=0
        end
    end
end)
SA.addCleanup(function()
    unblockServerCommands()
    if connAnti then pcall(function() connAnti:Disconnect() end) end
    if connServerMove then pcall(function() connServerMove:Disconnect() end) end
end)

-- ===== vertical lock (BigLuck) =====
motion.lockY=nil
motion.lockMode=nil
SA.onRender("SA7_VerticalLock",180,function()
    if not (CFG.Enabled and CFG.BigLuck) then
        motion.lockY=nil; motion.lockMode=nil
        return
    end
    local veh=ClientState and ClientState.Vehicle
    local ch=LP.Character
    local hum=ch and ch:FindFirstChildOfClass("Humanoid")
    local hrp=ch and ch:FindFirstChild("HumanoidRootPart")
    local mode,part
    if veh and veh.Driver and veh.Root and veh.Root.Parent then
        mode="veh"; part=veh.Root
    elseif hrp and hum and not hum.SeatPart and not CFG.CharDesync then
        mode="char"; part=hrp
    else
        motion.lockY=nil; motion.lockMode=nil
        return
    end
    if motion.lockMode~=mode or not motion.lockY then
        motion.lockMode=mode; motion.lockY=part.Position.Y
    end
    local y=part.Position.Y
    if math.abs(y-motion.lockY)>0.004 then
        pcall(function()
            part.CFrame=CFrame.new(part.Position.X,motion.lockY,part.Position.Z)*part.CFrame.Rotation
        end)
        state.bigLuckYLock=(state.bigLuckYLock or 0)+1
    end
    local v=part.AssemblyLinearVelocity
    if math.abs(v.Y)>0.02 then
        pcall(function() part.AssemblyLinearVelocity=Vector3.new(v.X,0,v.Z) end)
    end
end)

-- ===== SyncState writer pipeline (BigLuck ram > VehHalfGod > VehDesync) =====
local function isOwnVehicle(model)
    if not model then return false end
    if ClientState and ClientState.Vehicle and ClientState.Vehicle.Driver and ClientState.Vehicle.Model==model then return true end
    local ok,res=pcall(function()
        if not model.GetDescendants then return false end
        for _,d in ipairs(model:GetDescendants()) do
            if (d:IsA("VehicleSeat") or d:IsA("Seat")) and d.Occupant then
                local pl=Players:GetPlayerFromCharacter(d.Occupant.Parent)
                if pl==LP then return true end
            end
        end
        return false
    end)
    return ok and res
end
motion.isOwnVehicle=isOwnVehicle
function motion.getShift()
    if not (CFG.ForceLegal or CFG.TrueGod) then return Vector3.zero end
    local shift=Vector3.zero
    local bl=SA.bigluck and SA.bigluck.target
    local usedVeh=false
    if (CFG.VehHalfGod or CFG.TrueGod) and vehHalf.active and (CFG.TrueGod or not bl) then
        shift=shift+vehHalf.sentOffset
        usedVeh=true
    end
    if (not usedVeh) and (CFG.CharDesync or CFG.TrueGod) and charDesync.lastOffset then shift=shift+charDesync.lastOffset end
    -- server pulled us to a different spot while we hold local pose: shoot from the server-agreed pose
    if CFG.BlockPullback and motion.pullShift and (os.clock()-(motion.pullShiftAt or 0))<1.2 then
        shift=shift+motion.pullShift
    end
    return shift
end
if Net and Net.addHandler then
    Net.addHandler("sync",900,function(a,ctx)
        local syncNow=SA.SyncState
        if not (CFG.Enabled and syncNow and a[1]==syncNow and typeof(a[3])=="CFrame" and isOwnVehicle(a[2])) then return end
        local bl=SA.bigluck
        if CFG.BigLuck and bl and bl.ramming and bl.target and ((not CFG.BigLuckChase) or CFG.BigLuckSilentChase) then
            local base=a[3]
            local tCF=bl.ramCF or bl.targetCF
            local tp=tCF and tCF.Position or (base.Position+Vector3.new(0,0,-12))
            local dx,dz=tp.X-base.Position.X,tp.Z-base.Position.Z
            local hlen=math.sqrt(dx*dx+dz*dz)
            if hlen<1 then dx,dz,hlen=0,-1,1 end
            local dirH=Vector3.new(dx/hlen,0,dz/hlen)
            local lockY=motion.lockY or base.Position.Y
            local ramPos=Vector3.new(tp.X-dirH.X*(1.5+math.random()*2.5),lockY,tp.Z-dirH.Z*(1.5+math.random()*2.5))
            local rr=bl.ramRoot or bl.targetRoot
            local targetRot=rr and rr.Parent and rr.CFrame.Rotation or base.Rotation
            a[3]=CFrame.new(ramPos)*targetRot*CFrame.Angles(0,0,math.rad(90))*CFrame.Angles(math.rad(math.random()*50-25),math.rad(math.random()*360),math.rad(math.random()*50-25))
            if typeof(a[4])=="Vector3" then a[4]=dirH*(220+math.random()*100) end
            if typeof(a[5])=="Vector3" then
                local sp=tonumber(CFG.VehSpinPower) or 25
                a[5]=Vector3.new((math.random()*2-1)*sp*5,(math.random()*2-1)*sp*7,(math.random()*2-1)*sp*5)
            end
            state.bigLuckSync=(state.bigLuckSync or 0)+1
            if state.bigLuckSync<=2 or state.bigLuckSync%300==0 then SA.log("bigluck sync#"..state.bigLuckSync) end
        elseif (CFG.VehHalfGod or CFG.TrueGod) and vehHalf.active and (CFG.TrueGod or not (bl and bl.target)) then
            local base=a[3]
            local off=vehHalf.offset
            local spinRate=tonumber(CFG.VehHalfSpin) or 720
            local ang=os.clock()*spinRate
            local flipRot=CFrame.Angles(0,0,math.rad(90))
            local spinRot=CFrame.Angles(math.rad(ang*0.7),math.rad(ang*1.3),math.rad(ang))
            a[3]=CFrame.new(base.Position+off)*base.Rotation*flipRot*spinRot
            vehHalf.sentOffset=off
            local sp=tonumber(CFG.VehSpinPower) or 25
            if CFG.TrueGod then
                if typeof(a[4])=="Vector3" then a[4]=Vector3.new(0,0,0) end
                if typeof(a[5])=="Vector3" then a[5]=Vector3.new(0,0,0) end
            else
                if typeof(a[4])=="Vector3" then a[4]=Vector3.new((math.random()*2-1)*sp*2,(math.random()*2-1)*sp,(math.random()*2-1)*sp*2) end
                if typeof(a[5])=="Vector3" then a[5]=Vector3.new((math.random()*2-1)*sp*2,(math.random()*2-1)*sp*3,(math.random()*2-1)*sp*2) end
            end
            state.vehHalfSync=(state.vehHalfSync or 0)+1
            if state.vehHalfSync<=2 or state.vehHalfSync%300==0 then SA.log("veh half sync#"..state.vehHalfSync) end
        elseif CFG.VehDesync and not (bl and bl.target) then
            local r=tonumber(CFG.VehJitterRadius) or 6
            local spin=tonumber(CFG.VehSpinPower) or 25
            local base=a[3]
            local off=Vector3.new((math.random()*2-1)*r,(math.random()*2-1)*r*0.5,(math.random()*2-1)*r)
            local rot=CFrame.fromEulerAnglesXYZ(math.rad(math.random()*360),math.rad(math.random()*360),math.rad(math.random()*360))
            a[3]=CFrame.new(base.Position+off)*base.Rotation*rot
            if typeof(a[4])=="Vector3" then a[4]=Vector3.new((math.random()*2-1)*spin*2,(math.random()*2-1)*spin,(math.random()*2-1)*spin*2) end
            if typeof(a[5])=="Vector3" then a[5]=Vector3.new((math.random()*2-1)*spin,(math.random()*2-1)*spin*2,(math.random()*2-1)*spin) end
            state.vehChaos=(state.vehChaos or 0)+1
            if state.vehChaos<=3 or state.vehChaos%300==0 then SA.log("veh chaos#"..state.vehChaos) end
        end
    end)
end

-- ===== anti-aim underground =====
local antiState={active=false,floorY=nil,standOffset=nil,sink=0,lastCamOut=nil}
SA.antiState=antiState
local antiRay=RaycastParams.new()
antiRay.FilterType=Enum.RaycastFilterType.Exclude
antiRay.IgnoreWater=true
local function antiFilter()
    local f={}
    local function add(x) if x then f[#f+1]=x end end
    add(LP.Character); add(Workspace:FindFirstChild("FX")); add(Workspace:FindFirstChild("ClientHitboxes"))
    add(Workspace:FindFirstChild("Cars"))
    if ClientState and ClientState.Vehicle then add(ClientState.Vehicle.Model) end
    return f
end
local function groundProbe(hrp,sink)
    antiRay.FilterDescendantsInstances=antiFilter()
    local sy=hrp.Position.Y+(sink or 0)+10
    local hit=Workspace:Raycast(Vector3.new(hrp.Position.X,sy,hrp.Position.Z),Vector3.new(0,-((sink or 0)+40),0),antiRay)
    if hit and hit.Normal.Y>0.5 then return hit.Position.Y end
    return nil
end
local function applyAntiCam(cam,sink)
    if not cam or sink<=0.01 then return end
    local cur=cam.CFrame
    if antiState.lastCamOut==nil or cur~=antiState.lastCamOut then
        cam.CFrame=cur+Vector3.new(0,sink,0)
        antiState.lastCamOut=cam.CFrame
    end
end
local function updateAntiAim(dt)
    local cam=Workspace.CurrentCamera
    local ch=LP.Character
    local hum=ch and ch:FindFirstChildOfClass("Humanoid")
    local hrp=ch and ch:FindFirstChild("HumanoidRootPart")
    local want=CFG.Enabled and CFG.AntiAim and ch and hum and hrp and hum.Health>0 and not hum.SeatPart and not ch:GetAttribute("Downed") and not ch:GetAttribute("CarriedBy")
    if not want then
        if antiState.active and ch and hrp and hum then
            applyAntiCam(cam,antiState.sink)
            local fy=groundProbe(hrp,antiState.sink) or antiState.floorY
            if fy then
                local target=fy+(antiState.standOffset or 3)
                local dy=target-hrp.Position.Y
                if math.abs(dy)>0.12 then
                    hrp.CFrame=hrp.CFrame+Vector3.new(0,math.clamp(dy,-0.5,0.5),0)
                    antiState.sink=math.max(0,(fy+(antiState.standOffset or 3))-hrp.Position.Y)
                else
                    antiState.active=false; antiState.sink=0; antiState.lastCamOut=nil
                end
            else
                antiState.active=false; antiState.sink=0; antiState.lastCamOut=nil
            end
        end
        return
    end
    if not antiState.active then
        local fy=groundProbe(hrp,0)
        if not fy then return end
        antiState.floorY=fy
        antiState.standOffset=math.clamp(hrp.Position.Y-fy,1.5,5)
        antiState.sink=0; antiState.lastCamOut=nil; antiState.active=true
    end
    applyAntiCam(cam,antiState.sink)
    local fy=groundProbe(hrp,antiState.sink) or antiState.floorY
    if fy then
        antiState.floorY=fy
        local depth=tonumber(CFG.AntiAimDepth) or 6
        local dy=(fy-depth+(antiState.standOffset or 3))-hrp.Position.Y
        if math.abs(dy)>0.01 then
            local step=math.clamp(dy,-0.45,0.45)
            if antiState.sink<0.2 and step<0 then step=math.max(step,-0.2) end
            hrp.CFrame=hrp.CFrame+Vector3.new(0,step,0)
        end
        antiState.sink=math.max(0,(fy+(antiState.standOffset or 3))-hrp.Position.Y)
        local md=hum.MoveDirection
        if md and md.Magnitude>0.05 then
            local flat=Vector3.new(md.X,0,md.Z)
            if flat.Magnitude>0.05 then
                local sp=math.max(4,hum.WalkSpeed)
                hrp.CFrame=hrp.CFrame+flat.Unit*math.min(sp*dt,0.6)
            end
        end
    end
end
SA.onRender("SA7_AntiAim",201,function(dt) updateAntiAim(dt) end)

-- ===== speed / jump =====
local speedState={cur=0,adapt=1,lastPos=nil,lastDir=nil,pull=0,quiet=0,ping=60,pingAt=0,jumpBase=nil,lastLog=0,lastCheck=0}
SA.speedState=speedState
local function readPing()
    local ms=nil
    pcall(function()
        local Stats=game:GetService("Stats")
        ms=Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
    end)
    if type(ms)~="number" then pcall(function() ms=LP:GetNetworkPing()*1000 end) end
    if type(ms)~="number" or ms<=0 then ms=60 end
    return ms
end
local function legitCeiling(ch)
    local g=(type(Config)=="table" and Config.Global) or {}
    local walk=tonumber(g.WalkSpeed) or 18
    local sprint=tonumber(g.SprintSpeed) or 26
    local tac=sprint*(tonumber(g.TacSprintMul) or 1)
    local mul=tonumber(g.MoveSpeedMul) or 1
    local ceil=math.max(walk,sprint,tac)*mul
    if ch then
        local tool=ch:FindFirstChildOfClass("Tool")
        if tool then ceil=ceil*(tonumber(tool:GetAttribute("RunMul")) or 1) end
        local ed=ch:GetAttribute("EDrinkUntil")
        if ed then
            local okT,nowT=pcall(function() return Workspace:GetServerTimeNow() end)
            if okT and nowT<ed then ceil=ceil*(tonumber(ch:GetAttribute("EDrinkSpeed")) or 1) end
        end
    end
    if ceil<8 then ceil=8 end
    return ceil
end
SA.legitCeiling=legitCeiling
local function speedTick(dt)
    if not (CFG.Enabled and CFG.SpeedHack) then
        speedState.cur=0; speedState.lastPos=nil; speedState.lastDir=nil
        return
    end
    local ch=LP.Character
    local hum=ch and ch:FindFirstChildOfClass("Humanoid")
    local hrp=ch and ch:FindFirstChild("HumanoidRootPart")
    if not (ch and hum and hrp) or hum.Health<=0 or hum.SeatPart or ch:GetAttribute("Downed") or ch:GetAttribute("CarriedBy") then
        speedState.cur=0; speedState.lastPos=nil; speedState.lastDir=nil
        return
    end
    local now=os.clock()
    if now-speedState.pingAt>0.25 then speedState.pingAt=now; speedState.ping=readPing() end
    local pos=hrp.Position
    if speedState.lastPos and speedState.lastDir then
        local moved=pos-speedState.lastPos
        local along=moved:Dot(speedState.lastDir)
        if along<-0.5 then
            speedState.pull=speedState.pull+1; speedState.quiet=0
            if CFG.SpeedAdapt then speedState.adapt=math.max(0.5,speedState.adapt*0.8) end
            if CFG.SpeedLog and now-(speedState.lastLog or 0)>0.8 then
                speedState.lastLog=now
                SA.log(string.format("speed pullback #%d along=%.2f adapt=%.2f",speedState.pull,along,speedState.adapt))
            end
        elseif moved.Magnitude<8 then
            speedState.quiet=speedState.quiet+dt
            if CFG.SpeedAdapt and speedState.quiet>0.8 and speedState.adapt<1 then
                speedState.adapt=math.min(1,speedState.adapt+dt*0.12)
                if speedState.adapt>=1 then speedState.quiet=0 end
            end
        end
    end
    local ceiling=legitCeiling(ch)
    local maxAllowed=ceiling
    if CFG.PingComp then maxAllowed=ceiling*(1+(tonumber(CFG.PingGain) or 0)*(speedState.ping/1000)) end
    local target=ceiling*(tonumber(CFG.SpeedMult) or 1)*speedState.adapt
    if target>maxAllowed then target=maxAllowed end
    if target<8 then target=8 end
    local smooth=math.max(0.02,tonumber(CFG.SpeedSmooth) or 0.12)
    local k=1-math.exp(-(dt or 0.016)/smooth)
    speedState.cur=speedState.cur+(target-speedState.cur)*k
    if speedState.cur>0.1 and math.abs(hum.WalkSpeed-speedState.cur)>0.01 then hum.WalkSpeed=speedState.cur end
    local vel=hrp.AssemblyLinearVelocity
    local horiz=Vector3.new(vel.X,0,vel.Z)
    if horiz.Magnitude>0.3 then speedState.lastDir=horiz.Unit
    else
        local md=hum.MoveDirection
        if md and md.Magnitude>0.05 then
            local flat=Vector3.new(md.X,0,md.Z)
            if flat.Magnitude>0.05 then speedState.lastDir=flat.Unit end
        end
    end
    speedState.lastPos=pos
    if CFG.SpeedLog and now-(speedState.lastCheck or 0)>3 then
        speedState.lastCheck=now
        SA.log(string.format("speed cur=%.2f ceil=%.2f target=%.2f adapt=%.2f ping=%.0f pulls=%d",speedState.cur,ceiling,target,speedState.adapt,speedState.ping,speedState.pull))
    end
end
SA.onRender("SA7_Speed",1999,function(dt) speedTick(dt) end)
SA.loop(0.2,function()
    local ch=LP.Character
    local hum=ch and ch:FindFirstChildOfClass("Humanoid")
    if not hum then return end
    if CFG.Enabled and CFG.JumpBoost then
        if speedState.jumpBase==nil then speedState.jumpBase=hum.JumpPower end
        local want=(speedState.jumpBase or 50)*(tonumber(CFG.JumpMul) or 1)
        if math.abs(hum.JumpPower-want)>0.05 then hum.JumpPower=want end
    elseif speedState.jumpBase then
        pcall(function() hum.JumpPower=speedState.jumpBase end)
        speedState.jumpBase=nil
    end
end)

-- ===== silent visual =====
SA.onRender("SA7_SilentVisual",2000,function()
    if not (SA.ClientState and CFG.Enabled and CFG.SilentNoAim and state.target) then return end
    local cs=SA.ClientState
    cs.Aiming=true; cs.LaserFire=false; cs.Stance="Low"; cs.Combat=false; cs.AimZoomK=nil; cs.Scoped=false
end)

-- ===== half-god animation =====
local halfGod={char=nil,tracks={},anims={},lastTry=0}
local HALF_ANIM_IDS={"rbxassetid://91133306449431"}
local function stopHalfGod()
    for i=#halfGod.tracks,1,-1 do
        local tr=halfGod.tracks[i]
        pcall(function() tr:Stop() end); pcall(function() tr:Destroy() end)
    end
    for i=#halfGod.anims,1,-1 do
        local an=halfGod.anims[i]; pcall(function() an:Destroy() end)
    end
    halfGod.tracks={}; halfGod.anims={}; halfGod.char=nil
end
SA.stopHalfGod=stopHalfGod
local function playHalfGodAnim()
    local ch=LP.Character
    if not ch then return end
    local hum=ch:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health<=0 then return end
    local animator=hum:FindFirstChildOfClass("Animator")
    if not animator then return end
    if halfGod.char~=ch then stopHalfGod(); halfGod.char=ch end
    local need=#halfGod.tracks==0
    if not need then
        for i=1,#halfGod.tracks do if not halfGod.tracks[i].IsPlaying then need=true break end end
    end
    if not need then return end
    for i=#halfGod.tracks,1,-1 do
        local tr=halfGod.tracks[i]; pcall(function() tr:Stop(); tr:Destroy() end)
    end
    for i=#halfGod.anims,1,-1 do
        local an=halfGod.anims[i]; pcall(function() an:Destroy() end)
    end
    halfGod.tracks={}; halfGod.anims={}
    for _,id in ipairs(HALF_ANIM_IDS) do
        local anim=Instance.new("Animation"); anim.AnimationId=id
        local ok,track=pcall(function() return animator:LoadAnimation(anim) end)
        if ok and track then
            pcall(function()
                track.Priority=Enum.AnimationPriority.Action4
                track.Looped=true
                track:Play(0.05,1,1)
            end)
            halfGod.tracks[#halfGod.tracks+1]=track
            halfGod.anims[#halfGod.anims+1]=anim
        else
            pcall(function() anim:Destroy() end)
        end
    end
end
SA.loop(0.5,function()
    if CFG.Enabled and CFG.HalfGod then
        local now=os.clock()
        if now-halfGod.lastTry>0.4 then halfGod.lastTry=now; playHalfGodAnim() end
    elseif halfGod.char then
        stopHalfGod()
    end
end)
SA.addCleanup(stopHalfGod)

-- ===== vehicle repair + fire angle =====
local function vehicleNeedsRepair(model)
    if model:GetAttribute("Destroyed") then return false end
    local hp=model:GetAttribute("Health")
    local mx=model:GetAttribute("MaxHealth")
    if type(hp)=="number" and type(mx)=="number" and hp<mx then return true end
    for _,d in ipairs(model:GetDescendants()) do
        if d:IsA("BasePart") then
            local bt=d:GetAttribute("BaseTransparency")
            if bt~=nil and bt~=false and d.Transparency~=bt then return true end
        end
        if d:GetAttribute("VehicleWheel") and (d:GetAttribute("TireHits") or d:GetAttribute("Flat")) then return true end
    end
    return false
end
local repairing,repairCooldown=false,0
local RepairPrices=SA.RepairPrices
SA.loop(0.5,function()
    if CFG.Enabled and CFG.AutoRepair and SA.VehicleAction then
        local veh=ClientState and ClientState.Vehicle
        if veh and veh.Driver and not repairing and os.clock()>=repairCooldown then
            local model=veh.Model
            if model and model.Parent and vehicleNeedsRepair(model) then
                local owner=model:GetAttribute("OwnerId")
                if owner==nil or owner==LP.UserId then
                    local cost=0
                    if RepairPrices and RepairPrices.VehicleCost then
                        local okc,c=pcall(RepairPrices.VehicleCost,model:GetAttribute("Health"),model:GetAttribute("MaxHealth"),model.Name)
                        if okc and type(c)=="number" then cost=c end
                    end
                    local money=tonumber(LP:GetAttribute("Money")) or 0
                    if (not CFG.RepairCheckMoney) or money>=cost then
                        repairing=true
                        pcall(function() SA.VehicleAction:FireServer("RepairStart") end)
                        task.delay(4.1,function()
                            pcall(function() SA.VehicleAction:FireServer("Repair") end)
                            repairing=false; repairCooldown=os.clock()+2
                        end)
                    end
                end
            end
        end
    end
    local ch=LP.Character
    local hum=ch and ch:FindFirstChildOfClass("Humanoid")
    local seat=hum and hum.SeatPart
    if CFG.ClearFireAngle and seat and seat:GetAttribute("MaxFireAngle")~=nil then
        pcall(function() seat:SetAttribute("MaxFireAngle",nil) end)
    end
end)

SA.log("motion ready")

end
__SA_OPEN_3_30_motion()

local function __SA_OPEN_4_40_bigluck()
-- SA7 BigLuck: nearest occupied vehicle chase + vertical-locked ram + silent packet mode + visible 1s FX
local SA=((getgenv and getgenv()) or _G).SA
if not SA then return end
local CFG=SA.CFG
local state=SA.state
local LP=SA.LP
local Workspace=SA.Workspace
local Players=SA.Players
local CS=SA.CS
local RunService=SA.RunService
local Vector3new=Vector3.new
local CFrameNew=CFrame.new
local TweenService=SA.svc.TweenService
local Net=SA.net
local motion=SA.motion

local bl={target=nil,targetRoot=nil,targetHit=nil,targetCF=nil,targetHitPos=nil,lastSelect=0,nextRam=0,rams=0,ramming=false,silentMode=false,waitingFinish=false,packetShot=0,nextSilent=0,
    targetDist=1e9,nextAllIdx=0,multiOffAt=nil,
    steerDir=nil,avoiding=false,avoidSide=1,avoidAngle=35,avoidHoldUntil=0,clearSince=0,probeAt=0,probeBlocked=false}
SA.bigluck=bl

local function ownPos()
    local cs=SA.ClientState
    local veh=cs and cs.Vehicle
    if veh and veh.Root and veh.Root.Parent then return veh.Root.Position end
    local ch=LP.Character
    local hrp=ch and (ch:FindFirstChild("HumanoidRootPart") or ch:FindFirstChild("Head"))
    return hrp and hrp.Position
end

-- ===== transparent vehicle ghost with edge lines (local-only overlay; no 2D/3D ray) =====
local GHOST_COLOR=Color3.fromRGB(255,140,205)
local GHOST_EDGE=Color3.fromRGB(255,245,252)
local GHOST_BASE_T=0.80
local GHOST_MAX_PARTS=64

local function ensureGhostFolder()
    local f=Workspace:FindFirstChild("SA7_GhostFX")
    if not f then
        f=Instance.new("Folder")
        f.Name="SA7_GhostFX"
        f.Parent=Workspace
    end
    return f
end

local function destroyGhost(keepFolder)
    if bl.ghostBoxes then
        for i=#bl.ghostBoxes,1,-1 do
            pcall(function() bl.ghostBoxes[i]:Destroy() end)
        end
    end
    bl.ghostBoxes={}
    if bl.ghost then pcall(function() bl.ghost:Destroy() end) end
    bl.ghost=nil
    bl.ghostHL=nil
    bl.ghostModel=nil
    bl.ghostParts={}
    bl.ghostAt=0
    if not keepFolder then
        local f=Workspace:FindFirstChild("SA7_GhostFX")
        if f and #f:GetChildren()==0 then pcall(function() f:Destroy() end) end
    end
end

local function applyGhostAlpha(alpha)
    if not (bl.ghost and bl.ghost.Parent) then return end
    alpha=math.clamp(alpha or 0,0,1)
    local partT=GHOST_BASE_T+(1-GHOST_BASE_T)*alpha
    local ps=bl.ghostParts or {}
    for i=1,#ps do
        local d=ps[i].dst
        if d and d.Parent then pcall(function() d.Transparency=partT end) end
    end
    local hl=bl.ghostHL
    if hl and hl.Parent then
        pcall(function()
            hl.FillTransparency=0.78+0.22*alpha
            hl.OutlineTransparency=alpha
        end)
    end
    local boxes=bl.ghostBoxes or {}
    for i=1,#boxes do
        local b=boxes[i]
        if b and b.Parent then pcall(function() b.Transparency=0.02+0.98*alpha end) end
    end
end

local function buildGhost(model)
    destroyGhost(true)
    if not (model and model.Parent) then return end
    local folder=ensureGhostFolder()
    local cands={}
    for _,d in ipairs(model:GetDescendants()) do
        if d:IsA("BasePart") and d.Transparency<1 then
            local sz=d.Size
            local vol=sz.X*sz.Y*sz.Z
            if vol>0.05 then cands[#cands+1]={p=d,vol=vol} end
        end
    end
    table.sort(cands,function(a,b) return a.vol>b.vol end)
    if #cands>GHOST_MAX_PARTS then
        for i=#cands,GHOST_MAX_PARTS+1,-1 do cands[i]=nil end
    end
    if #cands==0 then return end
    local ghost=Instance.new("Model")
    ghost.Name="SA7_BigLuckGhost"
    ghost.Parent=folder
    local hl=Instance.new("Highlight")
    hl.Name="SA7_GhostEdge"
    hl.Adornee=ghost
    hl.FillColor=GHOST_COLOR
    hl.FillTransparency=0.78
    hl.OutlineColor=GHOST_EDGE
    hl.OutlineTransparency=0.0
    hl.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop
    hl.Enabled=true
    hl.Parent=ghost
    local parts={}
    local boxes={}
    for i=1,#cands do
        local src=cands[i].p
        local ok,dst=pcall(function() return src:Clone() end)
        if ok and dst then
            -- strip anything that could run or fight local physics
            for _,c in ipairs(dst:GetChildren()) do
                if c:IsA("Script") or c:IsA("LocalScript") or c:IsA("ModuleScript")
                    or c:IsA("JointInstance") or c:IsA("WeldConstraint")
                    or c:IsA("Constraint") or c:IsA("Explosion") then
                    pcall(function() c:Destroy() end)
                end
            end
            dst.Anchored=true
            dst.CanCollide=false
            dst.CanQuery=false
            dst.CanTouch=false
            dst.CastShadow=false
            dst.Massless=true
            dst.Transparency=GHOST_BASE_T
            dst.Color=GHOST_COLOR
            dst.Material=Enum.Material.Neon
            dst.Name="G_"..src.Name
            dst.Parent=ghost
            parts[#parts+1]={src=src,dst=dst}
            local box=Instance.new("SelectionBox")
            box.Name="SA7_GhostLine"
            box.Adornee=dst
            box.Color3=GHOST_EDGE
            box.LineThickness=0.035
            box.SurfaceTransparency=1
            box.Transparency=0.02
            box.Parent=Workspace
            boxes[#boxes+1]=box
        end
    end
    bl.ghost=ghost
    bl.ghostHL=hl
    bl.ghostModel=model
    bl.ghostParts=parts
    bl.ghostBoxes=boxes
    bl.ghostAt=0
    applyGhostAlpha(0)
end

local function refreshGhost(model)
    if not CFG.BigLuckGhost then return end
    if not (model and model.Parent) then return end
    if bl.ghostModel~=model or not (bl.ghost and bl.ghost.Parent) then
        local now=os.clock()
        if os.clock()-(bl.ghostBuildAt or 0)<0.2 then return end
        bl.ghostBuildAt=now
        buildGhost(model)
    end
    if not (bl.ghost and bl.ghost.Parent) then return end
    local ps=bl.ghostParts or {}
    for i=1,#ps do
        local a,b=ps[i].src,ps[i].dst
        if a and a.Parent and b and b.Parent then
            pcall(function() b.CFrame=a.CFrame end)
        end
    end
    bl.ghostAt=os.clock()
    applyGhostAlpha(0)
end

local destroyOwnGhost, applyOwnGhostAlpha, refreshOwnImpact

local function updateGhost()
    if bl.ownGhost and bl.ownGhost.Parent then
        if not CFG.BigLuckImpactGhost then
            destroyOwnGhost()
        else
            local oage=os.clock()-(bl.ownGhostAt or 0)
            if oage>=1.0 then destroyOwnGhost() else applyOwnGhostAlpha(oage) end
        end
    end
    if not CFG.BigLuckGhost then destroyGhost(); return end
    if not (bl.ghost and bl.ghost.Parent) then return end
    local age=os.clock()-(bl.ghostAt or 0)
    if age>=1.0 then
        destroyGhost()
        return
    end
    applyGhostAlpha(age) -- linear 1s fade
end

-- ===== own-car impact ghost at contact point (for silent chase) =====
do
    local OWN_BASE_T=0.78
    local OWN_COLOR=Color3.fromRGB(120,235,255)
    local OWN_EDGE=Color3.fromRGB(255,255,255)
    local OWN_MAX_PARTS=64

    destroyOwnGhost=function()
        if bl.ownGhostBoxes then
            for i=#bl.ownGhostBoxes,1,-1 do pcall(function() bl.ownGhostBoxes[i]:Destroy() end) end
        end
        bl.ownGhostBoxes={}
        if bl.ownGhost then pcall(function() bl.ownGhost:Destroy() end) end
        bl.ownGhost=nil; bl.ownGhostHL=nil; bl.ownGhostParts={}; bl.ownGhostModel=nil; bl.ownGhostAt=0
    end

    applyOwnGhostAlpha=function(alpha)
        if not (bl.ownGhost and bl.ownGhost.Parent) then return end
        alpha=math.clamp(alpha or 0,0,1)
        local partT=OWN_BASE_T+(1-OWN_BASE_T)*alpha
        local ps=bl.ownGhostParts or {}
        for i=1,#ps do
            local d=ps[i].dst
            if d and d.Parent then pcall(function() d.Transparency=partT end) end
        end
        local hl=bl.ownGhostHL
        if hl and hl.Parent then
            pcall(function()
                hl.FillTransparency=0.75+0.25*alpha
                hl.OutlineTransparency=alpha
            end)
        end
        local boxes=bl.ownGhostBoxes or {}
        for i=1,#boxes do
            local b=boxes[i]
            if b and b.Parent then pcall(function() b.Transparency=0.02+0.98*alpha end) end
        end
    end

    local function buildOwnGhost(veh)
        destroyOwnGhost()
        local model=veh.Model
        local root=veh.Root or (model and SA.vehicleRoot(model))
        if not (model and root) then return end
        local folder=ensureGhostFolder()
        local cands={}
        for _,d in ipairs(model:GetDescendants()) do
            if d:IsA("BasePart") and d.Transparency<1 then
                local sz=d.Size
                local vol=sz.X*sz.Y*sz.Z
                if vol>0.05 then cands[#cands+1]={p=d,vol=vol} end
            end
        end
        table.sort(cands,function(a,b) return a.vol>b.vol end)
        if #cands>OWN_MAX_PARTS then for i=#cands,OWN_MAX_PARTS+1,-1 do cands[i]=nil end end
        if #cands==0 then return end
        local ghost=Instance.new("Model"); ghost.Name="SA7_OwnImpactGhost"; ghost.Parent=folder
        local hl=Instance.new("Highlight")
        hl.Name="SA7_OwnImpactHL"
        hl.Adornee=ghost
        hl.FillColor=OWN_COLOR; hl.FillTransparency=0.75
        hl.OutlineColor=OWN_EDGE; hl.OutlineTransparency=0.0
        hl.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop
        hl.Enabled=true; hl.Parent=ghost
        local rootCF=root.CFrame
        local parts,boxes={},{}
        for i=1,#cands do
            local src=cands[i].p
            local ok,dst=pcall(function() return src:Clone() end)
            if ok and dst then
                for _,c in ipairs(dst:GetChildren()) do
                    if c:IsA("Script") or c:IsA("LocalScript") or c:IsA("ModuleScript")
                        or c:IsA("JointInstance") or c:IsA("WeldConstraint")
                        or c:IsA("Constraint") or c:IsA("Explosion") then
                        pcall(function() c:Destroy() end)
                    end
                end
                local rel=rootCF:Inverse()*src.CFrame
                dst.Anchored=true; dst.CanCollide=false; dst.CanQuery=false; dst.CanTouch=false
                dst.CastShadow=false; dst.Massless=true
                dst.Transparency=OWN_BASE_T; dst.Color=OWN_COLOR; dst.Material=Enum.Material.Neon
                dst.Name="I_"..src.Name; dst.Parent=ghost
                parts[#parts+1]={src=src,dst=dst,rel=rel}
                local box=Instance.new("SelectionBox")
                box.Name="SA7_OwnImpactLine"; box.Adornee=dst
                box.Color3=OWN_EDGE; box.LineThickness=0.04
                box.SurfaceTransparency=1; box.Transparency=0.02; box.Parent=Workspace
                boxes[#boxes+1]=box
            end
        end
        bl.ownGhost=ghost; bl.ownGhostHL=hl; bl.ownGhostModel=model
        bl.ownGhostParts=parts; bl.ownGhostBoxes=boxes; bl.ownGhostAt=0
        applyOwnGhostAlpha(0)
    end

    local function spawnImpactFlash(pos)
        local folder=ensureGhostFolder()
        local f=Instance.new("Part")
        f.Name="SA7_ImpactFlash"
        f.Shape=Enum.PartType.Ball
        f.Anchored=true; f.CanCollide=false; f.CanQuery=false; f.CanTouch=false; f.CastShadow=false
        f.Material=Enum.Material.Neon
        f.Color=Color3.fromRGB(255,238,250)
        f.Size=Vector3.new(3,3,3); f.CFrame=CFrame.new(pos); f.Transparency=0.05
        f.Parent=folder
        pcall(function()
            local tw=TweenService:Create(f,TweenInfo.new(0.28,Enum.EasingStyle.Quad,Enum.EasingDirection.Out),{Size=Vector3.new(13,13,13),Transparency=1})
            tw:Play()
        end)
        task.delay(0.34,function() if f.Parent then pcall(function() f:Destroy() end) end end)
    end

    refreshOwnImpact=function(target)
        if not CFG.BigLuckImpactGhost then return end
        local cs=SA.ClientState
        local veh=cs and cs.Vehicle
        if not (veh and veh.Driver and veh.Model and veh.Root and veh.Root.Parent and target and target.Parent) then return end
        if bl.ownGhostModel~=veh.Model or not (bl.ownGhost and bl.ownGhost.Parent) then
            buildOwnGhost(veh)
        end
        if not (bl.ownGhost and bl.ownGhost.Parent) then return end
        local tRoot=SA.vehicleRoot(target) or ((bl.ramRoot and bl.ramRoot.Parent) and bl.ramRoot or nil)
        if not tRoot then return end
        local ownRoot=veh.Root
        local tpos=tRoot.Position
        local ownPos=ownRoot.Position
        local delta=tpos-ownPos
        if delta.Magnitude<0.5 then delta=ownRoot.CFrame.LookVector end
        local dir=delta.Unit
        local radius=5
        pcall(function() local _,size=target:GetBoundingBox(); if size then radius=math.max(size.X,size.Z)*0.5 end end)
        local contact=tpos-dir*(radius+0.6)
        local ownLen=math.max(ownRoot.Size.Z,ownRoot.Size.X)*0.45
        local gpos=contact-dir*(ownLen+0.2)
        local gcf=CFrame.lookAt(gpos,tpos,Vector3.new(0,1,0))
        local parts=bl.ownGhostParts or {}
        for i=1,#parts do
            local d=parts[i].dst
            if d and d.Parent then
                pcall(function() d.CFrame=gcf*parts[i].rel end)
            end
        end
        bl.ownGhostAt=os.clock()
        applyOwnGhostAlpha(0)
        local now=os.clock()
        if now-(bl.lastImpactFlash or 0)>0.07 then
            bl.lastImpactFlash=now
            pcall(spawnImpactFlash,contact)
        end
        local rel=tRoot.CFrame:PointToObjectSpace(ownPos)
        local side
        if math.abs(rel.X)>math.abs(rel.Z) then side=rel.X>0 and "right" or "left"
        else side=rel.Z>0 and "back" or "front" end
        bl.impacts=(bl.impacts or 0)+1
        if bl.impacts<=3 or bl.impacts%30==0 then
            SA.log("bigluck impact#"..bl.impacts.." -> "..tostring(target.Name).." side="..side)
        end
    end
end

local function hasDownedEnemy(tpos)
    for _,pl in ipairs(Players:GetPlayers()) do
        if pl~=LP and not SA.isAlly(pl) then
            local ch=pl.Character
            local hum=ch and ch:FindFirstChildOfClass("Humanoid")
            local hrp=ch and ch:FindFirstChild("HumanoidRootPart")
            if ch and hum and hrp and hum.Health>0 then
                local downed=ch:GetAttribute("Downed")==true or hum:GetAttribute("Downed")==true
                if downed and (hrp.Position-tpos).Magnitude<=90 then return pl end
            end
        end
    end
    return nil
end

local function silentShot(entry,baseOrigin)
    local shot=math.max((bl.packetShot or 0)+1,(state.lastShotIndex or 0)+1)
    bl.packetShot=shot
    local shift=motion.getShift and motion.getShift() or Vector3new(0,0,0)
    local args=Net.buildVehicleArgs(entry.hit,baseOrigin,shot,shift)
    if not args then return false end
    Net.setAimFromDir(args[13])
    Net.sendAim(Net.lastAimPitch or 0)
    local ok=Net.sendVehicleShot(args)
    return ok
end

local function flingVehicle(model)
    local sync=SA.SyncState
    if not (sync and sync.FireServer and model and model.Parent) then return end
    local root=SA.vehicleRoot(model)
    if not root then return end
    local base=root.CFrame
    local dir=base.Position-(ownPos() or base.Position)
    if dir.Magnitude<1 then dir=Vector3new(0,0,-1) end
    local out=(dir.Unit+Vector3new((math.random()*2-1)*0.8,0.9+math.random()*0.8,(math.random()*2-1)*0.8)).Unit
    local fc=CFrameNew(base.Position+out*(8+math.random()*10))*base.Rotation*CFrame.Angles(math.rad(math.random()*180),math.rad(math.random()*360),math.rad(math.random()*180))
    local lv=out*(260+math.random()*220)
    local av=Vector3new((math.random()*2-1)*140,(math.random()*2-1)*240,(math.random()*2-1)*140)
    pcall(function() sync:FireServer(model,fc,lv,av,Workspace:GetServerTimeNow()) end)
end

-- ===== ray corridor + heading controller =====
local function makeRayParams(ownModel,targetModel)
    local ok,rp=pcall(function()
        local p=RaycastParams.new()
        local exclude={}
        if ownModel then exclude[#exclude+1]=ownModel end
        if targetModel then exclude[#exclude+1]=targetModel end
        local ch=LP.Character
        if ch then exclude[#exclude+1]=ch end
        for _,fxName in ipairs({"SA7_PathFX","SA7_GhostFX"}) do
            local fx=Workspace and Workspace:FindFirstChild(fxName)
            if fx then exclude[#exclude+1]=fx end
        end
        local okF=pcall(function() p.FilterType=Enum.RaycastFilterType.Exclude end)
        if not okF then pcall(function() p.FilterType=Enum.RaycastFilterType.Blacklist end) end
        p.FilterDescendantsInstances=exclude
        p.RespectCanCollide=true
        return p
    end)
    return ok and rp or nil
end

local function clearLine(pos,dir,length,rp)
    if not (Workspace and Workspace.Raycast and rp) then return true end
    local ok,hit=pcall(function()
        return Workspace:Raycast(pos+Vector3new(0,3,0),dir*length,rp)
    end)
    if not ok then return true end
    return hit==nil
end

local function corridorClear(pos,dir,length,rp)
    if not clearLine(pos,dir,length,rp) then return false end
    local perp=Vector3new(-dir.Z,0,dir.X)
    for _,off in ipairs({-4,4}) do
        if not clearLine(pos+perp*off,dir,length,rp) then return false end
    end
    return true
end

local function rotateDir(dir,deg)
    local r=math.rad(deg)
    local c,s=math.cos(r),math.sin(r)
    return Vector3new(dir.X*c-dir.Z*s,0,dir.X*s+dir.Z*c)
end

local function smoothDir(cur,want,maxDeg)
    if not cur then return want end
    local dot=cur.X*want.X+cur.Z*want.Z
    if dot>0.9999 then return want end
    dot=math.max(-1,math.min(1,dot))
    local ang=math.acos(dot)
    local lim=math.rad(maxDeg or 7)
    if ang<=lim then return want end
    local cross=cur.X*want.Z-cur.Z*want.X
    local sign=(cross>=0) and 1 or -1
    return rotateDir(cur,(maxDeg or 7)*sign)
end

local AVOID_ANGLES={20,35,50,65,80,100,120,140,160,180}
local function chooseAvoidSide(pos,dir,rp,probe)
    local function score(side)
        local s=0
        for i=1,#AVOID_ANGLES do
            local a=AVOID_ANGLES[i]
            if corridorClear(pos,rotateDir(dir,a*side),math.min(probe,16),rp) then s=s+(1/a) end
        end
        return s
    end
    local sl=score(1); local sr=score(-1)
    if sl>sr+0.01 then return 1 end
    if sr>sl+0.01 then return -1 end
    return bl.avoidSide or 1
end

local function chooseAvoidDir(pos,dir,side,rp,probe)
    local best=bl.avoidAngle or 35
    local list={}
    for i=1,#AVOID_ANGLES do
        local a=AVOID_ANGLES[i]
        list[#list+1]={a=a,d=math.abs(a-best)}
    end
    table.sort(list,function(x,y) return x.d<y.d end)
    for i=1,#list do
        local a=list[i].a
        local d=rotateDir(dir,a*side)
        if corridorClear(pos,d,math.min(probe,20),rp) then
            bl.avoidAngle=a
            return d,a
        end
    end
    return nil,nil
end

local function resetSteer()
    bl.steerDir=nil; bl.avoiding=false; bl.avoidSide=1; bl.avoidAngle=35
    bl.avoidHoldUntil=0; bl.clearSince=0; bl.probeAt=0; bl.probeBlocked=false
end

-- ===== simple 3D visual (one path line + one forward ray) =====
local PATHFX_NAME="SA7_PathFX"
local PATH_COL=Color3.fromRGB(120,215,255)
local RAY_OK_COL=Color3.fromRGB(110,255,180)
local RAY_BLOCK_COL=Color3.fromRGB(255,90,110)
local pathFx={folder=nil,segs={},count=0,lastAt=0}
local function hideSeg(p) if p then pcall(function() p.Transparency=1 end) end end
local function ensurePathFxFolder()
    local f=Workspace:FindFirstChild(PATHFX_NAME)
    if not f then
        f=Instance.new("Folder"); f.Name=PATHFX_NAME; f.Parent=Workspace
    end
    pathFx.folder=f
    return f
end
local function getPathSeg(i)
    ensurePathFxFolder()
    local p=pathFx.segs[i]
    if not p or not p.Parent then
        p=Instance.new("Part")
        p.Name="SA7PathSeg"..i; p.Anchored=true; p.CanCollide=false
        p.CastShadow=false; p.Massless=true; p.Material=Enum.Material.Neon
        p.Transparency=1
        pcall(function() p.CanQuery=false end)
        p.Parent=pathFx.folder
        pathFx.segs[i]=p
    end
    return p
end
local function drawSeg(i,a,b,col,transp,thick)
    local p=getPathSeg(i)
    local d=b-a
    local len=d.Magnitude
    if len<0.25 then hideSeg(p); return end
    p.Size=Vector3new(thick or 0.08,thick or 0.08,len)
    p.CFrame=CFrame.lookAt((a+b)*0.5,b)
    p.Color=col; p.Transparency=transp or 0.4
end
local function hidePathVis()
    local segs=pathFx.segs or {}
    for i=1,#segs do hideSeg(segs[i]) end
    pathFx.count=0
end
local function updatePathVis(pos,tp,directDir,chosenDir,mode,blocked,dist)
    if not (CFG.Enabled and CFG.BigLuck and CFG.BigLuckChase and not CFG.BigLuckSilentChase and CFG.BigLuckPath and CFG.BigLuckPathVis) then
        hidePathVis(); return
    end
    local now=os.clock()
    if now-(pathFx.lastAt or 0)<0.08 then return end
    pathFx.lastAt=now
    local base=pos+Vector3new(0,2.8,0)
    local idx=0
    if mode~="direct" and chosenDir then
        idx=idx+1
        local len=math.min(math.max(dist or 10,3),20)
        drawSeg(idx,base,base+chosenDir*len,PATH_COL,0.42,0.08)
    end
    if directDir then
        idx=idx+1
        local origin=base+Vector3new(0,0.8,0)
        local len=math.min(math.max((dist or 12)+1,6),24)
        drawSeg(idx,origin,origin+directDir*len,blocked and RAY_BLOCK_COL or RAY_OK_COL,0.32,0.06)
    end
    local old=pathFx.count or 0
    for i=idx+1,old do hideSeg(pathFx.segs[i]) end
    pathFx.count=idx
end

-- ===== main BigLuck target + FX loop =====
SA.loop(0.05,function()
    if not (CFG.Enabled and CFG.BigLuck) then
        if bl.target then SA.log("bigluck OFF") end
        bl.target=nil; bl.targetRoot=nil; bl.targetHit=nil; bl.targetCF=nil; bl.targetHitPos=nil
        bl.targetDist=1e9; bl.ramming=false; bl.silentMode=false; bl.waitingFinish=false; bl.multiOffAt=nil
        bl.silentChaseLogged=false
        resetSteer(); hidePathVis()
        destroyGhost(); if destroyOwnGhost then destroyOwnGhost() end
        return
    end
    if not CFG.BigLuckImpactGhost and bl.ownGhost and destroyOwnGhost then destroyOwnGhost() end
    local silentChase=CFG.BigLuckSilentChase and true or false
    if silentChase~=bl.silentChaseLogged then
        bl.silentChaseLogged=silentChase
        SA.log(silentChase and "bigluck silent chase ON" or "bigluck silent chase OFF")
    end
    updateGhost()
    local origin=ownPos()
    if not origin then return end
    local now=os.clock()
    local list=SA.vehicleList(origin)
    bl.enemyCount=#list
    local t=bl.target
    if t then
        local dead=(not t.Parent) or t:GetAttribute("Destroyed")==true or SA.vehicleIsFriendly(t)
        if not dead then
            local hp=tonumber(t:GetAttribute("Health"))
            if hp and hp<=0 then dead=true end
        end
        if dead then
            SA.log("bigluck destroyed/lost -> "..tostring(t.Name))
            bl.target=nil; bl.targetRoot=nil; bl.targetHit=nil; bl.targetCF=nil; bl.targetHitPos=nil
            bl.targetDist=1e9; resetSteer(); t=nil
        elseif bl.targetRoot and bl.targetRoot.Parent then
            local q=bl.targetRoot.Position
            local ddx,ddz=q.X-origin.X,q.Z-origin.Z
            bl.targetDist=math.sqrt(ddx*ddx+ddz*ddz)
        end
    end
    if (not t) or (now-(bl.lastSelect or 0))>0.15 then
        bl.lastSelect=now
        local e=list[1]
        if e then
            local curDist=tonumber(bl.targetDist) or 1e9
            local switch=(t~=e.model) and ((not t) or (e.d+35<curDist) or (curDist>e.d*1.6))
            if switch then
                if t then SA.log("bigluck switch -> "..e.model.Name) end
                bl.target=e.model; bl.targetRoot=e.root; bl.targetHit=e.hit; bl.targetDist=e.d
                resetSteer(); t=e.model; bl.nextRam=0; bl.noTargetLogged=false
                SA.log("bigluck target -> "..t.Name.." dist="..string.format("%.0f",e.d or 0))
            elseif t==e.model then
                bl.targetRoot=e.root; bl.targetHit=e.hit; bl.targetDist=e.d
            end
        else
            if t and not bl.noTargetLogged then
                bl.noTargetLogged=true
                SA.log("bigluck target lost -> "..tostring(t.Name).." (no occupied in range)")
            end
            bl.target=nil; bl.targetRoot=nil; bl.targetHit=nil; bl.targetCF=nil; bl.targetHitPos=nil
            bl.targetDist=1e9; resetSteer(); t=nil
        end
    end
    local multi=#list>=2
    if multi then
        bl.multiOffAt=nil
        if not bl.silentMode then bl.silentMode=true; SA.log("bigluck silent mode ON count="..#list) end
    elseif bl.silentMode then
        if not bl.multiOffAt then bl.multiOffAt=now+1.0 end
        if now>=bl.multiOffAt then bl.silentMode=false; bl.multiOffAt=nil; SA.log("bigluck silent mode OFF") end
    end
    if not t then bl.ramming=false; updateGhost(); return end
    if not bl.targetRoot or not bl.targetRoot.Parent then bl.targetRoot=SA.vehicleRoot(t) end
    if not bl.targetHit or not bl.targetHit.Parent then bl.targetHit=SA.vehicleAimPart(t) end
    local root=bl.targetRoot or SA.vehicleRoot(t)
    local hit=bl.targetHit or SA.vehicleAimPart(t)
    if root then bl.targetCF=root.CFrame end
    bl.targetHitPos=hit and hit.Position or (root and root.Position)
    -- BigLuckAll: rotate auxiliary ram/fling target at 0.6s; chase/ghost/impact stay on stable primary target
    local ramModel,ramRoot,ramHit=t,root,hit
    if CFG.BigLuckAll and #list>1 then
        if now>=(bl.nextAllIdx or 0) then
            bl.nextAllIdx=now+0.6
            bl.ramIdx=((bl.ramIdx or 0)%#list)+1
        end
        local idx=math.max(1,math.min(bl.ramIdx or 1,#list))
        local e=list[idx]
        if e then ramModel,ramRoot,ramHit=e.model,e.root,e.hit end
    end
    bl.ramModel=ramModel; bl.ramRoot=ramRoot; bl.ramHit=ramHit
    bl.ramCF=ramRoot and ramRoot.CFrame or bl.targetCF
    local tpos=(root and root.Position) or origin
    local downed=hasDownedEnemy(tpos)
    if downed then
        if not bl.waitingFinish then bl.waitingFinish=true; SA.log("bigluck wait finish -> "..tostring(downed.Name)) end
    elseif bl.waitingFinish then
        bl.waitingFinish=false; bl.nextRam=0; SA.log("bigluck resume ram")
    end
    -- silent shots at non-primary occupied vehicles
    if multi and bl.silentMode then
        local prate=math.max(10,(tonumber(CFG.BigLuckRate) or 12)*3)
        if now>=(bl.nextSilent or 0) then
            bl.nextSilent=now+1/prate
            local extras={}
            for _,e in ipairs(list) do if e.model~=t then extras[#extras+1]=e end end
            if #extras>0 then
                bl.silentIdx=(bl.silentIdx or 0)+1
                local e=extras[((bl.silentIdx-1)%#extras)+1]
                local ch=LP.Character
                local hd=ch and (ch:FindFirstChild("Head") or ch:FindFirstChild("HumanoidRootPart"))
                local baseOrigin=hd and hd.Position or origin
                if silentShot(e,baseOrigin) then
                    bl.silentShots=(bl.silentShots or 0)+1
                    if bl.silentShots<=3 or bl.silentShots%50==0 then
                        SA.log("bigluck silent shot#"..bl.silentShots.." -> "..e.model.Name.." (round "..tostring(bl.silentIdx).."/"..tostring(#extras)..")")
                    end
                end
            end
        end
    end
    bl.ramming=(not bl.waitingFinish)
    if bl.ramming then
        local rate=math.max(1,tonumber(CFG.BigLuckRate) or 12)
        if now>=(bl.nextRam or 0) then
            bl.nextRam=now+1/rate
            if not CFG.BigLuckFlingAll then pcall(flingVehicle,ramModel) end
            pcall(refreshGhost,t)
            pcall(refreshOwnImpact,t)
            bl.rams=(bl.rams or 0)+1
            if bl.rams<=3 or bl.rams%20==0 then SA.log("bigluck ram#"..bl.rams.." -> "..tostring(t and t.Name)) end
        end
        if CFG.BigLuckFlingAll and #list>0 then
            local frate=math.max(1,tonumber(CFG.BigLuckFlingRate) or 8)
            if now>=(bl.nextFlingAll or 0) then
                bl.nextFlingAll=now+1/frate
                for i=1,#list do pcall(flingVehicle,list[i].model) end
                bl.flingAll=(bl.flingAll or 0)+1
                if bl.flingAll<=3 or bl.flingAll%50==0 then SA.log("bigluck fling all#"..bl.flingAll.." count="..#list) end
            end
        end
    end
end)

-- ===== local homing chase: smooth corridor controller with committed avoidance =====
SA.loop(0.02,function()
    if not (CFG.Enabled and CFG.BigLuck and CFG.BigLuckChase and not CFG.BigLuckSilentChase) then return end
    local bl=SA.bigluck
    if not (bl and bl.ramming and bl.target and bl.target.Parent) then return end
    local cs=SA.ClientState
    local veh=cs and cs.Vehicle
    local root=veh and veh.Driver and veh.Root
    if not (root and root.Parent) then return end
    local tRoot=bl.targetRoot or SA.vehicleRoot(bl.target)
    if not (tRoot and tRoot.Parent) then return end
    local tp=tRoot.Position
    local pos=root.Position
    local dx,dz=tp.X-pos.X,tp.Z-pos.Z
    local dist=math.sqrt(dx*dx+dz*dz)
    if dist<0.5 then return end
    local now=os.clock()
    local directDir=Vector3new(dx/dist,0,dz/dist)
    local dir=directDir
    local mode="direct"
    local directBlocked=false
    local speed=tonumber(CFG.BigLuckSpeed) or 180
    local ownModel=veh.Model or root.Parent
    local rp=makeRayParams(ownModel,bl.target)
    local probe=math.min(26,math.max(6,dist-1))
    if CFG.BigLuckPath and dist>9 then
        local gap=math.max(0.02,math.min(0.09,8/math.max(speed,1)))
        if now>=(bl.probeAt or 0) then
            bl.probeAt=now+gap
            bl.probeBlocked=not corridorClear(pos,directDir,probe,rp)
        end
        directBlocked=bl.probeBlocked and true or false
        if directBlocked then
            bl.clearSince=0
            if not bl.avoiding then
                bl.avoiding=true
                bl.avoidSide=chooseAvoidSide(pos,directDir,rp,probe)
                bl.avoidAngle=35
                bl.avoidHoldUntil=now+0.35
            end
            local ad,ang=chooseAvoidDir(pos,directDir,bl.avoidSide or 1,rp,probe)
            if ad then
                dir=ad; mode="avoid"
                bl.avoidHoldUntil=now+0.35
            elseif now>=(bl.avoidHoldUntil or 0) then
                bl.avoidSide=-(bl.avoidSide or 1)
                bl.avoidAngle=35
                bl.avoidHoldUntil=now+0.5
                ad,ang=chooseAvoidDir(pos,directDir,bl.avoidSide,rp,probe)
                if ad then dir=ad; mode="avoid" else mode="blocked" end
            else
                mode="blocked"
            end
        else
            if bl.avoiding then
                if (bl.clearSince or 0)==0 then bl.clearSince=now end
                if now-(bl.clearSince or 0)>=0.3 then
                    bl.avoiding=false; bl.clearSince=0; bl.avoidAngle=35
                end
            end
            mode="direct"
        end
    end
    if CFG.BigLuckPath and mode~="blocked" then
        local maxTurn=(dist<45) and 14 or 7
        dir=smoothDir(bl.steerDir,dir,maxTurn)
        bl.steerDir=dir
    end
    if CFG.BigLuckPathVis then
        pcall(updatePathVis,pos,tp,directDir,dir,mode,directBlocked,dist)
    end
    if mode=="blocked" then
        state.bigLuckBlocked=(state.bigLuckBlocked or 0)+1
        if state.bigLuckBlocked<=3 or state.bigLuckBlocked%100==0 then
            SA.log("bigluck blocked -> hold #"..state.bigLuckBlocked.." dist="..string.format("%.0f",dist))
        end
        pcall(function() root.AssemblyLinearVelocity=Vector3new(0,0,0) end)
        return
    end
    if mode=="avoid" then
        state.bigLuckAvoid=(state.bigLuckAvoid or 0)+1
        if state.bigLuckAvoid<=3 or state.bigLuckAvoid%100==0 then
            SA.log("bigluck avoid#"..state.bigLuckAvoid.." dist="..string.format("%.0f",dist))
        end
    end
    local stepCap=speed*0.02
    if dist<25 then stepCap=math.min(stepCap,math.max(1.5,dist*0.35)) end
    local step=math.min(stepCap,math.max(0,dist-1.5))
    local ny=SA.motion and SA.motion.lockY or pos.Y
    local newPos=Vector3new(pos.X+dir.X*step,ny,pos.Z+dir.Z*step)
    local aimPos=tp
    if mode~="direct" then aimPos=Vector3new(pos.X+dir.X*14,ny,pos.Z+dir.Z*14) end
    local look=CFrame.lookAt(newPos,aimPos)
    pcall(function()
        root.CFrame=look
        root.AssemblyLinearVelocity=dir*math.max(speed,math.min(dist*6,320))
        root.AssemblyAngularVelocity=Vector3new(0,0,0)
    end)
    state.bigLuckChase=(state.bigLuckChase or 0)+1
    if state.bigLuckChase<=2 or state.bigLuckChase%300==0 then
        SA.log("bigluck chase dist="..string.format("%.0f",dist).." speed="..tostring(speed).." mode="..mode)
    end
end)

local pathVisState=false
SA.loop(0.15,function()
    local on=CFG.Enabled and CFG.BigLuck and CFG.BigLuckChase and not CFG.BigLuckSilentChase and CFG.BigLuckPath and CFG.BigLuckPathVis
    if on~=pathVisState then
        pathVisState=on
        SA.log("bigluck pathvis "..(on and "ON" or "OFF"))
    end
    if not on then hidePathVis() end
end)

SA.addCleanup(function()
    hidePathVis()
    local f=pathFx.folder
    pathFx.segs={}; pathFx.folder=nil
    if f then pcall(function() f:Destroy() end) end
    destroyGhost()
    if destroyOwnGhost then destroyOwnGhost() end
    bl.target=nil; bl.targetRoot=nil; bl.targetHit=nil; bl.targetCF=nil; bl.targetHitPos=nil
    bl.ramming=false; bl.waitingFinish=false; bl.ramModel=nil; bl.ramRoot=nil
    resetSteer()
end)
SA.log("bigluck ready")

end
__SA_OPEN_4_40_bigluck()

local function __SA_OPEN_5_50_combat()
-- SA7 Combat: weapon patch, auto fire, aim spoof, reload/switch, tracer, sounds, stats
local SA=((getgenv and getgenv()) or _G).SA
if not SA then return end
local CFG=SA.CFG
local state=SA.state
local LP=SA.LP
local Workspace=SA.Workspace
local UIS=SA.svc.UIS
local ClientState=SA.ClientState
local Controls=SA.Controls
local WeaponData=SA.WeaponData
local Net=SA.net
local NetLag=SA.NetLag
local Fire=SA.Fire
local AimState,AimFlag=SA.AimState,SA.AimFlag
local G=(getgenv and getgenv()) or _G

-- ===== weapon data patch (fire rate / reload / handling) =====
local OGF=G.__SA_ORIG_FIRE or {}
local OGA=G.__SA_ORIG_AMMO or {}
local OGH=G.__SA_ORIG_HANDLING or {}
local HIP_FOV=70
G.__SA_ORIG_FIRE=OGF; G.__SA_ORIG_AMMO=OGA; G.__SA_ORIG_HANDLING=OGH
local patchedFire,patchedAmmo=0,0
local function applyWeapons()
    if not WeaponData then return end
    patchedFire,patchedAmmo=0,0
    local mult=tonumber(CFG.FireRateMult) or 1
    local rt=tonumber(CFG.ReloadTimeValue) or 0.05
    for name,wd in pairs(WeaponData) do
        if type(wd)=="table" then
            if type(wd.Fire)=="table" then
                local src=OGF[name] or wd.Fire
                if not OGF[name] then OGF[name]=src end
                local baseRPM=src.RPM
                local c={}
                for k,v in pairs(src) do c[k]=v end
                c.__sa=true; c.__origRPM=baseRPM
                if type(baseRPM)=="number" and baseRPM>0 then
                    c.RPM=baseRPM*(mult>0 and mult or 1)
                    if type(src.FireRate)=="number" then c.FireRate=src.FireRate/(mult>0 and mult or 1) end
                    if CFG.SilentSwitch then c.SwapCooldown=nil end
                    local ok=pcall(function() wd.Fire=c end)
                    if ok then patchedFire=patchedFire+1 end
                end
            end
            if type(wd.Handling)=="table" then
                if not OGH[name] then OGH[name]=wd.Handling end
                if CFG.SilentNoAim then
                    local src=OGH[name]
                    local c={}
                    for k,v in pairs(src) do c[k]=v end
                    c.AimFOV=HIP_FOV
                    pcall(function() wd.Handling=c end)
                else
                    pcall(function() wd.Handling=OGH[name] end)
                end
            end
            if type(wd.Ammo)=="table" then
                local src=wd.Ammo
                local baseReload=(src.__sa and src.__origReload) or src.ReloadTime
                if not OGA[name] then OGA[name]=src end
                local c={}
                for k,v in pairs(src) do c[k]=v end
                c.__sa=true; c.__origReload=baseReload
                c.ReloadTime=CFG.InstantReload and rt or baseReload
                local ok=pcall(function() wd.Ammo=c end)
                if ok then patchedAmmo=patchedAmmo+1 end
            end
        end
    end
    SA.log("weaponPatch fire="..patchedFire.." ammo="..patchedAmmo.." mult="..tostring(mult))
end
SA.applyWeapons=applyWeapons
applyWeapons()

-- 真正禁用游戏内置 AimAssist（导出的 Weapons/AimAssist 模块 Step 返回 0 强度）
local AimAssist,origAimStep=nil,nil
pcall(function()
    local W=SA.RS:WaitForChild("Weapons",10)
    local mod=W and W:WaitForChild("AimAssist",10)
    if mod then
        local ok,m=pcall(function() return require(mod) end)
        if ok and type(m)=="table" and type(m.Step)=="function" then
            AimAssist=m; origAimStep=m.Step
            m.Step=function(...)
                if CFG.Enabled and CFG.DisableGameAimAssist then return 1,0,0 end
                return origAimStep(...)
            end
        end
    end
end)
SA.addCleanup(function() if AimAssist and origAimStep then AimAssist.Step=origAimStep end end)

-- ===== tracer / hit feedback =====
local tracerFolder=nil
SA.tracerFolder=nil
local function ensureTracerFolder()
    if tracerFolder and tracerFolder.Parent then SA.tracerFolder=tracerFolder; return tracerFolder end
    local f=Instance.new("Folder"); f.Name="SA_Tracers"; f.Parent=Workspace
    tracerFolder=f; SA.tracerFolder=f
    return f
end
SA.ensureTracerFolder=ensureTracerFolder
local function spawnTracer(from3,to3)
    if CFG.Tracer and CFG.LaserFX and SA.fx and SA.fx.spawnLaser then
        local ok,handled=pcall(SA.fx.spawnLaser,from3,to3)
        if ok and handled then return end
    end
    local d=to3-from3
    local dist=d.Magnitude
    if dist<1 then return end
    local dir=d/dist
    local startPos=from3+dir*math.min(1.5,dist*0.1)
    local width=math.max(0.08,(tonumber(CFG.TracerWidth) or 3)*0.09)
    local life=math.max(0.1,tonumber(CFG.TracerLife) or 1.0)
    local folder=ensureTracerFolder()
    local p0=Instance.new("Part")
    p0.Anchored=true; p0.CanCollide=false; p0.CanQuery=false; p0.CanTouch=false
    p0.Transparency=1; p0.Size=Vector3.new(0.2,0.2,0.2); p0.CFrame=CFrame.new(startPos); p0.Parent=folder
    local p1=Instance.new("Part")
    p1.Anchored=true; p1.CanCollide=false; p1.CanQuery=false; p1.CanTouch=false
    p1.Transparency=1; p1.Size=Vector3.new(0.2,0.2,0.2); p1.CFrame=CFrame.new(to3); p1.Parent=folder
    local a0=Instance.new("Attachment"); a0.Parent=p0
    local a1=Instance.new("Attachment"); a1.Parent=p1
    local beam=Instance.new("Beam")
    beam.Attachment0=a0; beam.Attachment1=a1
    beam.Color=ColorSequence.new(Color3.fromRGB(0,255,210))
    beam.Width0=width; beam.Width1=width*0.5
    beam.FaceCamera=true; beam.LightEmission=1; beam.LightInfluence=0; beam.Brightness=3
    beam.Transparency=NumberSequence.new(0)
    beam.Parent=p0
    task.delay(life,function()
        task.spawn(function()
            for i=1,4 do
                task.wait(0.05)
                pcall(function() beam.Transparency=NumberSequence.new(i/4) end)
            end
        end)
        task.delay(0.25,function()
            pcall(function() p0:Destroy() end); pcall(function() p1:Destroy() end)
        end)
    end)
end
local watch={}
local function onShot(tp,origin,aim,impact)
    state.shots=(state.shots or 0)+1
    state.hitAt=os.clock()
    if CFG.Tracer then spawnTracer(origin,impact or aim) end
    if CFG.ShotSound then pcall(SA.playCue,1.35,0.45) end
    if tp and tp.Character then
        local hum=tp.Character:FindFirstChildOfClass("Humanoid")
        if hum then watch[tp]={hum=hum,until_=os.clock()+2.5} end
    end
end
SA.onShot=onShot
SA.loop(0.1,function()
    local now=os.clock()
    for pl,w in pairs(watch) do
        if now>w.until_ or not w.hum or w.hum.Parent==nil then
            watch[pl]=nil
        elseif w.hum.Health<=0 then
            watch[pl]=nil
            state.kills=(state.kills or 0)+1
            state.lastKill=pl.Name
            if CFG.HitSound then pcall(SA.playCue,2.0,0.55) end
            if SA.emit then pcall(SA.emit,"kill",pl) end
            if CFG.KillNotify then SA.notify("击杀",pl.Name) end
        end
    end
end)

-- ===== input press helpers =====
local pressingFire,pressingAim=false,false
local silentAimingHeld=false
local function setPress(fireOn,aimOn)
    if aimOn~=pressingAim then
        pressingAim=aimOn
        if Controls then pcall(function() Controls.Press("Aim",aimOn,false) end) end
    end
    if fireOn~=pressingFire then
        pressingFire=fireOn
        if Controls then pcall(function() Controls.Press("Fire",fireOn,false) end) end
    end
end
SA.setPress=setPress
SA.combat={pressingFire=false,pressingAim=false}
function SA.combat.sync() SA.combat.pressingFire=pressingFire; SA.combat.pressingAim=pressingAim end
SA.addCleanup(function() setPress(false,false) end)

-- ===== weapon tool helpers =====
local switchState={phase="",tool=nil,back=nil,t0=0,reloadAt=0,sawReload=false,equipped=false,nextTry=0,pressed=false,doneAt=0}
local function ownWeaponTool()
    local ch=LP.Character
    if not ch then return nil end
    for _,t in ipairs(ch:GetChildren()) do
        if t:IsA("Tool") and t:GetAttribute("Weapon") then return t end
    end
    return nil
end
SA.ownWeaponTool=ownWeaponTool
local lastWeaponData=nil
local defaultWeaponName=nil
for name,wd in pairs(WeaponData or {}) do
    if type(wd)=="table" and wd.Fire and type(wd.Fire.RPM)=="number" then defaultWeaponName=name break end
end
local synthLast,synthShot=0,0
local lastRefresh=0
local function myOrigin()
    local cam=Workspace.CurrentCamera
    if CFG.AntiAim and SA.antiState and SA.antiState.active and cam then return cam.CFrame.Position end
    local ch=LP.Character
    local h=ch and ch:FindFirstChild("Head")
    if h and h:IsA("BasePart") then return h.Position end
    return cam and cam.CFrame.Position or nil
end
local function autoFireStep()
    if switchState.phase~="" then
        if pressingFire or pressingAim then setPress(false,false) end
        return
    end
    if not CFG.Enabled or (not CFG.AutoFire and not CFG.AutoAim) then
        if pressingFire or pressingAim then setPress(false,false) end
        if CFG.SilentNoAim and ClientState and ClientState.Aiming then ClientState.Aiming=false end
        return
    end
    local origin=myOrigin()
    if not origin then return end
    local wt=ownWeaponTool()
    if wt then
        local wn=wt:GetAttribute("Weapon")
        local wd=wn and WeaponData and WeaponData[wn]
        if wd then lastWeaponData=wd end
    end
    local tp=SA.pickTarget(origin)
    local bl=SA.bigluck
    if CFG.BigLuck and bl and bl.target and tp and tp.Character then
        local dch=tp.Character
        local dhum=dch:FindFirstChildOfClass("Humanoid")
        local downed=(dch:GetAttribute("Downed")==true) or (dhum and dhum:GetAttribute("Downed")==true)
        if not downed then tp=nil end
    end
    local now=os.clock()
    if CFG.SilentNoAim and ClientState then
        ClientState.Aiming=(tp~=nil)
        ClientState.LaserFire=false
        silentAimingHeld=(tp~=nil)
    elseif silentAimingHeld then
        silentAimingHeld=false
        if ClientState and not pressingAim then ClientState.Aiming=false end
    end
    if tp then
        local holdCarGod=CFG.AntiCarGod and CFG.CarGodHold and (not CFG.TrueGod) and SA.isCarGod(tp) and not SA.weaponIsRocket()
        local holdGrace=CFG.FinishDowned and CFG.FinishGraceWait and tp.Character and SA.downedGraceRemaining(tp.Character)>0.02
        local wantFire=CFG.AutoFire and (not holdCarGod) and (not holdGrace)
        if CFG.NoGunFire and wantFire and not ownWeaponTool() then
            local wd=lastWeaponData or (defaultWeaponName and WeaponData and WeaponData[defaultWeaponName])
            local baseRPM=600
            if wd and wd.Fire then baseRPM=tonumber(wd.Fire.__origRPM or wd.Fire.RPM) or 600 end
            local rate=baseRPM*(tonumber(CFG.FireRateMult) or 1)
            local interval=60/math.max(1,rate)
            if now-synthLast>=interval then
                synthLast=now; synthShot=synthShot+1
                local cam=Workspace.CurrentCamera
                local camOrigin=(cam and cam.CFrame.Position) or origin
                local camDir=(cam and cam.CFrame.LookVector) or Vector3.new(0,0,-1)
                local placeholder=origin+camDir*10
                pcall(function()
                    NetLag.Out(Fire.FireServer,Fire,origin,camDir,tp.Character,"Head",placeholder,nil,nil,nil,nil,synthShot,camOrigin,camDir,placeholder)
                end)
            end
        end
        local wantAim=(not CFG.SilentNoAim) and (CFG.AutoAim or CFG.AutoFire) and true or false
        if pressingFire~=wantFire or pressingAim~=wantAim then
            setPress(wantFire,wantAim); lastRefresh=now
        elseif now-lastRefresh>(tonumber(CFG.RepressInterval) or 0.12) then
            local lastShot=ClientState and ClientState.LastShot or 0
            if now-lastShot>0.6 then setPress(false,false); setPress(wantFire,wantAim) end
            lastRefresh=now
        end
    else
        if pressingFire or pressingAim then setPress(false,false) end
    end
    SA.combat.pressingFire=pressingFire
    SA.combat.pressingAim=pressingAim
end
SA.combat.autoFireStep=autoFireStep
SA.loop(0,autoFireStep)

-- ===== active aim-state spoof loop =====
SA.loop(0.05,function()
    if not CFG.Enabled or not (CFG.SilentNoAim or CFG.ForceLegal or CFG.TrueGod) then return end
    if not state.target then return end
    local aimPos=SA.targetAimPoint()
    if not aimPos then return end
    local cam=Workspace.CurrentCamera
    if not cam then return end
    local camPos=cam.CFrame.Position
    local shift=SA.motion and SA.motion.getShift and SA.motion.getShift() or Vector3.new(0,0,0)
    camPos=camPos+shift
    local dv=aimPos-camPos
    if dv.Magnitude<0.01 then return end
    local pitch=math.floor(math.deg(math.asin(math.clamp(dv.Unit.Y,-1,1)))+0.5)
    Net.setAimPitch(pitch)
    Net.sendAim(pitch)
    state.aimSpoof=(state.aimSpoof or 0)+1
    if state.aimSpoof<=3 or state.aimSpoof%200==0 then SA.log("aim spoof#"..state.aimSpoof.." pitch="..tostring(pitch)) end
end)

-- ===== silent switch =====
local silentTool=nil
local hiddenSaved={}
local lastSilentEquipAt=0
local function hideSilentTool(tool)
    if not tool then return end
    for _,d in ipairs(tool:GetDescendants()) do
        if d:IsA("BasePart") then
            if hiddenSaved[d]==nil then hiddenSaved[d]=d.LocalTransparencyModifier end
            pcall(function() d.LocalTransparencyModifier=1 end)
        end
    end
end
local function restoreSilentTool()
    for d,old in pairs(hiddenSaved) do
        if d and d.Parent then pcall(function() d.LocalTransparencyModifier=old end) end
    end
    hiddenSaved={}; silentTool=nil
end
SA.restoreSilentTool=restoreSilentTool
SA.loop(0.2,function()
    if not (CFG.Enabled and CFG.SilentSwitch) then
        if silentTool then restoreSilentTool() end
        return
    end
    local ch=LP.Character
    local hum=ch and ch:FindFirstChildOfClass("Humanoid")
    if not (ch and hum) then if silentTool then restoreSilentTool() end; return end
    if hum.SeatPart or hum.Health<=0 or ch:GetAttribute("Downed") then
        if silentTool then restoreSilentTool() end
        return
    end
    local equipped=ownWeaponTool()
    if equipped then
        if silentTool and equipped~=silentTool then restoreSilentTool() end
        if silentTool then hideSilentTool(silentTool) end
        return
    end
    if silentTool then restoreSilentTool() end
    local bp=LP:FindFirstChildOfClass("Backpack")
    if not bp then return end
    local tool=nil
    for _,t in ipairs(bp:GetChildren()) do
        if t:IsA("Tool") and t:GetAttribute("Weapon") and t:GetAttribute("Broken")~=true then
            local ammo=t:GetAttribute("Ammo")
            if type(ammo)~="number" or ammo>0 then tool=t; break end
            if not tool then tool=t end
        end
    end
    if not tool then return end
    local now=os.clock()
    if now-lastSilentEquipAt<0.45 then return end
    lastSilentEquipAt=now
    pcall(function() hum:EquipTool(tool) end)
    if tool.Parent==ch then silentTool=tool; hiddenSaved={}; hideSilentTool(tool) end
end)

-- ===== auto switch + silent reload =====
local reloadHidden={}
local function hideReloadPart(tool)
    if not tool then return end
    pcall(function()
        for _,d in ipairs(tool:GetDescendants()) do
            if d:IsA("BasePart") then
                if reloadHidden[d]==nil then reloadHidden[d]=d.LocalTransparencyModifier end
                d.LocalTransparencyModifier=1
            end
        end
    end)
end
local function restoreReloadHidden()
    for d,old in pairs(reloadHidden) do
        if d and d.Parent then pcall(function() d.LocalTransparencyModifier=old end) end
    end
    reloadHidden={}
end
local function toolAmmo(tool)
    if not tool then return 0,0,0 end
    local name=tool:GetAttribute("Weapon")
    local wd=name and WeaponData and WeaponData[name]
    local mag=tonumber(tool:GetAttribute("MagSize")) or (wd and wd.Ammo and tonumber(wd.Ammo.Mag)) or 0
    local ammo=tonumber(tool:GetAttribute("Ammo"))
    if ammo==nil then ammo=mag end
    local reserve=tool:GetAttribute("Reserve")
    if reserve==nil and wd and wd.Ammo then reserve=tonumber(wd.Ammo.Reserve) end
    return ammo,mag,tonumber(reserve) or 0
end
local function isValidGunTool(t)
    return t and t:IsA("Tool") and t.Parent~=nil and t:GetAttribute("Weapon")~=nil and t:GetAttribute("Broken")~=true
end
local function pressReloadKey()
    if not Controls then return end
    pcall(function() Controls.Press("Reload",true,false) end)
    task.delay(0.05,function() pcall(function() Controls.Press("Reload",false,false) end) end)
end
local function toolReloadWait(tool)
    local name=tool and tool:GetAttribute("Weapon")
    local wd=name and WeaponData and WeaponData[name]
    local rt=wd and wd.Ammo and tonumber(wd.Ammo.ReloadTime) or 1
    return math.clamp(rt,0.05,6)+0.15
end
local function finishReloadSwitch(reason)
    local back=switchState.back
    local ch=LP.Character
    local hum=ch and ch:FindFirstChildOfClass("Humanoid")
    if back and back.Parent and hum and back.Parent~=ch then pcall(function() hum:EquipTool(back) end) end
    switchState.phase=""; switchState.tool=nil; switchState.back=nil
    switchState.sawReload=false; switchState.equipped=false; switchState.pressed=false
    switchState.doneAt=0; switchState.nextTry=0
    restoreReloadHidden()
    if CFG.SilentSwitch then
        local eq=ownWeaponTool()
        if eq then silentTool=eq; hiddenSaved={}; hideSilentTool(eq) end
    end
    if reason then SA.log("silent reload done: "..tostring(reason)) end
end
SA.loop(0.08,function()
    if not (CFG.Enabled and (CFG.AutoSwitch or CFG.SilentReload)) then
        if switchState.phase~="" then finishReloadSwitch("off") end
        return
    end
    local ch=LP.Character
    local hum=ch and ch:FindFirstChildOfClass("Humanoid")
    if not (ch and hum) then if switchState.phase~="" then finishReloadSwitch("nochar") end; return end
    local now=os.clock()
    local seated=(hum.SeatPart~=nil) or hum.Health<=0 or ch:GetAttribute("Downed")==true
    if switchState.phase=="reload" then
        local tool=switchState.tool
        if not tool or not tool.Parent then finishReloadSwitch("toolgone"); return end
        if not switchState.equipped then
            if tool.Parent~=ch then
                if now-switchState.t0>=0.06 then
                    pcall(function() hum:EquipTool(tool) end)
                    if tool.Parent==ch then
                        switchState.equipped=true; switchState.t0=now; switchState.reloadAt=now+0.08
                    end
                end
                return
            else
                switchState.equipped=true; switchState.t0=now; switchState.reloadAt=now+0.08
            end
        end
        if now<switchState.reloadAt then return end
        if ClientState and ClientState.Reloading then switchState.sawReload=true end
        local ammo,mag,reserve=toolAmmo(tool)
        if switchState.sawReload and not (ClientState and ClientState.Reloading) then
            if ammo<=0 and mag>0 then pcall(function() tool:SetAttribute("Ammo",mag) end) end
            finishReloadSwitch(tool.Name); return
        end
        if not switchState.pressed then
            pressReloadKey(); switchState.pressed=true
            switchState.doneAt=now+toolReloadWait(tool); switchState.nextTry=now+0.4
        end
        if now>=switchState.doneAt and not (ClientState and ClientState.Reloading) then
            if ammo<=0 and mag>0 then pcall(function() tool:SetAttribute("Ammo",mag) end) end
            finishReloadSwitch(tool.Name); return
        end
        if now-switchState.t0>6 then finishReloadSwitch(tool.Name); return end
        if now>=switchState.nextTry then pressReloadKey(); switchState.nextTry=now+0.5 end
        return
    end
    local cur=ownWeaponTool()
    if not cur then
        if CFG.AutoSwitch and not seated and now>=(switchState.nextEmptyTry or 0) then
            switchState.nextEmptyTry=now+0.45
            local bp=LP:FindFirstChildOfClass("Backpack")
            if bp then
                for _,t in ipairs(bp:GetChildren()) do
                    if isValidGunTool(t) and toolAmmo(t)>0 then
                        pcall(function() hum:EquipTool(t) end)
                        if t.Parent==ch then
                            restoreReloadHidden()
                            if CFG.SilentSwitch then silentTool=t; hiddenSaved={}; hideSilentTool(t) end
                            switchState.emptyLog=(switchState.emptyLog or 0)+1
                            if switchState.emptyLog<=3 or switchState.emptyLog%10==0 then
                                SA.log("autoswitch(empty hands) -> "..t.Name)
                            end
                        end
                        break
                    end
                end
            end
        end
        return
    end
    local curAmmo,curMag,curReserve=toolAmmo(cur)
    if curAmmo<=0 then
        if CFG.AutoSwitch then
            local best,bestScore=nil,-1
            for _,cont in ipairs({LP:FindFirstChildOfClass("Backpack"),ch}) do
                if cont then
                    for _,t in ipairs(cont:GetChildren()) do
                        if t~=cur and isValidGunTool(t) then
                            local a,m,res=toolAmmo(t)
                            if a>0 then
                                local score=a*10+res
                                if score>bestScore then best=t; bestScore=score end
                            end
                        end
                    end
                end
            end
            if best then
                if CFG.SilentReload or CFG.SilentSwitch then hideReloadPart(cur); hideReloadPart(best) end
                pcall(function() hum:EquipTool(best) end)
                if best.Parent==ch then
                    SA.log("autoswitch -> "..best.Name)
                    if CFG.SilentReload and curReserve>0 then
                        switchState.phase="reload"; switchState.tool=cur; switchState.back=best
                        switchState.t0=now; switchState.reloadAt=now+0.12
                        switchState.sawReload=false; switchState.equipped=false
                        switchState.nextTry=0; switchState.pressed=false; switchState.doneAt=0
                        return
                    end
                    restoreReloadHidden()
                    if CFG.SilentSwitch then silentTool=best; hiddenSaved={}; hideSilentTool(best) end
                    return
                end
            end
        end
        if CFG.SilentReload and curReserve>0 and not (ClientState and ClientState.Reloading) and now>=switchState.nextTry then
            pressReloadKey(); switchState.nextTry=now+0.4
            SA.log("silent reload current (empty mag)")
        end
        return
    end
    if CFG.SilentReload then
        local bp=LP:FindFirstChildOfClass("Backpack")
        if bp then
            for _,t in ipairs(bp:GetChildren()) do
                if t~=cur and isValidGunTool(t) then
                    local a,m,res=toolAmmo(t)
                    if a<=0 and res>0 then
                        hideReloadPart(t); hideReloadPart(cur)
                        pcall(function() hum:EquipTool(t) end)
                        if t.Parent==ch then
                            switchState.phase="reload"; switchState.tool=t; switchState.back=cur
                            switchState.t0=now; switchState.reloadAt=now+0.08
                            switchState.sawReload=false; switchState.equipped=true
                            switchState.nextTry=0; switchState.pressed=false; switchState.doneAt=0
                            SA.log("silent reload start: "..t.Name)
                        end
                        break
                    end
                end
            end
        end
    end
end)

-- ===== auto reload / sprint / anti-afk =====
local lastAutoReload=0
SA.loop(0.6,function()
    if CFG.AutoReload and Controls and not (ClientState and ClientState.Aiming) then
        local veh=ClientState and ClientState.Vehicle
        if not (veh and veh.Driver) and os.clock()-lastAutoReload>1.5 then
            local ch=LP.Character
            local tool=ch and ch:FindFirstChildOfClass("Tool")
            if tool and tool:GetAttribute("Weapon") then
                pcall(function() Controls.Press("Reload",true,false) end)
                task.delay(0.05,function() pcall(function() Controls.Press("Reload",false,false) end) end)
                lastAutoReload=os.clock()
            end
        end
    end
end)
local sprintOn=false
SA.loop(0.5,function()
    if Controls then
        local want=CFG.AutoSprint and true or false
        if want~=sprintOn then sprintOn=want; pcall(function() Controls.Press("Sprint",want,false) end) end
    end
end)
SA.loop(45,function()
    if CFG.AntiAFK then
        local ok=pcall(function()
            local VU=game:GetService("VirtualUser")
            VU:CaptureController(); VU:ClickButton1(Vector2.new(120,120))
        end)
        if not ok and Controls then
            pcall(function() Controls.Press("Crouch",true,false) end)
            task.delay(0.05,function() pcall(function() Controls.Press("Crouch",false,false) end) end)
        end
    end
end)

-- ===== reload attribute override + auto fire angle =====
local reloadOrig=setmetatable({},{__mode="k"})
SA.loop(0.5,function()
    local ch=LP.Character
    if ch and Controls then
        local tool=ch:FindFirstChildOfClass("Tool")
        if tool then
            local attr=tool:GetAttribute("ReloadTime")
            if CFG.InstantReload then
                local rt=tonumber(CFG.ReloadTimeValue) or 0.05
                if attr~=rt then
                    if reloadOrig[tool]==nil then reloadOrig[tool]={has=attr~=nil,val=attr} end
                    pcall(function() tool:SetAttribute("ReloadTime",rt) end)
                end
            elseif reloadOrig[tool] then
                local o=reloadOrig[tool]; reloadOrig[tool]=nil
                pcall(function() tool:SetAttribute("ReloadTime",o.has and o.val or nil) end)
            end
        end
    end
end)

SA.log("combat ready")

end
__SA_OPEN_5_50_combat()

local function __SA_OPEN_6_55_fx()
-- SA7 visual FX: advanced lasers, muzzle flash, impact burst, kill burst
local SA=((getgenv and getgenv()) or _G).SA
if not SA then return end
local CFG=SA.CFG
local Workspace=SA.Workspace
local TweenService=SA.svc and SA.svc.TweenService
local Vector3new=Vector3.new
local CFrameNew=CFrame.new
local MAX_RIGS=72
local rigs={}

local function ensureFolder()
    if SA.ensureTracerFolder then
        local ok,f=pcall(SA.ensureTracerFolder)
        if ok and f then return f end
    end
    local f=Workspace:FindFirstChild("SA_Tracers")
    if not f then
        f=Instance.new("Folder"); f.Name="SA_Tracers"; f.Parent=Workspace
    end
    return f
end

local function makeRig(folder)
    local rig={busy=false,gen=0}
    local function endpoint()
        local p=Instance.new("Part")
        p.Anchored=true; p.CanCollide=false; p.CanQuery=false; p.CanTouch=false
        p.CastShadow=false; p.Massless=true; p.Transparency=1
        p.Size=Vector3new(0.2,0.2,0.2)
        p.Parent=folder
        return p
    end
    rig.p0=endpoint(); rig.p1=endpoint()
    rig.a0=Instance.new("Attachment"); rig.a0.Parent=rig.p0
    rig.a1=Instance.new("Attachment"); rig.a1.Parent=rig.p1
    local beam=Instance.new("Beam")
    beam.Attachment0=rig.a0; beam.Attachment1=rig.a1
    beam.FaceCamera=true; beam.LightEmission=1; beam.LightInfluence=0
    beam.Brightness=3.5; beam.Enabled=false
    beam.Transparency=NumberSequence.new(1)
    beam.Parent=rig.p0
    rig.beam=beam
    return rig
end

local function acquireRig()
    local alive={}
    for i=1,#rigs do
        local r=rigs[i]
        if r.p0 and r.p0.Parent then
            if not r.busy then return r end
            alive[#alive+1]=r
        end
    end
    rigs=alive
    if #rigs>=MAX_RIGS then return nil end
    local rig=makeRig(ensureFolder())
    rigs[#rigs+1]=rig
    return rig
end

local function releaseRig(rig)
    rig.busy=false
    pcall(function()
        rig.beam.Enabled=false
        rig.beam.Transparency=NumberSequence.new(1)
        rig.p0.Transparency=1; rig.p1.Transparency=1
    end)
end

local function spawnBeam(from,to,colorSeq,width,life,transp)
    local d=to-from
    if d.Magnitude<0.5 then return false end
    local rig=acquireRig()
    if not rig then return false end
    rig.busy=true
    rig.gen=(rig.gen or 0)+1
    local gen=rig.gen
    rig.p0.CFrame=CFrameNew(from)
    rig.p1.CFrame=CFrameNew(to)
    rig.p0.Transparency=1; rig.p1.Transparency=1
    rig.beam.Color=colorSeq
    rig.beam.Width0=width
    rig.beam.Width1=math.max(0.05,width*0.55)
    rig.beam.Transparency=NumberSequence.new(transp or 0)
    rig.beam.Enabled=true
    if CFG.LaserPulse then
        task.spawn(function()
            for i=1,4 do
                task.wait(life/5)
                if rig.gen~=gen or not rig.busy then return end
                local k=0.78+0.38*math.abs(math.sin(i*1.7))
                pcall(function()
                    rig.beam.Width0=width*k
                    rig.beam.Width1=math.max(0.05,width*0.55*k)
                end)
            end
        end)
    end
    task.delay(life,function()
        if rig.gen~=gen then return end
        pcall(function() rig.beam.Transparency=NumberSequence.new(0.85) end)
        task.delay(0.12,function()
            if rig.gen~=gen then return end
            releaseRig(rig)
        end)
    end)
    return true
end

local function flash(pos,color,size)
    local folder=ensureFolder()
    local ok,folderOk=pcall(function() return #folder:GetChildren()<220 end)
    if ok and not folderOk then return end
    local p=Instance.new("Part")
    p.Shape=Enum.PartType.Ball
    p.Anchored=true; p.CanCollide=false; p.CanQuery=false; p.CanTouch=false
    p.CastShadow=false; p.Massless=true; p.Material=Enum.Material.Neon
    p.Color=color; p.Size=Vector3new(size,size,size)
    p.CFrame=CFrameNew(pos); p.Transparency=0.05; p.Parent=folder
    if TweenService then
        pcall(function()
            local tw=TweenService:Create(p,TweenInfo.new(0.2,Enum.EasingStyle.Quad,Enum.EasingDirection.Out),{
                Size=Vector3new(size*3.2,size*3.2,size*3.2),Transparency=1,
            })
            tw:Play()
        end)
    end
    task.delay(0.3,function()
        if p.Parent then pcall(function() p:Destroy() end) end
    end)
end

local TONES={
    auto=nil,
    cyan=Color3.fromRGB(0,255,230),
    pink=Color3.fromRGB(255,80,200),
    red=Color3.fromRGB(255,60,80),
    green=Color3.fromRGB(70,255,150),
    purple=Color3.fromRGB(190,100,255),
}

local function rainbowSeq()
    return ColorSequence.new({
        ColorSequenceKeypoint.new(0,Color3.fromRGB(255,60,120)),
        ColorSequenceKeypoint.new(0.25,Color3.fromRGB(255,190,50)),
        ColorSequenceKeypoint.new(0.5,Color3.fromRGB(70,255,160)),
        ColorSequenceKeypoint.new(0.75,Color3.fromRGB(70,180,255)),
        ColorSequenceKeypoint.new(1,Color3.fromRGB(190,100,255)),
    })
end

local function seqFor(color)
    if color==nil then color=Color3.fromRGB(0,255,230) end
    return ColorSequence.new(color),color
end

local function spawnLaser(from,to)
    if not (CFG.Tracer and CFG.LaserFX) then return false end
    local d=to-from
    local dist=d.Magnitude
    if dist<1 then return false end
    local dir=d/dist
    local perp=Vector3new(-dir.Z,0,dir.X)
    local width=math.max(0.08,(tonumber(CFG.TracerWidth) or 3)*0.09)
    local life=math.max(0.1,tonumber(CFG.TracerLife) or 0.6)
    local mode=CFG.LaserMode or "rainbow"
    local tone=CFG.LaserTone or "auto"
    local override=TONES[tone]
    local seq,core=seqFor(override)
    if not override then
        if mode=="rainbow" then seq=rainbowSeq(); core=Color3.fromRGB(120,240,255)
        elseif mode=="lightning" then seq=ColorSequence.new(Color3.fromRGB(180,230,255)); core=Color3.fromRGB(180,230,255)
        elseif mode=="dual" then seq,core=seqFor(Color3.fromRGB(0,255,230))
        elseif mode=="prism" then seq,core=seqFor(Color3.fromRGB(255,255,255))
        else seq,core=seqFor(Color3.fromRGB(0,255,230)) end
    end
    local spawned=false
    local function add(a,b,c,w,tr)
        if spawnBeam(a,b,c,w,life,tr) then spawned=true end
    end
    if mode=="dual" then
        local c1=override or Color3.fromRGB(0,255,230)
        local c2=override or Color3.fromRGB(255,80,200)
        add(from+perp*width*2.2,to+perp*width*2.2,ColorSequence.new(c1),width*0.9,0)
        add(from-perp*width*2.2,to-perp*width*2.2,ColorSequence.new(c2),width*0.9,0)
    elseif mode=="prism" then
        local cols={Color3.fromRGB(255,70,90),Color3.fromRGB(70,255,150),Color3.fromRGB(80,150,255)}
        for i=-1,1 do
            local c=override or cols[i+2]
            add(from+perp*width*2.2*i,to+perp*width*2.2*i,ColorSequence.new(c),width*0.85,0)
        end
    elseif mode=="lightning" then
        for i=1,3 do
            local j=Vector3new((math.random()*2-1)*1.8,math.random()*0.8,(math.random()*2-1)*1.8)
            add(from+j*0.4,to+j,seq,width*0.72,0)
        end
    else
        add(from,to,seq,width,0)
    end
    if CFG.LaserGlow and mode~="lightning" then
        add(from,to,seq,width*2.2,0.68)
    end
    if CFG.LaserMuzzle then
        flash(from,core,math.max(0.7,width*2.2))
    end
    if CFG.LaserImpact then
        flash(to,core,math.max(0.9,width*2.6))
    end
    return spawned
end

local function killBurst(pos,color)
    if not pos then return end
    local folder=ensureFolder()
    local ok,folderOk=pcall(function() return #folder:GetChildren()<220 end)
    if ok and not folderOk then return end
    local cols={color,Color3.fromRGB(255,120,220),Color3.fromRGB(120,235,255),Color3.fromRGB(255,230,120)}
    for i=1,8 do
        local ang=i*math.pi*2/8
        local off=Vector3new(math.cos(ang)*5,1.5+math.random()*2,math.sin(ang)*5)
        local p=Instance.new("Part")
        p.Shape=Enum.PartType.Ball
        p.Anchored=true; p.CanCollide=false; p.CanQuery=false; p.CanTouch=false
        p.CastShadow=false; p.Massless=true; p.Material=Enum.Material.Neon
        p.Color=cols[(i-1)%#cols+1]
        p.Size=Vector3new(0.55,0.55,0.55)
        p.CFrame=CFrameNew(pos); p.Transparency=0.05; p.Parent=folder
        if TweenService then
            pcall(function()
                local tw=TweenService:Create(p,TweenInfo.new(0.42,Enum.EasingStyle.Quad,Enum.EasingDirection.Out),{
                    CFrame=CFrameNew(pos+off*1.8),Size=Vector3new(0.1,0.1,0.1),Transparency=1,
                })
                tw:Play()
            end)
        end
        task.delay(0.5,function()
            if p.Parent then pcall(function() p:Destroy() end) end
        end)
    end
    flash(pos+Vector3new(0,1,0),color,2.4)
end

SA.fx={spawnLaser=spawnLaser,killBurst=killBurst}

SA.on("kill",function(pl)
    if not (CFG.Enabled and CFG.KillBurst) then return end
    local ch=pl and pl.Character
    local root=ch and (ch:FindFirstChild("HumanoidRootPart") or ch:FindFirstChild("Head"))
    local pos=root and root.Position
    local col=TONES[CFG.LaserTone or "auto"] or Color3.fromRGB(255,120,220)
    pcall(killBurst,pos,col)
end)

SA.addCleanup(function()
    for i=1,#rigs do
        if rigs[i] and rigs[i].busy then releaseRig(rigs[i]) end
    end
    local f=Workspace and Workspace:FindFirstChild("SA_Tracers")
    if f then pcall(function() f:Destroy() end) end
end)
SA.log("fx ready")

end
__SA_OPEN_6_55_fx()

local function __SA_OPEN_7_70_troll()
-- SA7 Troll: multi-target silent aim + vehicle chaos (fling/stack/freeze/magnet)
local SA=((getgenv and getgenv()) or _G).SA
if not SA then return end
local CFG=SA.CFG
local state=SA.state
local LP=SA.LP
local Players=SA.Players
local Workspace=SA.Workspace
local Net=SA.net
local motion=SA.motion
local BOX_NAMES=SA.BOX_NAMES
local getPart=SA.getPart

-- ================= multi-target silent aim =================
local multi={list={},listAt=0,shot=0,nextAim=0,sent=0}
SA.multi=multi
local function refreshTargets(origin)
    local now=os.clock()
    if now-multi.listAt<0.12 then return multi.list end
    multi.listAt=now
    local cam=Workspace.CurrentCamera
    local camPos=cam and cam.CFrame.Position or origin
    local maxN=math.max(1,math.floor(tonumber(CFG.MultiAimMax) or 6))
    local maxD=tonumber(CFG.MaxDist) or 0
    local range=maxD>0 and maxD or 2500
    if CFG.RangeCheck then
        local wr=SA.currentWeaponRange()
        if wr and wr>0 then range=math.min(range,wr) end
    end
    local cands={}
    for _,pl in ipairs(Players:GetPlayers()) do
        if pl~=LP and not SA.isAlly(pl) then
            local char=pl.Character
            local hum=char and char:FindFirstChildOfClass("Humanoid")
            local hrp=char and char:FindFirstChild("HumanoidRootPart")
            if char and hum and hrp and hum.Health>0 then
                local downed=(char:GetAttribute("Downed")==true) or (hum:GetAttribute("Downed")==true)
                local ok=true
                if CFG.MultiAimDownedOnly and not downed then ok=false end
                if ok and CFG.IgnoreDowned and not CFG.FinishDowned and downed then ok=false end
                if ok and CFG.IgnoreShield and SA.isShielded(char,pl) then ok=false end
                if ok and CFG.IgnoreVehicle and hum.SeatPart then ok=false end
                if ok then
                    local dx,dy,dz=hrp.Position.X-origin.X,hrp.Position.Y-origin.Y,hrp.Position.Z-origin.Z
                    local sq=dx*dx+dy*dy+dz*dz
                    if sq<=range*range then
                        local part,pos
                        if CFG.MultiAimNoWall or not CFG.WallCheck then
                            part=getPart(char,CFG.Part) or getPart(char,"Head") or getPart(char,"UpperTorso") or getPart(char,"HumanoidRootPart")
                            pos=part and part.Position or nil
                            if not pos then part,pos=SA.resolveAim(char,origin,camPos) end
                        else
                            part,pos=SA.resolveAim(char,origin,camPos)
                        end
                        if pos then cands[#cands+1]={pl=pl,char=char,hum=hum,part=part,pos=pos,sq=sq} end
                    end
                end
            end
        end
    end
    table.sort(cands,function(a,b) return a.sq<b.sq end)
    if #cands>maxN then for i=#cands,maxN+1,-1 do cands[i]=nil end end
    multi.list=cands
    return cands
end

local function sendToPlayer(entry,origin,shift,cam)
    local pl=entry.pl
    local char=pl.Character
    if not (char and char.Parent) then return false end
    local hum=char:FindFirstChildOfClass("Humanoid")
    if not (hum and hum.Health>0) then return false end
    local camPos=cam and cam.CFrame.Position or origin
    local part,pos=SA.resolveAim(char,origin,camPos)
    if not pos then return false end
    local aim=SA.predict(origin,part,pos)
    local o=origin
    if shift and shift.Magnitude>0.05 then
        local so=o+shift
        if (not CFG.WallCheck) or SA.isVisible(so,aim,char) then o=so end
    end
    if CFG.WallCheck and not CFG.MultiAimNoWall and not SA.isVisible(o,aim,char) then return false end
    local d=aim-o
    if d.Magnitude<0.01 then return false end
    local dir=d.Unit
    local hitPos=SA.surfaceHitPos(o,dir,char,d.Magnitude+4) or aim
    local box=(part and BOX_NAMES[part.Name] and part.Name) or CFG.Part
    if not BOX_NAMES[box] then box="Head" end
    if CFG.OnlyHead and (not CFG.HeadFallback) then box="Head" end
    local cpos=camPos+(shift or Vector3.new(0,0,0))
    local cd=aim-cpos
    local camDir=cd.Magnitude>0.01 and cd.Unit or dir
    local pitch=math.floor(math.deg(math.asin(math.clamp(camDir.Y,-1,1)))+0.5)
    Net.setAimPitch(pitch)
    local now=os.clock()
    if now>multi.nextAim then
        multi.nextAim=now+0.05
        Net.sendAim(pitch)
    end
    multi.shot=math.max((multi.shot or 0)+1,(state.lastShotIndex or 0)+1)
    state.lastShotIndex=multi.shot
    local report=CFG.ForgeHit and hitPos or aim
    local args={o,dir,char,box,report,nil,{},nil,nil,multi.shot,cpos,camDir,report}
    local ok=pcall(function() SA.Fire:FireServer(table.unpack(args,1,13)) end)
    if ok then
        state.multiShots=(state.multiShots or 0)+1
        if state.multiShots<=3 or state.multiShots%100==0 then
            SA.log("multiaim shot#"..state.multiShots.." -> "..pl.Name.." box="..box)
        end
    end
    return ok
end

SA.loop(0.02,function()
    if not (CFG.Enabled and CFG.MultiAim and SA.Fire) then multi.list={}; return end
    local cam=Workspace.CurrentCamera
    local ch=LP.Character
    local head=ch and (ch:FindFirstChild("Head") or ch:FindFirstChild("HumanoidRootPart"))
    local origin=head and head.Position or (cam and cam.CFrame.Position)
    if not origin then return end
    if CFG.AntiAim and SA.antiState and SA.antiState.active and cam then origin=cam.CFrame.Position end
    local list=refreshTargets(origin)
    if #list==0 then return end
    local shift=motion.getShift and motion.getShift() or Vector3.new(0,0,0)
    local rate=math.max(1,tonumber(CFG.MultiAimRate) or 12)
    local now=os.clock()
    multi.nextBy=multi.nextBy or {}
    for i=1,#list do
        local e=list[i]
        local key=e.pl
        if now>=(multi.nextBy[key] or 0) then
            multi.nextBy[key]=now+1/rate
            pcall(sendToPlayer,e,origin,shift,cam)
        end
    end
end)

-- ================= vehicle chaos / grief modes =================
local vt={flingNext=0,stackNext=0,freezeNext=0,magnetNext=0,flingCount=0,stackCount=0,freezeCount=0,magnetCount=0}
local function localOrigin()
    local cs=SA.ClientState
    local veh=cs and cs.Vehicle
    if veh and veh.Root and veh.Root.Parent then return veh.Root.Position end
    local ch=LP.Character
    local hrp=ch and (ch:FindFirstChild("HumanoidRootPart") or ch:FindFirstChild("Head"))
    return hrp and hrp.Position
end
local function sendSync(model,cf,vel,ang)
    local sync=SA.SyncState
    if not (sync and sync.FireServer) then return false end
    return pcall(function() sync:FireServer(model,cf,vel or Vector3.new(0,0,0),ang or Vector3.new(0,0,0),Workspace:GetServerTimeNow()) end)
end
local function flingModel(e,origin)
    local base=e.root.CFrame
    local dir=base.Position-origin
    if dir.Magnitude<1 then dir=Vector3.new(0,0,-1) end
    local out=(dir.Unit+Vector3.new((math.random()*2-1)*0.8,0.9+math.random()*0.8,(math.random()*2-1)*0.8)).Unit
    local fc=CFrame.new(base.Position+out*(8+math.random()*12))*base.Rotation*CFrame.Angles(math.rad(math.random()*180),math.rad(math.random()*360),math.rad(math.random()*180))
    local lv=out*(280+math.random()*240)
    local av=Vector3.new((math.random()*2-1)*160,(math.random()*2-1)*260,(math.random()*2-1)*160)
    return sendSync(e.model,fc,lv,av)
end
local function isBigLuckPrimary(model)
    local bl=SA.bigluck
    return bl and bl.target and bl.target==model
end

SA.loop(0.05,function()
    vt.flingNext=vt.flingNext or 0
    if not (CFG.Enabled and SA.SyncState) then return end
    if not (CFG.VehFlingAll or CFG.VehStackAll or CFG.VehFreezeAll or CFG.VehMagnet) then return end
    local origin=localOrigin()
    if not origin then return end
    local range=tonumber(CFG.VehTrollRange) or 320
    local list=SA.vehicleList(origin,range,false)
    if #list==0 then return end
    local now=os.clock()
    local cam=Workspace.CurrentCamera
    local look=cam and cam.CFrame.LookVector or Vector3.new(0,0,-1)
    if CFG.VehFlingAll then
        local rate=math.max(1,tonumber(CFG.VehFlingRate) or 6)
        if now>=vt.flingNext then
            vt.flingNext=now+1/rate
            local n=0
            for i=1,#list do
                local e=list[i]
                if (not CFG.BigLuck) or (not isBigLuckPrimary(e.model)) or CFG.BigLuckFlingAll then
                    if flingModel(e,origin) then n=n+1 end
                end
            end
            vt.flingCount=vt.flingCount+1
            if vt.flingCount<=3 or vt.flingCount%50==0 then SA.log("veh fling all#"..vt.flingCount.." count="..n) end
        end
    elseif CFG.VehStackAll then
        if now>=(vt.stackNext or 0) then
            vt.stackNext=now+0.15
            local basePos=origin+look*20+Vector3.new(0,28,0)
            local n=0
            for i=1,#list do
                local e=list[i]
                if not (CFG.BigLuck and isBigLuckPrimary(e.model)) then
                    local off=Vector3.new(((i%3)-1)*5,((i%4)-1)*2,((i%3)-1)*3)
                    local fc=CFrame.new(basePos+off)*e.root.CFrame.Rotation*CFrame.Angles(math.rad(math.random()*140),math.rad(math.random()*360),math.rad(math.random()*140))
                    if sendSync(e.model,fc,Vector3.new(0,0,0),Vector3.new(0,0,0)) then n=n+1 end
                end
            end
            vt.stackCount=(vt.stackCount or 0)+1
            if vt.stackCount<=3 or vt.stackCount%50==0 then SA.log("veh stack all#"..vt.stackCount.." count="..n) end
        end
    elseif CFG.VehFreezeAll then
        if now>=(vt.freezeNext or 0) then
            vt.freezeNext=now+0.1
            local n=0
            for i=1,#list do
                local e=list[i]
                if not (CFG.BigLuck and isBigLuckPrimary(e.model)) then
                    local flip=e.root.CFrame*CFrame.Angles(math.pi,math.rad((i*97)%360),math.rad((i*53)%360))
                    if sendSync(e.model,flip,Vector3.new(0,0,0),Vector3.new(0,0,0)) then n=n+1 end
                end
            end
            vt.freezeCount=(vt.freezeCount or 0)+1
            if vt.freezeCount<=3 or vt.freezeCount%50==0 then SA.log("veh freeze all#"..vt.freezeCount.." count="..n) end
        end
    elseif CFG.VehMagnet then
        if now>=(vt.magnetNext or 0) then
            vt.magnetNext=now+0.12
            local basePos=origin+look*10+Vector3.new(0,2,0)
            local n=0
            for i=1,#list do
                local e=list[i]
                if not (CFG.BigLuck and isBigLuckPrimary(e.model)) then
                    local pos=basePos+Vector3.new(((i%3)-1)*4,0,((i%3)-1)*4)
                    local fc=CFrame.new(pos)*e.root.CFrame.Rotation
                    local pull=(basePos-e.root.Position)
                    local lv=pull.Magnitude>0.1 and pull.Unit*180 or Vector3.new(0,0,0)
                    if sendSync(e.model,fc,lv,Vector3.new((math.random()*2-1)*80,(math.random()*2-1)*120,(math.random()*2-1)*80)) then n=n+1 end
                end
            end
            vt.magnetCount=(vt.magnetCount or 0)+1
            if vt.magnetCount<=3 or vt.magnetCount%50==0 then SA.log("veh magnet#"..vt.magnetCount.." count="..n) end
        end
    end
end)

-- ================= vehicle direct Fire damage (correct car hit args) =================
local vs={nextBy={},shot=0,nextAim=0,count=0}
SA.loop(0.03,function()
    if not (CFG.Enabled and CFG.VehShootAll and SA.Fire) then return end
    local ch=LP.Character
    local head=ch and (ch:FindFirstChild("Head") or ch:FindFirstChild("HumanoidRootPart"))
    local origin=head and head.Position
    if not origin then return end
    local range=tonumber(CFG.VehTrollRange) or 320
    local list=SA.vehicleList(origin,range,false)
    if #list==0 then return end
    local maxN=math.max(1,math.floor(tonumber(CFG.VehShootMax) or 4))
    if #list>maxN then for i=#list,maxN+1,-1 do list[i]=nil end end
    local now=os.clock()
    local rate=math.max(1,tonumber(CFG.VehShootRate) or 8)
    local shift=motion.getShift and motion.getShift() or Vector3.new(0,0,0)
    local sent=0
    for i=1,#list do
        local e=list[i]
        if now>=(vs.nextBy[e.model] or 0) then
            vs.nextBy[e.model]=now+1/rate
            local shot=math.max((vs.shot or 0)+1,(state.lastShotIndex or 0)+1)
            vs.shot=shot
            state.lastShotIndex=shot
            local args=Net.buildVehicleArgs(e.hit,origin,shot,shift,CFG.VehShootNoWall)
            if args then
                Net.setAimFromDir(args[13])
                if now>vs.nextAim then
                    vs.nextAim=now+0.05
                    Net.sendAim(Net.lastAimPitch or 0)
                end
                if Net.sendVehicleShot(args) then
                    sent=sent+1
                    vs.count=vs.count+1
                    if vs.count<=3 or vs.count%100==0 then
                        SA.log("vehshoot#"..vs.count.." -> "..e.model.Name.." part="..tostring(e.hit.Name))
                    end
                end
            end
        end
    end
    state.vehShots=(state.vehShots or 0)+sent
end)

-- ================= RocketNuke: full-map rocket carpet (RPG AoE 150 dmg / 16 studs) =================
local rk={nextBy={},seq=0,shot=0,nextAim=0,nextEquip=0,nextWarn=0,count=0}
local function isRocketTool(t)
    if not (t and t:IsA("Tool")) then return false end
    local wn=t:GetAttribute("Weapon")
    local wd=wn and SA.WeaponData and SA.WeaponData[wn]
    return wd and wd.Fire and wd.Fire.Mode=="Rocket" or false
end
local function currentRocketTool()
    local ch=LP.Character
    if not ch then return nil,nil end
    for _,t in ipairs(ch:GetChildren()) do
        if isRocketTool(t) then return t,ch end
    end
    return nil,ch
end
local function rocketInBackpack()
    local bp=LP:FindFirstChildOfClass("Backpack")
    if not bp then return nil end
    for _,t in ipairs(bp:GetChildren()) do
        if isRocketTool(t) then return t end
    end
    return nil
end
local function refillTool(tool)
    if not tool then return end
    local wn=tool:GetAttribute("Weapon")
    local wd=wn and SA.WeaponData and SA.WeaponData[wn]
    local mag=wd and wd.Ammo and tonumber(wd.Ammo.Mag) or tonumber(tool:GetAttribute("MagSize")) or 30
    if not mag or mag<=0 then mag=1 end
    pcall(function()
        tool:SetAttribute("Ammo",mag)
        tool:SetAttribute("Reserve",9999)
    end)
end

-- infinite ammo attributes: client tool attributes are what the weapon client mirrors
SA.loop(0.2,function()
    if not (CFG.Enabled and CFG.InfiniteAmmo) then return end
    local ch=LP.Character
    if not ch then return end
    local t=ch:FindFirstChildOfClass("Tool")
    if t and t:GetAttribute("Weapon") then refillTool(t) end
end)

local function rocketTargets(origin)
    local maxR=tonumber(CFG.RocketNukeRadius) or 450
    local out={}
    for _,pl in ipairs(Players:GetPlayers()) do
        if pl~=LP and not SA.isAlly(pl) then
            local char=pl.Character
            local hum=char and char:FindFirstChildOfClass("Humanoid")
            local hrp=char and char:FindFirstChild("HumanoidRootPart")
            if char and hum and hrp and hum.Health>0 then
                local p=char:FindFirstChild("UpperTorso") or char:FindFirstChild("Head") or hrp
                local pos=p.Position
                local d=(pos-origin).Magnitude
                if d<=maxR then out[#out+1]={key=pl,kind="player",name=pl.Name,pos=pos,d=d} end
            end
        end
    end
    local vehs=SA.vehicleList(origin,maxR,false)
    for _,e in ipairs(vehs) do
        out[#out+1]={key=e.model,kind="vehicle",name=e.model.Name,pos=e.hit.Position,d=e.d or 0}
    end
    table.sort(out,function(a,b) return a.d<b.d end)
    local maxN=math.max(1,math.floor(tonumber(CFG.RocketNukeMax) or 8))
    if #out>maxN then for i=#out,maxN+1,-1 do out[i]=nil end end
    return out
end

SA.loop(0.03,function()
    if not (CFG.Enabled and CFG.RocketNuke and SA.Fire) then return end
    local tool,ch=currentRocketTool()
    if not ch then return end
    local hum=ch:FindFirstChildOfClass("Humanoid")
    local now=os.clock()
    if not tool then
        if CFG.RocketAutoEquip and hum and hum.Health>0 and not hum.SeatPart then
            local bag=rocketInBackpack()
            if bag and now>=rk.nextEquip then
                rk.nextEquip=now+0.35
                pcall(function() hum:EquipTool(bag) end)
                if bag.Parent==ch then tool=bag end
            end
        end
        if not tool and not CFG.RocketForce then
            if now>=rk.nextWarn then
                rk.nextWarn=now+8
                SA.log("rocketnuke paused: no RPG/GiftLauncher equipped (RocketForce off)")
            end
            return
        end
        if not tool and now>=rk.nextWarn then
            rk.nextWarn=now+8
            SA.log("rocketnuke forced: no rocket tool, sending rocket packets anyway")
        end
    end
    if hum and hum.Health<=0 then return end
    local forced=(tool==nil)
    local cam=Workspace.CurrentCamera
    local head=ch:FindFirstChild("Head") or ch:FindFirstChild("HumanoidRootPart")
    local origin=head and head.Position or (cam and cam.CFrame.Position)
    if not origin then return end
    local list=rocketTargets(origin)
    if #list==0 then return end
    if CFG.InfiniteAmmo then refillTool(tool) end
    local rate=math.max(1,tonumber(CFG.RocketNukeRate) or 4)
    local shift=motion.getShift and motion.getShift() or Vector3.new(0,0,0)
    local camPos=(cam and cam.CFrame.Position or origin)+shift
    for i=1,#list do
        local tgt=list[i]
        if now>=(rk.nextBy[tgt.key] or 0) then
            rk.nextBy[tgt.key]=now+1/rate
            local shot=math.max((rk.shot or 0)+1,(state.lastShotIndex or 0)+1)
            rk.shot=shot; state.lastShotIndex=shot
            rk.seq=rk.seq+1
            local o=origin+shift
            local aim=tgt.pos
            local dir=aim-o
            if dir.Magnitude<0.1 then dir=Vector3.new(0,0,-1) end
            local camDir=aim-camPos
            if camDir.Magnitude<0.1 then camDir=dir end
            local pitch=math.floor(math.deg(math.asin(math.clamp(camDir.Unit.Y,-1,1)))+0.5)
            Net.setAimPitch(pitch)
            if now>=rk.nextAim then
                rk.nextAim=now+0.05
                Net.sendAim(pitch)
            end
            local args={o,dir.Unit,tostring(rk.seq),nil,nil,nil,nil,nil,nil,shot,camPos,camDir.Unit,aim}
            local ok=pcall(function() SA.Fire:FireServer(table.unpack(args,1,13)) end)
            if ok then
                rk.count=rk.count+1
                state.rockets=(state.rockets or 0)+1
                if rk.count<=3 or rk.count%50==0 then
                    SA.log("rocketnuke#"..rk.count.." -> "..tgt.kind.." "..tostring(tgt.name)..(forced and " (forced)" or ""))
                end
            end
        end
    end
end)

-- horn spam for annoying everyone nearby
local horn={next=0,count=0}
SA.loop(0.1,function()
    if not (CFG.Enabled and CFG.HornSpam and SA.VehicleAction) then return end
    local cs=SA.ClientState
    local veh=cs and cs.Vehicle
    if not (veh and veh.Driver) then return end
    local now=os.clock()
    if now>=horn.next then
        horn.next=now+1/math.max(1,tonumber(CFG.HornRate) or 6)
        pcall(function() SA.VehicleAction:FireServer("Horn") end)
        horn.count=horn.count+1
        if horn.count<=3 or horn.count%100==0 then SA.log("horn spam#"..horn.count) end
    end
end)

-- ================= FistStorm: global Fists remote hit (no weapon needed) =================
local fs={nextBy={},nextAim=0,nextPunch=0,count=0,warned=false}
local function fistTargets(origin)
    local configured=tonumber(CFG.FistStormRadius) or 15
    local maxR=CFG.FistStormGlobal and configured or math.min(configured,12)
    local out={}
    for _,pl in ipairs(Players:GetPlayers()) do
        if pl~=LP and not SA.isAlly(pl) then
            local char=pl.Character
            local hum=char and char:FindFirstChildOfClass("Humanoid")
            local hrp=char and char:FindFirstChild("HumanoidRootPart")
            if char and hum and hrp and hum.Health>0 then
                local d=(hrp.Position-origin).Magnitude
                if d<=maxR then out[#out+1]={pl=pl,char=char,d=d} end
            end
        end
    end
    table.sort(out,function(a,b) return a.d<b.d end)
    local maxN=math.max(1,math.floor(tonumber(CFG.FistStormMax) or 8))
    if #out>maxN then for i=#out,maxN+1,-1 do out[i]=nil end end
    return out
end
SA.loop(0.05,function()
    if not (CFG.Enabled and CFG.FistStorm) then
        if fs.active then
            fs.active=false
            if SA.ClientState then pcall(function() SA.ClientState.FistsSelected=false; SA.ClientState.FistsReady=false end) end
        end
        return
    end
    fs.active=true
    if not SA.Fists or not SA.Fists.FireServer then
        if not fs.warned then fs.warned=true; SA.log("fiststorm: Remotes.Fists not found") end
        return
    end
    local ch=LP.Character
    local head=ch and (ch:FindFirstChild("Head") or ch:FindFirstChild("HumanoidRootPart"))
    local origin=head and head.Position
    if not origin then return end
    local cs=SA.ClientState
    if cs then pcall(function() cs.FistsSelected=true; cs.FistsReady=true end) end
    local list=fistTargets(origin)
    if #list==0 then return end
    local now=os.clock()
    local rate=math.max(1,tonumber(CFG.FistStormRate) or 4)
    if now>=fs.nextPunch then
        fs.nextPunch=now+0.12
        pcall(function() SA.Fists:FireServer("punch") end)
    end
    for i=1,#list do
        local e=list[i]
        if now>=(fs.nextBy[e.pl] or 0) then
            fs.nextBy[e.pl]=now+1/rate
            local ok=pcall(function() SA.Fists:FireServer("hit",e.char,"Head") end)
            if ok then
                fs.count=fs.count+1
                state.fistStorm=(state.fistStorm or 0)+1
                if fs.count<=3 or fs.count%100==0 then
                    SA.log("fiststorm#"..fs.count.." -> "..e.pl.Name.." dist="..string.format("%.0f",e.d))
                end
            end
        end
    end
end)

-- ================= CarJackAll: attempt remote VehicleAction Enter on occupied enemy cars =================
local cj={next=0,count=0,nextLog=0}
local function driverSeatOf(model)
    local fallback=nil
    for _,d in ipairs(model:GetDescendants()) do
        if d:IsA("VehicleSeat") or d:IsA("Seat") then
            if not fallback then fallback=d end
            if d:GetAttribute("Role")=="Driver" then return d end
        end
    end
    return fallback
end
SA.loop(0.25,function()
    if not (CFG.Enabled and CFG.CarJackAll and SA.VehicleAction) then return end
    local cs=SA.ClientState
    local ch=LP.Character
    local hum=ch and ch:FindFirstChildOfClass("Humanoid")
    if not (ch and hum) or hum.Health<=0 then return end
    local curVeh=cs and cs.Vehicle
    if hum.SeatPart or (curVeh and (curVeh.Driver or curVeh.Model)) then
        if cj.hijackModel and curVeh and curVeh.Model==cj.hijackModel then return end
        if CFG.CarJackExit then
            local now=os.clock()
            if now>=(cj.nextExit or 0) then
                cj.nextExit=now+0.9
                pcall(function() SA.VehicleAction:FireServer("Exit") end)
                SA.log("carjack: exit own vehicle to start hijack")
            end
        end
        return
    end
    local head=ch:FindFirstChild("Head") or ch:FindFirstChild("HumanoidRootPart")
    if not head then return end
    local origin=head.Position
    local range=tonumber(CFG.CarJackRange) or 500
    local list=SA.vehicleList(origin,range,false)
    if #list==0 then return end
    local now=os.clock()
    local rate=math.max(1,tonumber(CFG.CarJackRate) or 3)
    if now<cj.next then return end
    cj.next=now+1/rate
    cj.idx=(cj.idx or 0)+1
    local e=list[((cj.idx-1)%#list)+1]
    local seat=driverSeatOf(e.model)
    if not seat then return end
    local ok=pcall(function() SA.VehicleAction:FireServer("Enter",e.model,seat) end)
    if ok then
        cj.hijackModel=e.model
        cj.count=cj.count+1
        state.carjack=(state.carjack or 0)+1
        if cj.count<=3 or cj.count%50==0 then
            SA.log("carjack#"..cj.count.." -> "..e.model.Name.." seat="..tostring(seat.Name).." dist="..string.format("%.0f",e.d or 0))
        end
    end
end)

SA.log("troll ready")

end
__SA_OPEN_7_70_troll()

local function __SA_OPEN_9_SA_ESP()
-- SA · DELTA v3.5 — ESP（ScreenGui 原生 Frame/Text 绘制，不依赖 Drawing，规避偏移/失效）
local SA=((getgenv and getgenv()) or _G).SA
if not SA then return end
local CFG=SA.CFG
local Players=game:GetService("Players")
local Workspace=game:GetService("Workspace")
local RunService=game:GetService("RunService")
local RS=game:GetService("ReplicatedStorage")
local CS=game:GetService("CollectionService")
local LP=Players.LocalPlayer
local SafeZone=nil
pcall(function() SafeZone=require(RS:WaitForChild("SafeZone",10)) end)

local playerGui=LP:WaitForChild("PlayerGui")
local espGui=Instance.new("ScreenGui")
espGui.Name="SA_ESP"
espGui.ResetOnSpawn=false
espGui.IgnoreGuiInset=true
espGui.DisplayOrder=90
espGui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling
espGui.Parent=playerGui
local root=Instance.new("Frame")
root.Name="Root"
root.BackgroundTransparency=1
root.BorderSizePixel=0
root.Size=UDim2.fromScale(1,1)
root.Parent=espGui

local ACCENT=Color3.fromRGB(0,255,210)
local RED=Color3.fromRGB(255,85,85)
local BLUE=Color3.fromRGB(80,170,255)
local YELLOW=Color3.fromRGB(255,200,80)
local WHITE=Color3.fromRGB(240,245,250)

local linePool={}; local lineN=0
local textPool={}; local textN=0
local dotPool={}; local dotN=0

local function newLineObj()
    local f=Instance.new("Frame")
    f.AnchorPoint=Vector2.new(0.5,0.5)
    f.BorderSizePixel=0
    f.BackgroundColor3=ACCENT
    f.ZIndex=2
    f.Visible=false
    f.Parent=root
    return f
end
local function newTextObj()
    local t=Instance.new("TextLabel")
    t.AnchorPoint=Vector2.new(0.5,0.5)
    t.BackgroundTransparency=1
    t.BorderSizePixel=0
    t.Size=UDim2.fromOffset(260,18)
    t.Font=Enum.Font.GothamBold
    t.TextSize=13
    t.TextColor3=WHITE
    t.TextXAlignment=Enum.TextXAlignment.Center
    t.ZIndex=3
    t.Visible=false
    t.Parent=root
    local st=Instance.new("UIStroke")
    st.Color=Color3.fromRGB(0,0,0)
    st.Thickness=1
    st.Transparency=0.25
    st.ApplyStrokeMode=Enum.ApplyStrokeMode.Contextual
    st.Parent=t
    return t
end
local function newDotObj()
    local f=Instance.new("Frame")
    f.AnchorPoint=Vector2.new(0.5,0.5)
    f.BorderSizePixel=0
    f.BackgroundColor3=ACCENT
    f.ZIndex=3
    f.Visible=false
    f.Parent=root
    return f
end
local function getLineAt(i)
    if not linePool[i] then linePool[i]=newLineObj() end
    return linePool[i]
end
local function getTextAt(i)
    if not textPool[i] then textPool[i]=newTextObj() end
    return textPool[i]
end
local function getDotAt(i)
    if not dotPool[i] then dotPool[i]=newDotObj() end
    return dotPool[i]
end
local function resetPools()
    lineN,textN,dotN=0,0,0
end
local function hideLeftovers()
    for i=lineN+1,#linePool do
        if linePool[i].Visible then linePool[i].Visible=false end
    end
    for i=textN+1,#textPool do
        if textPool[i].Visible then textPool[i].Visible=false end
    end
    for i=dotN+1,#dotPool do
        if dotPool[i].Visible then dotPool[i].Visible=false end
    end
end

local function line(p1,p2,color,thick,trans)
    local dx,dy=p2.X-p1.X,p2.Y-p1.Y
    local len=math.sqrt(dx*dx+dy*dy)
    if len<0.8 then return end
    lineN=lineN+1
    local f=getLineAt(lineN)
    f.Visible=true
    f.Position=UDim2.fromOffset((p1.X+p2.X)*0.5,(p1.Y+p2.Y)*0.5)
    f.Size=UDim2.fromOffset(len,math.max(1,thick or 1))
    f.Rotation=math.deg(math.atan2(dy,dx))
    f.BackgroundColor3=color or ACCENT
    f.BackgroundTransparency=trans or 0
end

local function txt(str,pos,color,size,center)
    textN=textN+1
    local t=getTextAt(textN)
    t.Visible=true
    t.Text=str
    t.Position=UDim2.fromOffset(pos.X,pos.Y)
    t.TextColor3=color or WHITE
    t.TextSize=size or (tonumber(CFG.ESP_TextSize) or 13)
    t.TextXAlignment=(center and true) and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left
    t.AnchorPoint=(center and true) and Vector2.new(0.5,0.5) or Vector2.new(0,0.5)
    t.Size=UDim2.fromOffset(center and 260 or 200,18)
end

local function dot(pos,color,size)
    dotN=dotN+1
    local f=getDotAt(dotN)
    f.Visible=true
    f.Position=UDim2.fromOffset(pos.X,pos.Y)
    f.Size=UDim2.fromOffset(size or 3,size or 3)
    f.BackgroundColor3=color or ACCENT
    f.BackgroundTransparency=0
end

local function cross(p,color,size,thick)
    line(Vector2.new(p.X-size,p.Y-size),Vector2.new(p.X+size,p.Y+size),color,thick or 1,0)
    line(Vector2.new(p.X-size,p.Y+size),Vector2.new(p.X+size,p.Y-size),color,thick or 1,0)
end

local function drawCorners(rect,color)
    local x,y,w,h=rect.X,rect.Y,rect.W,rect.H
    local L=math.clamp(math.min(w,h)*0.24,4,26)
    local T=1.2
    line(Vector2.new(x,y),Vector2.new(x+L,y),color,T)
    line(Vector2.new(x,y),Vector2.new(x,y+L),color,T)
    line(Vector2.new(x+w,y),Vector2.new(x+w-L,y),color,T)
    line(Vector2.new(x+w,y),Vector2.new(x+w,y+L),color,T)
    line(Vector2.new(x,y+h),Vector2.new(x+L,y+h),color,T)
    line(Vector2.new(x,y+h),Vector2.new(x,y+h-L),color,T)
    line(Vector2.new(x+w,y+h),Vector2.new(x+w-L,y+h),color,T)
    line(Vector2.new(x+w,y+h),Vector2.new(x+w,y+h-L),color,T)
end

local SKEL={
    {"Head","UpperTorso"},{"UpperTorso","LowerTorso"},
    {"UpperTorso","LeftUpperArm"},{"LeftUpperArm","LeftLowerArm"},{"LeftLowerArm","LeftHand"},
    {"UpperTorso","RightUpperArm"},{"RightUpperArm","RightLowerArm"},{"RightLowerArm","RightHand"},
    {"LowerTorso","LeftUpperLeg"},{"LeftUpperLeg","LeftLowerLeg"},{"LeftLowerLeg","LeftFoot"},
    {"LowerTorso","RightUpperLeg"},{"RightUpperLeg","RightLowerLeg"},{"RightLowerLeg","RightFoot"},
}

local function project(cam,v3)
    local s,on=cam:WorldToViewportPoint(v3)
    if not on then return nil end
    return Vector2.new(s.X,s.Y)
end

local function drawPlayerESP(pl,cam,vp)
    if pl==LP then return end
    local char=pl.Character
    if not char then return end
    local head=char:FindFirstChild("Head")
    local hrp=char:FindFirstChild("HumanoidRootPart")
    if not (head and hrp) then return end
    local hum=char:FindFirstChildOfClass("Humanoid")
    local pos=hrp.Position
    local camPos=cam.CFrame.Position
    local dx,dy,dz=pos.X-camPos.X,pos.Y-camPos.Y,pos.Z-camPos.Z
    local dist=math.sqrt(dx*dx+dy*dy+dz*dz)
    local maxD=tonumber(CFG.ESP_MaxDist) or 800
    if dist>maxD then return end
    local size,cf=nil,nil
    local okb=pcall(function()
        local sz,c=char:GetBoundingBox()
        size,cf=sz,c
    end)
    local topPos,bottomPos,widthK
    if okb and typeof(size)=="Vector3" and typeof(cf)=="CFrame" then
        topPos=cf.Position+Vector3.new(0,size.Y*0.5,0)
        bottomPos=cf.Position-Vector3.new(0,size.Y*0.5,0)
        widthK=math.clamp(size.X/size.Y*1.2,0.4,1.15)
    else
        topPos=head.Position+Vector3.new(0,0.6,0)
        bottomPos=pos-Vector3.new(0,3.0,0)
        widthK=0.6
    end
    local pTop=project(cam,topPos)
    local pBot=project(cam,bottomPos)
    local pHead=project(cam,head.Position)
    if not pTop or not pBot or not pHead then return end
    if pTop.X<-300 or pTop.X>vp.X+300 or pTop.Y<-300 or pTop.Y>vp.Y+300 then return end
    local h=math.abs(pBot.Y-pTop.Y)
    if h<8 then h=8 end
    local w=h*widthK
    local x=pTop.X-w*0.5
    local y=pTop.Y
    local ally=SA.isAlly and SA.isAlly(pl) or false
    local col=ally and BLUE or RED

    if CFG.ESP_Corner then
        drawCorners({X=x,Y=y,W=w,H=h},col)
    end
    if CFG.ESP_Health and hum then
        local frac=0
        local mx=hum.MaxHealth
        if mx and mx>0 then frac=math.clamp(hum.Health/mx,0,1) end
        local bx=x-7
        line(Vector2.new(bx,y),Vector2.new(bx,y+h),Color3.fromRGB(30,30,34),3,0.2)
        line(Vector2.new(bx,y+h*(1-frac)),Vector2.new(bx,y+h),Color3.fromRGB(90,255,130),3,0)
        if CFG.ESP_HealthText then
            txt(string.format("%d",math.floor(hum.Health)),Vector2.new(bx-14,y+h*(1-frac)),Color3.fromRGB(220,255,220),11,true)
        end
    end
    local yCursor=pHead.Y-20
    if CFG.ESP_Name then
        txt(pl.Name,Vector2.new(pHead.X,yCursor),col,tonumber(CFG.ESP_TextSize) or 13,true)
        yCursor=yCursor-15
    end
    if CFG.ESP_Team and ally then
        txt("队友",Vector2.new(pHead.X,yCursor),BLUE,11,true)
        yCursor=yCursor-14
    end
    if CFG.AntiCarGod and SA.isCarGod and SA.isCarGod(pl) then
        txt("车载无敌",Vector2.new(pHead.X,yCursor),Color3.fromRGB(255,170,60),11,true)
        yCursor=yCursor-14
    end
    if CFG.IgnoreShield and SA.isShielded and SA.isShielded(char) then
        txt("无敌保护",Vector2.new(pHead.X,yCursor),Color3.fromRGB(255,220,90),11,true)
        yCursor=yCursor-14
    end
    if CFG.FinishDowned and SA.downedGraceRemaining then
        local rem=SA.downedGraceRemaining(char)
        if rem>0.02 then
            txt(string.format("倒地保护 %.1fs",rem),Vector2.new(pHead.X,yCursor),Color3.fromRGB(255,140,200),11,true)
            yCursor=yCursor-14
        end
    end
    if CFG.ESP_Weapon then
        local tool=char:FindFirstChildOfClass("Tool")
        local wn=tool and (tool:GetAttribute("Weapon") or tool.Name)
        if wn then
            txt(tostring(wn),Vector2.new(pHead.X,yCursor),Color3.fromRGB(200,210,220),11,true)
            yCursor=yCursor-14
        end
    end
    if CFG.ESP_Armor then
        local armor=char:GetAttribute("Armor")
        if armor and armor>0 then
            txt("护甲 "..tostring(armor),Vector2.new(pHead.X,yCursor),Color3.fromRGB(140,200,255),11,true)
        end
    end
    if CFG.ESP_Dist then
        txt(string.format("%dm",math.floor(dist)),Vector2.new(pBot.X,pBot.Y+6),Color3.fromRGB(180,190,200),11,true)
    end
    if CFG.ESP_HeadDot then
        cross(pHead,col,3,1.2)
    end
    if CFG.ESP_Skeleton then
        for i=1,#SKEL do
            local a=char:FindFirstChild(SKEL[i][1])
            local b=char:FindFirstChild(SKEL[i][2])
            if a and b and a:IsA("BasePart") and b:IsA("BasePart") then
                local pa=project(cam,a.Position)
                local pb=project(cam,b.Position)
                if pa and pb then line(pa,pb,col,1.5,0.15) end
            end
        end
    end
    if CFG.ESP_Line then
        line(Vector2.new(vp.X*0.5,vp.Y),pHead,col,1,0.15)
    end
end

local function drawVehicles(cam)
    local tags=CS:GetTagged("Vehicle")
    for i=1,#tags do
        local m=tags[i]
        local ok,pos=pcall(function()
            if m:IsA("Model") then local piv=m:GetPivot(); if typeof(piv)=="CFrame" then return piv.Position elseif typeof(piv)=="Vector3" then return piv end return nil end
            if m:IsA("BasePart") then return m.Position end
            return nil
        end)
        if ok and pos then
            local p=project(cam,pos+Vector3.new(0,2,0))
            if p then
                local hp=m:GetAttribute("Health")
                local mx=m:GetAttribute("MaxHealth")
                local label=tostring(m.Name)
                if CFG.ESP_VehHealth and type(hp)=="number" then
                    label=label.."  "..tostring(hp).."/"..tostring(mx or 0)
                end
                txt(label,p,YELLOW,12,true)
            end
        end
    end
end

local function drawRadar(cam,vp)
    if not (CFG.ESP and CFG.ESP_Radar) then return end
    local size=140
    local x=20
    local y=vp.Y-size-20
    local a=Vector2.new(x,y)
    local b=Vector2.new(x+size,y+size)
    line(a,Vector2.new(b.X,a.Y),ACCENT,1.5,0.35)
    line(Vector2.new(b.X,a.Y),b,ACCENT,1.5,0.35)
    line(b,Vector2.new(a.X,b.Y),ACCENT,1.5,0.35)
    line(Vector2.new(a.X,b.Y),a,ACCENT,1.5,0.35)
    local lpChar=LP.Character
    local hrp=lpChar and lpChar:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    local center=Vector2.new(x+size*0.5,y+size*0.5)
    local range=200
    local scale=(size*0.5)/range
    local players=Players:GetPlayers()
    for i=1,#players do
        local pl=players[i]
        if pl~=LP and pl.Character then
            local ch=pl.Character:FindFirstChild("HumanoidRootPart")
            if ch then
                local lv=cam.CFrame:VectorToObjectSpace(ch.Position-hrp.Position)
                local p=Vector2.new(center.X+lv.X*scale,center.Y+lv.Z*scale)
                local ally=SA.isAlly and SA.isAlly(pl) or false
                cross(p,ally and BLUE or RED,2.5,1.5)
            end
        end
    end
end

local function drawFovCircle(cam,vp)
    if not (CFG.ESP and CFG.ESP_FOVCircle) then return end
    local fov=tonumber(CFG.FOV) or 360
    if fov>=360 then return end
    local c=vp*0.5
    local fovCam=cam.FieldOfView or 70
    local rad=math.tan(math.rad(fov*0.5))/math.tan(math.rad(fovCam*0.5))*(vp.Y*0.5)
    rad=math.clamp(rad,20,4000)
    local prev=nil
    for i=0,32 do
        local ang=i/32*math.pi*2
        local p=Vector2.new(c.X+math.cos(ang)*rad,c.Y+math.sin(ang)*rad)
        if prev then line(prev,p,ACCENT,1.2,0.35) end
        prev=p
    end
end

local function drawCrosshair(vp)
    if not (CFG.ESP and CFG.ESP_Crosshair) then return end
    local c=vp*0.5
    local g=4
    local l=8
    line(Vector2.new(c.X-l-g,c.Y),Vector2.new(c.X-g,c.Y),ACCENT,1.5,0)
    line(Vector2.new(c.X+g,c.Y),Vector2.new(c.X+l+g,c.Y),ACCENT,1.5,0)
    line(Vector2.new(c.X,c.Y-l-g),Vector2.new(c.X,c.Y-g),ACCENT,1.5,0)
    line(Vector2.new(c.X,c.Y+g),Vector2.new(c.X,c.Y+l+g),ACCENT,1.5,0)
end

local function drawHitFx(vp)
    if not (CFG.HitFx and SA.state and SA.state.hitAt) then return end
    local age=os.clock()-SA.state.hitAt
    if age>0.18 or age<0 then return end
    local c=vp*0.5
    local s=6
    line(Vector2.new(c.X-s,c.Y-s),Vector2.new(c.X-s*2,c.Y-s*2),ACCENT,2,0)
    line(Vector2.new(c.X+s,c.Y-s),Vector2.new(c.X+s*2,c.Y-s*2),ACCENT,2,0)
    line(Vector2.new(c.X-s,c.Y+s),Vector2.new(c.X-s*2,c.Y+s*2),ACCENT,2,0)
    line(Vector2.new(c.X+s,c.Y+s),Vector2.new(c.X+s*2,c.Y+s*2),ACCENT,2,0)
end

-- ===== HUD（精简版，按启用项动态收缩） =====
local playerGui=LP:WaitForChild("PlayerGui")
local hudGui=Instance.new("ScreenGui")
hudGui.Name="SA_HUD"
hudGui.ResetOnSpawn=false
hudGui.IgnoreGuiInset=true
hudGui.DisplayOrder=120
hudGui.Parent=playerGui

local hud=Instance.new("Frame")
hud.Name="SAHud"
hud.AnchorPoint=Vector2.new(0,0)
hud.Position=UDim2.new(0,12,0,12)
hud.Size=UDim2.fromOffset(150,60)
hud.BackgroundColor3=Color3.fromRGB(12,14,19)
hud.BackgroundTransparency=0.4
hud.BorderSizePixel=0
hud.Parent=hudGui
local hc=Instance.new("UICorner")
hc.CornerRadius=UDim.new(0,7)
hc.Parent=hud
local hstroke=Instance.new("UIStroke")
hstroke.Color=Color3.fromRGB(0,255,210)
hstroke.Transparency=0.85
hstroke.Thickness=1
hstroke.Parent=hud

local HUD_DEFS={
    {id="HUD_Watermark",label="SA",key="wm"},
    {id="HUD_FPS",label="FPS",key="fps"},
    {id="HUD_Ping",label="PING",key="ping"},
    {id="HUD_Clock",label="TIME",key="time"},
    {id="HUD_Money",label="$",key="money"},
    {id="HUD_Ammo",label="AMMO",key="ammo"},
    {id="HUD_SafeZone",label="ZONE",key="zone"},
    {id="HUD_Players",label="PLY",key="players"},
    {id="HUD_Kills",label="KILL",key="kills"},
}

local hudRows={}
for i,def in ipairs(HUD_DEFS) do
    local lbl=Instance.new("TextLabel")
    lbl.BackgroundTransparency=1
    lbl.BorderSizePixel=0
    lbl.Size=UDim2.new(1,-12,0,14)
    lbl.Position=UDim2.new(0,6,0,6)
    lbl.Font=(i==1) and Enum.Font.GothamBold or Enum.Font.Gotham
    lbl.TextSize=(i==1) and 12 or 10
    lbl.TextXAlignment=Enum.TextXAlignment.Left
    lbl.TextColor3=(i==1) and ACCENT or Color3.fromRGB(225,232,240)
    lbl.Text=""
    lbl.Parent=hud
    hudRows[i]=lbl
end

local frames=0
local fpsT=os.clock()
local fps=0

local function updateHud(now)
    if frames>0 and now-fpsT>=1 then
        fps=math.floor(frames/(now-fpsT)+0.5)
        frames=0
        fpsT=now
    end
    local pingVal="--"
    pcall(function()
        local Stats=game:GetService("Stats")
        local v=Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
        pingVal=tostring(math.floor(v))
    end)
    local money=LP:GetAttribute("Money")
    local ch=LP.Character
    local tool=ch and ch:FindFirstChildOfClass("Tool")
    local ammo="--"
    if tool then
        local a=tool:GetAttribute("Ammo")
        local m=tool:GetAttribute("MagSize")
        if a or m then ammo=tostring(a or "?").."/"..tostring(m or "?") end
    end
    local zone="--"
    if SafeZone and SafeZone.IsIn then
        local ok,v=pcall(SafeZone.IsIn,ch)
        if ok then zone=v and "安全区" or "野外" end
    end
    local values={
        wm="SA·DELTA",
        fps=tostring(fps),
        ping=pingVal,
        time=os.date("%H:%M:%S"),
        money=tostring(money or "--"),
        ammo=ammo,
        zone=zone,
        players=tostring(#Players:GetPlayers()),
        kills=tostring(SA.state and SA.state.kills or 0),
    }
    local y=6
    for i,def in ipairs(HUD_DEFS) do
        local lbl=hudRows[i]
        local showRow=CFG[def.id] and true or false
        lbl.Visible=showRow and true or false
        if showRow then
            lbl.Position=UDim2.new(0,6,0,y)
            lbl.Text=def.label.." "..tostring(values[def.key])
            y=y+15
        end
    end
    hud.Size=UDim2.fromOffset(150,y+2)
end

local hl=nil
local function updateHighlight()
    local tp=SA.state and SA.state.target
    local char=tp and tp.Character
    if CFG.ESP and CFG.ESP_Highlight and char then
        if not hl then
            local ok,h=pcall(function() return Instance.new("Highlight") end)
            if ok and h then hl=h end
        end
        if hl then
            pcall(function()
                hl.Adornee=char
                hl.FillColor=ACCENT
                hl.OutlineColor=Color3.fromRGB(255,255,255)
                hl.FillTransparency=0.8
                hl.OutlineTransparency=0.2
                hl.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop
                hl.Parent=char
            end)
        end
    elseif hl then
        pcall(function() hl.Adornee=nil hl.Parent=nil end)
    end
end

local acc=0
local espErrCount=0
local conn=RunService.RenderStepped:Connect(function(dt)
    local okFrame,errFrame=pcall(function()
        local now=os.clock()
        frames=frames+1
        local cam=Workspace.CurrentCamera
        if not cam then return end
        local vp=cam.ViewportSize or Vector2.new(1920,1080)
        resetPools()
        if CFG.ESP then
            local players=Players:GetPlayers()
            for i=1,#players do
                    local okP,errP=xpcall(function() drawPlayerESP(players[i],cam,vp) end,function(e) return debug.traceback(tostring(e),2) end)
                if not okP and espErrCount<3 then
                    espErrCount=espErrCount+1
                    SA.log("esp err: "..tostring(errP))
                end
            end
            if CFG.ESP_Vehicle then pcall(drawVehicles,cam) end
        end
        pcall(drawRadar,cam,vp)
        pcall(drawFovCircle,cam,vp)
        pcall(drawCrosshair,vp)
        pcall(drawHitFx,vp)
        hideLeftovers()
        acc=acc+(dt or 0.016)
        if acc>=0.25 then
            acc=0
            pcall(updateHud,now)
        end
        pcall(updateHighlight)
    end)
    if not okFrame and espErrCount<3 then
        espErrCount=espErrCount+1
        SA.log("esp frame err: "..tostring(errFrame))
    end
end)

SA.cleanups[#SA.cleanups+1]=function()
    conn:Disconnect()
    pcall(function() hudGui:Destroy() end)
    pcall(function() espGui:Destroy() end)
    if hl then pcall(function() hl:Destroy() end) end
end

SA.ESP={refreshHud=function() pcall(updateHud,os.clock()) end}
SA.log("esp ready (gui)")


end
__SA_OPEN_9_SA_ESP()

local function __SA_OPEN_10_SA_Matrix()
-- SA · DELTA — 暴力矩阵化 v3：黑体地图 + 粉色霓虹结构件 + 世界地面网格 + 部件框/高亮
local SA=((getgenv and getgenv()) or _G).SA
if not SA then return end
local CFG=SA.CFG
local Players=game:GetService("Players")
local Workspace=game:GetService("Workspace")
local Lighting=game:GetService("Lighting")
local RunService=game:GetService("RunService")
local CollectionService=game:GetService("CollectionService")
local LP=Players.LocalPlayer

local TONES={
    pink={line=Color3.fromRGB(255,186,214),glow=Color3.fromRGB(255,135,190),fog=Color3.fromRGB(255,190,218)},
    rose={line=Color3.fromRGB(255,150,190),glow=Color3.fromRGB(255,86,148),fog=Color3.fromRGB(255,165,205)},
    ice={line=Color3.fromRGB(205,232,255),glow=Color3.fromRGB(150,205,255),fog=Color3.fromRGB(205,230,255)},
}
local function tone() return TONES[CFG.MatrixTone] or TONES.pink end

local savedParts=setmetatable({},{__mode="k"})
local mapParts={}
local mapModels={}
local savedTerrain={}
local savedLight={}
local savedSky={}
local boxPool={}
local hlPool={}
local gridFolder=nil
local gridRecs={}
local nodeRecs={}
local scanRecs={}
local cc=nil
local atmo=nil
local enabledNow=false
local buildRunning=false
local addedConn=nil
local matrixCount=0
local accentCount=0
local poolLogged=false
local poolErrLogged=false
local gridErrLogged=false
local buildDone=false
local lastVisualLog=0
local lastVisualParts=-1
local appliedCount=0
local excludedCount=0
local basePartCount=0
local builtTone=nil
local GRID_STEP=10
local GRID_HALF=22

local function isExcluded(part)
    if not part or not part.Parent then return true end
    if part:IsA("Terrain") then return true end
    if part.Transparency>=0.98 then return true end
    local p=part.Parent
    while p and p~=Workspace do
        if p.Name=="SA_Tracers" or p.Name=="SA_MatrixFrames" then return true end
        p=p.Parent
    end
    p=part
    local depth=0
    while p and p~=Workspace and depth<8 do
        local n=p.Name
        if n=="FX" or n=="ClientHitboxes" or n=="Cars" or n=="SA_Tracers" or n=="SA_MatrixFrames" or n=="Camera" then
            return true
        end
        p=p.Parent
        depth=depth+1
    end
    local model=part:FindFirstAncestorOfClass("Model")
    if model then
        if model:FindFirstChildOfClass("Humanoid") then return true end
        if CollectionService:HasTag(model,"Vehicle") then return true end
        local pm=model:FindFirstAncestorOfClass("Model")
        if pm and pm:FindFirstChildOfClass("Humanoid") then return true end
    end
    return false
end

local function accentName(name)
    local n=string.lower(name or "")
    for _,k in ipairs({"window","glass","light","lamp","neon","sign","emissive","glow","tube","wire","rail","frame","border","fence","fenetre","vitre","lumiere","phare","enseigne","grille","bar"}) do
        if string.find(n,k,1,true) then return true end
    end
    return false
end

local function applyPart(part)
    if savedParts[part] then return end
    if isExcluded(part) then return end
    local idx=matrixCount+1
    local accent=false
    if CFG.MatrixAccent and (CFG.MatrixGrid or CFG.MatrixRain) then
        if accentName(part.Name) then
            accent=true
        elseif idx%4==0 then
            local s=part.Size
            local vol=s.X*s.Y*s.Z
            if vol>=0.3 and vol<=5000 and math.max(s.X,s.Y,s.Z)>=1.5 then accent=true end
        end
    end
    local ok=pcall(function()
        savedParts[part]={
            Color=part.Color,Material=part.Material,Reflectance=part.Reflectance,CastShadow=part.CastShadow,Accent=accent,
        }
        if accent then
            part.Color=tone().line
            part.Material=Enum.Material.Neon
        else
            part.Color=Color3.fromRGB(10,2,16)
            part.Material=Enum.Material.SmoothPlastic
        end
        part.Reflectance=0
        if CFG.MatrixPerf then part.CastShadow=false end
    end)
    if ok then
        matrixCount=idx
        if accent then accentCount=accentCount+1 end
        mapParts[#mapParts+1]=part
        local m=part:FindFirstAncestorOfClass("Model")
        if m and not m:FindFirstChildOfClass("Humanoid") then mapModels[m]=true end
    end
end

local function ensureGrid()
    if gridFolder and gridFolder.Parent then return end
    gridFolder=Instance.new("Folder")
    gridFolder.Name="SA_MatrixFrames"
    gridFolder.Parent=Workspace
    gridRecs={}
    local len=(GRID_HALF*2+1)*GRID_STEP
    local col=tone().line
    for axis=1,2 do
        for i=-GRID_HALF,GRID_HALF do
            local p=Instance.new("Part")
            p.Name="SAGrid"
            p.Anchored=true
            p.CanCollide=false
            p.CanQuery=false
            p.CanTouch=false
            p.CastShadow=false
            p.Material=Enum.Material.Neon
            p.Color=col
            p.Transparency=0.2
            if axis==1 then
                p.Size=Vector3.new(len,0.08,0.12)
            else
                p.Size=Vector3.new(0.12,0.08,len)
            end
            p.Parent=gridFolder
            gridRecs[#gridRecs+1]={p=p,axis=axis,i=i}
        end
    end
    for i=-5,5 do
        for j=-5,5 do
            local n=Instance.new("Part")
            n.Name="SANode"
            n.Anchored=true
            n.CanCollide=false
            n.CanQuery=false
            n.CanTouch=false
            n.CastShadow=false
            n.Material=Enum.Material.Neon
            n.Color=col
            n.Transparency=0.1
            n.Size=Vector3.new(0.35,0.08,0.35)
            n.Parent=gridFolder
            nodeRecs[#nodeRecs+1]={p=n,tx=i,tz=j}
        end
    end
    for i=1,4 do
        local sp=Instance.new("Part")
        sp.Name="SAScan"
        sp.Anchored=true
        sp.CanCollide=false
        sp.CanQuery=false
        sp.CanTouch=false
        sp.CastShadow=false
        sp.Material=Enum.Material.Neon
        sp.Color=col
        sp.Transparency=0.3
        sp.Size=Vector3.new(1,0.08,0.16)
        sp.Parent=gridFolder
        scanRecs[#scanRecs+1]={p=sp,i=i}
    end
end

local function restoreAll()
    if addedConn then pcall(function() addedConn:Disconnect() end) addedConn=nil end
    for part,s in pairs(savedParts) do
        pcall(function()
            if part.Parent then
                part.Color=s.Color
                part.Material=s.Material
                part.Reflectance=s.Reflectance
                part.CastShadow=s.CastShadow
            end
        end)
    end
    savedParts={}
    setmetatable(savedParts,{__mode="k"})
    mapParts={}
    mapModels={}
    matrixCount=0
    accentCount=0
    for mat,col in pairs(savedTerrain) do
        pcall(function() Workspace.Terrain:SetMaterialColor(mat,col) end)
    end
    savedTerrain={}
    for k,v in pairs(savedLight) do
        pcall(function() Lighting[k]=v end)
    end
    savedLight={}
    for k,v in pairs(savedSky) do
        pcall(function() Lighting:FindFirstChildOfClass("Sky")[k]=v end)
    end
    savedSky={}
    for i=1,#boxPool do pcall(function() boxPool[i]:Destroy() end) end
    for i=1,#hlPool do pcall(function() hlPool[i]:Destroy() end) end
    boxPool={}; hlPool={}
    if gridFolder then pcall(function() gridFolder:Destroy() end) gridFolder=nil end
    gridRecs={}; nodeRecs={}; scanRecs={}
    poolLogged=false
    poolErrLogged=false
    gridErrLogged=false
    buildDone=false
    lastVisualLog=0
    appliedCount=0
    excludedCount=0
    basePartCount=0
    builtTone=nil
    if cc then pcall(function() cc:Destroy() end) cc=nil end
    if atmo then pcall(function() atmo:Destroy() end) atmo=nil end
end

local function saveLight()
    local names={"Ambient","OutdoorAmbient","Brightness","FogColor","FogStart","FogEnd","GlobalShadows","EnvironmentDiffuseScale","EnvironmentSpecularScale"}
    for _,k in ipairs(names) do
        local ok,v=pcall(function() return Lighting[k] end)
        if ok then savedLight[k]=v end
    end
    local sky=Lighting:FindFirstChildOfClass("Sky")
    if sky then
        for _,k in ipairs({"StarCount","CelestialBodiesShown","SunAngularSize","MoonAngularSize"}) do
            local ok,v=pcall(function() return sky[k] end)
            if ok then savedSky[k]=v end
        end
    end
end

local function applyLight()
    local t=tone()
    saveLight()
    pcall(function()
        Lighting.Ambient=Color3.fromRGB(30,6,16)
        Lighting.OutdoorAmbient=Color3.fromRGB(140,35,70)
        Lighting.Brightness=1.4
        Lighting.FogColor=t.fog
        Lighting.FogStart=40
        Lighting.FogEnd=520
        Lighting.EnvironmentDiffuseScale=0
        Lighting.EnvironmentSpecularScale=0
        if CFG.MatrixPerf then Lighting.GlobalShadows=false end
    end)
    local sky=Lighting:FindFirstChildOfClass("Sky")
    if sky then
        pcall(function()
            sky.StarCount=0
            sky.CelestialBodiesShown=false
            sky.SunAngularSize=0
            sky.MoonAngularSize=0
        end)
    end
    if not cc then
        cc=Instance.new("ColorCorrectionEffect")
        cc.Name="SA_MatrixCC"
        cc.Parent=Lighting
    end
    cc.Enabled=true
    cc.Brightness=0.02
    cc.Contrast=1.35
    cc.Saturation=0.35
    cc.TintColor=Color3.fromRGB(255,205,228)
    if not atmo then
        pcall(function()
            atmo=Instance.new("Atmosphere")
            atmo.Name="SA_MatrixAtmo"
            atmo.Parent=Lighting
        end)
    end
    if atmo then
        pcall(function()
            atmo.Density=0.45
            atmo.Offset=0
            atmo.Glare=0
            atmo.Haze=0
            atmo.Color=t.fog
            atmo.Decay=Color3.fromRGB(12,1,6)
        end)
    end
    local terrain=Workspace.Terrain
    if terrain then
        local okM,mats=pcall(function() return Enum.Material:GetEnumItems() end)
        if okM and mats then
            for _,mat in ipairs(mats) do
                local ok,col=pcall(function() return terrain:GetMaterialColor(mat) end)
                if ok and col then
                    savedTerrain[mat]=col
                    pcall(function()
                        if mat==Enum.Material.Water then
                            terrain:SetMaterialColor(mat,Color3.fromRGB(86,14,46))
                        else
                            terrain:SetMaterialColor(mat,Color3.fromRGB(10,1,6))
                        end
                    end)
                end
            end
        end
    end
end

local function buildPools()
    for i=1,#boxPool do pcall(function() boxPool[i]:Destroy() end) end
    for i=1,#hlPool do pcall(function() hlPool[i]:Destroy() end) end
    boxPool={}; hlPool={}
    local t=tone()
    local cap=CFG.MatrixPerf and 600 or 1200
    local n=math.clamp(math.floor(tonumber(CFG.MatrixDensity) or 700),0,cap)
    for i=1,n do
        local b=Instance.new("SelectionBox")
        b.Name="SA_MatrixBox"
        b.Color3=t.line
        b.LineThickness=math.clamp(tonumber(CFG.MatrixLine) or 0.12,0.04,0.25)
        b.Transparency=0
        pcall(function() b.SurfaceTransparency=1 end)
        b.Parent=Workspace
        boxPool[#boxPool+1]=b
    end
    local hn=math.clamp(math.floor(n/3),0,24)
    for i=1,hn do
        local h=Instance.new("Highlight")
        h.Name="SA_MatrixHL"
        h.FillColor=Color3.fromRGB(0,0,0)
        h.FillTransparency=1
        h.OutlineColor=t.line
        h.OutlineTransparency=0.0
        h.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop
        h.Enabled=true
        h.Parent=Workspace
        hlPool[#hlPool+1]=h
    end
    poolLogged=false
    poolErrLogged=false
end

local function nearestParts(limit,maxDist)
    local cam=Workspace.CurrentCamera
    if not cam then return {} end
    local cp=cam.CFrame.Position
    local maxD2=maxDist*maxDist
    local top={}
    local worst=math.huge
    for i=1,#mapParts do
        local p=mapParts[i]
        if p.Parent then
            local pos=p.Position
            local dx,dy,dz=pos.X-cp.X,pos.Y-cp.Y,pos.Z-cp.Z
            local d2=dx*dx+dy*dy+dz*dz
            if d2<=maxD2 and d2<worst then
                top[#top+1]={p=p,d=d2}
                if #top>=limit*3 then
                    table.sort(top,function(a,b) return a.d<b.d end)
                    while #top>limit do table.remove(top) end
                    worst=top[#top].d
                end
            end
        end
    end
    table.sort(top,function(a,b) return a.d<b.d end)
    while #top>limit do table.remove(top) end
    return top
end

local function updateGrid(cam)
    if not cam then return end
    ensureGrid()
    local camPos=cam.CFrame.Position
    local rp=RaycastParams.new()
    rp.FilterType=Enum.RaycastFilterType.Exclude
    local ex={}
    local function add(x) if x then ex[#ex+1]=x end end
    add(LP.Character)
    add(Workspace:FindFirstChild("FX"))
    add(Workspace:FindFirstChild("ClientHitboxes"))
    add(Workspace:FindFirstChild("Cars"))
    add(Workspace:FindFirstChild("SA_Tracers"))
    add(Workspace:FindFirstChild("SA_MatrixFrames"))
    rp.FilterDescendantsInstances=ex
    rp.IgnoreWater=false
    local hit=Workspace:Raycast(camPos+Vector3.new(0,2,0),Vector3.new(0,-350,0),rp)
    local gy=hit and (hit.Position.Y+0.08) or (camPos.Y-9)
    local sx=math.floor(camPos.X/GRID_STEP+0.5)*GRID_STEP
    local sz=math.floor(camPos.Z/GRID_STEP+0.5)*GRID_STEP
    local t=tone()
    local spd=tonumber(CFG.MatrixSpeed) or 1
    local pulse=0.5+0.5*math.sin(os.clock()*spd*2.4)
    local vis=CFG.MatrixGrid and true or false
    for i=1,#gridRecs do
        local rec=gridRecs[i]
        local p=rec.p
        if not vis then p.Transparency=1 end
        if vis then
            p.Color=t.line
            p.Transparency=math.clamp(0.20+0.20*pulse,0,0.8)
            if rec.axis==1 then
                p.CFrame=CFrame.new(camPos.X,gy,sz+rec.i*GRID_STEP)
            else
                p.CFrame=CFrame.new(sx+rec.i*GRID_STEP,gy,camPos.Z)
            end
        end
    end
    local nvis=CFG.MatrixNodes and true or false
    for i=1,#nodeRecs do
        local rec=nodeRecs[i]
        local p=rec.p
        if not nvis then p.Transparency=1 end
        if nvis then
            p.CFrame=CFrame.new(sx+rec.tx*GRID_STEP,gy+0.06,sz+rec.tz*GRID_STEP)
            p.Color=t.line
            local d=math.sqrt(rec.tx*rec.tx+rec.tz*rec.tz)
            local tw=0.5+0.5*math.sin(os.clock()*spd*4-d*0.7)
            p.Transparency=math.clamp(0.5-0.42*tw,0,0.9)
        end
    end
    local svis=CFG.MatrixScan and true or false
    local phase=(os.clock()*spd*30)%90
    local half=8+phase
    local alpha=math.clamp(1-phase/90,0,1)
    for i=1,#scanRecs do
        local rec=scanRecs[i]
        local p=rec.p
        if not svis then p.Transparency=1 end
        if svis then
            p.Color=t.glow
            p.Transparency=math.clamp(0.15+0.75*(1-alpha),0,1)
            local L=half*2+0.4
            if rec.i==1 then
                p.Size=Vector3.new(L,0.08,0.18)
                p.CFrame=CFrame.new(camPos.X,gy+0.10,camPos.Z+half)
            elseif rec.i==2 then
                p.Size=Vector3.new(L,0.08,0.18)
                p.CFrame=CFrame.new(camPos.X,gy+0.10,camPos.Z-half)
            elseif rec.i==3 then
                p.Size=Vector3.new(0.18,0.08,L)
                p.CFrame=CFrame.new(camPos.X+half,gy+0.10,camPos.Z)
            else
                p.Size=Vector3.new(0.18,0.08,L)
                p.CFrame=CFrame.new(camPos.X-half,gy+0.10,camPos.Z)
            end
        end
    end
end

local function updatePools()
    if not enabledNow then return end
    local cam=Workspace.CurrentCamera
    if not cam then return end
    local okG,errG=pcall(updateGrid,cam)
    if not okG and not gridErrLogged then
        gridErrLogged=true
        SA.log("matrix grid err: "..tostring(errG))
    end
    local t=tone()
    local spd=tonumber(CFG.MatrixSpeed) or 1
    local pulse=0.5+0.5*math.sin(os.clock()*spd*2.4)
    local n=#boxPool
    local near=nearestParts(math.max(n,24),tonumber(CFG.MatrixDist) or 600)
    for i=1,n do
        local b=boxPool[i]
        local item=near[i]
        if item and CFG.MatrixGrid then
            b.Adornee=item.p
            b.Color3=t.line
            b.LineThickness=math.clamp(tonumber(CFG.MatrixLine) or 0.18,0.06,0.30)
            local wave=0.5+0.5*math.sin(os.clock()*spd*3.2-math.sqrt(item.d or 0)*0.18)
            b.Transparency=math.clamp(0.0+0.14*(1-wave),0,0.25)
        else
            b.Adornee=nil
        end
    end
    local hn=#hlPool
    if hn>0 and CFG.MatrixRain then
        local used={}
        local hi=1
        for i=1,#near do
            if hi>hn then break end
            local part=near[i].p
            if not used[part] then
                used[part]=true
                local h=hlPool[hi]
                h.Adornee=part
                h.OutlineColor=t.line
                h.FillColor=t.glow
                h.FillTransparency=0.92
                h.OutlineTransparency=math.clamp(0.03+0.20*(1-pulse),0,1)
                hi=hi+1
            end
        end
        for i=hi,hn do hlPool[i].Adornee=nil end
    else
        for i=1,hn do hlPool[i].Adornee=nil end
    end
    if builtTone~=CFG.MatrixTone then
        builtTone=CFG.MatrixTone
        for part,s in pairs(savedParts) do
            if s.Accent and part.Parent then
                pcall(function() part.Color=t.line end)
            elseif part.Parent then
                pcall(function() part.Color=Color3.fromRGB(10,2,16) end)
            end
        end
        local ag=Workspace:FindFirstChild("SA_MatrixFrames")
        if ag then
            for _,p in ipairs(ag:GetChildren()) do
                if p:IsA("BasePart") then pcall(function() p.Color=t.line end) end
            end
        end
    end
    if (not poolLogged) or (buildDone and ((os.clock()-(lastVisualLog or 0)>15) or lastVisualParts~=#mapParts)) then
        poolLogged=true
        lastVisualLog=os.clock()
        lastVisualParts=#mapParts
        SA.log("matrix visuals parts="..#mapParts.." boxes="..#boxPool.." hl="..#hlPool.." grid="..#gridRecs.." nodes="..#nodeRecs.." scan="..#scanRecs.." accent="..accentCount.." done="..tostring(buildDone))
    end
end

local function startBuild()
    if buildRunning then return end
    buildRunning=true
    buildDone=false
    appliedCount=0
    excludedCount=0
    basePartCount=0
    task.spawn(function()
        local descendants=Workspace:GetDescendants()
        local count=0
        for i=1,#descendants do
            if not enabledNow then break end
            local d=descendants[i]
            if d:IsA("BasePart") then
                basePartCount=basePartCount+1
                local before=#mapParts
                applyPart(d)
                if #mapParts>before then appliedCount=appliedCount+1 else excludedCount=excludedCount+1 end
            end
            count=count+1
            if count>=1500 then
                count=0
                task.wait()
            end
        end
        buildRunning=false
        buildDone=true
        SA.log("matrix build done base="..tostring(basePartCount).." applied="..tostring(appliedCount).." excluded="..tostring(excludedCount))
    end)
end

local function setEnabled(on)
    if on then
        if enabledNow then return end
        enabledNow=true
        local ok1,e1=pcall(applyLight)
        if not ok1 then SA.log("matrix light err: "..tostring(e1)) end
        local ok2,e2=pcall(buildPools)
        if not ok2 then SA.log("matrix pools err: "..tostring(e2)) end
        local ok3,e3=pcall(ensureGrid)
        if not ok3 then SA.log("matrix grid err: "..tostring(e3)) end
        startBuild()
        if addedConn then pcall(function() addedConn:Disconnect() end) end
        addedConn=Workspace.DescendantAdded:Connect(function(d)
            if not enabledNow then return end
            if d:IsA("BasePart") then pcall(applyPart,d) end
        end)
        SA.log("matrix ON")
    else
        enabledNow=false
        restoreAll()
        SA.log("matrix OFF")
    end
end

local acc=0
local conn=RunService.RenderStepped:Connect(function(dt)
    local want=CFG.Enabled and CFG.Matrix
    if want~=enabledNow then
        pcall(setEnabled,want and true or false)
    end
    if not enabledNow then return end
    acc=acc+(dt or 0.016)
    if acc<0.18 then return end
    acc=0
    local okU,errU=pcall(updatePools)
    if not okU and not poolErrLogged then
        poolErrLogged=true
        SA.log("matrix pool err: "..tostring(errU))
    end
end)

SA.cleanups[#SA.cleanups+1]=function()
    pcall(function() conn:Disconnect() end)
    enabledNow=false
    restoreAll()
end
SA.Matrix={setEnabled=setEnabled}
SA.log("matrix ready")

end
__SA_OPEN_10_SA_Matrix()


end)
local __saG = (getgenv and getgenv()) or _G
if __saCoreOk and __saG.SA and __saG.SA.FEATS and __saG.SA.CFG then
    __saG.__SA_COMBAT_OK = true
else
    __saG.__SA_COMBAT_OK = false
end

-- sa_extensions.lua — pure UI external extension (no SA UI / no SA controls)
local __extG = (getgenv and getgenv()) or _G
if type(Rlin) ~= "table" then Rlin = __extG.Rlin end
if type(Rlin) ~= "table" then return end

-- Categories (the pure UI starts with an empty category list).
if type(Rlin.SetCategories) == "function" then
    pcall(Rlin.SetCategories, {
        { id = "COMBAT",  label = "战斗", image = 79553288246001 },
        { id = "MOVE",    label = "移动", image = 84975379290297 },
        { id = "RENDER",  label = "渲染", image = 140044849060953 },
        { id = "HOME",    label = "主页", image = 123110829155178 },
        { id = "DEBUG",   label = "调试", image = 126688543664699 },
        { id = "HUD",     label = "HUD" },
        { id = "VEHICLE", label = "载具" },
        { id = "FX",      label = "特效" },
        { id = "MISC",    label = "杂项", image = 111824680696135 },
        { id = "UI",      label = "界面" },
    })
end

-- First ported SA feature: SpeedHack + JumpBoost, using the pure UI's own controls.
Rlin.AddModule({
    id = "SpeedHack", name = "移速加速", desc = "SA 移植 · 移速倍率 / 平滑",
    category = "MOVE", defaultOn = false,
    settings = {
        { type = "slider", key = "速度倍率", min = 1, max = 3, step = 0.05, def = 1.15 },
        { type = "slider", key = "速度平滑", min = 0.02, max = 0.5, step = 0.02, def = 0.12 },
    },
})
Rlin.AddModule({
    id = "JumpBoost", name = "高跳", desc = "SA 移植 · 跳跃倍率",
    category = "MOVE", defaultOn = false,
    settings = {
        { type = "slider", key = "跳跃倍率", min = 1, max = 2.5, step = 0.05, def = 1.2 },
    },
})

local State = Rlin.State
local currentHum, baseWalk, baseJump, curSpeed = nil, nil, nil, 0
local function restore()
    if currentHum then
        pcall(function()
            if baseWalk then currentHum.WalkSpeed = baseWalk end
            if baseJump then currentHum.JumpPower = baseJump end
        end)
    end
    currentHum, baseWalk, baseJump, curSpeed = nil, nil, nil, 0
end
local function tick(dt)
    if not State or not State:IsEnabled("SpeedHack") then restore(); return end
    local lp = (Rlin._ and type(Rlin._.localPlayer) == "function") and Rlin._.localPlayer()
    local ch = lp and lp.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then restore(); return end
    if hum ~= currentHum then
        restore()
        currentHum, baseWalk, baseJump = hum, hum.WalkSpeed or 16, hum.JumpPower
        curSpeed = baseWalk
    end
    local mult = tonumber(State:GetSetting("SpeedHack", "速度倍率")) or 1.15
    local smooth = tonumber(State:GetSetting("SpeedHack", "速度平滑")) or 0.12
    local target = (baseWalk or 16) * mult
    local k = 1 - math.exp(-(tonumber(dt) or 0.016) / math.max(0.02, smooth))
    curSpeed = curSpeed + (target - curSpeed) * k
    pcall(function() hum.WalkSpeed = curSpeed end)
end
local rs = (Rlin._ and Rlin._.RunService) or Rlin.RunService
if rs and type(Rlin._ and Rlin._.connect) == "function" then
    Rlin._.connect(rs.RenderStepped, function(dt) pcall(tick, dt) end)
elseif rs and type(rs.RenderStepped) == "table" and type(rs.RenderStepped.Connect) == "function" then
    rs.RenderStepped:Connect(function(dt) pcall(tick, dt) end)
end

-- Separate high-jump module (does not affect SpeedHack).
local jumpState = { hum = nil, base = nil, active = false, serial = 0 }
local function jumpDelay(sec, fn)
    if type(task) == "table" and type(task.delay) == "function" then
        task.delay(sec, fn)
    elseif Rlin._ and type(Rlin._.delay) == "function" then
        Rlin._.delay(sec, fn)
    end
end
local function restoreJump()
    local hum, base = jumpState.hum, jumpState.base
    jumpState.hum, jumpState.base = nil, nil
    jumpState.active = false
    jumpState.serial = jumpState.serial + 1
    local serial = jumpState.serial
    if not (hum and base) then return end
    -- Restore immediately, then a few times in case the game rewrites JumpPower
    -- on the next frames. Never re-apply while the player re-enabled the module.
    local function apply()
        if serial ~= jumpState.serial then return end
        if State and State:IsEnabled("JumpBoost") then return end
        pcall(function() hum.JumpPower = base end)
    end
    apply()
    for i = 1, 5 do jumpDelay(i * 0.1, apply) end
end
local function tickJump()
    if not State or not State:IsEnabled("JumpBoost") then
        if jumpState.active or jumpState.hum then restoreJump() end
        return
    end
    local lp = (Rlin._ and type(Rlin._.localPlayer) == "function") and Rlin._.localPlayer()
    local ch = lp and lp.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then restoreJump(); return end
    if hum ~= jumpState.hum or not jumpState.active then
        if jumpState.hum ~= hum then restoreJump() end
        jumpState.hum = hum
        jumpState.base = hum.JumpPower or 50
        jumpState.active = true
        jumpState.serial = jumpState.serial + 1
    end
    local jm = tonumber(State:GetSetting("JumpBoost", "跳跃倍率")) or 1.2
    pcall(function() hum.JumpPower = (jumpState.base or 50) * jm end)
end

if State and type(State.AddListener) == "function" then
    State:AddListener(function(reason, id)
        if reason == "toggle" and id == "SpeedHack" and not State:IsEnabled("SpeedHack") then restore() end
        if reason == "toggle" and id == "JumpBoost" and not State:IsEnabled("JumpBoost") then restoreJump() end
    end)
end

if rs then
    local ok = pcall(function()
        if type(Rlin._ and Rlin._.connect) == "function" then
            Rlin._.connect(rs.RenderStepped, function() pcall(tickJump) end)
        elseif type(rs.RenderStepped) == "table" and type(rs.RenderStepped.Connect) == "function" then
            rs.RenderStepped:Connect(function() pcall(tickJump) end)
        end
    end)
end

-- ===== SA Combat port (split into independent modules; no SA UI/controls) =====
pcall(function()
    -- Always register a working fallback combat module first, so the category
    -- is never empty even if the SA feature core fails in this executor.
    local function addFallbackCombat()
        if type(Rlin.State) ~= "table" then return end
        pcall(Rlin.AddModule, {
            id = "Combat", name = "自瞄", desc = "锁敌镜头自瞄（SA 核心不可用时的回退版）",
            category = "COMBAT", defaultOn = false,
            settings = {
                { type = "slider", key = "锁定范围", min = 10, max = 360, step = 5, def = 120 },
                { type = "slider", key = "最大距离", min = 10, max = 2000, step = 10, def = 500 },
                { type = "slider", key = "平滑强度", min = 1, max = 20, step = 1, def = 5 },
                { type = "choice", key = "瞄准部位", options = { "头部", "躯干" }, def = 1 },
                { type = "toggle", key = "忽略队友", def = true },
                { type = "toggle", key = "仅可见", def = false },
            },
        })
        local cam = nil
        pcall(function() cam = game:GetService("Workspace").CurrentCamera end)
        local lp = (Rlin._ and type(Rlin._.localPlayer) == "function") and Rlin._.localPlayer()
        local function step()
            if not Rlin.State:IsEnabled("Combat") then return end
            local ch = lp and lp.Character
            local root = ch and ch:FindFirstChild("HumanoidRootPart")
            if not root or not cam then return end
            local maxd = tonumber(Rlin.State:GetSetting("Combat", "最大距离")) or 500
            local smooth = tonumber(Rlin.State:GetSetting("Combat", "平滑强度")) or 5
            local fov = tonumber(Rlin.State:GetSetting("Combat", "锁定范围")) or 120
            local partName = (Rlin.State:GetSetting("Combat", "瞄准部位") == 2) and "UpperTorso" or "Head"
            local teamCheck = Rlin.State:GetSetting("Combat", "忽略队友") == true
            local wallCheck = Rlin.State:GetSetting("Combat", "仅可见") == true
            local best, bestD = nil, maxd
            pcall(function()
                local rayParams = nil
                if wallCheck and type(RaycastParams) == "function" then
                    rayParams = RaycastParams.new()
                    rayParams.FilterType = Enum.RaycastFilterType.Exclude
                    rayParams.FilterDescendantsInstances = { lp.Character }
                end
                for _, pl in ipairs(game:GetService("Players"):GetPlayers()) do
                    if pl ~= lp and pl.Character and not (teamCheck and pl.Team == lp.Team) then
                        local hum = pl.Character:FindFirstChildOfClass("Humanoid")
                        local rh = pl.Character:FindFirstChild("HumanoidRootPart")
                        if rh and hum and hum.Health > 0 then
                            local dist = (rh.Position - root.Position).Magnitude
                            if dist < bestD then
                                local hp = pl.Character:FindFirstChild(partName) or pl.Character:FindFirstChild("HumanoidRootPart")
                                if hp then
                                    local dir = hp.Position - cam.CFrame.Position
                                    local flat = Vector3.new(dir.X, 0, dir.Z)
                                    local look = cam.CFrame.LookVector
                                    local ang = math.deg(math.acos(math.clamp(look:Dot(dir.Unit), -1, 1)))
                                    local visible = true
                                    if rayParams then
                                        local hit = game:GetService("Workspace"):Raycast(cam.CFrame.Position, dir, rayParams)
                                        visible = (hit == nil or hit.Instance:IsDescendantOf(pl.Character))
                                    end
                                    if ang <= fov / 2 and visible then best, bestD = hp, dist end
                                end
                            end
                        end
                    end
                end
            end)
            if not best then return end
            local cf = cam.CFrame
            cam.CFrame = cf:Lerp(CFrame.new(cf.Position, best.Position), math.clamp(0.25 / math.max(1, smooth), 0.02, 0.5))
        end
        local rs2 = (Rlin._ and Rlin._.RunService) or Rlin.RunService
        if rs2 and type(rs2.RenderStepped) == "table" and type(rs2.RenderStepped.Connect) == "function" then
            rs2.RenderStepped:Connect(function() pcall(step) end)
        elseif Rlin._ and type(Rlin._.connect) == "function" then
            Rlin._.connect(rs2.RenderStepped, function() pcall(step) end)
        end
    end
    addFallbackCombat()

    local G = (getgenv and getgenv()) or _G
    local SA = G.SA
    if not (type(SA) == "table" and type(SA.FEATS) == "table") then
        local names = { "sa_combat_core.lua", "/sdcard/Delta/Workspace/sa_combat_core.lua", "/storage/emulated/0/奈涵/sa_combat_core.lua" }
        local src = nil
        if type(readfile) == "function" then
            for i = 1, #names do
                local ok, body = pcall(readfile, names[i])
                if ok and type(body) == "string" and body ~= "" then src = body; break end
            end
        end
        if src and type(loadstring) == "function" then
            local fn, err = loadstring(src, "sa_combat_core")
            if fn then
                local coreOk = pcall(fn)
                SA = G.SA
                if coreOk and type(SA) == "table" and type(SA.FEATS) == "table" and type(SA.CFG) == "table" then
                    G.__SA_COMBAT_OK = true
                end
            else
                pcall(function() warn("[SA combat] " .. tostring(err)) end)
            end
        end
    end

    if not (G.__SA_COMBAT_OK and type(SA) == "table" and type(SA.FEATS) == "table" and type(SA.CFG) == "table") then
        G.__SA_COMBAT_ERR = "core not loaded"
        pcall(function() warn("[SA combat] core not loaded, fallback 自瞄 stays") end)
        Rlin.AddModule({
            id = "AutoFire", name = "自动开火", desc = "准星附近有目标时自动触发手中工具",
            category = "COMBAT", defaultOn = false,
            settings = {
                { type = "slider", key = "触发范围", min = 5, max = 120, step = 5, def = 30 },
                { type = "slider", key = "开火间隔", min = 0.05, max = 0.5, step = 0.01, def = 0.1 },
            },
        })
        local lp2 = (Rlin._ and type(Rlin._.localPlayer) == "function") and Rlin._.localPlayer()
        local lastShot = 0
        local function autoFireStep()
            if not Rlin.State:IsEnabled("AutoFire") then return end
            local now = os.clock()
            local interval = tonumber(Rlin.State:GetSetting("AutoFire", "开火间隔")) or 0.1
            if now - lastShot < interval then return end
            local ch = lp2 and lp2.Character
            local root = ch and ch:FindFirstChild("HumanoidRootPart")
            local cam = nil
            pcall(function() cam = game:GetService("Workspace").CurrentCamera end)
            if not root or not cam then return end
            local range = tonumber(Rlin.State:GetSetting("AutoFire", "触发范围")) or 30
            local found = false
            pcall(function()
                for _, pl in ipairs(game:GetService("Players"):GetPlayers()) do
                    if pl ~= lp2 and pl.Character then
                        local rh = pl.Character:FindFirstChild("HumanoidRootPart")
                        if rh then
                            local dir = rh.Position - cam.CFrame.Position
                            local ang = math.deg(math.acos(math.clamp(cam.CFrame.LookVector:Dot(dir.Unit), -1, 1)))
                            if ang <= range and dir.Magnitude <= 800 then found = true break end
                        end
                    end
                end
            end)
            if not found then return end
            local tool = ch:FindFirstChildOfClass("Tool")
            if tool then pcall(function() tool:Activate() end); lastShot = now end
        end
        local rs3 = (Rlin._ and Rlin._.RunService) or Rlin.RunService
        if rs3 and type(rs3.RenderStepped) == "table" and type(rs3.RenderStepped.Connect) == "function" then
            rs3.RenderStepped:Connect(function() pcall(autoFireStep) end)
        elseif Rlin._ and type(Rlin._.connect) == "function" then
            Rlin._.connect(rs3.RenderStepped, function() pcall(autoFireStep) end)
        end
        return
    end

    local CFG = SA.CFG
    -- Start completely off. Only modules the user turns on will write their own
    -- SA feature; no master switch silently enables everything.
    for i = 1, #SA.FEATS do
        local f = SA.FEATS[i]
        if f.kind == "toggle" then CFG[f.id] = false end
    end
    CFG.Enabled = false

    local featByKey = {}
    for i = 1, #SA.FEATS do
        local f = SA.FEATS[i]
        if f.cat == "c" then featByKey[f.id] = f end
    end

    -- Slider / cycle controls are attached to the most related toggle module.
    local attach = {
        AutoAim = { "FOV", "MaxDist", "Part", "TargetMode", "BulletSpeed", "OnlyHead", "HeadFallback" },
        PreFire = { "PreFireRange", "PreFireWindow" },
        AntiAim = { "AntiAimDepth" },
        FireGuard = { "FireGuardRate" },
        InstantReload = { "ReloadTimeValue" },
        OriginJitter = { "OriginJitterRadius" },
        CharDesync = { "CharJitterRadius", "CharJitterRate" },
        LatencyLead = { "LeadFactor" },
        AutoFire = { "FireRateMult", "RepressInterval" },
        Tracer = { "TracerLife", "TracerWidth" },
        MultiAim = { "MultiAimRate", "MultiAimMax" },
        RocketNuke = { "RocketNukeRate", "RocketNukeMax", "RocketNukeRadius" },
        FistStorm = { "FistStormRate", "FistStormMax", "FistStormRadius" },
    }

    local moduleKey = {}
    local settingMaps = {}
    local modIds = {}
    local function addSetting(skey, f)
        local out = nil
        if f.kind == "toggle" then
            out = { type = "toggle", key = skey, def = CFG[f.id] == true }
        elseif f.kind == "slider" then
            local p = {}
            for x in tostring(f.extra or ""):gmatch("[^,]+") do p[#p + 1] = tonumber(x) end
            local mn, mx, st = p[1] or 0, p[2] or 100, p[3] or 1
            out = { type = "slider", key = skey, min = mn, max = mx, step = st,
                def = tonumber(CFG[f.id]) or tonumber(f.def) or mn }
        elseif f.kind == "cycle" then
            local list = {}
            for x in tostring(f.extra or ""):gmatch("[^,]+") do list[#list + 1] = x end
            local idx = 1
            for j = 1, #list do if list[j] == tostring(CFG[f.id]) then idx = j break end end
            out = { type = "choice", key = skey, options = list, def = idx }
        end
        return out
    end

    for i = 1, #SA.FEATS do
        local f = SA.FEATS[i]
        if f.cat == "c" and f.kind == "toggle" and f.id ~= "Enabled" then
            local modId = "Combat_" .. f.id
            local settings = {}
            local map = {}
            for _, childKey in ipairs(attach[f.id] or {}) do
                local cf = featByKey[childKey]
                if cf then
                    local skey = cf.name or cf.id
                    local st = addSetting(skey, cf)
                    if st then
                        settings[#settings + 1] = st
                        map[skey] = { id = cf.id, kind = cf.kind }
                        if cf.kind == "cycle" then
                            local list = {}
                            for x in tostring(cf.extra or ""):gmatch("[^,]+") do list[#list + 1] = x end
                            map[skey].options = list
                        end
                    end
                end
            end
            Rlin.AddModule({ id = modId, name = f.name or f.id, desc = "SA · " .. f.id,
                category = "COMBAT", defaultOn = false, settings = settings })
            moduleKey[modId] = f.id
            settingMaps[modId] = map
            modIds[#modIds + 1] = modId
        end
    end

    if #modIds > 0 then pcall(Rlin.RemoveModule, "Combat") end

    Rlin.State:AddListener(function(reason, id, key, value)
        if not moduleKey[id] then return end
        if reason == "toggle" then
            CFG[moduleKey[id]] = Rlin.State:IsEnabled(id) and true or false
            -- The SA master flag is kept true whenever any combat submodule is on.
            local any = false
            for i = 1, #modIds do
                if Rlin.State:IsEnabled(modIds[i]) then any = true break end
            end
            CFG.Enabled = any
        elseif reason == "setting" then
            local m = settingMaps[id] and settingMaps[id][key]
            if not m then return end
            if m.kind == "cycle" then
                local list = m.options or {}
                CFG[m.id] = list[tonumber(value) or 1] or tostring(value)
            else
                CFG[m.id] = value
            end
        end
    end)
end)

-- ===== Extra render feature: 人物透视 (ESP) =====
pcall(function()
    Rlin.AddModule({
        id = "ESP", name = "人物透视", desc = "名字 / 血量 / 距离 / 方框高亮",
        category = "RENDER", defaultOn = false,
        settings = {
            { type = "slider", key = "最大距离", min = 50, max = 2000, step = 50, def = 500 },
            { type = "toggle", key = "显示名字", def = true },
            { type = "toggle", key = "显示血量", def = true },
            { type = "toggle", key = "显示距离", def = true },
            { type = "toggle", key = "区分队伍", def = true },
        },
    })
    local gui = nil
    local cache = {}
    local last = 0
    local function getGui()
        if not gui or not gui.Parent then
            gui = Instance.new("ScreenGui")
            gui.Name = "text_esp"
            gui.ResetOnSpawn = false
            gui.IgnoreGuiInset = true
            gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
            pcall(function() gui.Parent = game:GetService("CoreGui") end)
            if not gui.Parent then pcall(function() gui.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui") end) end
        end
        return gui
    end
    local function cleanOne(pl, ent)
        pcall(function() if ent.bg then ent.bg:Destroy() end end)
        pcall(function() if ent.hl then ent.hl:Destroy() end end)
        cache[pl] = nil
    end
    local function clearAll()
        for pl, ent in pairs(cache) do cleanOne(pl, ent) end
        cache = {}
        if gui then pcall(function() gui:Destroy() end) gui = nil end
    end
    local function step()
        if not Rlin.State:IsEnabled("ESP") then clearAll(); return end
        local now = os.clock()
        if now - last < 0.15 then return end
        last = now
        local lp = game:GetService("Players").LocalPlayer
        local maxd = tonumber(Rlin.State:GetSetting("ESP", "最大距离")) or 500
        local showName = Rlin.State:GetSetting("ESP", "显示名字") == true
        local showHp = Rlin.State:GetSetting("ESP", "显示血量") == true
        local showDist = Rlin.State:GetSetting("ESP", "显示距离") == true
        local teamCheck = Rlin.State:GetSetting("ESP", "区分队伍") == true
        local g = getGui()
        local keep = {}
        local myRoot = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
        if not myRoot then clearAll(); return end
        for _, pl in ipairs(game:GetService("Players"):GetPlayers()) do
            if pl ~= lp and pl.Character then
                local head = pl.Character:FindFirstChild("Head")
                local hum = pl.Character:FindFirstChildOfClass("Humanoid")
                local root = pl.Character:FindFirstChild("HumanoidRootPart")
                if head and hum and root then
                    local dist = (root.Position - myRoot.Position).Magnitude
                    if dist <= maxd then
                        keep[pl] = true
                        local ent = cache[pl]
                        if not ent or ent.head ~= head then
                            if ent then cleanOne(pl, ent) end
                            local hl = Instance.new("Highlight")
                            hl.Name = "text_esp_hl"
                            hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                            hl.FillTransparency = 0.72
                            hl.OutlineTransparency = 0.1
                            hl.Parent = pl.Character
                            local bg = Instance.new("BillboardGui")
                            bg.Name = "text_esp_bg"
                            bg.AlwaysOnTop = true
                            bg.Size = UDim2.fromOffset(160, 54)
                            bg.StudsOffset = Vector3.new(0, 2.2, 0)
                            bg.Parent = head
                            local label = Instance.new("TextLabel")
                            label.BackgroundTransparency = 1
                            label.Size = UDim2.new(1, 0, 1, 0)
                            label.Font = Enum.Font.BuilderSansBold
                            label.TextScaled = true
                            label.RichText = true
                            label.TextColor3 = Color3.fromRGB(255, 255, 255)
                            label.TextStrokeTransparency = 0.4
                            label.Parent = bg
                            ent = { head = head, bg = bg, hl = hl, label = label }
                            cache[pl] = ent
                        end
                        local teamColor = false
                        pcall(function() teamColor = teamCheck and pl.Team == lp.Team end)
                        if ent.hl then
                            ent.hl.FillColor = teamColor and Color3.fromRGB(90, 170, 255) or Color3.fromRGB(255, 90, 90)
                            ent.hl.OutlineColor = Color3.fromRGB(255, 255, 255)
                            ent.hl.Enabled = true
                        end
                        local lines = {}
                        if showName then lines[#lines + 1] = pl.DisplayName or pl.Name end
                        if showHp then lines[#lines + 1] = string.format("HP %d/%d", math.floor(hum.Health), math.floor(hum.MaxHealth)) end
                        if showDist then lines[#lines + 1] = string.format("%dm", math.floor(dist)) end
                        if ent.label then ent.label.Text = table.concat(lines, "  ") end
                    end
                end
            end
        end
        for pl, ent in pairs(cache) do
            if not keep[pl] then cleanOne(pl, ent) end
        end
    end
    local rs = (Rlin._ and Rlin._.RunService) or Rlin.RunService
    if rs and type(rs.RenderStepped) == "table" and type(rs.RenderStepped.Connect) == "function" then
        rs.RenderStepped:Connect(function() pcall(step) end)
    elseif Rlin._ and type(Rlin._.connect) == "function" then
        Rlin._.connect(rs.RenderStepped, function() pcall(step) end)
    end
    if Rlin.State and type(Rlin.State.AddListener) == "function" then
        Rlin.State:AddListener(function(reason, id)
            if reason == "toggle" and id == "ESP" and not Rlin.State:IsEnabled("ESP") then clearAll() end
        end)
    end
end)
