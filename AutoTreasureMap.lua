--[[
    RLW | Auto Treasure Map, Dig Minigame & Pirate Vault (Standalone)
    Repository: https://github.com/therlw/rlwscripts
    Loadstring:
        loadstring(game:HttpGet("https://raw.githubusercontent.com/therlw/rlwscripts/main/AutoTreasureMap.lua"))()

    Özellikler:
    - Auto Treasure Map: Harita okuma (1 / 10 / 25 / Akıllı), otomatik Dünya 1 & Dünya 2 ada geçişi,
      X koordinatına güvenli ışınlanma ve DigConfig sunucu zamanlamasına %100 uyumlu otomatik kazma minigame'i.
    - Auto Pirate Vault: Çıkan PirateVaultKey'leri Pirate Island kasasında otomatik açma (1 / 5 / 25 / Akıllı).
    - Auto Autumn Digsite: Saatlik 10 kazma haklı Autumn Digsite minigame'ini otomatik tamamlama.
    - Merkezi Koordinatör: Tüm modüller tek sıralı scheduler üzerinden çalışır; pozisyon çakışması olmaz.
]]

-- Tekil (Singleton) Önceki Çalışmayı Temizle
do
    local genFn = (type(getgenv) == "function") and getgenv or function() return _G end
    local genv = genFn()
    if type(genv._RLW_AutoTreasureMap_Cleanup) == "function" then
        pcall(genv._RLW_AutoTreasureMap_Cleanup)
    end
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local VirtualUser = nil
local VirtualInputManager = nil
pcall(function()
    VirtualUser = game:GetService("VirtualUser")
end)
pcall(function()
    VirtualInputManager = game:GetService("VirtualInputManager")
end)

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui", 15)

-- Oyun Modüllerini Güvenli Yükle
local function safeRequire(inst)
    if not inst then
        return nil
    end
    local ok, mod = pcall(require, inst)
    if ok and type(mod) == "table" then
        return mod
    end
    return nil
end

local RemoteServices = ReplicatedStorage:WaitForChild("RemoteServices", 15)
local function getRF(serviceName, funcName)
    local svc = RemoteServices and RemoteServices:FindFirstChild(serviceName)
    local rfFolder = svc and svc:FindFirstChild("RF")
    local rf = rfFolder and rfFolder:FindFirstChild(funcName)
    if rf and rf:IsA("RemoteFunction") then
        return rf
    end
    return nil
end

local function invokeRF(serviceName, funcName, ...)
    local rf = getRF(serviceName, funcName)
    if not rf then
        return false, { Error = "RemoteMissing:" .. tostring(serviceName) .. "." .. tostring(funcName) }
    end
    local args = table.pack(...)
    local ok, res = pcall(function()
        return rf:InvokeServer(table.unpack(args, 1, args.n))
    end)
    if not ok then
        return false, { Error = tostring(res) }
    end
    return true, res
end

local Controllers = ReplicatedStorage:WaitForChild("Controllers", 15)
local Shared = ReplicatedStorage:WaitForChild("Shared", 15)

local DataController = safeRequire(Controllers and Controllers:FindFirstChild("Core") and Controllers.Core:FindFirstChild("DataController"))
local IslandController = safeRequire(Controllers and Controllers:FindFirstChild("Game") and Controllers.Game:FindFirstChild("IslandController"))
local MinigamesControllers = Controllers and Controllers:FindFirstChild("Minigames")
local TreasureHuntController = safeRequire(MinigamesControllers and MinigamesControllers:FindFirstChild("TreasureHuntController"))
local DigController = safeRequire(MinigamesControllers and MinigamesControllers:FindFirstChild("DigController"))

local MinigamesShared = Shared and Shared:FindFirstChild("Minigames")
local ProgressionShared = Shared and Shared:FindFirstChild("Progression")

local TreasureHuntConfig = safeRequire(MinigamesShared and MinigamesShared:FindFirstChild("TreasureHuntConfig"))
local DigConfig = safeRequire(MinigamesShared and MinigamesShared:FindFirstChild("DigConfig"))
local DigWorld = safeRequire(MinigamesShared and MinigamesShared:FindFirstChild("DigWorld"))
local PirateVaultConfig = safeRequire(MinigamesShared and MinigamesShared:FindFirstChild("PirateVaultConfig"))
local IslandConfig = safeRequire(ProgressionShared and ProgressionShared:FindFirstChild("IslandConfig"))
local RiftIslandConfig = safeRequire(ProgressionShared and ProgressionShared:FindFirstChild("RiftIslandConfig"))

-- Rayfield Gen2 Yükle
local Rayfield = loadstring(game:HttpGet("https://sirius.menu/gen2"))()

local Window = Rayfield:CreateWindow({
    name = "Tap Simulator | Treasure Map",
    subtitle = "by RLW · Standalone",
    sidebarLayout = true,
    configuration = {
        autoSave = true,
        autoLoad = true,
        fileName = "RLW_AutoTreasureMap",
    },
})

-- Çalışma Durumu ve Ayarlar
local Alive = true
local IsTaskRunning = false
local Connections = {}
local CleanupCallbacks = {}

local State = {
    AutoTreasureMap = false,
    MapBatchMode = "Akıllı (25 > 10 > 1)",
    DigAimMode = "Güvenli Perfect",

    AutoPirateVault = false,
    VaultBatchMode = "Akıllı (25 > 5 > 1)",
    VaultMinKeys = 1,

    AutoAutumnDigsite = false,

    AnchorWhileDigging = true,
    AntiAFK = true,
    Notifications = true,

    BusyTask = "Boşta",
    LastActionLog = "Hazır",

    Stats = {
        ChestsDug = 0,
        MapsSpent = 0,
        VaultKeysOpened = 0,
        DigsiteCompleted = 0,
        LastReward = "-",
        AntiAfkPulses = 0,
        LastAntiAfk = "-",
        SuppressedIdleCount = 0,
    },
}

local UIRefs = {}

local function trackConn(conn)
    if conn then
        table.insert(Connections, conn)
    end
    return conn
end

local function notify(title, content)
    if not State.Notifications then
        return
    end
    pcall(function()
        if Window and Window.Notify then
            Window:Notify({
                title = title,
                content = tostring(content),
            })
        end
    end)
end

local function logLine(msg)
    local line = string.format("[%s] %s", os.date("%H:%M:%S"), tostring(msg))
    State.LastActionLog = tostring(msg)
    pcall(function()
        if UIRefs.Console and UIRefs.Console.Append then
            UIRefs.Console:Append(line)
        end
    end)
end

-- Veri Okuma Yardımcıları
local function getData()
    if not DataController or type(DataController.GetReplica) ~= "function" then
        return nil
    end
    local ok, rep = pcall(function()
        return DataController:GetReplica()
    end)
    if ok and type(rep) == "table" then
        return rep.Data
    end
    return nil
end

local function getItemOwned(data, itemName)
    if type(data) ~= "table" then
        return 0
    end
    local items = data.Items and data.Items.Owned
    local val = (type(items) == "table") and items[itemName] or 0
    if type(val) ~= "number" then
        return 0
    end
    return math.max(0, math.floor(val))
end

local function isIslandUnlocked(data, islandName)
    if not islandName or islandName == "" or islandName == "Spawn" then
        return true
    end
    if type(data) ~= "table" or type(data.Progression) ~= "table" then
        return false
    end
    local unlocked = data.Progression.UnlockedIslands
    if type(unlocked) ~= "table" then
        return false
    end
    if unlocked[islandName] == true then
        return true
    end
    for _, v in pairs(unlocked) do
        if v == islandName then
            return true
        end
    end
    return false
end

local function isWorld2Unlocked(data)
    return type(data) == "table"
        and type(data.Progression) == "table"
        and type(data.Progression.UnlockedWorlds) == "table"
        and data.Progression.UnlockedWorlds.TimeRift == true
end

local function isTreasureUnlocked(data)
    if not TreasureHuntConfig then
        return false, "TreasureHuntConfig eksik"
    end
    if TreasureHuntConfig.Enabled ~= true then
        return false, "Treasure Hunt sunucuda kapalı"
    end
    if type(TreasureHuntConfig.MapsUnlocked) == "function" then
        if not TreasureHuntConfig.MapsUnlocked(data) then
            return false, TreasureHuntConfig.LockedMessage or "Pirate Island kilitli"
        end
    elseif not isIslandUnlocked(data, "Pirate Island") then
        return false, "Pirate Island kilitli"
    end
    return true, nil
end

local function getCharacterParts()
    local char = LocalPlayer.Character
    if not char then
        return nil, nil, nil
    end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hrp and hrp:IsA("BasePart") and hum and hum.Health > 0 then
        return char, hrp, hum
    end
    return nil, nil, nil
end

-- Dünya & Ada Seyahati (Sunucu Kurallarına Uyumlu)
local function isRiftIsland(islandName)
    if not islandName then
        return false
    end
    if islandName == "World 2 Spawn" or islandName == "TimeRift" then
        return true
    end
    if RiftIslandConfig and RiftIslandConfig.Islands and RiftIslandConfig.Islands[islandName] ~= nil then
        return true
    end
    if TreasureHuntConfig and type(TreasureHuntConfig.Island) == "function" then
        local info = TreasureHuntConfig.Island(islandName)
        if info and info.World == "TimeRift" then
            return true
        end
    end
    return false
end

local function getFallbackIslandCenter(islandName)
    if islandName == "Spawn" then
        return Vector3.new(-16, -514, -1848)
    end
    if RiftIslandConfig and RiftIslandConfig.Islands and RiftIslandConfig.Islands[islandName] then
        local inf = RiftIslandConfig.Islands[islandName]
        if inf.Landing and inf.Landing.Position then
            return inf.Landing.Position
        end
        if inf.Floor then
            return inf.Floor + Vector3.new(0, 6, 0)
        end
    end
    if TreasureHuntConfig and TreasureHuntConfig.MapImages and TreasureHuntConfig.MapImages[islandName] then
        local img = TreasureHuntConfig.MapImages[islandName]
        return Vector3.new(img.MinX + img.Width / 2, (img.MinY + img.MaxY) / 2, img.MinZ + img.Depth / 2)
    end
    return nil
end

local function isPhysicallyNearIsland(islandName, pos)
    if not pos or not islandName then
        return false
    end
    if TreasureHuntConfig and type(TreasureHuntConfig.IslandBounds) == "function" then
        local cf, sz = TreasureHuntConfig.IslandBounds(islandName)
        if cf and sz then
            local rel = pos - cf.Position
            if math.abs(rel.X) <= (sz.X * 0.6 + 60)
                and math.abs(rel.Z) <= (sz.Z * 0.6 + 60)
                and math.abs(rel.Y) <= (sz.Y * 0.5 + 160) then
                return true
            end
            return false
        end
    end
    return true
end

local function travelToIsland(targetIsland, forceTravel)
    if not Alive or not targetIsland or targetIsland == "" then
        return false, "Geçersiz ada"
    end

    local data = getData()
    local curWorld = data and data.Progression and data.Progression.World or "Main"
    local curIsland = data and data.Progression and data.Progression.Island or "Spawn"
    local wantRift = isRiftIsland(targetIsland)

    if wantRift and not isWorld2Unlocked(data) then
        return false, "World 2 (TimeRift) açık değil"
    end
    if targetIsland ~= "Spawn" and targetIsland ~= "World 2 Spawn" and not isIslandUnlocked(data, targetIsland) then
        return false, tostring(targetIsland) .. " adasının kilidi açık değil"
    end

    local _, hrp, hum = getCharacterParts()
    local targetWorld = wantRift and "TimeRift" or "Main"
    local apiIsland = (targetIsland == "World 2 Spawn") and "Spawn" or targetIsland

    -- Zaten doğru dünya, ada ve fiziksel bölgedeysek bekleme yapma (forceTravel istenmediyse)
    if not forceTravel and curWorld == targetWorld and curIsland == apiIsland and hrp and isPhysicallyNearIsland(apiIsland, hrp.Position) then
        return true
    end

    -- World 1 -> World 2 geçişinde önce TimeRiftIslandService Spawn'a atla
    if wantRift and curWorld ~= "TimeRift" then
        local okW2, resW2 = invokeRF("TimeRiftIslandService", "Travel", { Island = "Spawn", Source = "Menu" })
        if not okW2 or (type(resW2) == "table" and resW2.Success == false) then
            if IslandController and type(IslandController.TravelFromMenu) == "function" then
                pcall(function()
                    IslandController:TravelFromMenu("Spawn", nil, nil, true)
                end)
            end
        end
        local deadline = os.clock() + 4
        while Alive and os.clock() < deadline do
            local d = getData()
            if d and d.Progression and d.Progression.World == "TimeRift" then
                curWorld = "TimeRift"
                curIsland = d.Progression.Island
                break
            end
            task.wait(0.1)
        end
        task.wait(0.25)
    end

    if wantRift then
        if apiIsland ~= "Spawn" or curIsland ~= "Spawn" then
            local okTr, resTr = invokeRF("TimeRiftIslandService", "Travel", { Island = apiIsland, Source = "Menu" })
            if not okTr or (type(resTr) == "table" and resTr.Success == false) then
                if IslandController and type(IslandController.TravelFromMenu) == "function" then
                    pcall(function()
                        IslandController:TravelFromMenu(apiIsland, nil, nil, true)
                    end)
                end
            end
        end
    else
        local okTr, resTr = invokeRF("IslandService", "Travel", { Island = apiIsland, Source = "Menu" })
        if not okTr or (type(resTr) == "table" and resTr.Success == false) then
            if IslandController and type(IslandController.TravelFromMenu) == "function" then
                pcall(function()
                    IslandController:TravelFromMenu(apiIsland, nil, nil, false)
                end)
            end
        end
    end

    local tEnd = os.clock() + 4.5
    while Alive and os.clock() < tEnd do
        local d = getData()
        local w = d and d.Progression and d.Progression.World
        local isl = d and d.Progression and d.Progression.Island
        local _, h2 = getCharacterParts()
        if w == targetWorld and isl == apiIsland and h2 and isPhysicallyNearIsland(apiIsland, h2.Position) then
            break
        end
        task.wait(0.12)
    end

    local deadlineArrival = os.clock() + 4.5
    while Alive and os.clock() < deadlineArrival do
        local _, hCheck = getCharacterParts()
        if hCheck and not hCheck.Anchored then
            break
        end
        if hCheck then
            pcall(function()
                LocalPlayer:RequestStreamAroundAsync(hCheck.Position, 1.5)
            end)
        end
        task.wait(0.12)
    end

    -- Fallback: sunucu dünya/adayla eşleştiyse ama Streaming/CFrame geciktiyse güvenli iniş
    local dFinal = getData()
    local _, hFinal, humFinal = getCharacterParts()
    if hFinal and dFinal and dFinal.Progression and dFinal.Progression.World == targetWorld then
        if not isPhysicallyNearIsland(apiIsland, hFinal.Position) then
            local fb = getFallbackIslandCenter(apiIsland)
            if fb then
                pcall(function()
                    LocalPlayer:RequestStreamAroundAsync(fb, 2)
                end)
                if humFinal then humFinal.Sit = false end
                if hFinal.Anchored then hFinal.Anchored = false end
                hFinal.AssemblyLinearVelocity = Vector3.zero
                local chFinal = LocalPlayer.Character
                if chFinal then
                    chFinal:PivotTo(CFrame.new(fb))
                else
                    hFinal.CFrame = CFrame.new(fb)
                end
                task.wait(0.3)
            end
        end
        return true
    end

    return true
end

local function waitForCharacterUnanchored(maxWaitSec)
    local deadline = os.clock() + (maxWaitSec or 4.0)
    while Alive and os.clock() < deadline do
        local _, h = getCharacterParts()
        if h and not h.Anchored then
            return true
        end
        if h then
            pcall(function()
                LocalPlayer:RequestStreamAroundAsync(h.Position, 1.5)
            end)
        end
        task.wait(0.1)
    end
    local _, h = getCharacterParts()
    if h and h.Anchored then
        h.Anchored = false
    end
    return true
end

-- Raycast ile Güvenli ve Dikkatli Yerleştirme (DigHeight = 9 içinde kalır, CanCollide=false çarpmaz)
local function findGroundYNear(spot, hrp, hum)
    local standOffset = 3.0
    if hum and hrp then
        standOffset = math.clamp((hum.HipHeight or 2.0) + (hrp.Size.Y * 0.5), 2.2, 4.2)
    end

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.RespectCanCollide = true
    local exclude = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr.Character then
            table.insert(exclude, plr.Character)
        end
    end
    for _, ignoreName in ipairs({
        "TreasureMarker", "TreasureFx", "PetInstances", "Pets",
        "GoldPets", "RainbowPets", "DiamondPets", "HighlightedPets",
        "SelectedPets", "Effects", "Vfx", "Zones", "Eggs",
    }) do
        local inst = Workspace:FindFirstChild(ignoreName)
        if inst then
            table.insert(exclude, inst)
        end
    end
    params.FilterDescendantsInstances = exclude

    -- Önce X'e yakın yükseklikten tara ki üstteki ağaç/kaya/mantar çatısına çıkmasın
    local nearOrigin = Vector3.new(spot.X, spot.Y + 5.0, spot.Z)
    local hit = Workspace:Raycast(nearOrigin, Vector3.new(0, -14, 0), params)
    if not hit then
        local wideOrigin = Vector3.new(spot.X, spot.Y + 14, spot.Z)
        hit = Workspace:Raycast(wideOrigin, Vector3.new(0, -34, 0), params)
    end

    local candY
    if hit and hit.Position then
        candY = hit.Position.Y + standOffset
    else
        candY = spot.Y + standOffset
    end

    -- Hem silindirik menzil (DigHeight = 9) hem 3D mesafe (<= 7) içinde kalmayı garanti et
    return math.clamp(candY, spot.Y - 4.5, spot.Y + 5.0)
end

local function stepMoveToPoint(targetPos)
    local char, hrp, hum = getCharacterParts()
    if not char or not hrp or not hum then
        return false
    end

    local startPos = hrp.Position
    local totalDist = (targetPos - startPos).Magnitude
    -- Farklı dünyalar arası yanlışlıkla adım atmayı önle
    if totalDist > 1800 then
        return false
    end

    -- Sunucunun ~180 stud üzeri tek-frame anti-teleport kilidini tetiklememek için 42 stud adımlarla ilerle
    local stepLen = 42
    local nSteps = math.max(1, math.ceil(totalDist / stepLen))
    for i = 1, nSteps do
        if not Alive then
            return false
        end
        char, hrp, hum = getCharacterParts()
        if not char or not hrp or not hum then
            return false
        end
        local p = (i == nSteps) and targetPos or startPos:Lerp(targetPos, i / nSteps)
        pcall(function()
            LocalPlayer:RequestStreamAroundAsync(p, 1.5)
        end)
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.AssemblyAngularVelocity = Vector3.zero
        char:PivotTo(CFrame.new(p))
        pcall(function()
            hum:Move(Vector3.new(0, 0, -0.05), false)
        end)
        if nSteps > 1 then
            task.wait(0.115)
        else
            RunService.Heartbeat:Wait()
            task.wait(0.08)
        end
    end
    pcall(function()
        hum:Move(Vector3.zero, false)
    end)
    hrp.AssemblyLinearVelocity = Vector3.zero
    task.wait(0.28)
    return true
end

local function teleportToSpot(spot, offsetVec, forceExactY)
    local char, hrp, hum = getCharacterParts()
    if not char or not hrp or not hum then
        return false
    end

    local dest = offsetVec and (spot + offsetVec) or spot
    pcall(function()
        LocalPlayer:RequestStreamAroundAsync(dest, 2.5)
    end)
    waitForCharacterUnanchored(4.0)

    char, hrp, hum = getCharacterParts()
    if not char or not hrp or not hum then
        return false
    end

    hum.Sit = false
    hum.PlatformStand = false
    if hrp.Anchored then
        hrp.Anchored = false
    end
    pcall(function()
        hum:ChangeState(Enum.HumanoidStateType.GettingUp)
    end)

    local targetY = forceExactY and (spot.Y + 2.5) or findGroundYNear(dest, hrp, hum)
    local finalPos = Vector3.new(dest.X, targetY, dest.Z)
    return stepMoveToPoint(finalPos)
end

local function inTreasureRange(spot, pos)
    if not spot or not pos then
        return false
    end
    if TreasureHuntConfig and type(TreasureHuntConfig.InRange) == "function" then
        return TreasureHuntConfig.InRange(spot, pos)
    end
    local dx = pos.X - spot.X
    local dz = pos.Z - spot.Z
    return (dx * dx + dz * dz) <= 49 and math.abs(pos.Y - spot.Y) <= 9
end

-- DigConfig Bar Zamanlayıcısı (Sunucuyla %100 Uyumlu)
local function findTargetHitTime(round, earliestTime, wantPerfect)
    if not round or not DigConfig or type(DigConfig.Cursor) ~= "function" then
        return earliestTime
    end

    local bestTime = nil
    local bestDist = math.huge
    local perfectHalf = (round.Width or 0.25) * ((TreasureHuntConfig and TreasureHuntConfig.PerfectShare or 0.4) * 0.5)
    local hitHalf = (round.Width or 0.25) * 0.5

    local step = 0.005
    local cyclePeriod = 2 / math.max(0.1, (round.Speed or 1) * 0.6)
    local maxScan = math.max(3.6, cyclePeriod + 0.25)
    for dt = 0, maxScan, step do
        local t = earliestTime + dt
        local cursor = DigConfig.Cursor(round, t)
        local dist = math.abs(cursor - round.Center)

        if wantPerfect then
            if dist <= perfectHalf * 0.85 then
                -- Tam merkeze en yakın tepe noktasını yakalamak için birkaç adım ileri bak
                local bestLocalT = t
                local bestLocalDist = dist
                for sub = step, 0.12, step do
                    local t2 = t + sub
                    local c2 = DigConfig.Cursor(round, t2)
                    local d2 = math.abs(c2 - round.Center)
                    if d2 < bestLocalDist then
                        bestLocalDist = d2
                        bestLocalT = t2
                    elseif d2 > bestLocalDist + 0.004 then
                        break
                    end
                end
                return bestLocalT
            end
        else
            if dist <= hitHalf * 0.88 then
                return t
            end
        end

        if dist < bestDist then
            bestDist = dist
            bestTime = t
        end
    end

    return bestTime or earliestTime
end

-- Kazma Barı Minigame Çözücü (TreasureHuntService veya DigService)
local function clearManualDigSession(serviceName)
    if LocalPlayer:GetAttribute("DiggingActive") == true then
        pcall(function()
            if TreasureHuntController and type(TreasureHuntController.Cancel) == "function" then
                TreasureHuntController:Cancel()
            end
        end)
        pcall(function()
            if DigController and type(DigController.Cancel) == "function" then
                DigController:Cancel()
            end
        end)
        task.wait(0.25)
    end
end

local function playDigMinigame(serviceName, keepPositionFn, abortCheckFn)
    clearManualDigSession(serviceName)
    local okBegin, beginRes = invokeRF(serviceName, "Begin")
    if okBegin and type(beginRes) == "table" and (beginRes.Error == "Busy" or beginRes.Error == "AlreadyActive") then
        clearManualDigSession(serviceName)
        task.wait(0.35)
        okBegin, beginRes = invokeRF(serviceName, "Begin")
    end
    if not okBegin or type(beginRes) ~= "table" then
        return false, "BeginFailed"
    end
    if beginRes.Error then
        return false, tostring(beginRes.Error)
    end
    if beginRes.Complete then
        return true, beginRes
    end

    local session = beginRes
    local lastHitSrv = Workspace:GetServerTimeNow()
    local minInterval = (DigConfig and DigConfig.MinHitInterval) or 0.16
    local wantPerfect = (State.DigAimMode == "Güvenli Perfect")
    local attempts = 0
    local maxAttempts = 28

    while Alive and session and session.Round and not session.Complete and attempts < maxAttempts do
        if abortCheckFn and abortCheckFn() then
            pcall(function()
                invokeRF(serviceName, "Cancel", session.Id)
            end)
            return false, "Aborted"
        end

        if keepPositionFn then
            keepPositionFn()
        end

        attempts += 1
        local round = session.Round
        local nowSrv = Workspace:GetServerTimeNow()
        local earliest = math.max(nowSrv + 0.015, (round.Epoch or nowSrv) + 0.01, lastHitSrv + minInterval + 0.025)
        local targetTime = findTargetHitTime(round, earliest, wantPerfect)

        -- Hedef ana kadar bekle (gerekiyorsa beklerken pozisyonu sabit tut)
        while Alive do
            if abortCheckFn and abortCheckFn() then
                pcall(function()
                    invokeRF(serviceName, "Cancel", session.Id)
                end)
                return false, "Aborted"
            end
            local curSrv = Workspace:GetServerTimeNow()
            local remain = targetTime - curSrv
            if remain <= 0 then
                break
            end
            if keepPositionFn then
                keepPositionFn()
            end
            if remain > 0.04 then
                task.wait(math.min(remain - 0.02, 0.15))
            else
                RunService.Heartbeat:Wait()
            end
        end

        if keepPositionFn then
            keepPositionFn()
        end

        local sendSrv = Workspace:GetServerTimeNow()
        -- Eğer ufak gecikme yüzünden hedef pencereden çıktıysak bir sonraki pencereyi bekle
        if DigConfig and type(DigConfig.IsHit) == "function" and not DigConfig.IsHit(round, sendSrv) then
            local retryTime = findTargetHitTime(round, math.max(sendSrv + 0.015, round.Epoch or sendSrv), wantPerfect)
            local waitSec = retryTime - Workspace:GetServerTimeNow()
            if waitSec > 0 and waitSec < 3.6 then
                task.wait(waitSec)
                sendSrv = Workspace:GetServerTimeNow()
            end
        end

        lastHitSrv = sendSrv
        local okHit, hitRes = invokeRF(serviceName, "Hit", session.Id, round.Sequence, sendSrv)
        if not okHit or type(hitRes) ~= "table" then
            task.wait(0.2)
            break
        end

        if hitRes.Error then
            if hitRes.Error == "NoSession" or hitRes.Error == "Expired" then
                return false, hitRes.Error
            elseif hitRes.Error == "TooSoon" or hitRes.Error == "StaleRound" then
                task.wait(0.18)
            else
                pcall(function()
                    invokeRF(serviceName, "Cancel", session.Id)
                end)
                return false, tostring(hitRes.Error)
            end
        elseif hitRes.Complete then
            return true, hitRes
        elseif hitRes.Round then
            session = hitRes
        else
            break
        end
    end

    if session and session.Id and not (session and session.Complete) then
        pcall(function()
            invokeRF(serviceName, "Cancel", session.Id)
        end)
    end
    return false, "MaxAttemptsOrInterrupted"
end

-- Harita Miktar Seçimi
local function pickMapAmount(owned)
    if owned <= 0 then
        return nil
    end
    local mode = State.MapBatchMode
    if mode == "Akıllı (25 > 10 > 1)" or mode == "25x (Yoksa En Yüksek)" then
        if owned >= 25 then return 25 end
        if owned >= 10 then return 10 end
        return 1
    elseif mode == "25x" then
        return (owned >= 25) and 25 or nil
    elseif mode == "10x" then
        return (owned >= 10) and 10 or nil
    else
        return 1
    end
end

local function pickVaultAmount(owned)
    if owned <= 0 then
        return nil
    end
    local mode = State.VaultBatchMode
    if mode == "Akıllı (25 > 5 > 1)" then
        if owned >= 25 then return 25 end
        if owned >= 5 then return 5 end
        return 1
    elseif mode == "25x" then
        return (owned >= 25) and 25 or nil
    elseif mode == "5x" then
        return (owned >= 5) and 5 or nil
    else
        return 1
    end
end

-- Görev 1: Tek Döngü Treasure Map (Oku -> Git -> Kaz)
local function formatRewards(rewards)
    if type(rewards) ~= "table" then
        return "-"
    end
    local parts = {}
    for _, r in ipairs(rewards) do
        if type(r) == "table" then
            local amt = (type(r.Amount) == "number" and r.Amount > 1) and (" x" .. tostring(r.Amount)) or ""
            table.insert(parts, tostring(r.Name or r.Kind or "?") .. amt)
        end
    end
    return (#parts > 0) and table.concat(parts, ", ") or "-"
end

local function runSerializedTask(taskFn)
    if IsTaskRunning then
        return false, "Başka bir görev şu anda çalışıyor"
    end
    IsTaskRunning = true
    local okCall, r1, r2 = pcall(taskFn)
    IsTaskRunning = false
    State.BusyTask = "Boşta"
    if not okCall then
        return false, "İç hata: " .. tostring(r1)
    end
    return r1, r2
end

local function isSpotRangeError(errMsg)
    if type(errMsg) ~= "string" then
        return false
    end
    local lower = string.lower(errMsg)
    return errMsg == "NotNearSpot"
        or errMsg == "TooFar"
        or lower:find("walk up", 1, true) ~= nil
        or lower:find("to the x", 1, true) ~= nil
        or lower:find("to x to dig", 1, true) ~= nil
        or lower:find("spot", 1, true) ~= nil
        or lower:find("closer", 1, true) ~= nil
end

local function runOneTreasureMapCycle(allowAutoUseMap)
    local data = getData()
    local okUnlock, lockReason = isTreasureUnlocked(data)
    if not okUnlock then
        return false, lockReason
    end

    local th = data and data.TreasureHunt
    if not TreasureHuntConfig.HasMap(th) then
        if not allowAutoUseMap then
            return false, "Aktif harita yok"
        end
        local owned = getItemOwned(data, TreasureHuntConfig.MapItem or "TreasureMap")
        local useAmt = pickMapAmount(owned)
        if not useAmt then
            return false, "Yeterli Treasure Map yok (Mevcut: " .. tostring(owned) .. ")"
        end

        State.BusyTask = string.format("Harita okunuyor (x%d)...", useAmt)
        local okUse, useRes = invokeRF("TreasureHuntService", "UseMap", useAmt)
        if not okUse or (type(useRes) == "table" and useRes.Error) then
            local errMsg = (type(useRes) == "table" and useRes.Error) or "UseMap hatası"
            return false, tostring(errMsg)
        end
        logLine(string.format("Harita okundu: x%d", useAmt))

        local waitEnd = os.clock() + 3.0
        while Alive and os.clock() < waitEnd do
            data = getData()
            th = data and data.TreasureHunt
            if TreasureHuntConfig.HasMap(th) then
                break
            end
            task.wait(0.1)
        end
        if not TreasureHuntConfig.HasMap(th) then
            return false, "Harita verisi gelmedi"
        end
    end

    local targetIsland = th.Island
    local spot = TreasureHuntConfig.SpotOf(th)
    local mapCount = TreasureHuntConfig.CountOf(th)
    if not targetIsland or not spot then
        return false, "Geçersiz X koordinatı"
    end

    State.BusyTask = string.format("%s adasına gidiliyor (x%d)...", targetIsland, mapCount)
    local okTravel, trErr = travelToIsland(targetIsland)
    if not okTravel then
        return false, trErr or "Ada seyahati başarısız"
    end

    -- Ada zemininin ve TeleportArrival kontrolünün tamamen yerleşmesini bekle
    waitForCharacterUnanchored(4.0)
    task.wait(0.25)

    -- MapMoved kontrolü ile güncel spotu al
    data = getData()
    th = data and data.TreasureHunt
    if not TreasureHuntConfig.HasMap(th) then
        return false, "Harita kayboldu"
    end
    targetIsland = th.Island
    spot = TreasureHuntConfig.SpotOf(th)

    local offsets = { nil, Vector3.new(1.5, 0, 0), Vector3.new(-1.5, 0, 1.5) }
    local lastDigErr = "Unknown"

    for attempt = 1, 3 do
        if not Alive then
            return false, "Stopped"
        end

        data = getData()
        th = data and data.TreasureHunt
        if not TreasureHuntConfig.HasMap(th) then
            return false, "Harita kayboldu"
        end
        if th.Island ~= targetIsland or attempt > 1 then
            targetIsland = th.Island
            local okTr2, trErr2 = travelToIsland(targetIsland, attempt > 1)
            if not okTr2 then
                return false, trErr2 or "Ada seyahati başarısız"
            end
            waitForCharacterUnanchored(4.0)
        end
        spot = TreasureHuntConfig.SpotOf(th)
        mapCount = TreasureHuntConfig.CountOf(th)

        teleportToSpot(spot, offsets[attempt], attempt == 2)

        local _, hrp, hum = getCharacterParts()
        if hrp and not inTreasureRange(spot, hrp.Position) then
            teleportToSpot(spot, nil, true)
        end
        if hum then
            pcall(function()
                hum:MoveTo(spot)
            end)
            task.wait(0.25)
        end
        local spotAttrDeadline = os.clock() + 0.5
        while Alive and os.clock() < spotAttrDeadline do
            if LocalPlayer:GetAttribute("AtTreasureSpot") == true then
                break
            end
            task.wait(0.05)
        end

        State.BusyTask = string.format("Kazılıyor: %s (x%d Loot)", targetIsland, mapCount)

        local anchoredSpot = spot
        local function keepNearX()
            local _, h, humKeep = getCharacterParts()
            if not h then
                return
            end
            local currentData = getData()
            local curTh = currentData and currentData.TreasureHunt
            if curTh and TreasureHuntConfig.HasMap(curTh) then
                local newSpot = TreasureHuntConfig.SpotOf(curTh)
                if newSpot and (newSpot - anchoredSpot).Magnitude > 1 then
                    anchoredSpot = newSpot
                end
            end
            if State.AnchorWhileDigging then
                h.AssemblyLinearVelocity = Vector3.zero
                h.AssemblyAngularVelocity = Vector3.zero
            end
            if not inTreasureRange(anchoredSpot, h.Position) then
                if humKeep then humKeep.Sit = false end
                teleportToSpot(anchoredSpot, nil)
            end
        end

        local okDig, digResult = playDigMinigame("TreasureHuntService", keepNearX, function()
            return not Alive
        end)

        if okDig and type(digResult) == "table" then
            local rwText = formatRewards(digResult.Rewards)
            State.Stats.ChestsDug += 1
            State.Stats.MapsSpent += mapCount
            State.Stats.LastReward = rwText
            logLine(string.format("Sandık açıldı! (%s · x%d) -> %s", targetIsland, mapCount, rwText))
            notify("Hazine Çıktı! (" .. targetIsland .. ")", rwText)
            return true, rwText
        end

        lastDigErr = tostring(digResult)
        if isSpotRangeError(digResult) then
            local _, hDiag = getCharacterParts()
            local dx = hDiag and (hDiag.Position.X - spot.X) or 999
            local dz = hDiag and (hDiag.Position.Z - spot.Z) or 999
            local dXZ = math.sqrt(dx * dx + dz * dz)
            local dY = hDiag and math.abs(hDiag.Position.Y - spot.Y) or 999
            logLine(string.format("X menzil senkronu (%d/3): %s | dXZ=%.1f dY=%.1f Anch=%s AtX=%s",
                attempt, lastDigErr, dXZ, dY,
                tostring(hDiag and hDiag.Anchored), tostring(LocalPlayer:GetAttribute("AtTreasureSpot"))))
            task.wait(0.35)
        else
            return false, lastDigErr
        end
    end

    return false, lastDigErr
end

-- Görev 2: Tek Döngü Pirate Vault Açma
local function runOnePirateVaultCycle(ignoreMinThreshold)
    if not PirateVaultConfig or PirateVaultConfig.Enabled ~= true then
        return false, "Pirate Vault sunucuda kapalı"
    end
    local data = getData()
    if not isWorld2Unlocked(data) or not isIslandUnlocked(data, "Pirate Island") then
        return false, "Pirate Island kilidi açık değil"
    end

    local keyCount = getItemOwned(data, PirateVaultConfig.KeyItem or "PirateVaultKey")
    if keyCount < 1 then
        return false, "Pirate Vault Key yok"
    end
    if not ignoreMinThreshold and keyCount < State.VaultMinKeys then
        return false, string.format("Anahtar eşiği bekleniyor (%d / %d)", keyCount, State.VaultMinKeys)
    end

    local openAmt = pickVaultAmount(keyCount)
    if not openAmt then
        return false, string.format("Seçili paket (%s) için anahtar yetersiz (%d)", State.VaultBatchMode, keyCount)
    end

    State.BusyTask = "Pirate Island Vault'a gidiliyor..."
    local okTravel, trErr = travelToIsland("Pirate Island")
    if not okTravel then
        return false, trErr or "Pirate Island seyahati başarısız"
    end
    task.wait(0.35)

    local lockPos = nil
    for _ = 1, 15 do
        if type(PirateVaultConfig.LockPosition) == "function" then
            local okPos, p = pcall(PirateVaultConfig.LockPosition)
            if okPos and p then
                lockPos = p
                break
            end
        end
        task.wait(0.15)
    end

    if not lockPos then
        local fb = getFallbackIslandCenter("Pirate Island")
        if fb then
            teleportToSpot(fb)
            task.wait(0.4)
            pcall(function()
                lockPos = PirateVaultConfig.LockPosition()
            end)
        end
    end

    if not lockPos then
        return false, "Pirate Vault kilidi (TreasureVault) Workspace'de bulunamadı"
    end

    local ch, hrp, hum = getCharacterParts()
    if not ch or not hrp then
        return false, "Karakter bulunamadı"
    end

    waitForCharacterUnanchored(4.0)
    if not PirateVaultConfig.InRange(hrp.Position, 12) then
        pcall(function()
            LocalPlayer:RequestStreamAroundAsync(lockPos, 2.5)
        end)
        if hum then hum.Sit = false end
        if hrp.Anchored then hrp.Anchored = false end
        stepMoveToPoint(lockPos + Vector3.new(0, 3, 4))
    end

    State.BusyTask = string.format("Pirate Vault açılıyor (x%d Key)...", openAmt)
    local okOpen, openRes = invokeRF("PirateVaultService", "Open", openAmt)
    if okOpen and type(openRes) == "table" and not openRes.Error then
        local results = openRes.Results or {}
        local openedCount = openRes.Opened or openAmt
        local rwText = formatRewards(results)
        State.Stats.VaultKeysOpened += openedCount
        State.Stats.LastReward = rwText
        logLine(string.format("Pirate Vault açıldı (x%d Key) -> %s", openedCount, rwText))
        notify("Pirate Vault x" .. tostring(openedCount), rwText)
        task.wait((PirateVaultConfig.Cooldown or 1) + 0.15)
        return true, rwText
    end

    local err = (type(openRes) == "table" and openRes.Error) or "Vault Open hatası"
    if err == "Cooldown" or err == "Busy" then
        task.wait(1.0)
    end
    return false, tostring(err)
end

-- Görev 3: Tek Döngü Autumn Digsite Minigame
local function getDigsiteRemaining()
    local data = getData()
    local digging = data and data.Digging
    if not digging or not DigConfig or type(DigConfig.Allowance) ~= "function" then
        return 0, 0
    end
    local rem, resetSec = DigConfig.Allowance(digging, os.time())
    return rem or 0, resetSec or 0
end

local function ensureAtAutumnDigsite()
    local data = getData()
    if not isIslandUnlocked(data, "Autumn") then
        return false, "Autumn adası açık değil"
    end

    State.BusyTask = "Autumn Digsite'a gidiliyor..."
    local okTravel, trErr = travelToIsland("Autumn")
    if not okTravel then
        return false, trErr or "Autumn seyahati başarısız"
    end
    task.wait(0.35)

    local digZone = nil
    for _ = 1, 15 do
        local site = DigWorld and type(DigWorld.GetSite) == "function" and DigWorld.GetSite()
        if site then
            digZone = site:FindFirstChild("DigZone")
            if not digZone and type(DigWorld.Ensure) == "function" then
                pcall(function()
                    digZone = DigWorld.Ensure()
                end)
            end
            if digZone then
                break
            end
        end
        task.wait(0.15)
    end

    if not digZone then
        return false, "Autumn DigZone bulunamadı"
    end

    local char, hrp, hum = getCharacterParts()
    if not char or not hrp then
        return false, "Karakter yok"
    end

    waitForCharacterUnanchored(4.0)
    if DigWorld and type(DigWorld.Contains) == "function" and not DigWorld.Contains(digZone, char) then
        pcall(function()
            LocalPlayer:RequestStreamAroundAsync(digZone.Position, 2.5)
        end)
        if hum then hum.Sit = false end
        if hrp.Anchored then hrp.Anchored = false end
        stepMoveToPoint((digZone.CFrame * CFrame.new(0, 3, 0)).Position)
    end

    return true, digZone
end

local function runOneDigsiteCycle()
    local rem, resetSec = getDigsiteRemaining()
    if rem <= 0 then
        return false, string.format("Kazı hakkı bitti (Yenilenme: %02d:%02d)", math.floor(resetSec / 60), resetSec % 60)
    end

    local okZone, digZoneOrErr = ensureAtAutumnDigsite()
    if not okZone then
        return false, digZoneOrErr
    end
    local digZone = digZoneOrErr

    State.BusyTask = string.format("Autumn Digsite kazılıyor (Kalan: %d)...", rem)
    local function keepInsideZone()
        local char, hrp, hum = getCharacterParts()
        if not char or not hrp then
            return
        end
        if State.AnchorWhileDigging then
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero
        end
        if DigWorld and type(DigWorld.Contains) == "function" and not DigWorld.Contains(digZone, char) then
            if hum then hum.Sit = false end
            hrp.CFrame = digZone.CFrame * CFrame.new(0, 3, 0)
        end
    end

    local okDig, res = playDigMinigame("DigService", keepInsideZone, function()
        return not Alive
    end)

    if okDig and type(res) == "table" then
        local rwText = tostring(res.Reward or "Treat") .. ((type(res.Amount) == "number" and res.Amount > 1) and (" x" .. tostring(res.Amount)) or "")
        State.Stats.DigsiteCompleted += 1
        State.Stats.LastReward = rwText
        logLine("Autumn Digsite tamamlandı -> " .. rwText)
        notify("Autumn Digsite!", rwText)
        task.wait(0.5)
        return true, rwText
    end

    return false, tostring(res)
end

-- Rayfield Gen2 Arayüzünü Kur
local TreasureTab = Window:CreateTab({ name = "Treasure Map", icon = 93364949241311 })
TreasureTab:CreateSection({ name = "Canlı Durum & İstatistikler" })

UIRefs.StatusText = TreasureTab:CreateText({
    name = "Canlı Durum",
    text = "Başlatılıyor...",
})

UIRefs.StatsText = TreasureTab:CreateText({
    name = "Kazı İstatistikleri",
    text = "Sandık: 0 | Harita: 0 | Vault Key: 0 | Digsite: 0",
})

TreasureTab:CreateSection({ name = "Auto Treasure Map (Hazine Avı + Minigame)" })

UIRefs.AutoTreasureToggle = TreasureTab:CreateToggle({
    name = "Auto Treasure Map + Otomatik Kazma",
    flag = "AutoTreasureMap",
    description = "Haritayı okur, adaya & X noktasına gider ve minigame'i sunucu senkronuyla otomatik tamamlar",
    value = false,
    callback = function(val)
        State.AutoTreasureMap = val
        logLine(val and "Auto Treasure Map BAŞLATILDI" or "Auto Treasure Map DURDURULDU")
    end,
})

UIRefs.MapBatchDropdown = TreasureTab:CreateDropdown({
    name = "Harita Kullanım Miktarı",
    flag = "MapBatchMode",
    description = "Tek seferde kaç Treasure Map birleştirilip okunsun",
    options = { "Akıllı (25 > 10 > 1)", "25x (Yoksa En Yüksek)", "25x", "10x", "1x" },
    value = "Akıllı (25 > 10 > 1)",
    callback = function(selected)
        local opt = type(selected) == "table" and selected[1] or selected
        if opt then
            State.MapBatchMode = opt
        end
    end,
})

UIRefs.DigAimDropdown = TreasureTab:CreateDropdown({
    name = "Kazma Minigame Zamanlaması",
    flag = "DigAimMode",
    description = "Güvenli Perfect tam merkeze denk getirir; Güvenli Normal ilk yeşil alanda vurur",
    options = { "Güvenli Perfect", "Güvenli Normal" },
    value = "Güvenli Perfect",
    callback = function(selected)
        local opt = type(selected) == "table" and selected[1] or selected
        if opt then
            State.DigAimMode = opt
        end
    end,
})

TreasureTab:CreateSection({ name = "Manuel / Tek Seferlik İşlemler" })

TreasureTab:CreateButton({
    name = "Tek Sefer Harita Oku (Seçili Miktar)",
    callback = function()
        task.spawn(function()
            local okRun, resMsg = runSerializedTask(function()
                local data = getData()
                local okU, reason = isTreasureUnlocked(data)
                if not okU then
                    return false, reason
                end
                local th = data and data.TreasureHunt
                if TreasureHuntConfig and TreasureHuntConfig.HasMap(th) then
                    return false, "Zaten aktif harita var: " .. tostring(th.Island)
                end
                local owned = getItemOwned(data, (TreasureHuntConfig and TreasureHuntConfig.MapItem) or "TreasureMap")
                local amt = pickMapAmount(owned)
                if not amt then
                    return false, "Yetersiz harita (Sahip olunan: " .. tostring(owned) .. ")"
                end
                State.BusyTask = string.format("Harita okunuyor (x%d)...", amt)
                local ok, res = invokeRF("TreasureHuntService", "UseMap", amt)
                if ok and type(res) == "table" and not res.Error then
                    return true, "Harita okundu: x" .. tostring(amt)
                end
                local err = (type(res) == "table" and res.Error) or "UseMap hatası"
                return false, tostring(err)
            end)
            if okRun then
                logLine(tostring(resMsg))
                notify("Harita Okundu", tostring(resMsg))
            else
                logLine("Harita okunamadı: " .. tostring(resMsg))
                notify("Uyarı", tostring(resMsg))
            end
        end)
    end,
})

TreasureTab:CreateButton({
    name = "Aktif X Noktasına Git (Travel + TP)",
    callback = function()
        task.spawn(function()
            local okRun, resMsg = runSerializedTask(function()
                local data = getData()
                local th = data and data.TreasureHunt
                if not TreasureHuntConfig or not TreasureHuntConfig.HasMap(th) then
                    return false, "Şu anda aktif bir Treasure Map yok."
                end
                local spot = TreasureHuntConfig.SpotOf(th)
                State.BusyTask = tostring(th.Island) .. " adasına gidiliyor..."
                local okTr, trErr = travelToIsland(th.Island)
                if not okTr then
                    return false, tostring(trErr)
                end
                task.wait(0.3)
                teleportToSpot(spot)
                return true, string.format("%s @ %.0f, %.0f, %.0f", tostring(th.Island), spot.X, spot.Y, spot.Z)
            end)
            if okRun then
                logLine("X noktasına gidildi: " .. tostring(resMsg))
                notify("Konuma Gidildi", tostring(resMsg))
            else
                notify("Bilgi", tostring(resMsg))
            end
        end)
    end,
})

TreasureTab:CreateButton({
    name = "Aktif Haritayı 1 Kez Oku, Git ve Kaz",
    callback = function()
        task.spawn(function()
            local ok, msg = runSerializedTask(function()
                return runOneTreasureMapCycle(true)
            end)
            if not ok then
                logLine("Tek tur sonuç: " .. tostring(msg))
                notify("Bilgi", tostring(msg))
            end
        end)
    end,
})

TreasureTab:CreateButton({
    name = "Aktif Haritayı At (Discard)",
    description = "Sadece takılı kalmış veya istemediğin haritayı silmek için kullan",
    callback = function()
        task.spawn(function()
            local okRun, resMsg = runSerializedTask(function()
                State.BusyTask = "Harita atılıyor..."
                local ok, res = invokeRF("TreasureHuntService", "Discard")
                if ok and (type(res) ~= "table" or not res.Error) then
                    return true, "Mevcut harita temizlendi"
                end
                local err = (type(res) == "table" and res.Error) or "Atılamadı"
                return false, tostring(err)
            end)
            if okRun then
                logLine("Aktif harita atıldı (Discard).")
                notify("Harita Atıldı", tostring(resMsg))
            else
                notify("Hata", tostring(resMsg))
            end
        end)
    end,
})

-- Tab 2: Pirate Vault & Digsite
local VaultTab = Window:CreateTab({ name = "Vault & Digsite", icon = 93364949241311 })
VaultTab:CreateSection({ name = "Pirate Vault (Pirate Island Anahtarları)" })

UIRefs.VaultStatusText = VaultTab:CreateText({
    name = "Pirate Vault Durumu",
    text = "Kontrol ediliyor...",
})

UIRefs.AutoVaultToggle = VaultTab:CreateToggle({
    name = "Auto Pirate Vault Aç",
    flag = "AutoPirateVault",
    description = "Yeterli PirateVaultKey birikince Pirate Island kasasına gidip otomatik açar",
    value = false,
    callback = function(val)
        State.AutoPirateVault = val
        logLine(val and "Auto Pirate Vault BAŞLATILDI" or "Auto Pirate Vault DURDURULDU")
    end,
})

UIRefs.VaultBatchDropdown = VaultTab:CreateDropdown({
    name = "Kasa Açma Paketi",
    flag = "VaultBatchMode",
    options = { "Akıllı (25 > 5 > 1)", "25x", "5x", "1x" },
    value = "Akıllı (25 > 5 > 1)",
    callback = function(selected)
        local opt = type(selected) == "table" and selected[1] or selected
        if opt then
            State.VaultBatchMode = opt
        end
    end,
})

UIRefs.VaultMinSlider = VaultTab:CreateSlider({
    name = "Minimum Anahtar Eşiği",
    flag = "VaultMinKeys",
    description = "En az bu kadar Pirate Vault Key birikmeden kasaya gitmez",
    range = { 1, 50 },
    increment = 1,
    value = 1,
    suffix = " Key",
    callback = function(val)
        State.VaultMinKeys = math.max(1, math.floor(val))
    end,
})

VaultTab:CreateButton({
    name = "Pirate Vault'a Git ve 1 Kez Aç",
    callback = function()
        task.spawn(function()
            local ok, msg = runSerializedTask(function()
                return runOnePirateVaultCycle(true)
            end)
            if not ok then
                logLine("Pirate Vault: " .. tostring(msg))
                notify("Pirate Vault", tostring(msg))
            end
        end)
    end,
})

VaultTab:CreateSection({ name = "Autumn Digsite (Saatlik 10 Kazma Minigame)" })

UIRefs.DigsiteStatusText = VaultTab:CreateText({
    name = "Digsite Durumu",
    text = "Kontrol ediliyor...",
})

UIRefs.AutoDigsiteToggle = VaultTab:CreateToggle({
    name = "Auto Autumn Digsite (Saatlik 10 Hak)",
    flag = "AutoAutumnDigsite",
    description = "Saatlik kazma hakkı varken Autumn Digsite alanına gidip minigame'i otomatik tamamlar",
    value = false,
    callback = function(val)
        State.AutoAutumnDigsite = val
        logLine(val and "Auto Autumn Digsite BAŞLATILDI" or "Auto Autumn Digsite DURDURULDU")
    end,
})

VaultTab:CreateButton({
    name = "Autumn Digsite'a Git ve 1 Kez Kaz",
    callback = function()
        task.spawn(function()
            local ok, msg = runSerializedTask(function()
                return runOneDigsiteCycle()
            end)
            if not ok then
                logLine("Digsite: " .. tostring(msg))
                notify("Autumn Digsite", tostring(msg))
            end
        end)
    end,
})

-- Tab 3: Loglar & Ayarlar
local MiscTab = Window:CreateTab({ name = "Log & Ayarlar", icon = 93364949241311 })
MiscTab:CreateSection({ name = "Güvenlik & Koruma" })

MiscTab:CreateToggle({
    name = "Kazarken Pozisyonu Sabitle",
    flag = "AnchorWhileDigging",
    description = "Kazma minigame'i sırasında karakter hızını sıfırlayıp menzil dışına düşmeyi önler",
    value = true,
    callback = function(val)
        State.AnchorWhileDigging = val
    end,
})

-- Çok Katmanlı Anti-AFK Sistemi (VIM + VirtualUser + Idled Bastırma)
local SuppressedIdleConns = {}
local AntiAfkRunning = false
local updateAntiAfkLabel

local function onOwnIdled() end

local function syncIdledSuppression(enable)
    local gc = (type(getconnections) == "function") and getconnections or nil
    if not gc or not LocalPlayer then
        State.Stats.SuppressedIdleCount = 0
        return 0
    end
    if enable then
        local disabledCount = 0
        pcall(function()
            for _, conn in ipairs(gc(LocalPlayer.Idled)) do
                if conn and conn.Function ~= onOwnIdled then
                    if conn.Enabled then
                        pcall(function()
                            conn:Disable()
                            table.insert(SuppressedIdleConns, conn)
                        end)
                    end
                    if not conn.Enabled then
                        disabledCount += 1
                    end
                end
            end
        end)
        State.Stats.SuppressedIdleCount = disabledCount
        return disabledCount
    else
        for _, conn in ipairs(SuppressedIdleConns) do
            pcall(function()
                if conn and conn.Enable then
                    conn:Enable()
                end
            end)
        end
        table.clear(SuppressedIdleConns)
        State.Stats.SuppressedIdleCount = 0
        return 0
    end
end

local function performAntiAfkPulse(reason)
    if not Alive or AntiAfkRunning then
        return false
    end
    AntiAfkRunning = true
    local actedVim, actedVu = false, false

    if State.AntiAFK then
        syncIdledSuppression(true)
    end

    if VirtualInputManager then
        local okKey = pcall(function()
            VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.F15, false, game)
            task.wait(0.05)
            VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.F15, false, game)
        end)
        if okKey then
            actedVim = true
        end

        pcall(function()
            if UserInputService.MouseBehavior == Enum.MouseBehavior.Default then
                local pos = UserInputService:GetMouseLocation()
                VirtualInputManager:SendMouseMoveEvent(pos.X + 1, pos.Y, game)
                task.wait(0.02)
                VirtualInputManager:SendMouseMoveEvent(pos.X, pos.Y, game)
                actedVim = true
            end
        end)
    end

    if VirtualUser then
        local okVu = pcall(function()
            local cam = Workspace.CurrentCamera
            local cf = cam and cam.CFrame or CFrame.new()
            VirtualUser:CaptureController()
            VirtualUser:Button2Down(Vector2.new(0, 0), cf)
            task.wait(0.05)
            VirtualUser:Button2Up(Vector2.new(0, 0), cf)
            VirtualUser:ClickButton2(Vector2.new(0, 0))
        end)
        if okVu then
            actedVu = true
        end
    end

    if actedVim or actedVu then
        State.Stats.AntiAfkPulses += 1
        State.Stats.LastAntiAfk = os.date("%H:%M:%S")
    end

    if updateAntiAfkLabel then
        pcall(updateAntiAfkLabel)
    end

    AntiAfkRunning = false
    if reason == "Test" then
        logLine(string.format("Anti-AFK test OK (VIM:%s | VU:%s | Idled Bastırma:%d)",
            tostring(actedVim), tostring(actedVu), State.Stats.SuppressedIdleCount))
    end
    return actedVim or actedVu
end

updateAntiAfkLabel = function()
    if UIRefs.AntiAfkStatusText and UIRefs.AntiAfkStatusText.Set then
        local vimFlag = VirtualInputManager and "VIM" or "-"
        local vuFlag = VirtualUser and "VU" or "-"
        UIRefs.AntiAfkStatusText:Set(string.format(
            "Durum: %s (%s + %s + Idled) | Nabız: %d | Son: %s\nBastırılan Oyun/Sistem Idled Bağlantısı: %d",
            State.AntiAFK and "Aktif" or "Kapalı",
            vimFlag,
            vuFlag,
            State.Stats.AntiAfkPulses,
            tostring(State.Stats.LastAntiAfk),
            State.Stats.SuppressedIdleCount
        ))
    end
end

MiscTab:CreateToggle({
    name = "Anti-AFK Koruması",
    flag = "AntiAFK",
    description = "60s aralıkla VIM + VirtualUser nabzı gönderir ve oyun/Roblox Idled atmasını bastırır",
    value = true,
    callback = function(val)
        State.AntiAFK = val
        syncIdledSuppression(val)
        updateAntiAfkLabel()
        if val then
            task.spawn(performAntiAfkPulse, "ToggleOn")
        end
    end,
})

MiscTab:CreateToggle({
    name = "Bildirimleri Göster",
    flag = "ShowNotifications",
    value = true,
    callback = function(val)
        State.Notifications = val
    end,
})

UIRefs.AntiAfkStatusText = MiscTab:CreateText({
    name = "Anti-AFK Durumu",
    text = "Başlatılıyor...",
})

MiscTab:CreateButton({
    name = "Anti-AFK Şimdi Test Et",
    callback = function()
        task.spawn(function()
            local ok = performAntiAfkPulse("Test")
            notify("Anti-AFK Test", ok and ("Başarılı! Nabız #" .. tostring(State.Stats.AntiAfkPulses)) or "Başarısız")
        end)
    end,
})

MiscTab:CreateSection({ name = "Config (Tüm Hesaplar Ortak)" })

MiscTab:CreateText({
    name = "Otomatik Config Sistemi",
    text = "Tüm ayarların Rayfield/Configurations/RLW_AutoTreasureMap.rfld dosyasına otomatik kaydedilir ve tüm hesaplarda ortak yüklenir.",
})

MiscTab:CreateButton({
    name = "Ayarları Şimdi Kaydet (Tüm Hesaplar)",
    callback = function()
        local okSave = false
        pcall(function()
            if Window and type(Window.Save) == "function" then
                okSave = Window:Save() == true
            end
        end)
        logLine(okSave and "Config kaydedildi (tüm hesaplarda ortak)." or "Config kaydedilemedi.")
        notify("Config", okSave and "Ayarlar tüm hesaplar için kaydedildi!" or "Kaydedilemedi!")
    end,
})

MiscTab:CreateSection({ name = "Canlı Konsol" })

UIRefs.Console = MiscTab:CreateConsole({
    name = "İşlem Kayıtları",
    height = 170,
    follow = true,
    maxLines = 150,
    text = "",
})

MiscTab:CreateButton({
    name = "Logları Temizle",
    callback = function()
        if UIRefs.Console and UIRefs.Console.Clear then
            UIRefs.Console:Clear()
        end
    end,
})

MiscTab:CreateButton({
    name = "Scripti Kapat (Unload)",
    callback = function()
        local genFn = (type(getgenv) == "function") and getgenv or function() return _G end
        local fn = genFn()._RLW_AutoTreasureMap_Cleanup
        if type(fn) == "function" then
            fn()
        end
    end,
})

-- Reaktif Idled + Proaktif 60s Anti-AFK Döngüsü
onOwnIdled = function()
    if Alive and State.AntiAFK then
        task.spawn(performAntiAfkPulse, "IdledEvent")
    end
end
trackConn(LocalPlayer.Idled:Connect(onOwnIdled))

task.spawn(function()
    task.wait(1.2)
    if Alive and State.AntiAFK then
        performAntiAfkPulse("Startup")
    end
    local elapsed = 0
    while Alive do
        task.wait(15)
        if not Alive then
            break
        end
        elapsed += 15
        if State.AntiAFK then
            syncIdledSuppression(true)
            updateAntiAfkLabel()
            if elapsed >= 60 then
                elapsed = 0
                performAntiAfkPulse("Heartbeat")
            end
        else
            elapsed = 0
        end
    end
end)

-- İlk çalıştırmada paylaşımlı config dosyası yoksa otomatik oluştur
task.delay(2.5, function()
    if not Alive then
        return
    end
    pcall(function()
        if type(isfile) == "function" and not isfile("Rayfield/Configurations/RLW_AutoTreasureMap.rfld") then
            if Window and type(Window.Save) == "function" then
                Window:Save()
            end
        end
    end)
end)

-- Durum & İstatistik Yenileme Döngüsü
task.spawn(function()
    while Alive do
        pcall(function()
            local data = getData()
            local maps = getItemOwned(data, (TreasureHuntConfig and TreasureHuntConfig.MapItem) or "TreasureMap")
            local keys = getItemOwned(data, (PirateVaultConfig and PirateVaultConfig.KeyItem) or "PirateVaultKey")
            local curWorld = data and data.Progression and data.Progression.World or "?"
            local curIsland = data and data.Progression and data.Progression.Island or "?"
            local th = data and data.TreasureHunt
            local totalChests = (th and th.Found) or 0

            local okU, lockReason = isTreasureUnlocked(data)
            local mapInfoStr
            if not okU then
                mapInfoStr = "Kilitli: " .. tostring(lockReason)
            elseif TreasureHuntConfig and TreasureHuntConfig.HasMap(th) then
                local spot = TreasureHuntConfig.SpotOf(th)
                local cnt = TreasureHuntConfig.CountOf(th)
                mapInfoStr = string.format("Aktif X: %s (%.0f, %.0f, %.0f) [x%d]", tostring(th.Island), spot.X, spot.Y, spot.Z, cnt)
            else
                mapInfoStr = "Aktif harita yok"
            end

            if UIRefs.StatusText and UIRefs.StatusText.Set then
                UIRefs.StatusText:Set(string.format(
                    "Konum: %s / %s | Map: %d | Key: %d\n%s\nİşlem: %s",
                    tostring(curWorld), tostring(curIsland), maps, keys, mapInfoStr, State.BusyTask
                ))
            end

            if UIRefs.StatsText and UIRefs.StatsText.Set then
                UIRefs.StatsText:Set(string.format(
                    "Oyun Toplam Sandık: %d | Oturum -> Sandık: %d (Map: %d) | Vault Key: %d | Digsite: %d\nSon Ödül: %s",
                    totalChests, State.Stats.ChestsDug, State.Stats.MapsSpent, State.Stats.VaultKeysOpened, State.Stats.DigsiteCompleted, State.Stats.LastReward
                ))
            end

            if UIRefs.VaultStatusText and UIRefs.VaultStatusText.Set then
                local pUnlocked = isWorld2Unlocked(data) and isIslandUnlocked(data, "Pirate Island")
                local petOk = PirateVaultConfig and type(PirateVaultConfig.PetAvailable) == "function" and PirateVaultConfig.PetAvailable(Workspace:GetServerTimeNow())
                UIRefs.VaultStatusText:Set(string.format(
                    "Pirate Island: %s | Sahip Olunan Key: %d | Dreadhook Pet: %s",
                    pUnlocked and "Açık" or "Kilitli", keys, petOk and "Aktif" or "Kapalı"
                ))
            end

            if UIRefs.DigsiteStatusText and UIRefs.DigsiteStatusText.Set then
                local aUnlocked = isIslandUnlocked(data, "Autumn")
                local rem, resetSec = getDigsiteRemaining()
                UIRefs.DigsiteStatusText:Set(string.format(
                    "Autumn: %s | Kalan Hak: %d / %d | Yenilenme: %02d:%02d",
                    aUnlocked and "Açık" or "Kilitli",
                    rem, (DigConfig and DigConfig.MaxGames) or 10,
                    math.floor(resetSec / 60), resetSec % 60
                ))
            end
        end)
        task.wait(0.8)
    end
end)

-- Merkezi Görev Koordinatörü (Tek Thread -> Çakışmasız Dünya/Pozisyon Yönetimi)
task.spawn(function()
    local lastErrLog = {}
    local function logCooldown(key, msg)
        local now = os.clock()
        if not lastErrLog[key] or (now - lastErrLog[key]) >= 15 then
            lastErrLog[key] = now
            logLine(msg)
        end
    end

    while Alive do
        local didWork = false
        local data = getData()

        -- 1. Öncelik: Auto Treasure Map
        if Alive and State.AutoTreasureMap then
            local okU = isTreasureUnlocked(data)
            local th = data and data.TreasureHunt
            local hasActive = TreasureHuntConfig and TreasureHuntConfig.HasMap(th)
            local ownedMaps = getItemOwned(data, (TreasureHuntConfig and TreasureHuntConfig.MapItem) or "TreasureMap")
            if okU and (hasActive or pickMapAmount(ownedMaps) ~= nil) then
                didWork = true
                local ok, msg = runSerializedTask(function()
                    return runOneTreasureMapCycle(true)
                end)
                if not ok then
                    logCooldown("th_" .. tostring(msg), "Treasure Map beklemede: " .. tostring(msg))
                    task.wait(1.0)
                else
                    task.wait(0.25)
                end
            elseif not okU then
                logCooldown("th_lock", "Treasure Map kilitli (Pirate Island gerekli).")
            end
        end

        -- 2. Öncelik: Auto Pirate Vault
        if Alive and State.AutoPirateVault then
            data = getData()
            local keys = getItemOwned(data, (PirateVaultConfig and PirateVaultConfig.KeyItem) or "PirateVaultKey")
            local pOk = isWorld2Unlocked(data) and isIslandUnlocked(data, "Pirate Island")
            if pOk and keys >= State.VaultMinKeys and pickVaultAmount(keys) ~= nil then
                didWork = true
                local ok, msg = runSerializedTask(function()
                    return runOnePirateVaultCycle(false)
                end)
                if not ok then
                    logCooldown("pv_" .. tostring(msg), "Pirate Vault beklemede: " .. tostring(msg))
                    task.wait(1.0)
                else
                    task.wait(0.2)
                end
            end
        end

        -- 3. Öncelik: Auto Autumn Digsite
        if Alive and State.AutoAutumnDigsite then
            data = getData()
            local rem = getDigsiteRemaining()
            if isIslandUnlocked(data, "Autumn") and rem > 0 then
                didWork = true
                local ok, msg = runSerializedTask(function()
                    return runOneDigsiteCycle()
                end)
                if not ok then
                    logCooldown("dig_" .. tostring(msg), "Autumn Digsite beklemede: " .. tostring(msg))
                    task.wait(1.0)
                else
                    task.wait(0.3)
                end
            end
        end

        State.BusyTask = "Boşta"
        task.wait(didWork and 0.15 or 0.75)
    end
end)

-- Cleanup Kaydı
local function cleanup()
    if not Alive then
        return
    end
    Alive = false
    IsTaskRunning = false
    pcall(syncIdledSuppression, false)
    for _, c in ipairs(Connections) do
        pcall(function()
            c:Disconnect()
        end)
    end
    table.clear(Connections)
    for _, fn in ipairs(CleanupCallbacks) do
        pcall(fn)
    end
    table.clear(CleanupCallbacks)
    pcall(function()
        if Window and type(Window.Unload) == "function" then
            Window:Unload()
        end
    end)
    pcall(function()
        local genFn = (type(getgenv) == "function") and getgenv or function() return _G end
        local genv = genFn()
        if genv._RLW_AutoTreasureMap_Cleanup == cleanup then
            genv._RLW_AutoTreasureMap_Cleanup = nil
        end
    end)
end

do
    local genFn = (type(getgenv) == "function") and getgenv or function() return _G end
    genFn()._RLW_AutoTreasureMap_Cleanup = cleanup
    if type(STATE) == "table" and type(STATE.onCleanup) == "function" then
        STATE.onCleanup(cleanup)
    end
end

-- Açılışta Treasure Map sekmesini seçili hale getir
local function selectTreasureTab()
    if not Alive or not TreasureTab then
        return
    end
    pcall(function()
        if Window and type(Window.Navigate) == "function" then
            Window:Navigate(TreasureTab)
        elseif type(TreasureTab.Select) == "function" then
            TreasureTab:Select()
        end
    end)
end

selectTreasureTab()
task.delay(0.4, selectTreasureTab)
task.delay(1.8, selectTreasureTab)

logLine("Auto Treasure Map scripti yüklendi ve hazır.")
notify("RLW Auto Treasure Map", "Hazır! Seçtiğin özellikleri aktif edebilirsin.")
