-- src/Systems/SquishyTrading/SquishyStoreSystem.lua
-- Handles all Squishy Trading (MysteryStore) automation features:
--   1. Auto Teleport To Best Squishy Area (BreakArea / BREAK_ZONES)
--   2. Auto Buy Next Squishy Area (Levels 2..5 via Plot GL_Ascend)
--   3. Auto Stock Squishy Booth (StockPad when booth has open slots & unlocked boxes)
--   4. Auto Unlock Selected Boxes (Plot BX_Hold for boxes 2..5)
--   5. Auto Combine Selected Boxes (Plot BX_Merge for boxes 1..4 -> next tier)
--   6. Auto Buy Selected Decor (Merchant_RequestPurchase on MysteryStoreDecorMerchant)
--   7. Auto Place Best Decor (Plot DP_Arrange onto Plinths 1..max)
--   8. Auto Buy Selected Squishy Upgrades (EventUpgradeCmds.Purchase)
--   9. Auto Use Selected Squishy Boosts (ConsumableCmds.Consume)
--  10. Auto Open Squishy Gifts (LootboxCmds.Open)

local SquishyStoreSystem = {}

function SquishyStoreSystem.Init(ctx)
    local LocalPlayer = ctx.Roblox.LocalPlayer
    local Net = ctx.Net
    local Utils = ctx.Utils
    local Move = ctx.Movement
    local States = ctx.States
    local CONFIG = ctx.Config
    local Lifecycle = ctx.Lifecycle
    local Cooldowns = ctx.Runtime.Cooldowns

    local Store = {
        _liveDecorState = nil,
        _stockingUntil = 0,
    }

    local BOX_NAMES = {
        "Basic Box",
        "Rare Box",
        "Epic Box",
        "Legendary Box",
        "Mythical Box",
    }

    local BOOST_ITEM_NAMES = {
        CustomerRarity = "Customer Rarity Boost",
        BoxDrops = "Box Drops Boost",
    }

    local function syncDecorOffersFromGC()
        if Store._liveDecorState and type(Store._liveDecorState.Offers) == "table" then
            return Store._liveDecorState
        end
        if type(getgc) ~= "function" or type(islclosure) ~= "function" or type(debug) ~= "table" or type(debug.getupvalues) ~= "function" then
            return nil
        end
        for _, fn in ipairs(getgc()) do
            if type(fn) == "function" and islclosure(fn) then
                local okSrc, src = pcall(debug.info, fn, "s")
                if okSrc and type(src) == "string" and string.find(src, "Merchants", 1, true) then
                    local okUp, ups = pcall(debug.getupvalues, fn)
                    if okUp and type(ups) == "table" then
                        for _, val in pairs(ups) do
                            if type(val) == "table" and getmetatable(val) == nil then
                                local dec = rawget(val, "MysteryStoreDecorMerchant")
                                if type(dec) == "table" and type(dec.Offers) == "table" then
                                    Store._liveDecorState = dec
                                    return dec
                                end
                            end
                        end
                    end
                end
            end
        end
        return nil
    end

    function Store.BindMerchantListener()
        local M = Net.Mod
        if M.Network and M.Network.Fired then
            local sig = M.Network.Fired("Merchant_Updated")
            if sig and sig.Connect then
                Lifecycle.TrackConnection(sig:Connect(function(payload)
                    if type(payload) == "table" and type(payload.MysteryStoreDecorMerchant) == "table" then
                        Store._liveDecorState = payload.MysteryStoreDecorMerchant
                    end
                end))
            end
        end
        task.spawn(function()
            task.wait(0.8)
            local ok, res = Net.NetworkInvoke("Merchant_GetOffers")
            if ok and type(res) == "table" and type(res.MysteryStoreDecorMerchant) == "table" then
                Store._liveDecorState = res.MysteryStoreDecorMerchant
            else
                syncDecorOffersFromGC()
            end
        end)
    end

    local function getCurrentStoreLevel(plot)
        local M = Net.Mod
        if not plot or not M.MS_Types or not M.Util_Buttons then return 1 end
        local ok, lvl = pcall(M.Util_Buttons.Level, plot:Save(M.MS_Types.VAR.Level))
        return (ok and type(lvl) == "number") and lvl or 1
    end

    local function isLegitWalk()
        return Move and Move.GetMode and Move.GetMode() == "Legit Walk"
    end

    local function moveNearTarget(targetPos, walkRadius, tpRadius, abortFn)
        if not targetPos or not Move or not Move.MoveTo then return true end
        local radius = isLegitWalk() and (walkRadius or 10) or (tpRadius or walkRadius or 10)
        return Move.MoveTo(targetPos, radius, 3.0, abortFn)
    end

    local function walkIfLegit(targetPos, walkRadius, abortFn)
        if not targetPos or not isLegitWalk() then return true end
        return Move.MoveTo(targetPos, walkRadius or 12, 3.0, abortFn)
    end

    local function isPlayerInsideBreakArea()
        local _, hrp = Utils.getCharacterParts()
        if not hrp then return false end
        local parts = Net.GetMysteryStoreBreakZoneParts()
        for _, part in ipairs(parts) do
            if Utils.isPointInZonePart(part, hrp.Position) then
                return true
            end
        end
        return false
    end

    local function getBoxLocks()
        local inst = Net.Mod.InstancingCmds and Net.Mod.InstancingCmds.Get and Net.Mod.InstancingCmds.Get()
        local varKey = (Net.Mod.MS_Types and Net.Mod.MS_Types.OWN and Net.Mod.MS_Types.OWN.BoxLocks) or "BoxLocks"
        if inst and inst.GetSavedValue then
            local ok, tbl = pcall(inst.GetSavedValue, inst, varKey)
            if ok and type(tbl) == "table" then
                return tbl
            end
        end
        return {}
    end

    local function hasUnlockedStockableBoxes()
        local M = Net.Mod
        if not M.MS_Types or not M.MS_Boxes or not M.LootboxItem then return false end
        local ST = States.SquishyTrading
        local filterActive = ST.AutoFilterStockBoxes == true
        local selectedSet = filterActive and Utils.arrayToSet(ST.SelectedStockBoxes) or nil
        local locks = getBoxLocks()
        local count = M.MS_Boxes.Count and M.MS_Boxes.Count() or 5
        for idx = 1, count do
            local boxDef = M.MS_Boxes.Box(idx)
            if boxDef then
                local isLocked = M.MS_Types.BoxLocked and M.MS_Types.BoxLocked(locks, idx)
                local matchesFilter = (not filterActive) or (selectedSet[boxDef.Name] == true or selectedSet[boxDef.Id] == true)
                if not isLocked and matchesFilter then
                    local okCnt, cnt = pcall(function()
                        return M.LootboxItem(boxDef.Id):CountAny()
                    end)
                    if okCnt and type(cnt) == "number" and cnt > 0 then
                        return true
                    end
                end
            end
        end
        return false
    end

    function Store.IsBoothFull()
        local M = Net.Mod
        if M.Pad and M.Pad.BoothFull then
            local ok, full = pcall(M.Pad.BoothFull)
            if ok then return full == true end
        end
        return false
    end

    function Store.IsOnStockPad()
        local M = Net.Mod
        if M.Pad and M.Pad.OnPad then
            local ok, onPad = pcall(M.Pad.OnPad)
            if ok then return onPad == true end
        end
        return false
    end

    local function resolveBreakAreaLandingPos()
        local plot = Net.GetPlot()
        local M = Net.Mod
        if plot and M.MSCmds and M.MSCmds.Feature then
            local base = M.MSCmds.Feature("Base")
            if base and base.ZoneLanding then
                local okZ, cf = pcall(base.ZoneLanding, plot)
                if okZ and typeof(cf) == "CFrame" then
                    return cf.Position
                end
            end
        end
        local parts = Net.GetMysteryStoreBreakZoneParts()
        if parts[1] then
            return parts[1].Position + Vector3.new(0, 4, 0)
        end
        local plotModel = Net.GetPlotModel()
        local stockPad = plotModel and plotModel:FindFirstChild("StockPad")
        local padPos = Utils.getInstancePos(stockPad)
        return padPos and (padPos + Vector3.new(0, 0, 14)) or nil
    end

    -- Step off StockPad and resume break farming once stocking finishes or filter cleanup is needed.
    local function ensureOffStockPad()
        Store._stockingUntil = 0
        ctx.Runtime._pauseBreakFarmingForStock = false
        if not Store.IsOnStockPad() then return false end
        local exitPos = resolveBreakAreaLandingPos()
        if not exitPos then return false end
        if os.clock() - (Store._lastLeavePadAt or 0) < 0.25 then return true end
        Store._lastLeavePadAt = os.clock()
        Cooldowns.LastTeleportBestAt = os.clock()
        moveNearTarget(exitPos, 4.5, 4.5, function()
            return not Net.IsInMysteryStore()
        end)
        return true
    end

    local function isBasicExcludedFromBooth(ST)
        local M = Net.Mod
        local basicDef = M.MS_Boxes and M.MS_Boxes.Box and M.MS_Boxes.Box(1)
        local stockSet = Utils.arrayToSet(ST.SelectedStockBoxes)
        if not basicDef or next(stockSet) == nil then return false end
        return stockSet[basicDef.Name] ~= true and stockSet[basicDef.Id] ~= true
    end

    function Store.IsActivelyStocking()
        return States.SquishyTrading.AutoStockBooth == true
            and os.clock() < (Store._stockingUntil or 0)
            and Store.IsOnStockPad()
            and not Store.IsBoothFull()
            and hasUnlockedStockableBoxes()
    end

    function Store.ShouldPauseFarmForStock()
        local ST = States.SquishyTrading
        if not ST.AutoStockBooth or not ST.AutoFilterStockBoxes or not Net.IsInMysteryStore() then
            Store._stockPauseStartedAt = nil
            return false
        end
        if Store.IsBoothFull() or not isBasicExcludedFromBooth(ST) or not hasUnlockedStockableBoxes() then
            Store._stockPauseStartedAt = nil
            return false
        end
        local now = os.clock()
        if now < (Store._stockPauseCooldownUntil or 0) then
            return false
        end
        Store._stockPauseStartedAt = Store._stockPauseStartedAt or now
        if now - Store._stockPauseStartedAt > 10.0 then
            Store._stockPauseStartedAt = nil
            Store._stockPauseCooldownUntil = now + 3.0
            return false
        end
        return true
    end

    --------------------------------------------------------------------
    -- 1. Auto Unlock Selected Boxes & Stock Lock Filter (BX_Hold)
    --------------------------------------------------------------------
    local function findPendingLockAction(selectedNames, allowLockUnselected)
        local M = Net.Mod
        if not M.MS_Types or not M.MS_Boxes then return nil end
        local selectedSet = Utils.arrayToSet(selectedNames)
        local locks = getBoxLocks()
        local startIdx = M.MS_Types.LOCKABLE_FROM or 2
        local count = M.MS_Boxes.Count and M.MS_Boxes.Count() or 5

        for idx = startIdx, count do
            local boxDef = M.MS_Boxes.Box(idx)
            if boxDef then
                local wantedStock = selectedSet[boxDef.Name] == true or selectedSet[boxDef.Id] == true
                local isLocked = M.MS_Types.BoxLocked and M.MS_Types.BoxLocked(locks, idx) == true
                if wantedStock and isLocked then
                    return idx, false, boxDef
                elseif allowLockUnselected and (not wantedStock) and (not isLocked) then
                    return idx, true, boxDef
                end
            end
        end
        return nil
    end

    local function syncBoxLocksBySelection(selectedNames, allowLockUnselected)
        if os.clock() - (Cooldowns.LastLockCheckAt or 0) < (CONFIG.BoxLockCooldown or 0.45) then
            return false
        end
        local idx, targetLocked, boxDef = findPendingLockAction(selectedNames, allowLockUnselected)
        if not idx then return false end

        local M = Net.Mod
        Cooldowns.LastLockCheckAt = os.clock()
        local ok = Net.PlotInvoke(M.MS_Types.NET.LockBox, idx, targetLocked)
        if ok then
            if targetLocked then
                ctx.Runtime.Status.Event = "Locked box (off booth): " .. tostring(boxDef.Name)
            else
                ctx.Runtime.Telemetry.BoxesUnlocked = (ctx.Runtime.Telemetry.BoxesUnlocked or 0) + 1
                ctx.Runtime.Status.Event = "Unlocked box: " .. tostring(boxDef.Name)
            end
            return true
        end
        return false
    end

    function Store.TryUnlockSelectedBoxes()
        local ST = States.SquishyTrading
        if not ST.AutoUnlockSelectedBoxes or not Net.IsInMysteryStore() then return false end
        -- Let AutoStock's box filter own BX_Hold when both are active so locks never ping-pong
        if ST.AutoStockBooth and ST.AutoFilterStockBoxes then return false end
        return syncBoxLocksBySelection(ST.SelectedUnlockBoxes, false)
    end

    function Store.TrySyncStockLocks()
        local ST = States.SquishyTrading
        if not ST.AutoStockBooth or not ST.AutoFilterStockBoxes or not Net.IsInMysteryStore() then
            return false
        end
        return syncBoxLocksBySelection(ST.SelectedStockBoxes, true)
    end

    local function getBasicCombineInfo(ST)
        local M = Net.Mod
        local basicDef = M.MS_Boxes and M.MS_Boxes.Box and M.MS_Boxes.Box(1)
        local stockSet = Utils.arrayToSet(ST.SelectedStockBoxes)
        if not basicDef or next(stockSet) == nil then return nil end
        if stockSet[basicDef.Name] == true or stockSet[basicDef.Id] == true then return nil end

        local combineSet = Utils.arrayToSet(ST.SelectedCombineBoxes)
        local combineBasic = ST.AutoCombineSelectedBoxes == true
            and (combineSet[basicDef.Name] == true or combineSet[basicDef.Id] == true)
        if not combineBasic then return nil end

        local ratio1 = (M.Util_Combine and M.Util_Combine.Ratio and M.Util_Combine.Ratio(1)) or 5
        if ratio1 < 1 then return nil end

        local invBasic = 0
        if M.LootboxItem then
            local okB, cB = pcall(function() return M.LootboxItem(basicDef.Id):CountAny() end)
            if okB and type(cB) == "number" then invBasic = cB end
        end
        return basicDef, ratio1, invBasic
    end

    local function findUnstockCandidate()
        local ST = States.SquishyTrading
        local M = Net.Mod
        local plot = Net.GetPlot()
        if not plot or not M.MS_Types or not M.MS_Boxes then return nil end

        local boothSave = plot:Save(M.MS_Types.VAR.Booth)
        if type(boothSave) ~= "table" then return nil end

        local selectedSet = Utils.arrayToSet(ST.SelectedStockBoxes)
        local lockableFrom = M.MS_Types.LOCKABLE_FROM or 2
        local boothBasicCount = 0

        for slotKey, entry in pairs(boothSave) do
            if M.MS_Types.SlotIndex(tostring(slotKey)) and type(entry) == "table" and type(entry.Id) == "string" then
                local idx = M.MS_Boxes.Index and M.MS_Boxes.Index(entry.Id)
                if idx == 1 then
                    boothBasicCount = boothBasicCount + 1
                elseif type(idx) == "number" and idx >= lockableFrom then
                    local boxDef = M.MS_Boxes.Box(idx)
                    local wanted = boxDef and (selectedSet[boxDef.Name] == true or selectedSet[boxDef.Id] == true)
                    if not wanted then
                        return idx, boxDef
                    end
                end
            end
        end

        -- Basic Box (idx 1) cannot be server-locked; only recall when Inv+Booth >= combine ratio.
        -- Shoppers (tier 1) clear < ratio1 remainders faster than oscillating Bag <-> StockPad.
        if boothBasicCount > 0 then
            local basicDef, ratio1, invBasic = getBasicCombineInfo(ST)
            if basicDef and invBasic < ratio1 and (boothBasicCount + invBasic >= ratio1) then
                return 1, basicDef
            end
        end

        return nil
    end

    function Store.TryUnstockFiltered()
        local ST = States.SquishyTrading
        if not ST.AutoStockBooth or not ST.AutoFilterStockBoxes or not ST.AutoUnstockFiltered or not Net.IsInMysteryStore() then
            return false
        end
        if os.clock() - (Cooldowns.LastLockCheckAt or 0) < (CONFIG.BoxLockCooldown or 0.45) then
            return false
        end

        local idx, boxDef = findUnstockCandidate()
        if not idx then return false end

        ensureOffStockPad()
        local M = Net.Mod
        Cooldowns.LastLockCheckAt = os.clock()
        local ok = Net.PlotInvoke(M.MS_Types.NET.UnstockBox, idx)
        if ok then
            ctx.Runtime.Status.Event = "Recalled box from booth: " .. tostring(boxDef and boxDef.Name or idx)
            return true
        end
        return false
    end

    --------------------------------------------------------------------
    -- 2. Auto Stock Squishy Booth (StockPad)
    --------------------------------------------------------------------
    function Store.TryStockBooth()
        local ST = States.SquishyTrading
        if not ST.AutoStockBooth or not Net.IsInMysteryStore() then return false end
        if Store.IsActivelyStocking() then
            ctx.Runtime.Status.Event = "Stocking Squishy Booth..."
            return true
        end
        if ST.AutoFilterStockBoxes then
            if Store.TrySyncStockLocks() then return true end
            if Store.TryUnstockFiltered() then return true end
            local basicDef, ratio1, invBasic = getBasicCombineInfo(ST)
            if findPendingLockAction(ST.SelectedStockBoxes, true) ~= nil
                or (ST.AutoUnstockFiltered and findUnstockCandidate() ~= nil)
                or (basicDef ~= nil and invBasic >= ratio1)
            then
                ensureOffStockPad()
                return true
            end
        end
        if os.clock() - (Cooldowns.LastStockCheckAt or 0) < 0.45 then
            return os.clock() < (Store._stockingUntil or 0)
        end

        local boothFull = Store.IsBoothFull()
        local hasBoxes = hasUnlockedStockableBoxes()
        if boothFull or not hasBoxes then
            ensureOffStockPad()
            return false
        end

        local plotModel = Net.GetPlotModel()
        local stockPad = plotModel and plotModel:FindFirstChild("StockPad")
        local padPos = Utils.getInstancePos(stockPad)
        if not padPos then return false end

        -- Pause BreakArea tapping/pets during the brief StockPad fill when Basic Box isn't selected,
        -- otherwise fast chest drops keep refilling Box 1 before StockPad reaches Mythical Box.
        local pauseForCleanStock = ST.AutoFilterStockBoxes == true and isBasicExcludedFromBooth(ST)

        Cooldowns.LastStockCheckAt = os.clock()
        if not Store.IsOnStockPad() then
            if pauseForCleanStock then
                ctx.Runtime._pauseBreakFarmingForStock = true
            end
            local arrived = moveNearTarget(padPos, 2.2, 2.2, function()
                return not States.SquishyTrading.AutoStockBooth
            end)
            if arrived then
                Store._stockingUntil = os.clock() + (pauseForCleanStock and 3.6 or 1.8)
                ctx.Runtime.Status.Event = "Stocking Squishy Booth..."
                return true
            end
            ctx.Runtime._pauseBreakFarmingForStock = false
            return false
        end

        if pauseForCleanStock then
            ctx.Runtime._pauseBreakFarmingForStock = true
        end
        if os.clock() >= (Store._stockingUntil or 0) then
            Store._stockingUntil = os.clock() + (pauseForCleanStock and 2.5 or 1.2)
        end
        ctx.Runtime.Status.Event = "Stocking Squishy Booth..."
        return true
    end

    --------------------------------------------------------------------
    -- 3. Auto Buy Next Squishy Area (GL_Ascend -> Level 2..5)
    --------------------------------------------------------------------
    function Store.TryBuyNextArea()
        local ST = States.SquishyTrading
        if not ST.AutoBuyNextArea or not Net.IsInMysteryStore() then return false end
        if os.clock() - (Cooldowns.LastAreaBuyAt or 0) < (CONFIG.LevelBuyCooldown or 0.65) then
            return false
        end

        local M = Net.Mod
        local plot = Net.GetPlot()
        if not plot or not M.MS_Types or not M.Util_Buttons then return false end

        local curLevel = getCurrentStoreLevel(plot)
        local nextLevel = curLevel + 1
        if nextLevel > #(M.MS_Types.LEVELS or {}) then return false end

        local okCan, _, _, price = pcall(M.Util_Buttons.CanBuy, curLevel, nextLevel)
        if not okCan or type(price) ~= "number" then
            price = M.Util_Buttons.Price and M.Util_Buttons.Price(nextLevel)
        end
        if type(price) ~= "number" or Net.GetMysteryStoreCoins() < price then
            return false
        end

        local plotModel = Net.GetPlotModel()
        local padPos = nil
        if plotModel and M.Util_Buttons.ResolvedSpot then
            local okS, cf = pcall(M.Util_Buttons.ResolvedSpot, plotModel, nextLevel)
            if okS and typeof(cf) == "CFrame" then
                padPos = cf.Position
            end
        end
        if not padPos then
            local lb = plotModel and plotModel:FindFirstChild("LevelButtons")
            local btnPart = lb and lb:FindFirstChild(tostring(nextLevel))
            padPos = Utils.getInstancePos(btnPart)
        end

        if padPos then
            local arrived = moveNearTarget(padPos, 4.5, 4.5, function()
                return not States.SquishyTrading.AutoBuyNextArea
            end)
            if not arrived then return false end
        end

        Cooldowns.LastAreaBuyAt = os.clock()
        local ok, reason = Net.PlotInvoke(M.MS_Types.NET.BuyLevel, nextLevel)
        if ok then
            ctx.Runtime.Telemetry.LevelsBought = (ctx.Runtime.Telemetry.LevelsBought or 0) + 1
            ctx.Runtime.Status.Event = string.format("Bought Squishy Area Level %d ($%s)", nextLevel, Utils.formatCompact(price))
            return true
        else
            Utils.debugLog("BuyLevel", reason)
        end
        return false
    end

    --------------------------------------------------------------------
    -- 4. Auto Combine Selected Boxes (BX_Merge)
    --------------------------------------------------------------------
    function Store.TryCombineSelectedBoxes()
        local ST = States.SquishyTrading
        if not ST.AutoCombineSelectedBoxes or not Net.IsInMysteryStore() then return false end
        if os.clock() - (Cooldowns.LastCombineAt or 0) < (CONFIG.CombineCooldown or 0.75) then
            return false
        end

        local M = Net.Mod
        if not M.MS_Types or not M.MS_Boxes or not M.Util_Combine or not M.LootboxItem then
            return false
        end

        local selectedSet = Utils.arrayToSet(ST.SelectedCombineBoxes)
        local maxCombIndex = (M.MS_Boxes.Count and M.MS_Boxes.Count() or 5) - 1
        local maxSets = M.Util_Combine.MAX_SETS or 1000
        local didCombineAny = false

        for idx = 1, maxCombIndex do
            local boxDef = M.MS_Boxes.Box(idx)
            local wantsCombine = boxDef and (selectedSet[boxDef.Name] == true or selectedSet[boxDef.Id] == true)
            if wantsCombine then
                local ratio = (M.Util_Combine.Ratio and M.Util_Combine.Ratio(idx)) or 5
                if ratio >= 1 then
                    local okFind, stacks = pcall(function()
                        return M.LootboxItem(boxDef.Id):FindAny()
                    end)
                    if okFind and type(stacks) == "table" then
                        for _, item in ipairs(stacks) do
                            local isLocked = item.IsLocked and item:IsLocked() == true
                            local amt = (item.GetAmount and item:GetAmount()) or 0
                            local sets = math.min(math.floor(amt / ratio), maxSets)
                            if not isLocked and sets >= 1 and item.GetUID then
                                local machPos = Move.FindClosestMachinePos and Move.FindClosestMachinePos("MysteryStoreCombineMachine")
                                if machPos then
                                    local arrived = walkIfLegit(machPos, 15, function()
                                        return not States.SquishyTrading.AutoCombineSelectedBoxes
                                    end)
                                    if not arrived then return didCombineAny end
                                end

                                Cooldowns.LastCombineAt = os.clock()
                                local ok, reason = Net.PlotInvoke(M.MS_Types.NET.CombineBoxes, item:GetUID(), sets)
                                if ok then
                                    didCombineAny = true
                                    ctx.Runtime.Telemetry.BoxesCombined = (ctx.Runtime.Telemetry.BoxesCombined or 0) + sets
                                    ctx.Runtime.Status.Event = string.format("Combined %dx %s (+%d)", sets * ratio, tostring(boxDef.Name), sets)
                                    task.wait(0.15)
                                else
                                    Utils.debugLog("CombineBoxes", reason)
                                end
                            end
                        end
                    end
                end
            end
        end
        return didCombineAny
    end

    --------------------------------------------------------------------
    -- 5. Auto Buy Selected Decor (Merchant_RequestPurchase)
    --------------------------------------------------------------------
    local function buildFallbackDecorState()
        local M = Net.Mod
        local save = Net.GetSave()
        if not save or not M.Util_Merchant then return nil end
        local mp = save.MerchantPurchases and save.MerchantPurchases.MysteryStoreDecorMerchant
        local seed = (type(mp) == "table" and tonumber(mp.Seed))
            or (M.Util_Merchant.Cycle and M.Util_Merchant.Cycle(workspace:GetServerTimeNow()))
        if not seed then return nil end

        local lvl = getCurrentStoreLevel(Net.GetPlot())
        local okShelf, rawShelf = pcall(M.Util_Merchant.Shelf, seed, lvl)
        if not okShelf or type(rawShelf) ~= "table" then return nil end

        -- Mirror server Offer grouping (Directory.Merchants.MysteryStoreDecorMerchant.GroupOffers = true)
        local offers = {}
        local indexById = {}
        local nextSlot = 0
        for _, entry in ipairs(rawShelf) do
            local existingKey = indexById[entry.id]
            if existingKey then
                offers[existingKey].Stock = offers[existingKey].Stock + 1
            else
                nextSlot = nextSlot + 1
                local slotStr = tostring(nextSlot)
                indexById[entry.id] = slotStr
                offers[slotStr] = {
                    ItemData = { class = "Misc", data = { id = entry.id } },
                    PriceData = { class = "Currency", data = { id = "MysteryStoreCoins", _am = entry.price } },
                    Stock = 1,
                }
            end
        end

        local purchases = (type(mp) == "table" and type(mp.Purchases) == "table") and mp.Purchases or {}
        for slotStr, boughtCount in pairs(purchases) do
            if offers[tostring(slotStr)] and type(boughtCount) == "number" then
                offers[tostring(slotStr)].Stock = math.max(0, offers[tostring(slotStr)].Stock - boughtCount)
            end
        end

        return { Seed = seed, Offers = offers }
    end

    local function getOwnedDecorByTierDesc()
        local M = Net.Mod
        if not M.MS_Decor or not M.MiscItem then return {} end
        local list = {}
        for _, piece in ipairs(M.MS_Decor.PIECES or {}) do
            local total = 0
            local okF, items = pcall(function()
                return M.MiscItem(piece.Id):FindAny()
            end)
            if okF and type(items) == "table" then
                for _, it in ipairs(items) do
                    if not (it.IsLocked and it:IsLocked()) then
                        total = total + ((it.GetAmount and it:GetAmount()) or 0)
                    end
                end
            end
            if total > 0 then
                table.insert(list, { id = piece.Id, name = piece.DisplayName, tier = piece.Tier, count = total })
            end
        end
        table.sort(list, function(a, b)
            return a.tier > b.tier
        end)
        return list
    end

    local function getMinEffectivePlinthTier(plot)
        local M = Net.Mod
        if not plot or not M.MS_Decor then return 0, false end
        if M.Util_Rarity and M.Util_Rarity.Maxed and M.Util_Rarity.Maxed(plot) == true then
            return math.huge, true
        end
        local maxPlinths = (M.Util_Decor and M.Util_Decor.Count and M.Util_Decor.Count(plot)) or 4
        local placed = (M.Util_Decor and M.Util_Decor.Placed and M.Util_Decor.Placed(plot)) or {}
        local allTiers = {}
        for slot = 1, maxPlinths do
            local pid = placed[slot]
            local piece = pid and M.MS_Decor.Piece and M.MS_Decor.Piece(pid)
            table.insert(allTiers, (piece and piece.Tier) or 0)
        end
        for _, entry in ipairs(getOwnedDecorByTierDesc()) do
            local addN = math.min(entry.count or 0, maxPlinths)
            for _ = 1, addN do
                table.insert(allTiers, entry.tier or 0)
            end
        end
        table.sort(allTiers, function(a, b) return a > b end)
        return allTiers[maxPlinths] or 0, false
    end

    function Store.TryBuySelectedDecor()
        local ST = States.SquishyTrading
        if not ST.AutoBuySelectedDecor or not Net.IsInMysteryStore() then return false end
        if os.clock() - (Cooldowns.LastDecorBuyAt or 0) < (CONFIG.DecorBuyCooldown or 0.45) then
            return false
        end

        local M = Net.Mod
        if not M.MS_Decor or not M.Util_Merchant then return false end

        local minEffectiveTier = 0
        if ST.SmartDecorOnly ~= false then
            local effMin, isCapMaxed = getMinEffectivePlinthTier(Net.GetPlot())
            if isCapMaxed then return false end
            minEffectiveTier = effMin
        end

        local state = Store._liveDecorState or syncDecorOffersFromGC() or buildFallbackDecorState()
        if not state or type(state.Offers) ~= "table" then return false end

        local selectedTiers = Utils.arrayToSet(ST.SelectedDecorTiers)
        local coins = Net.GetMysteryStoreCoins()

        -- Prefer highest-tier affordable selected decor offer with stock > 0
        local bestSlotNum = nil
        local bestTier = -1
        local bestId = nil
        local bestPrice = math.huge

        for slotKey, offer in pairs(state.Offers) do
            local slotNum = tonumber(slotKey)
            local stock = type(offer) == "table" and (tonumber(offer.Stock) or 0) or 0
            local id = offer and offer.ItemData and offer.ItemData.data and offer.ItemData.data.id
            local piece = id and M.MS_Decor.Piece and M.MS_Decor.Piece(id)
            local tierObj = piece and M.MS_Decor.Tier and M.MS_Decor.Tier(piece.Tier)
            local rawPrice = offer and offer.PriceData and offer.PriceData.data and tonumber(offer.PriceData.data._am)

            if slotNum and stock > 0 and piece and tierObj and type(rawPrice) == "number" then
                local wants = selectedTiers[tierObj.Rarity] == true or selectedTiers[piece.Id] == true or selectedTiers[piece.DisplayName] == true
                local isUpgrade = (ST.SmartDecorOnly == false) or (piece.Tier > minEffectiveTier)
                if wants and isUpgrade and coins >= rawPrice then
                    if piece.Tier > bestTier or (piece.Tier == bestTier and rawPrice < bestPrice) then
                        bestSlotNum = slotNum
                        bestTier = piece.Tier
                        bestId = id
                        bestPrice = rawPrice
                    end
                end
            end
        end

        if not bestSlotNum then return false end

        local merchPos = Move.FindClosestMachinePos and Move.FindClosestMachinePos(M.Util_Merchant.MERCHANT or "MysteryStoreDecorMerchant")
        if merchPos then
            local arrived = walkIfLegit(merchPos, 16, function()
                return not States.SquishyTrading.AutoBuySelectedDecor
            end)
            if not arrived then return false end
        end

        Cooldowns.LastDecorBuyAt = os.clock()
        local ok, reason = Net.NetworkInvoke("Merchant_RequestPurchase", "MysteryStoreDecorMerchant", bestSlotNum, false, state.Seed)
        if ok == true then
            if state.Offers[tostring(bestSlotNum)] then
                state.Offers[tostring(bestSlotNum)].Stock = math.max(0, (state.Offers[tostring(bestSlotNum)].Stock or 1) - 1)
            end
            ctx.Runtime.Telemetry.DecorBought = (ctx.Runtime.Telemetry.DecorBought or 0) + 1
            local piece = M.MS_Decor.Piece(bestId)
            ctx.Runtime.Status.Event = string.format("Bought Decor: %s", tostring(piece and piece.DisplayName or bestId))
            return true
        else
            if Store._liveDecorState == state then
                Store._liveDecorState = nil
            end
            Utils.debugLog("Merchant_RequestPurchase", reason)
        end
        return false
    end

    --------------------------------------------------------------------
    -- 6. Auto Place Best Decor (DP_Arrange onto Plinths)
    --------------------------------------------------------------------
    local function findPlinthPos(slot)
        local plotModel = Net.GetPlotModel()
        local M = Net.Mod
        local folderName = (M.MS_Decor and M.MS_Decor.PLINTH_FOLDER) or "Plinths"
        local plinths = plotModel and plotModel:FindFirstChild(folderName)
        if not plinths then return nil end
        local marker = (M.MS_Decor and M.MS_Decor.Marker and M.MS_Decor.Marker(slot)) or tostring(slot)
        local target = plinths:FindFirstChild(marker) or plinths:FindFirstChild(tostring(slot))
        return Utils.getInstancePos(target)
    end

    function Store.TryPlaceBestDecor()
        local ST = States.SquishyTrading
        if not ST.AutoPlaceBestDecor or not Net.IsInMysteryStore() then return false end
        if os.clock() - (Cooldowns.LastDecorPlaceAt or 0) < (CONFIG.DecorPlaceCooldown or 0.55) then
            return false
        end

        local M = Net.Mod
        local plot = Net.GetPlot()
        if not plot or not M.MS_Types or not M.MS_Decor or not M.Util_Decor then return false end

        local maxPlinths = M.Util_Decor.Count and M.Util_Decor.Count(plot) or 4
        local placed = (M.Util_Decor.Placed and M.Util_Decor.Placed(plot)) or {}
        local owned = getOwnedDecorByTierDesc()
        if #owned == 0 then return false end

        local bestOwned = owned[1]

        -- 1. Fill any empty unlocked plinth with the highest-tier owned decor
        for slot = 1, maxPlinths do
            if placed[slot] == nil then
                local pPos = findPlinthPos(slot)
                if pPos and not walkIfLegit(pPos, 12, function() return not States.SquishyTrading.AutoPlaceBestDecor end) then
                    return false
                end
                Cooldowns.LastDecorPlaceAt = os.clock()
                local ok = Net.PlotInvoke(M.MS_Types.NET.PlaceDecor, slot, bestOwned.id)
                if ok then
                    ctx.Runtime.Status.Event = string.format("Placed %s (Slot %d)", bestOwned.name, slot)
                    return true
                end
                return false
            end
        end

        -- 2. Otherwise upgrade the lowest-tier placed plinth if we own a strictly better piece
        local isCapMaxed = M.Util_Rarity and M.Util_Rarity.Maxed and M.Util_Rarity.Maxed(plot) == true
        if isCapMaxed then return false end

        local lowestSlot = nil
        local lowestTier = math.huge
        for slot = 1, maxPlinths do
            local curId = placed[slot]
            local piece = curId and M.MS_Decor.Piece(curId)
            if piece and piece.Tier < lowestTier then
                lowestTier = piece.Tier
                lowestSlot = slot
            end
        end

        if lowestSlot and bestOwned.tier > lowestTier then
            local pPos = findPlinthPos(lowestSlot)
            if pPos and not walkIfLegit(pPos, 12, function() return not States.SquishyTrading.AutoPlaceBestDecor end) then
                return false
            end
            Cooldowns.LastDecorPlaceAt = os.clock()
            local okRem = Net.PlotInvoke(M.MS_Types.NET.PlaceDecor, lowestSlot, nil)
            if okRem then
                task.wait(0.25)
                local okPut = Net.PlotInvoke(M.MS_Types.NET.PlaceDecor, lowestSlot, bestOwned.id)
                if okPut then
                    ctx.Runtime.Status.Event = string.format("Upgraded Plinth %d -> %s", lowestSlot, bestOwned.name)
                    return true
                end
            end
        end
        return false
    end

    --------------------------------------------------------------------
    -- 7. Auto Buy Selected Squishy Upgrades (EventUpgradeCmds.Purchase)
    --------------------------------------------------------------------
    function Store.TryBuySelectedUpgrades()
        local ST = States.SquishyTrading
        if not ST.AutoBuySelectedUpgrades or not Net.IsInMysteryStore() then return false end
        if os.clock() - (Cooldowns.LastUpgradeAt or 0) < (CONFIG.UpgradeCooldown or 0.45) then
            return false
        end

        local M = Net.Mod
        if not M.MS_Upgrades or not M.Util_Upgrades or not M.EventUpgradeCmds then
            return false
        end

        local selectedSet = Utils.arrayToSet(ST.SelectedUpgrades)
        local coins = Net.GetMysteryStoreCoins()
        if coins <= 0 then return false end

        local bestTrack = nil
        local bestUpgId = nil
        local bestCost = math.huge

        for _, track in ipairs(M.MS_Upgrades.TRACKS or {}) do
            if selectedSet[track] then
                local upgId = M.Util_Upgrades.Id(track)
                local curTier = (M.EventUpgradeCmds.GetTier and M.EventUpgradeCmds.GetTier(upgId)) or 0
                local maxTier = (M.MS_Upgrades.MaxTier and M.MS_Upgrades.MaxTier(track)) or 0
                if curTier < maxTier then
                    local cost = M.MS_Upgrades.Price and M.MS_Upgrades.Price(track, curTier + 1)
                    if type(cost) == "number" and coins >= cost and cost < bestCost then
                        bestCost = cost
                        bestTrack = track
                        bestUpgId = upgId
                    end
                end
            end
        end

        if not bestUpgId then return false end

        local machPos = Move.FindClosestMachinePos and Move.FindClosestMachinePos(M.MS_Upgrades.MACHINE or "MysteryStoreUpgradeMachine")
        if machPos then
            local arrived = walkIfLegit(machPos, 16, function()
                return not States.SquishyTrading.AutoBuySelectedUpgrades
            end)
            if not arrived then return false end
        end

        Cooldowns.LastUpgradeAt = os.clock()
        local ok, res = pcall(M.EventUpgradeCmds.Purchase, bestUpgId)
        if ok and res == true then
            ctx.Runtime.Status.Event = string.format("Upgraded %s ($%s)", tostring(bestTrack), Utils.formatCompact(bestCost))
            return true
        end
        return false
    end

    --------------------------------------------------------------------
    -- 8. Auto Use Selected Squishy Boosts
    --------------------------------------------------------------------
    function Store.TryUseSelectedBoosts()
        local ST = States.SquishyTrading
        if not ST.AutoUseSelectedBoosts or not Net.IsInMysteryStore() then return false end
        if os.clock() - (Cooldowns.LastBoostCheckAt or 0) < (CONFIG.BoostCheckInterval or 2.5) then
            return false
        end

        local M = Net.Mod
        if not M.ConsumableItem or not M.ConsumableCmds or not M.BoostCmds or not M.Util_Boosts then
            return false
        end

        Cooldowns.LastBoostCheckAt = os.clock()
        local maxTier = M.Util_Boosts.MAX_TIER or 2

        for _, axis in ipairs(ST.SelectedBoosts or {}) do
            local itemName = BOOST_ITEM_NAMES[axis] or (M.Util_Boosts.ITEMS and M.Util_Boosts.ITEMS[axis])
            if itemName then
                local bestItem, bestTier = nil, nil
                local hasHigherActive = false

                for tier = maxTier, 1, -1 do
                    local boostId = M.Util_Boosts.Id(axis, tier)
                    local timer = (M.BoostCmds.GetTimer and M.BoostCmds.GetTimer(boostId)) or 0
                    local paused = (M.BoostCmds.IsTierPaused and M.BoostCmds.IsTierPaused(boostId)) == true

                    if timer > 6 then
                        hasHigherActive = true
                        break
                    elseif not hasHigherActive and not paused then
                        local okF, found = pcall(function()
                            return M.ConsumableItem(itemName):SetTier(tier):FindAny()
                        end)
                        if okF and found and found[1] then
                            bestItem = found[1]
                            bestTier = tier
                            break
                        end
                    end
                end

                if bestItem and bestTier then
                    local ok, reason = pcall(M.ConsumableCmds.Consume, bestItem, 1)
                    if ok and reason ~= false then
                        ctx.Runtime.Status.Event = string.format("Used %s Tier %d", itemName, bestTier)
                        return true
                    end
                end
            end
        end
        return false
    end

    --------------------------------------------------------------------
    -- 9. Auto Open Squishy Gifts
    --------------------------------------------------------------------
    function Store.TryOpenSquishyGifts()
        local ST = States.SquishyTrading
        if not ST.AutoOpenGifts or not Net.IsInMysteryStore() then return false end
        if os.clock() - (Cooldowns.LastGiftOpenAt or 0) < (CONFIG.GiftOpenCooldown or 1.0) then
            return false
        end

        local M = Net.Mod
        if not M.LootboxItem or not M.LootboxCmds or not M.LootboxCmds.Open then return false end

        local giftId = (M.Util_Gift and M.Util_Gift.ID) or "Squishy Gift"
        local okF, found = pcall(function()
            return M.LootboxItem(giftId):FindAny()
        end)
        local item = okF and found and found[1]
        if not item then return false end

        local amt = (item.GetAmount and item:GetAmount()) or 1
        local count = math.clamp(math.floor(math.min(amt, ST.GiftOpenBatch or 8)), 1, 8)

        Cooldowns.LastGiftOpenAt = os.clock()
        local ok, res = pcall(M.LootboxCmds.Open, item, count)
        if ok and res == true then
            ctx.Runtime.Telemetry.GiftsOpened = (ctx.Runtime.Telemetry.GiftsOpened or 0) + count
            ctx.Runtime.Status.Event = string.format("Opened %dx %s", count, giftId)
            return true
        end
        return false
    end

    --------------------------------------------------------------------
    -- 10. Auto Teleport To Best Squishy Area (BreakArea)
    --------------------------------------------------------------------
    function Store.TryTeleportBestArea()
        local ST = States.SquishyTrading
        if not ST.AutoTeleportBestArea or not Net.IsInMysteryStore() then return false end
        if os.clock() - (Cooldowns.LastTeleportBestAt or 0) < 1.2 then return false end
        if os.clock() < (Store._stockingUntil or 0) then return false end

        if isPlayerInsideBreakArea() then
            return false
        end

        local standPos = resolveBreakAreaLandingPos()
        if not standPos then return false end

        Cooldowns.LastTeleportBestAt = os.clock()
        local arrived = moveNearTarget(standPos, 4.5, 4.5, function()
            return not States.SquishyTrading.AutoTeleportBestArea
        end)
        if arrived then
            ctx.Runtime.Status.Event = "At Squishy BreakArea"
        end
        return arrived
    end

    Store.BOX_NAMES = BOX_NAMES
    ctx.SquishyStore = Store
    return Store
end

return SquishyStoreSystem
