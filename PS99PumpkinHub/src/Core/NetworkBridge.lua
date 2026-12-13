-- src/Core/NetworkBridge.lua
-- Audited Wrapper over PS99 Client Modules, Hashed Network, ClientPlot & Live FFlags
-- Strictly routes calls through official ReplicatedStorage.Library.Client modules.

local NetworkBridge = {}

function NetworkBridge.Init(ctx)
    local RS = ctx.Roblox.ReplicatedStorage
    local Library = RS:WaitForChild("Library", 15)
    local Client = Library:WaitForChild("Client", 15)
    local Types = Library:WaitForChild("Types", 15)
    local Util = Library:WaitForChild("Util", 15)
    local Items = Library:WaitForChild("Items", 15)
    local Balancing = Library:WaitForChild("Balancing", 15)

    local function safeReq(parent, childName)
        local ok, mod = pcall(function()
            local c = parent and parent:FindFirstChild(childName)
            return c and require(c) or nil
        end)
        return ok and mod or nil
    end

    local M = {
        Network = safeReq(Client, "Network"),
        FFlags = safeReq(Client, "FFlags"),
        Save = safeReq(Client, "Save"),
        InstancingCmds = safeReq(Client, "InstancingCmds"),
        MapCmds = safeReq(Client, "MapCmds"),
        CurrencyCmds = safeReq(Client, "CurrencyCmds"),
        CustomEggsCmds = safeReq(Client, "CustomEggsCmds"),
        EggCmds = safeReq(Client, "EggCmds"),
        HatchingCmds = safeReq(Client, "HatchingCmds"),
        BreakableCmds = safeReq(Client, "BreakableCmds"),
        BreakableFrontend = safeReq(Client, "BreakableFrontend"),
        ConsumableCmds = safeReq(Client, "ConsumableCmds"),
        BoostCmds = safeReq(Client, "BoostCmds"),
        EnchantCmds = safeReq(Client, "EnchantCmds"),
        FlyingCmds = safeReq(Client, "FlyingCmds"),
        Gamepasses = safeReq(Client, "Gamepasses"),
        PlayerPet = safeReq(Client, "PlayerPet"),
        InventoryCmds = safeReq(Client, "InventoryCmds"),
        ZoneCmds = safeReq(Client, "ZoneCmds"),
        RebirthCmds = safeReq(Client, "RebirthCmds"),
        RankCmds = safeReq(Client, "RankCmds"),
        QuestCmds = safeReq(Client, "QuestCmds"),
        AutoFarmCmds = safeReq(Client, "AutoFarmCmds"),
        OrbCmds = safeReq(Client, "OrbCmds"),
        UltimateCmds = safeReq(Client, "UltimateCmds"),
        PotionCmds = safeReq(Client, "PotionCmds"),
        FruitCmds = safeReq(Client, "FruitCmds"),
        SprinklerCmds = safeReq(Client, "SprinklerCmds"),
        LootboxCmds = safeReq(Client, "LootboxCmds"),
        SpinnyWheelCmds = safeReq(Client, "SpinnyWheelCmds"),
        UpgradeCmds = safeReq(Client, "UpgradeCmds"),
        EventUpgradeCmds = safeReq(Client, "EventUpgradeCmds"),
        BoostExchangeCmds = safeReq(Client, "BoostExchangeCmds"),
        ForeverPackCmds = safeReq(Client, "ForeverPackCmds"),
        TeleportMapCmds = safeReq(Client, "TeleportMapCmds"),
        EventFishingCmds = safeReq(Client, "EventFishingCmds"),
        FarmHoldCmds = safeReq(Client, "FarmHoldCmds"),
        PlotCmds = safeReq(Client, "PlotCmds"),
        PetCmds = safeReq(Client, "PetCmds"),
        PetEquipCmds = safeReq(Client, "PetEquipCmds"),
        CharmCmds = safeReq(Client, "CharmCmds"),
        SettingsCmds = safeReq(Client, "SettingsCmds"),
        GUIFX = safeReq(Client, "GUIFX"),
        GUI = safeReq(Client, "GUI"),
        TabController = safeReq(Client, "TabController"),
        MachineCmds = safeReq(Client, "MachineCmds"),
        Signal = safeReq(Library, "Signal"),
        Directory = safeReq(Library, "Directory"),
        Types = Types,
        CalcEggPricePlayer = safeReq(Balancing, "CalcEggPricePlayer"),
        Balancing = Balancing,
        BoostTierFamilies = safeReq(Util, "BoostTierFamilies"),
        TapTargetPolicy = safeReq(Util, "TapTargetPolicy"),
        AutoFarmReach = safeReq(Util, "AutoFarmReach"),
        ZonesUtil = safeReq(Util, "ZonesUtil"),
        WorldsUtil = safeReq(Util, "WorldsUtil"),
        EventFishingUtil = safeReq(Util, "EventFishingUtil"),
        MiscItem = safeReq(Items, "MiscItem"),
        ConsumableItem = safeReq(Items, "ConsumableItem"),
        LootboxItem = safeReq(Items, "LootboxItem"),
        PetItem = safeReq(Items, "PetItem"),
        FruitItem = safeReq(Items, "FruitItem"),
        PotionItem = safeReq(Items, "PotionItem"),
        EnchantItem = safeReq(Items, "EnchantItem"),
        CharmItem = safeReq(Items, "CharmItem"),
        CatchItem = safeReq(Items, "CatchItem"),
        WorkerItem = safeReq(Items, "WorkerItem"),
        EggFarmItem = safeReq(Items, "EggFarmItem"),
        CurrencyItem = safeReq(Items, "CurrencyItem"),
        ItemsTypes = safeReq(Items, "Types"),
        PetUtil = safeReq(Util, "PetUtil"),
        FarmingTypes = safeReq(Types, "Farming"),

        EffectCmds = safeReq(Client, "EffectCmds"),
        InstanceZoneCmds = safeReq(Client, "InstanceZoneCmds"),
        LuckyDiceCmds = safeReq(Client, "LuckyDiceCmds"),
        RngEggCmds = safeReq(Client, "RngEggCmds"),
        EventPassCmds = safeReq(Client, "EventPassCmds"),
        ChristmasRngTreeCmds = safeReq(Client, "ChristmasRngTreeCmds"),
        ChristmasRngTreeFrontend = safeReq(Client, "ChristmasRngTreeFrontend"),

        -- Christmas RNG specific modules
        ChristmasRngCmds = safeReq(Client, "ChristmasRngCmds"),
        ChristmasRng_Types = safeReq(Types, "ChristmasRng"),
        LuckyDice_Types = safeReq(Types, "LuckyDice"),
        EventPass_Types = safeReq(Types, "EventPass"),
        Util_ChristmasRngTree = safeReq(Util, "ChristmasRngTree"),
        Util_ChristmasRngStations = safeReq(Util, "ChristmasRngStations"),
        Util_ChristmasRngMerchant = safeReq(Util, "ChristmasRngMerchant"),
        Util_ChristmasRngPerks = safeReq(Util, "ChristmasRngPerks"),
        Util_ChristmasRngWeather = safeReq(Util, "ChristmasRngWeather"),
        Util_ChristmasRngZones = safeReq(Util, "ChristmasRngZones"),
        Util_ChristmasRngBells = safeReq(Util, "ChristmasRngBells"),
        Util_ChristmasRngElf = safeReq(Util, "ChristmasRngElf"),
        Util_EventPass = safeReq(Util, "EventPassUtil"),
        RngInstanceDamage = safeReq(Library:FindFirstChild("Modules"), "RngInstanceDamage"),
    }

    local XRFolder = Client:FindFirstChild("ChristmasRngCmds")
    if XRFolder then
        M.XR_Zones = safeReq(XRFolder, "Zones")
        M.XR_Stations = safeReq(XRFolder, "Stations")
        M.XR_Chests = safeReq(XRFolder, "Chests")
        M.XR_Weather = safeReq(XRFolder, "Weather")
        M.XR_Crafting = safeReq(XRFolder, "Crafting")
        M.XR_DiceTable = safeReq(XRFolder, "DiceTable")
        M.XR_DiceMerchant = safeReq(XRFolder, "DiceMerchant")
        M.XR_Elf = safeReq(XRFolder, "Elf")
        M.XR_Merchant = safeReq(XRFolder, "Merchant")
        M.XR_Pass = safeReq(XRFolder, "Pass")
        M.XR_Egg = safeReq(XRFolder, "Egg")
        M.XR_Bells = safeReq(XRFolder, "Bells")
    end

    local XRTypesFolder = Types:FindFirstChild("ChristmasRng")
    if XRTypesFolder then
        M.XR_World = safeReq(XRTypesFolder, "World")
        M.XR_Potions = safeReq(XRTypesFolder, "Potions")
    end

    local LDTypesFolder = Types:FindFirstChild("LuckyDice")
    if LDTypesFolder then
        M.LuckyDice_Numbers = safeReq(LDTypesFolder, "Numbers")
    end

    local Net = {
        Mod = M,
    }

    function Net.GetFFlag(keyName, fallback)
        if M.FFlags and M.FFlags.Keys and M.FFlags.Keys[keyName] then
            local ok, val = pcall(M.FFlags.Get, M.FFlags.Keys[keyName])
            if ok and val ~= nil then
                return val
            end
        end
        return fallback
    end

    function Net.GetNumberFFlag(keyName, fallback)
        local v = Net.GetFFlag(keyName, fallback)
        if type(v) == "number" and v == v and v < math.huge and v > -math.huge then
            return v
        end
        return fallback
    end

    function Net.IsInChristmasRng()
        local inst = M.InstancingCmds and M.InstancingCmds.Get()
        local id = (M.ChristmasRng_Types and M.ChristmasRng_Types.INSTANCE) or "ChristmasRng"
        return inst ~= nil and inst.instanceID == id
    end

    function Net.GetChristmasRngInstance()
        local inst = M.InstancingCmds and M.InstancingCmds.Get()
        local id = (M.ChristmasRng_Types and M.ChristmasRng_Types.INSTANCE) or "ChristmasRng"
        if inst and inst.instanceID == id then
            return inst
        end
        return nil
    end

    function Net.GetChristmasRngModel()
        local inst = Net.GetChristmasRngInstance()
        if inst and inst.model then
            return inst.model
        end
        local things = workspace:FindFirstChild("__THINGS")
        local ic = things and things:FindFirstChild("__INSTANCE_CONTAINER")
        local active = ic and ic:FindFirstChild("Active")
        return active and active:FindFirstChild("ChristmasRng") or nil
    end

    function Net.InvokeChristmasRngCustom(verb, ...)
        if type(verb) ~= "string" then
            return false, "invalid_verb"
        end
        local args = { ... }
        local inst = Net.GetChristmasRngInstance()
        if inst and inst.InvokeCustom then
            local ok, r1, r2, r3, r4 = pcall(function()
                return inst:InvokeCustom(verb, table.unpack(args))
            end)
            if not ok then
                ctx.Utils.debugWarn("XRInvoke:" .. verb, r1)
                return false, tostring(r1)
            end
            return r1, r2, r3, r4
        end
        if M.InstancingCmds and M.InstancingCmds.InvokeCustom then
            local ok, r1, r2, r3, r4 = pcall(function()
                return M.InstancingCmds.InvokeCustom(verb, table.unpack(args))
            end)
            if not ok then
                ctx.Utils.debugWarn("InstInvoke:" .. verb, r1)
                return false, tostring(r1)
            end
            return r1, r2, r3, r4
        end
        return false, "no_instance"
    end

    function Net.NetworkInvoke(remoteName, ...)
        if not M.Network or not M.Network.Invoke then
            return false, "no_network"
        end
        local args = { ... }
        local ok, res1, res2, res3 = pcall(function()
            return M.Network.Invoke(remoteName, table.unpack(args))
        end)
        if not ok then
            ctx.Utils.debugWarn("NetworkInvoke:" .. tostring(remoteName), res1)
            return false, tostring(res1)
        end
        return res1, res2, res3
    end

    function Net.NetworkFire(remoteName, ...)
        if not M.Network or not M.Network.Fire then return false end
        local args = { ... }
        local ok, err = pcall(function()
            M.Network.Fire(remoteName, table.unpack(args))
        end)
        if not ok then
            ctx.Utils.debugWarn("NetworkFire:" .. tostring(remoteName), err)
        end
        return ok
    end

    function Net.NetworkUnreliableFire(remoteName, ...)
        if not M.Network or not M.Network.UnreliableFire then return false end
        local args = { ... }
        local ok, err = pcall(function()
            M.Network.UnreliableFire(remoteName, table.unpack(args))
        end)
        if not ok then
            ctx.Utils.debugWarn("UnreliableFire:" .. tostring(remoteName), err)
        end
        return ok
    end

    function Net.SignalFire(name, ...)
        if not M.Signal or not M.Signal.Fire then return false end
        local args = { ... }
        local ok, err = pcall(function()
            M.Signal.Fire(name, table.unpack(args))
        end)
        if not ok then
            ctx.Utils.debugWarn("SignalFire:" .. tostring(name), err)
        end
        return ok
    end

    function Net.GetChristmasRngCoins()
        if M.CurrencyCmds and M.CurrencyCmds.Get then
            local ok, v = pcall(M.CurrencyCmds.Get, (M.ChristmasRng_Types and M.ChristmasRng_Types.COIN) or "ChristmasRngCoins")
            if ok and type(v) == "number" then return v end
        end
        return 0
    end

    function Net.GetChristmasRngZone()
        local M_Zones = M.Util_ChristmasRngZones
        if M_Zones and M_Zones.ZoneAt then
            local ok, z = pcall(M_Zones.ZoneAt, ctx.Roblox.LocalPlayer)
            if ok and type(z) == "number" then
                return z
            end
        end
        local attr = ctx.Roblox.LocalPlayer and ctx.Roblox.LocalPlayer:GetAttribute("ChristmasRngZone")
        return (type(attr) == "number") and attr or 1
    end

    function Net.GetMiscCount(itemId)
        if not M.MiscItem then return 0 end
        local ok, c = pcall(function()
            return M.MiscItem(itemId):CountExact()
        end)
        return (ok and type(c) == "number") and c or 0
    end

    function Net.GetSave()
        if not M.Save or not M.Save.Get then return nil end
        local ok, s = pcall(M.Save.Get)
        return ok and type(s) == "table" and s or nil
    end

    function Net.GetClientPlot(dirId)
        local ClientPlot = nil
        local ptFolder = RS.Library.Client:FindFirstChild("PlotCmds")
        local okReq, mod = pcall(function()
            return ptFolder and ptFolder:FindFirstChild("ClientPlot") and require(ptFolder.ClientPlot)
        end)
        if okReq and type(mod) == "table" then
            ClientPlot = mod
        elseif M.PlotCmds then
            ClientPlot = M.PlotCmds
        end
        if not ClientPlot or not ClientPlot.GetAll then return nil end
        local okAll, list = pcall(ClientPlot.GetAll)
        if not okAll or type(list) ~= "table" then return nil end
        local lp = ctx.Roblox.LocalPlayer
        for _, p in pairs(list) do
            if (not p.IsDestroyed or not p:IsDestroyed()) and p.GetOwner and p:GetOwner() == lp then
                if not dirId or (p.GetDirectory and p:GetDirectory() and p:GetDirectory()._id == dirId) then
                    return p
                end
            end
        end
        return nil
    end

    function Net.GetChristmasRngBreakZoneParts()
        local model = Net.GetChristmasRngModel()
        local parts = {}
        local bz = model and model:FindFirstChild("BREAK_ZONES")
        if bz then
            for _, d in ipairs(bz:GetChildren()) do
                if d:IsA("BasePart") then
                    table.insert(parts, d)
                end
            end
        end
        return parts
    end

    ctx.Net = Net
    return Net
end

return NetworkBridge
