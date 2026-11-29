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
        PetUtil = safeReq(Util, "PetUtil"),
        FarmingTypes = safeReq(Types, "Farming"),

        -- Squishy Trading (MysteryStore) specific modules
        MSCmds = safeReq(Client, "MysteryStoreCmds"),
        MS_Types = safeReq(Types, "MysteryStore"),
    }

    local MSFolder = Client:FindFirstChild("MysteryStoreCmds")
    if MSFolder then
        M.Base = safeReq(MSFolder, "Base")
        M.Levels = safeReq(MSFolder, "Levels")
        M.Pad = safeReq(MSFolder, "Pad")
        M.Booth = safeReq(MSFolder, "Booth")
        M.Decor = safeReq(MSFolder, "Decor")
        M.Upgrades = safeReq(MSFolder, "Upgrades")
        M.Restock = safeReq(MSFolder, "Restock")
        M.Gift = safeReq(MSFolder, "Gift")
        M.BoxRail = safeReq(MSFolder, "BoxRail")
    end

    local MSTypesFolder = Types:FindFirstChild("MysteryStore")
    if MSTypesFolder then
        M.MS_Boxes = safeReq(MSTypesFolder, "Boxes")
        M.MS_Buttons = safeReq(MSTypesFolder, "Buttons")
        M.MS_Chase = safeReq(MSTypesFolder, "Chase")
        M.MS_Decor = safeReq(MSTypesFolder, "Decor")
        M.MS_Upgrades = safeReq(MSTypesFolder, "Upgrades")
    end

    M.Util_Buttons = safeReq(Util, "MysteryStoreButtons")
    M.Util_Upgrades = safeReq(Util, "MysteryStoreUpgrades")
    M.Util_Boosts = safeReq(Util, "MysteryStoreBoosts")
    M.Util_Merchant = safeReq(Util, "MysteryStoreMerchant")
    M.Util_Decor = safeReq(Util, "MysteryStoreDecor")
    M.Util_Combine = safeReq(Util, "MysteryStoreCombine")
    M.Util_Gift = safeReq(Util, "MysteryStoreGift")
    M.Util_Rarity = safeReq(Util, "MysteryStoreRarity")
    M.Util_Schedule = safeReq(Util, "MysteryStoreSchedule")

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

    function Net.IsInMysteryStore()
        local inst = M.InstancingCmds and M.InstancingCmds.Get()
        local id = (M.MS_Types and M.MS_Types.INSTANCE_ID) or "MysteryStore"
        return inst ~= nil and inst.instanceID == id
    end

    function Net.GetPlot()
        if M.Base and M.Base.Plot then
            local ok, plot = pcall(M.Base.Plot)
            if ok and plot and not (plot.IsDestroyed and plot:IsDestroyed()) then
                return plot
            end
        end
        return Net.GetClientPlot((M.MS_Types and M.MS_Types.PLOT_DIR) or "MysteryStore")
    end

    function Net.GetPlotModel()
        local plot = Net.GetPlot()
        if not plot or not plot.GetModel then return nil end
        local ok, model = pcall(plot.GetModel, plot)
        return ok and model or nil
    end

    function Net.PlotSave(varName)
        local plot = Net.GetPlot()
        if not plot or not plot.Save then return nil end
        local ok, val = pcall(plot.Save, plot, varName)
        return ok and val or nil
    end

    -- All MysteryStore (Squishy Trading) plot verbs MUST go via ClientPlot:Invoke -> Plots_Invoke
    function Net.PlotInvoke(verb, ...)
        local plot = Net.GetPlot()
        if not plot then
            return false, "no_plot"
        end
        if type(verb) ~= "string" then
            return false, "invalid_verb"
        end
        local args = { ... }
        local ok, res1, res2, res3 = pcall(function()
            return plot:Invoke(verb, table.unpack(args))
        end)
        if not ok then
            ctx.Utils.debugWarn("PlotInvoke:" .. verb, res1)
            return false, tostring(res1)
        end
        return res1, res2, res3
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

    function Net.GetMysteryStoreCoins()
        if M.CurrencyCmds and M.CurrencyCmds.Get then
            local ok, v = pcall(M.CurrencyCmds.Get, (M.MS_Types and M.MS_Types.COIN) or "MysteryStoreCoins")
            if ok and type(v) == "number" then return v end
        end
        return 0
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

    function Net.GetMysteryStoreBreakZoneParts()
        local plotModel = Net.GetPlotModel()
        local parts = {}
        local breakArea = plotModel and plotModel:FindFirstChild("BreakArea")
        local bz = breakArea and breakArea:FindFirstChild("BREAK_ZONES")
        if bz then
            for _, d in ipairs(bz:GetDescendants()) do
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
