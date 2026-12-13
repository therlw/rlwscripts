-- src/Systems/ChristmasRng/ChristmasRngSystem.lua
-- Complete, Anti-Cheat-Safe & Coin-Optimal Christmas RNG Automation Engine
-- Handles all 18 Christmas RNG systems:
--   1. Zone-Aware Movement (Hub <-> Zones 2..5 Portals in Teleport & Legit Walk)
--   2. Auto Teleport To Best Christmas Area (Weather-Aware Unlocked Zone Selection)
--   3. Auto Buy Next Christmas Area (Zones 2..5: 45K -> 200K -> 500K -> 1.1M)
--   4. Auto Buy Upgrade Tree (Mathematical Zero-to-Max ROI Order + Prerequisite Resolver)
--   5. Auto Buy Season Pass Rewards ("Winter 2026" Tier Unlocks)
--   6. Auto Roll Christmas Dice (Respects SpeedCap/Cooldown + Optional Native HideRolls)
--   7. Auto Use Lucky Dice (LD1/LD2 duration aware + Mega stack/craft-reserve aware)
--   8. Auto Craft Lucky Dice (Range <= 20 + 30/min rate limit + coin reserve aware)
--   9. Auto Buy Dice (AutoDiceBuy Tree Toggle + Direct Merchant Fallback)
--  10. Auto Break Mega Chest (Ring-Bound PetsInRingOnly + Legit CPS Tap + MinShare Safe)
--  11. Auto Break Luck Chests (Unlocked Zone 2..5 Chests, Ring + Pets + Legit CPS)
--  12. Auto Find Elf (Daily Spot 1..14 within ElfRange)
--  13. Auto Place Best Pets In Stations (Max PetFactor + Auto-Swap Stronger Bag Pets)
--  14. Auto Claim Stations (Walk/TP to CollectPad / Station + Claim Loot)
--  15. Auto Craft Christmas Potions (Claim Queue + Craft T3 -> T2 -> T1 at Potions Machine)
--  16. Auto Use Christmas Potions (Zero-Waste Skip During Stronger Zone Weather)
--  17. Auto Sell Pets To Pet Merchant (Within SellRange <= 20, Reserves Top Station Pets!)

local ChristmasRngSystem = {}

function ChristmasRngSystem.Init(ctx)
    local LocalPlayer = ctx.Roblox.LocalPlayer
    local Net = ctx.Net
    local Utils = ctx.Utils
    local Move = ctx.Movement
    local States = ctx.States
    local CONFIG = ctx.Config
    local Lifecycle = ctx.Lifecycle
    local Cooldowns = ctx.Runtime.Cooldowns

    local XR = {
        _liveDiceMerchant = nil,
        _passCache = nil,
        _passCacheAt = 0,
        _craftQueueCache = nil,
        _craftQueueAt = 0,
        _activeStationPetsCache = {},
        _zoneTransitionUntil = 0,
        _treeNodeMapCache = nil,
        _sortedStationsDirty = false,
        _busyMovementOwner = nil,
        _lastJoinedChestUid = nil,
        _lastJoinedPetCount = 0,
    }

    -- Analyzed optimal zero-to-max progression order across all 58 purchasable Upgrade Tree nodes.
    -- Guarantees prerequisite parents are unlocked before children and early speed/luck/merchant ROI
    -- accelerates Zone 2..5 progression without starving gates or wasting coins.
    local PROGRESSIVE_UPGRADE_ORDER = {
        -- Phase 1: Core Speed, Auto Roll & Hide Rolls (~1.5K total -> massive multiplier)
        2, 5, 3, 6, 4, 8, 920, 7, 921,

        -- Phase 2: Early Luck + Better Merchant + AutoDiceBuy + Bells + Potions I + Stations Base (~9K)
        100, 101, 102,
        600, 601, 607,
        700, 703, 900,
        200, 201, 215, 203,
        103, 930, 400, 104, 603, 714,

        -- Phase 3: Early Mid Power Spikes (~45K total cumulative)
        204, 206, 202, 216,
        300, 305, 308, 301,
        706, 709, 903, 712,
        205, 401, 105, 701,

        -- Phase 4: Zone 2-5 Progression Synergy (Stations Slots, Egg III, Huge Luck II, Egg Luck III)
        905, 302, 908, 402, 911, 106, 914,

        -- Phase 5: Mid-Late Multiplier Scaling (Coins II, Batch Craft, Better Egg IV, Speed VI-VII, Top Shelf, Stocked)
        704, 208, 922, 716, 717, 403, 602, 715, 207, 604, 931, 707, 710, 923,
        210, 605, 713, 904, 906, 909, 912, 915, 932, 107, 217, 907, 933,

        -- Phase 6: Endgame Powerhouses (Gargantuan, Double Roll, Roll Speed VIII, Perfect Storm, III tiers)
        910, 924, 502, 913, 309, 702, 304, 705, 916, 718, 209, 306, 211, 108,
        800, 708, 606, 303, 711, 307,
    }

    local DICE_IDS = {
        LD1 = "Lucky Dice V3",
        LD2 = "Lucky Dice II V3",
        Mega1 = "Mega Lucky Dice V3",
        Mega2 = "Mega Lucky Dice II V3",
    }

    local PERK_LIST = { "RollFaster", "MoreCoins", "GoldRainbow", "Shiny" }

    --------------------------------------------------------------------
    -- Helpers: Game State, Streaming, Coordinates & Zone Navigation
    --------------------------------------------------------------------
    local function getWorldMod()
        return Net.Mod.XR_World
    end

    local function getNextLockedZone()
        local ZUtil = Net.Mod.Util_ChristmasRngZones
        local IZ = Net.Mod.InstanceZoneCmds
        if not IZ or not IZ.IsUnlocked then return nil, nil end
        if ZUtil and ZUtil.NextZone then
            local okN, nextZ = pcall(ZUtil.NextZone, function(z)
                return IZ.IsUnlocked(z) == true
            end)
            if okN and type(nextZ) == "number" then
                local okP, price = pcall(ZUtil.PriceForZone, nextZ)
                return nextZ, (okP and type(price) == "number") and price or nil
            end
        else
            for z = 2, 5 do
                if IZ.IsUnlocked(z) ~= true then
                    return z, nil
                end
            end
        end
        return nil, nil
    end

    local function isZoneUnlocked(zone)
        if zone == 1 then return true end
        local IZ = Net.Mod.InstanceZoneCmds
        if IZ and IZ.IsUnlocked then
            local ok, res = pcall(IZ.IsUnlocked, zone)
            return ok and res == true
        end
        return false
    end

    local function getHighestUnlockedZone()
        local best = 1
        for z = 2, 5 do
            if isZoneUnlocked(z) then
                best = z
            end
        end
        return best
    end

    local function getMachinePos(machineName)
        local model = Net.GetChristmasRngModel()
        if model then
            local World = getWorldMod()
            if World and World.Machine then
                local okM, mach = pcall(World.Machine, model, machineName)
                if okM and mach then
                    local pad = mach:FindFirstChild("Pad")
                    if pad and pad:IsA("BasePart") then return pad.Position end
                    local p = Utils.getInstancePos(mach)
                    if p then return p end
                end
            end
            local found = model:FindFirstChild(machineName, true)
            if found then
                local pad = found:FindFirstChild("Pad")
                if pad and pad:IsA("BasePart") then return pad.Position end
                local p = Utils.getInstancePos(found)
                if p then return p end
            end
        end
        return Move.FindClosestMachinePos and Move.FindClosestMachinePos(machineName) or nil
    end

    local function getZoneSafePos(zone)
        local model = Net.GetChristmasRngModel()
        if not model then return nil end
        local World = getWorldMod()
        if zone == 1 then
            if World and World.Spot then
                local okS, eggSpot = pcall(World.Spot, model, "Egg")
                if okS and eggSpot then
                    local p = Utils.getInstancePos(eggSpot)
                    if p then return p end
                end
            end
        end
        if World and World.ZoneTeleport then
            local okT, tp = pcall(World.ZoneTeleport, model, zone)
            if okT and tp then
                local p = Utils.getInstancePos(tp)
                if p then return p end
            end
        end
        if World and World.Ground then
            local okG, gr = pcall(World.Ground, model, zone)
            if okG and gr then
                local p = Utils.getInstancePos(gr)
                if p then return p end
            end
        end
        return nil
    end

    local function requestStreamFloorAt(pos)
        if not pos then return nil end
        local char = LocalPlayer.Character
        local rayParams = RaycastParams.new()
        rayParams.FilterType = Enum.RaycastFilterType.Exclude
        rayParams.FilterDescendantsInstances = char and { char } or {}
        rayParams.RespectCanCollide = true

        local immediate = workspace:Raycast(pos + Vector3.new(0, 12, 0), Vector3.new(0, -100, 0), rayParams)
        if immediate then
            return Vector3.new(pos.X, immediate.Position.Y, pos.Z)
        end

        -- Never yield the coordinator thread on RequestStreamAroundAsync (it can hang indefinitely in live PS99)
        task.spawn(function()
            pcall(function()
                LocalPlayer:RequestStreamAroundAsync(pos, 1.0)
            end)
        end)

        local deadline = os.clock() + 0.65
        while os.clock() < deadline do
            local hit = workspace:Raycast(pos + Vector3.new(0, 12, 0), Vector3.new(0, -100, 0), rayParams)
            if hit then
                return Vector3.new(pos.X, hit.Position.Y, pos.Z)
            end
            task.wait(0.05)
        end
        return pos
    end

    --- Moves cleanly across Hub <-> Zones 2..5 using official portals (ChristmasRng_Portal / ChristmasRng_Hub)
    --- when changing elevation/island zones, obeying both "Teleport" and "Legit Walk" seamlessly.
    local function moveToChristmasZone(targetZone, targetPos, arrivalDist, abortCheckFn)
        if not Net.IsInChristmasRng() then return false end
        targetZone = tonumber(targetZone) or 1
        if targetZone >= 2 and not isZoneUnlocked(targetZone) then
            return false
        end

        local model = Net.GetChristmasRngModel()
        local World = getWorldMod()
        local curZone = Net.GetChristmasRngZone()
        local isTeleport = (Move.GetMode and Move.GetMode() == "Teleport")

        if isTeleport then
            local destPos = targetPos or getZoneSafePos(targetZone)
            if not destPos then return curZone == targetZone end

            local _, hrp = Utils.getCharacterParts()
            if not hrp then return false end
            if curZone == targetZone
                and Utils.flatDist(hrp.Position, destPos) <= (arrivalDist or 6.0)
                and math.abs(hrp.Position.Y - destPos.Y) <= 24 then
                return true
            end

            local grounded = requestStreamFloorAt(destPos) or destPos
            if not Move.TeleportTo(grounded, 3.3) then
                return false
            end
            if curZone ~= targetZone then
                task.wait(0.08)
            end
            return Net.GetChristmasRngZone() == targetZone
        end

        -- Legit Walk cross-zone navigation (supports bridge-connected zones when Return2..5 is absent)
        if curZone ~= targetZone then
            if curZone >= 2 then
                local retPortal = model and World and World.Return and World.Return(model, curZone)
                local retPart = retPortal and World.PortalPart and World.PortalPart(retPortal)
                if retPart then
                    Move.MoveTo(retPart.Position, 6.0, 3.2, abortCheckFn)
                    local okHub = Net.InvokeChristmasRngCustom("ChristmasRng_Hub")
                    if okHub == true then
                        local waitUntil = os.clock() + 2.2
                        while os.clock() < waitUntil and Net.GetChristmasRngZone() ~= 1 do
                            if abortCheckFn and abortCheckFn() then return false end
                            task.wait(0.08)
                        end
                        task.wait(0.15)
                    end
                elseif targetZone == 1 and targetPos then
                    Move.MoveTo(targetPos, arrivalDist or 8.0, 3.2, abortCheckFn)
                else
                    local hubDest = getZoneSafePos(1)
                    if hubDest then
                        Move.MoveTo(hubDest, 10.0, 3.2, abortCheckFn)
                    end
                end
                curZone = Net.GetChristmasRngZone()
            end

            if targetZone >= 2 and curZone ~= targetZone then
                local portal = model and World and World.Portal and World.Portal(model, targetZone)
                local pPart = portal and World.PortalPart and World.PortalPart(portal)
                if pPart then
                    Move.MoveTo(pPart.Position, 6.0, 3.2, abortCheckFn)
                end
                if abortCheckFn and abortCheckFn() then return false end
                local okP = Net.InvokeChristmasRngCustom("ChristmasRng_Portal", targetZone)
                if okP == true then
                    local waitUntil = os.clock() + 2.4
                    while os.clock() < waitUntil and Net.GetChristmasRngZone() ~= targetZone do
                        if abortCheckFn and abortCheckFn() then return false end
                        task.wait(0.08)
                    end
                    task.wait(0.18)
                elseif targetPos then
                    Move.MoveTo(targetPos, arrivalDist or 6.0, 3.2, abortCheckFn)
                end
            end

            if Net.GetChristmasRngZone() ~= targetZone then
                return false
            end
        end

        if not targetPos then
            return true
        end

        local _, hrp = Utils.getCharacterParts()
        if not hrp then return false end
        if Utils.flatDist(hrp.Position, targetPos) <= (arrivalDist or 6.0)
            and math.abs(hrp.Position.Y - targetPos.Y) <= 24 then
            return true
        end

        return Move.MoveTo(targetPos, arrivalDist or 6.0, 3.2, abortCheckFn)
    end

    local function getFakeGroundPart(zone)
        local things = workspace:FindFirstChild("__THINGS")
        local fake = things and things:FindFirstChild("__FAKE_INSTANCE_GROUND")
        local xrFake = fake and fake:FindFirstChild("ChristmasRng")
        if not xrFake then return nil end
        local p = xrFake:FindFirstChild(tostring(zone))
        return (p and p:IsA("BasePart")) and p or nil
    end

    local function computeChestStandPos(chestPos, chestZone, reach)
        if not chestPos then return nil end
        local desiredDist = math.max(3.5, math.min((reach or 16) - 4.0, 12.0))
        local _, hrp = Utils.getCharacterParts()
        local ref = hrp and hrp.Position or (chestPos + Vector3.new(desiredDist, 0, 0))
        local flat = Vector3.new(ref.X - chestPos.X, 0, ref.Z - chestPos.Z)
        local dir = (flat.Magnitude > 0.25) and flat.Unit or Vector3.new(1, 0, 0)
        local stand = chestPos + dir * math.min(flat.Magnitude, desiredDist)

        -- Clamp horizontally inside __FAKE_INSTANCE_GROUND[zone] so PetAI ringEligible is guaranteed true
        local fakePart = getFakeGroundPart(chestZone)
        if fakePart then
            local rel = fakePart.CFrame:PointToObjectSpace(stand)
            local halfX = math.max(1, fakePart.Size.X * 0.5 - 2.0)
            local halfZ = math.max(1, fakePart.Size.Z * 0.5 - 2.0)
            local clampedRel = Vector3.new(
                math.clamp(rel.X, -halfX, halfX),
                0,
                math.clamp(rel.Z, -halfZ, halfZ)
            )
            local worldInside = fakePart.CFrame:PointToWorldSpace(clampedRel)
            stand = Vector3.new(worldInside.X, chestPos.Y, worldInside.Z)
        end
        return stand
    end

    --------------------------------------------------------------------
    -- Merchant & Queue Listeners + GC Sync
    --------------------------------------------------------------------
    local function syncDiceMerchantFromGC()
        if XR._liveDiceMerchant and type(XR._liveDiceMerchant.Offers) == "table" then
            return XR._liveDiceMerchant
        end
        if type(getgc) ~= "function" or type(islclosure) ~= "function" or type(debug) ~= "table" or type(debug.getupvalues) ~= "function" then
            return nil
        end
        for _, fn in ipairs(getgc()) do
            if type(fn) == "function" and islclosure(fn) then
                local okS, src = pcall(debug.info, fn, "s")
                if okS and type(src) == "string" and string.find(src, "Merchants", 1, true) then
                    local okU, ups = pcall(debug.getupvalues, fn)
                    if okU and type(ups) == "table" then
                        for _, v in pairs(ups) do
                            if type(v) == "table" and getmetatable(v) == nil then
                                local dm = rawget(v, "ChristmasRngDiceMerchant")
                                if type(dm) == "table" and type(dm.Offers) == "table" then
                                    XR._liveDiceMerchant = dm
                                    return dm
                                end
                            end
                        end
                    end
                end
            end
        end
        return nil
    end

    function XR.BindListeners()
        local M = Net.Mod
        if M.Network and M.Network.Fired then
            local okSig, sig = pcall(M.Network.Fired, "Merchant_Updated")
            if okSig and sig and sig.Connect then
                Lifecycle.TrackConnection(sig:Connect(function(payload)
                    if type(payload) == "table" and type(payload.ChristmasRngDiceMerchant) == "table" then
                        XR._liveDiceMerchant = payload.ChristmasRngDiceMerchant
                    end
                end))
            end
        end
        if M.ChristmasRngTreeCmds and M.ChristmasRngTreeCmds.Changed and M.ChristmasRngTreeCmds.Changed.Connect then
            Lifecycle.TrackConnection(M.ChristmasRngTreeCmds.Changed:Connect(function()
                XR._sortedStationsDirty = true
            end))
        end
        task.spawn(function()
            task.wait(0.8)
            local res = Net.NetworkInvoke("Merchant_GetOffers")
            if type(res) == "table" and type(res.ChristmasRngDiceMerchant) == "table" then
                XR._liveDiceMerchant = res.ChristmasRngDiceMerchant
            else
                syncDiceMerchantFromGC()
            end
        end)
    end

    --------------------------------------------------------------------
    -- 1. Auto Roll Christmas Dice (Respects ComputeCooldown + HideRolls)
    --------------------------------------------------------------------
    function XR.TryRollChristmasDice()
        if not States.ChristmasRng.AutoRollDice or not Net.IsInChristmasRng() then
            return false
        end
        local M = Net.Mod
        local RngEggCmds = M.RngEggCmds
        local RngEggs = M.Directory and M.Directory.RngEggs
        local Types = M.ChristmasRng_Types
        if not RngEggCmds or not RngEggs or not Types then return false end

        local eggId = Types.EGG or "ChristmasRng"
        local eggDir = RngEggs[eggId]
        if not eggDir then return false end

        -- Respect native UI lock if player opens Upgrade Tree
        if RngEggCmds.UpgradesOpen and RngEggCmds.UpgradesOpen() then
            return false
        end
        if RngEggCmds.IsRevealing and RngEggCmds.IsRevealing() then
            return false
        end

        -- Sync native HideRolls when unlocked & requested
        if States.ChristmasRng.UseNativeHideRolls and RngEggCmds.GetPower then
            local okHP, hidePow = pcall(RngEggCmds.GetPower, eggDir, "HideRolls")
            if okHP and type(hidePow) == "number" and hidePow > 0 then
                if RngEggCmds.IsRollingHidden and not RngEggCmds.IsRollingHidden() then
                    pcall(RngEggCmds.SetHiddenRolls, true)
                    Net.NetworkFire("Rng_HiddenRoll_Enable_V3")
                end
            end
        end

        local okCD, cd = pcall(RngEggCmds.ComputeCooldown, eggDir)
        local rollInterval = ((okCD and type(cd) == "number") and cd or 4.0) + 0.08
        local now = os.clock()
        if now - (Cooldowns.LastRollAt or 0) < rollInterval then
            return false
        end

        Cooldowns.LastRollAt = now
        local okR, success, msg, summary = pcall(RngEggCmds.Roll, eggId)
        if okR and success then
            ctx.Runtime.Telemetry.RollsPerformed = (ctx.Runtime.Telemetry.RollsPerformed or 0) + 1
            if M.OddsPanel and M.OddsPanel.Refresh then
                pcall(M.OddsPanel.Refresh)
            end
            return true
        elseif okR and type(msg) == "string" and (msg:find("fast", 1, true) or msg:find("already", 1, true)) then
            Cooldowns.LastRollAt = now + 0.25
        end
        return false
    end

    --------------------------------------------------------------------
    -- 2. Auto Craft Lucky Dice (Range <= 20 + 30/min limit + coin safety)
    --------------------------------------------------------------------
    function XR.TryCraftLuckyDice()
        if not States.ChristmasRng.AutoCraftLuckyDice or not Net.IsInChristmasRng() then
            return false
        end
        if Net.GetFFlag("ChristmasRng_DiceCraftEnabled", true) ~= true then
            return false
        end

        local now = os.clock()
        local minInterval = math.max(CONFIG.DiceCraftCooldown or 2.3, 60 / math.max(1, Net.GetNumberFFlag("ChristmasRng_DiceCraftPerMinute", 30)) + 0.25)
        if now - (Cooldowns.LastDiceCraftAt or 0) < minInterval then
            return false
        end

        local M = Net.Mod
        local LDCmds = M.LuckyDiceCmds
        local LD = M.LuckyDice_Types
        if not LDCmds or not LD or not LD.Recipes then return false end

        local selectedSet = Utils.arrayToSet(States.ChristmasRng.SelectedCraftDice or {})
        local coins = Net.GetChristmasRngCoins()
        local nextZone, nextPrice = getNextLockedZone()
        local savingForArea = States.ChristmasRng.ReserveCoinsForAreas and States.ChristmasRng.AutoBuyNextArea and nextZone and nextPrice

        -- Priority: Mega2 -> Mega1 -> LD2 (higher tiers consume lower ones cleanly)
        local craftOrder = { DICE_IDS.Mega2, DICE_IDS.Mega1, DICE_IDS.LD2 }
        for _, diceId in ipairs(craftOrder) do
            if selectedSet[diceId] then
                local maxByItems = 0
                local okMax, mVal = pcall(LDCmds.ComputeMaxCraftable, diceId)
                if okMax and type(mVal) == "number" then
                    maxByItems = math.floor(mVal)
                end

                if maxByItems >= 1 then
                    local recipe = LD.Recipes[diceId]
                    local coinPerUnit = 0
                    if type(recipe) == "table" then
                        for _, ing in ipairs(recipe) do
                            if ing.IsA and ing:IsA("Currency") then
                                coinPerUnit = ing:GetAmount() or 0
                            end
                        end
                    end

                    -- Don't starve Zone 2..5 gate unlock or Phase-1 AutoRoll/HideRolls bootstrap
                    local TreeCmds = M.ChristmasRngTreeCmds
                    local coreReady = TreeCmds and TreeCmds.IsUnlocked and TreeCmds.IsUnlocked(5) and TreeCmds.IsUnlocked(8)
                    local coinBudget = coins
                    if savingForArea then
                        if (not coreReady) and coinPerUnit >= 50 then
                            coinBudget = math.max(0, coins - 220)
                        elseif coinPerUnit > 1000 then
                            coinBudget = coins - nextPrice
                        end
                    end

                    local maxByCoins = (coinPerUnit > 0) and math.floor(math.max(0, coinBudget) / coinPerUnit) or LD.MAX_AMOUNT
                    local craftAmt = math.min(maxByItems, maxByCoins, LD.MAX_AMOUNT or 1000, 100)

                    if craftAmt >= 1 then
                        local World = getWorldMod()
                        local tablePos = World and World.MACHINE and getMachinePos(World.MACHINE.DiceTable)
                        if tablePos then
                            local maxRange = math.max(8, Net.GetNumberFFlag("ChristmasRng_DiceCraftRange", 20) - 4)
                            if not moveToChristmasZone(1, tablePos, maxRange, function() return not States.ChristmasRng.AutoCraftLuckyDice end) then
                                return false
                            end
                        end

                        Cooldowns.LastDiceCraftAt = os.clock()
                        local okC, resOk = pcall(LDCmds.Craft, diceId, craftAmt)
                        if okC and resOk == true then
                            ctx.Runtime.Status.Event = string.format("Crafted %dx %s", craftAmt, diceId)
                            return true
                        end
                    end
                end
            end
        end
        return false
    end

    --------------------------------------------------------------------
    -- 3. Auto Use Lucky Dice (Duration & Mega Stack & Craft Reserve Aware)
    --------------------------------------------------------------------
    function XR.TryUseLuckyDice()
        if not States.ChristmasRng.AutoUseLuckyDice or not Net.IsInChristmasRng() then
            return false
        end
        local now = os.clock()
        if now - (Cooldowns.LastDiceUseAt or 0) < (CONFIG.DiceUseCooldown or 1.4) then
            return false
        end

        local M = Net.Mod
        local LDCmds = M.LuckyDiceCmds
        local BuffCmds = M.BoostCmds
        local Directory = M.Directory
        if not LDCmds then return false end

        local selectedUse = Utils.arrayToSet(States.ChristmasRng.SelectedUseDice or {})
        local selectedCraft = States.ChristmasRng.AutoCraftLuckyDice and Utils.arrayToSet(States.ChristmasRng.SelectedCraftDice or {}) or {}

        local function isStandardBuffActive(diceId)
            local okDir, hasBuff = pcall(function()
                return Directory and Directory.Buffs and rawget(Directory.Buffs, diceId) ~= nil
            end)
            if okDir and hasBuff and M.BuffCmds and M.BuffCmds.IsActive then
                return M.BuffCmds.IsActive(diceId)
            end
            if LDCmds.BuffActive then
                local okA, res = pcall(LDCmds.BuffActive, diceId)
                return okA and res == true
            end
            return false
        end

        local function getStandardTimer(orderIdx, diceId)
            if LDCmds.GetTimerForStandardIndex then
                local okT, tVal = pcall(LDCmds.GetTimerForStandardIndex, orderIdx)
                if okT and type(tVal) == "number" then
                    return math.max(0, tVal)
                end
            end
            if isStandardBuffActive(diceId) then
                local rem = LDCmds.ComputeStandardRemaining and LDCmds.ComputeStandardRemaining() or 60
                return math.max(1, tonumber(rem) or 60)
            end
            return 0
        end

        -- Standard dice: LD2 pauses LD1 in PS99 and gives +150 vs +100, so prefer LD2 (1x = 5m per refresh).
        -- Only refresh when the tier's own timer is < 8s so timers never stack for hours.
        local timer1 = getStandardTimer(1, DICE_IDS.LD1)
        local timer2 = getStandardTimer(2, DICE_IDS.LD2)

        if selectedUse[DICE_IDS.LD2] and timer2 < 8 then
            local amt2 = Net.GetMiscCount(DICE_IDS.LD2)
            if amt2 >= 1 then
                Cooldowns.LastDiceUseAt = os.clock()
                local okServer = Net.NetworkInvoke("LuckyDice_Consume_V3", DICE_IDS.LD2, 1)
                if okServer == true then
                    ctx.Runtime.Status.Event = string.format("Used 1x %s", DICE_IDS.LD2)
                    return true
                end
            end
        end

        if selectedUse[DICE_IDS.LD1] and timer2 <= 3 and timer1 < 8 then
            local amt1 = Net.GetMiscCount(DICE_IDS.LD1)
            local canSpend1 = amt1
            if selectedCraft[DICE_IDS.LD2] and amt1 > 0 then
                canSpend1 = (amt1 > 5) and (amt1 - 5) or 0
            end
            if canSpend1 >= 1 then
                Cooldowns.LastDiceUseAt = os.clock()
                local okServer = Net.NetworkInvoke("LuckyDice_Consume_V3", DICE_IDS.LD1, 1)
                if okServer == true then
                    ctx.Runtime.Status.Event = string.format("Used 1x %s", DICE_IDS.LD1)
                    return true
                end
            end
        end

        -- Mega dice: use Mega2 then Mega1 (respecting existing Mega stack)
        local megaAmtActive = (LDCmds.ComputeMegaAmount and LDCmds.ComputeMegaAmount()) or 0
        if (not States.ChristmasRng.UseMegaDiceOnlyWhenEmpty) or megaAmtActive <= 0 then
            local megaOrder = {
                { id = DICE_IDS.Mega2, reserveIf = nil, recipeMin = 0 },
                { id = DICE_IDS.Mega1, reserveIf = DICE_IDS.Mega2, recipeMin = 3 },
            }
            for _, entry in ipairs(megaOrder) do
                if selectedUse[entry.id] then
                    local amt = Net.GetMiscCount(entry.id)
                    local canSpend = amt
                    if entry.reserveIf and selectedCraft[entry.reserveIf] then
                        canSpend = (amt >= entry.recipeMin) and (amt % entry.recipeMin) or amt
                    end
                    if canSpend >= 1 and megaAmtActive <= 2 then
                        Cooldowns.LastDiceUseAt = os.clock()
                        local okServer = Net.NetworkInvoke("LuckyDice_ConsumeMega_V3", entry.id, 1)
                        if okServer == true then
                            ctx.Runtime.Status.Event = string.format("Used 1x %s", entry.id)
                            return true
                        end
                    end
                end
            end
        end
        return false
    end

    --------------------------------------------------------------------
    -- 4. Auto Buy Dice (Tree AutoDiceBuy Toggle + Pre-Unlock Direct Merchant)
    --------------------------------------------------------------------
    function XR.TryBuyDice()
        if not States.ChristmasRng.AutoBuyDice or not Net.IsInChristmasRng() then
            return false
        end
        if Net.GetFFlag("ChristmasRng_DiceMerchantEnabled", true) ~= true then
            return false
        end

        local now = os.clock()
        if now - (Cooldowns.LastDiceBuyAt or 0) < (CONFIG.DiceBuyCooldown or 1.5) then
            return false
        end

        local M = Net.Mod
        -- Step A: Once Tree Node "AutoDiceBuy" (607) is unlocked, ensure native auto-buy is enabled!
        local TreeUtil = M.Util_ChristmasRngTree
        local DiceMerchantCmds = M.XR_DiceMerchant
        if TreeUtil and TreeUtil.Power then
            local okP, pow = pcall(TreeUtil.Power, LocalPlayer, "AutoDiceBuy")
            if okP and type(pow) == "number" and pow > 0 and DiceMerchantCmds then
                if DiceMerchantCmds.AutoDiceBuyOn and not DiceMerchantCmds.AutoDiceBuyOn() then
                    Cooldowns.LastDiceBuyAt = now
                    local okSet = pcall(DiceMerchantCmds.SetAutoDiceBuy, true)
                    if okSet then
                        ctx.Runtime.Status.Event = "Auto Dice Buy toggled ON!"
                        return true
                    end
                end
            end
        end

        -- Step B: Before AutoDiceBuy is unlocked (or to scoop remaining stock safely)
        local dmState = XR._liveDiceMerchant or syncDiceMerchantFromGC()
        if not dmState or type(dmState.Offers) ~= "table" or not dmState.Seed then
            return false
        end

        local nextZone, nextPrice = getNextLockedZone()
        local coins = Net.GetChristmasRngCoins()
        local skipMegaIfSaving = States.ChristmasRng.SkipMegaMerchantIfSavingArea and nextZone and nextPrice
        local TreeCmds = M.ChristmasRngTreeCmds
        local autoRollReady = TreeCmds and TreeCmds.IsUnlocked and TreeCmds.IsUnlocked(5)

        for slotStr, offer in pairs(dmState.Offers) do
            if type(offer) == "table" and (tonumber(offer.Stock) or 0) > 0 then
                local priceData = offer.PriceData and offer.PriceData.data
                local cost = tonumber(priceData and priceData._am) or math.huge
                local itemId = offer.ItemData and offer.ItemData.data and offer.ItemData.data.id or "Dice"
                local tooExpensiveForGate = skipMegaIfSaving and cost >= 50000 and (coins - cost) < nextPrice
                local waitForAutoRoll = States.ChristmasRng.ReserveCoinsForAreas and (not autoRollReady) and (coins - cost) < 110
                if cost <= coins and not tooExpensiveForGate and not waitForAutoRoll then
                    local slotNum = tonumber(slotStr)
                    if slotNum then
                        local World = getWorldMod()
                        local merchPos = World and World.MACHINE and getMachinePos(World.MACHINE.DiceMerchant)
                        if merchPos then
                            if not moveToChristmasZone(1, merchPos, 14.0, function() return not States.ChristmasRng.AutoBuyDice end) then
                                return false
                            end
                        end
                        Cooldowns.LastDiceBuyAt = os.clock()
                        local resOk = Net.NetworkInvoke("Merchant_RequestPurchase", "ChristmasRngDiceMerchant", slotNum, false, dmState.Seed)
                        if resOk == true then
                            offer.Stock = math.max(0, (tonumber(offer.Stock) or 1) - 1)
                            ctx.Runtime.Status.Event = "Bought Dice: " .. tostring(itemId)
                            return true
                        end
                    end
                end
            end
        end
        return false
    end

    --------------------------------------------------------------------
    -- 5. Auto Buy Next Christmas Area (Zones 2..5: 45K -> 200K -> 500K -> 1.1M)
    --------------------------------------------------------------------
    function XR.TryBuyNextArea()
        if not States.ChristmasRng.AutoBuyNextArea or not Net.IsInChristmasRng() then
            return false
        end
        local now = os.clock()
        if now - (Cooldowns.LastAreaBuyAt or 0) < (CONFIG.AreaBuyCooldown or 1.5) then
            return false
        end

        local nextZone, price = getNextLockedZone()
        if not nextZone or not price then return false end

        local coins = Net.GetChristmasRngCoins()
        if coins < price then return false end

        local model = Net.GetChristmasRngModel()
        local World = getWorldMod()
        local gate = model and World and World.Gate and World.Gate(model, nextZone)
        local portal = model and World and World.Portal and World.Portal(model, nextZone)
        local gatePos = Utils.getInstancePos(gate) or Utils.getInstancePos(portal)
        if gatePos then
            if not moveToChristmasZone(1, gatePos, 18.0, function() return not States.ChristmasRng.AutoBuyNextArea end) then
                return false
            end
        end

        Cooldowns.LastAreaBuyAt = os.clock()
        local instanceId = (Net.Mod.ChristmasRng_Types and Net.Mod.ChristmasRng_Types.INSTANCE) or "ChristmasRng"
        local resOk = Net.NetworkInvoke("InstanceZones_RequestPurchase", instanceId, nextZone, price)
        if resOk == true then
            ctx.Runtime.Telemetry.AreasBought = (ctx.Runtime.Telemetry.AreasBought or 0) + 1
            ctx.Runtime.Status.Event = string.format("Bought Christmas Zone %d!", nextZone)
            return true
        end
        return false
    end

    --------------------------------------------------------------------
    -- 6. Auto Buy Upgrade Tree (Optimal ROI Order + Anti-Waste Gate Guard)
    --------------------------------------------------------------------
    function XR.TryBuyUpgradeTree()
        if not States.ChristmasRng.AutoBuyUpgradeTree or not Net.IsInChristmasRng() then
            return false
        end
        local now = os.clock()
        if now - (Cooldowns.LastUpgradeAt or 0) < (CONFIG.UpgradeCooldown or 0.55) then
            return false
        end

        local M = Net.Mod
        local TreeCmds = M.ChristmasRngTreeCmds
        local TreeUtil = M.Util_ChristmasRngTree
        if not TreeCmds or not TreeCmds.IsLoaded or not TreeCmds.IsLoaded() or not TreeUtil then
            return false
        end

        local coins = Net.GetChristmasRngCoins()
        local nextZone, nextZonePrice = getNextLockedZone()
        local reserveForArea = States.ChristmasRng.ReserveCoinsForAreas and States.ChristmasRng.AutoBuyNextArea and nextZone and nextZonePrice

        -- Helper: resolves the first unowned prerequisite ancestor for targetId, or targetId if immediately unlockable
        local function firstBuyableInChain(nodeId)
            local chain = {}
            local cur = TreeUtil.Node(nodeId)
            local guard = 0
            while cur and not cur.Root and guard < 20 do
                guard = guard + 1
                if not TreeCmds.IsUnlocked(cur.NodeId) then
                    table.insert(chain, 1, cur.NodeId)
                else
                    break
                end
                cur = cur.Parent
            end
            for _, cid in ipairs(chain) do
                if TreeCmds.IsUnlockable(cid) then
                    return cid
                end
            end
            return nil
        end

        -- Check whether buying `price` would delay an imminent Area Gate unlock disproportionately
        local function passesCoinDiscipline(nodeId, price)
            if not reserveForArea then return true end
            if coins - price >= nextZonePrice then return true end
            -- Always allow core ultra-cheap speed / autoroll / hide-roll / initial luck bootstrap
            if price <= 1500 and (nodeId <= 10 or nodeId == 100 or nodeId == 101 or nodeId == 102 or nodeId == 600 or nodeId == 601 or nodeId == 607 or nodeId == 900 or nodeId == 920 or nodeId == 921 or nodeId == 200 or nodeId == 201 or nodeId == 700 or nodeId == 703) then
                return true
            end
            -- Do not spend on mid-upgrades if > 55% saved toward next Zone gate and upgrade costs > 15% of next Zone gate
            if coins >= nextZonePrice * 0.55 and price > math.max(1500, nextZonePrice * 0.08) then
                return false
            end
            return price <= nextZonePrice * 0.14
        end

        local pickedId = nil
        local strategy = States.ChristmasRng.UpgradeStrategy or "Akıllı Progression Sırası (Önerilen)"

        if strategy == "En Ucuzundan Hepsini Al" then
            local bestPrice = math.huge
            for id, node in pairs(TreeUtil.All()) do
                if not node.Root and not TreeCmds.IsUnlocked(id) and TreeCmds.IsUnlockable(id) then
                    local p = TreeCmds.Price(id)
                    if p <= coins and p < bestPrice and passesCoinDiscipline(id, p) then
                        bestPrice = p
                        pickedId = id
                    end
                end
            end
        else
            for _, targetId in ipairs(PROGRESSIVE_UPGRADE_ORDER) do
                if not TreeCmds.IsUnlocked(targetId) then
                    local buyId = firstBuyableInChain(targetId)
                    if buyId then
                        local p = TreeCmds.Price(buyId)
                        if p <= coins and passesCoinDiscipline(buyId, p) then
                            pickedId = buyId
                            break
                        end
                    end
                end
            end
        end

        if not pickedId then return false end

        local node = TreeUtil.Node(pickedId)
        Cooldowns.LastUpgradeAt = now
        local okU, success = pcall(TreeCmds.Unlock, pickedId)
        if okU and success == true then
            ctx.Runtime.Telemetry.UpgradesBought = (ctx.Runtime.Telemetry.UpgradesBought or 0) + 1
            ctx.Runtime.Status.Event = string.format("Upgraded: %s", tostring(node and node.DisplayName or pickedId))
            return true
        end
        return false
    end

    --------------------------------------------------------------------
    -- 7. Auto Buy Season Pass Rewards ("Winter 2026")
    --------------------------------------------------------------------
    function XR.TryBuySeasonPassRewards()
        if not States.ChristmasRng.AutoBuySeasonPassRewards or not Net.IsInChristmasRng() then
            return false
        end
        local now = os.clock()
        if now - (Cooldowns.LastPassBuyAt or 0) < (CONFIG.PassBuyCooldown or 1.1) then
            return false
        end

        local M = Net.Mod
        local EPUtil = M.Util_EventPass
        if not EPUtil or not EPUtil.Current or not EPUtil.BuyingEnabled or not EPUtil.BuyingEnabled() then
            return false
        end

        local passId = EPUtil.Current()
        if not passId then return false end
        local dir = EPUtil.Get and EPUtil.Get(passId)
        if not dir then return false end

        if not XR._passCache or (now - XR._passCacheAt) >= 4.0 then
            local state = Net.NetworkInvoke("EventPass_Get", passId)
            if type(state) == "table" then
                XR._passCache = state
                XR._passCacheAt = now
            end
        end

        local state = XR._passCache
        if not state or not state.Buying then return false end

        local weekSet = EPUtil.WeekSet and EPUtil.WeekSet(dir, state.Week)
        if not weekSet or type(weekSet.Tiers) ~= "table" then return false end

        local stars = tonumber(state.Stars) or 0
        local spent = tonumber(state.Spent) or 0
        local owned = state.Owned or {}
        local tierUnlock = (type(state.TierUnlock) == "table" and state.TierUnlock)
            or (EPUtil.TierUnlock and EPUtil.TierUnlock(dir, weekSet))
            or weekSet.TierUnlock
            or dir.TierUnlock
            or {}

        local bestCard = nil
        local bestScore = -1
        for tierIdx, cards in ipairs(weekSet.Tiers) do
            local reqSpent = tonumber(tierUnlock[tierIdx])
            local tierOpen = (reqSpent ~= nil) and (spent >= reqSpent)
            if reqSpent == nil and EPUtil.TierOpen then
                tierOpen = EPUtil.TierOpen(dir, weekSet, tierIdx, spent)
            end
            if tierOpen and type(cards) == "table" then
                for _, card in ipairs(cards) do
                    local key = card.Key
                    local cost = tonumber(card.Cost) or math.huge
                    if key and not owned[key] and cost <= stars
                        and not (EPUtil.ComingSoon and EPUtil.ComingSoon(card))
                        and not (EPUtil.SoldOut and EPUtil.SoldOut(card)) then
                        -- Higher tier rewards prioritized; within same tier, cheaper cost unlocks higher tiers faster!
                        local score = tierIdx * 100000 - cost
                        if score > bestScore then
                            bestScore = score
                            bestCard = card
                        end
                    end
                end
            end
        end

        if not bestCard then return false end

        Cooldowns.LastPassBuyAt = now
        local resOk = Net.NetworkInvoke("EventPass_Buy", passId, bestCard.Key, state.RewardWorld)
        if resOk == true then
            owned[bestCard.Key] = true
            state.Stars = math.max(0, stars - (bestCard.Cost or 0))
            state.Spent = spent + (bestCard.Cost or 0)
            XR._passCacheAt = 0 -- force refresh soon
            ctx.Runtime.Status.Event = "Season Pass Reward Bought: " .. tostring(bestCard.Key)
            return true
        end
        return false
    end

    --------------------------------------------------------------------
    -- 8. Auto Find Elf (Daily Spot 1..14 within ElfRange)
    --------------------------------------------------------------------
    function XR.TryFindElf()
        if not States.ChristmasRng.AutoFindElf or not Net.IsInChristmasRng() then
            return false
        end
        if Net.GetFFlag("ChristmasRng_ElfEnabled", true) ~= true then
            return false
        end
        local now = os.clock()
        if now - (Cooldowns.LastElfCheckAt or 0) < (CONFIG.ElfCheckCooldown or 5.0) then
            return false
        end

        local M = Net.Mod
        local ElfCmds = M.XR_Elf
        local Types = M.ChristmasRng_Types
        local World = getWorldMod()
        if ElfCmds and ElfCmds.FoundToday and ElfCmds.FoundToday() then
            return false
        end

        local inst = Net.GetChristmasRngInstance()
        local model = Net.GetChristmasRngModel()
        if not inst or not model or not Types or not Types.ATTR or not World then
            return false
        end

        local spotAttr = inst:GetAttribute(Types.ATTR.ElfSpot or "ChristmasRngElfSpot")
        if type(spotAttr) ~= "number" or spotAttr < 1 then
            return false
        end
        local elfZone = inst:GetAttribute(Types.ATTR.ElfZone or "ChristmasRngElfZone")
        local targetZone = (type(elfZone) == "number" and elfZone >= 1) and elfZone or 1
        if targetZone >= 2 and not isZoneUnlocked(targetZone) then
            return false
        end

        local spotInst = World.ElfSpot and World.ElfSpot(model, spotAttr)
        local spotPos = Utils.getInstancePos(spotInst)
        if not spotPos then return false end

        Cooldowns.LastElfCheckAt = now
        if not moveToChristmasZone(targetZone, spotPos, 9.0, function() return not States.ChristmasRng.AutoFindElf end) then
            return false
        end

        local resOk = Net.InvokeChristmasRngCustom("ChristmasRng_ElfFind")
        if resOk == true then
            ctx.Runtime.Status.Event = string.format("Found Daily Elf (Spot #%d)!", spotAttr)
            return true
        end
        return false
    end

    --------------------------------------------------------------------
    -- 9 & 10. Auto Break Mega Chest & Auto Break Luck Chests
    --------------------------------------------------------------------
    local function attackActiveChest(chestData, isMega)
        local M = Net.Mod
        local PlayerPet = M.PlayerPet
        local Types = M.ChristmasRng_Types
        local ca = type(chestData.clientAttributes) == "table" and chestData.clientAttributes or {}
        local chestZone = tonumber(ca.ChristmasRngZone) or (isMega and 1 or nil)
        if not chestZone then
            local ZUtil = M.Util_ChristmasRngZones
            chestZone = (ZUtil and ZUtil.ZoneAt and ZUtil.ZoneAt(LocalPlayer, chestData.position)) or 1
        end
        if chestZone >= 2 and not isZoneUnlocked(chestZone) then
            return false
        end

        local reach = tonumber(ca.ChristmasRngReach) or 16
        local chestPos = chestData.position or Utils.getInstancePos(chestData.model)
        if not chestPos then return false end

        local standPos = computeChestStandPos(chestPos, chestZone, reach) or chestPos
        local abortFn = function()
            if isMega and not States.ChristmasRng.AutoBreakMegaChest then return true end
            if (not isMega) and not States.ChristmasRng.AutoBreakLuckChests then return true end
            if not Net.IsInChristmasRng() then return true end
            local bf = M.BreakableFrontend
            if bf and bf.Get and not bf.Get(chestData.uid) then return true end
            return false
        end

        -- Must stand cleanly inside ring & reach BEFORE tapping or joining pets
        local _, hrp = Utils.getCharacterParts()
        if Net.GetChristmasRngZone() ~= chestZone or not hrp or Utils.flatDist(hrp.Position, chestPos) > (reach - 1.5) then
            if not moveToChristmasZone(chestZone, standPos, math.max(4.5, reach - 3.0), abortFn) then
                return false
            end
            if M.BreakableFrontend and M.BreakableFrontend.Get then
                local fresh = M.BreakableFrontend.Get(chestData.uid)
                if fresh then
                    chestData = fresh
                end
            end
        end

        -- Assign equipped pets onto chest safely via Breakables_JoinPetBulk (if not already targeting it)
        local now = os.clock()
        if PlayerPet and PlayerPet.GetByPlayer and ((XR._lastJoinedChestUid ~= chestData.uid) or (now - (Cooldowns.LastChestJoinAt or 0) >= 0.9)) then
            local bulk = {}
            local joinedAny = false
            for _, pet in pairs(PlayerPet.GetByPlayer(LocalPlayer) or {}) do
                pcall(function()
                    local curTarget = pet.GetTarget and pet:GetTarget()
                    if (not chestData.model) or (curTarget ~= chestData.model) then
                        if pet.SetAnchored then pet:SetAnchored(false) end
                        if pet.SetTarget and chestData.model then pet:SetTarget(chestData.model) end
                        if pet.euid then
                            bulk[pet.euid] = chestData.uid
                            joinedAny = true
                        end
                    end
                end)
            end
            if joinedAny and next(bulk) then
                Net.NetworkFire("Breakables_JoinPetBulk", bulk)
            end
            XR._lastJoinedChestUid = chestData.uid
            Cooldowns.LastChestJoinAt = now
        end

        -- Player tap at <= legit CPS (8..16 CPS from Swift Taps enchant)
        local cps = 8
        if M.EnchantCmds and M.EnchantCmds.GetPower then
            local okS, swift = pcall(M.EnchantCmds.GetPower, "Swift Taps")
            if okS and type(swift) == "number" and swift > 0 then
                cps = math.min(8 * (1 + swift / 100), 16)
            end
        end
        local tapInterval = 1 / cps
        if now - (Cooldowns.LastChestTapAt or 0) >= tapInterval then
            Cooldowns.LastChestTapAt = now
            if not Net.SignalFire("AutoClicker_Nearby", chestData.uid) then
                Net.NetworkUnreliableFire("Breakables_PlayerDealDamage", chestData.uid)
            end
        end

        ctx.Runtime.Status.Event = isMega
            and "Breaking Mega RNG Chest!"
            or string.format("Breaking Zone %d Luck Chest!", chestZone)
        return true
    end

    function XR.FindActiveMegaChest()
        if not Net.IsInChristmasRng() then return nil end
        local BF = Net.Mod.BreakableFrontend
        local Types = Net.Mod.ChristmasRng_Types
        if not BF or not BF.AllByInstanceAndClass or not Types then return nil end
        local ok, map = pcall(BF.AllByInstanceAndClass, "Chest")
        if not ok or type(map) ~= "table" then return nil end
        local megaId = Types.MEGA_CHEST or "Mega Rng Chest"
        for _, brk in pairs(map) do
            if type(brk) == "table" and brk.id == megaId and (tonumber(brk.health) or 1) > 0 and (brk.position ~= nil or (brk.model and brk.model.Parent)) then
                return brk
            end
        end
        return nil
    end

    function XR.FindBestActiveLuckChest()
        if not Net.IsInChristmasRng() then return nil end
        local BF = Net.Mod.BreakableFrontend
        local Types = Net.Mod.ChristmasRng_Types
        if not BF or not BF.AllByInstanceAndClass or not Types or not Types.IsLuckChest then return nil end
        local ok, map = pcall(BF.AllByInstanceAndClass, "Chest")
        if not ok or type(map) ~= "table" then return nil end

        local bestBrk, bestZone = nil, -1
        for _, brk in pairs(map) do
            if type(brk) == "table" and Types.IsLuckChest(brk.id) and (tonumber(brk.health) or 1) > 0 and (brk.position ~= nil or (brk.model and brk.model.Parent)) then
                local ca = type(brk.clientAttributes) == "table" and brk.clientAttributes or {}
                local z = tonumber(ca.ChristmasRngZone)
                if not z and brk.position and Net.Mod.Util_ChristmasRngZones and Net.Mod.Util_ChristmasRngZones.ZoneAt then
                    z = Net.Mod.Util_ChristmasRngZones.ZoneAt(LocalPlayer, brk.position)
                end
                z = z or 2
                if isZoneUnlocked(z) and z > bestZone then
                    bestZone = z
                    bestBrk = brk
                end
            end
        end
        return bestBrk
    end

    function XR.TryBreakMegaChest()
        if not States.ChristmasRng.AutoBreakMegaChest or not Net.IsInChristmasRng() then
            return false
        end
        local mega = XR.FindActiveMegaChest()
        if not mega then return false end
        return attackActiveChest(mega, true)
    end

    function XR.TryBreakLuckChests()
        if not States.ChristmasRng.AutoBreakLuckChests or not Net.IsInChristmasRng() then
            return false
        end
        local luck = XR.FindBestActiveLuckChest()
        if not luck then return false end
        return attackActiveChest(luck, false)
    end

    --------------------------------------------------------------------
    -- Helper: Ranked Inventory Pets for Stations vs Selling
    --------------------------------------------------------------------
    local function computeStationFactorForDamage(stationDmg, zone, StationsUtil)
        local refMap = StationsUtil and StationsUtil.ZONE_REFERENCE_DAMAGE
        local zoneRef = (type(refMap) == "table" and tonumber(refMap[zone])) or 1000000
        local fMin = (StationsUtil and tonumber(StationsUtil.PET_FACTOR_MIN)) or 0.25
        local fMax = (StationsUtil and tonumber(StationsUtil.PET_FACTOR_MAX)) or 2
        return math.clamp(math.sqrt(math.max(0, tonumber(stationDmg) or 0) / math.max(1, zoneRef)), fMin, fMax)
    end

    local function getTeamEquipState()
        local M = Net.Mod
        local PetCmds = M.PetCmds
        local PetEquipCmds = M.PetEquipCmds
        local maxEq = (PetEquipCmds and PetEquipCmds.GetMaxEquipped and tonumber(PetEquipCmds.GetMaxEquipped())) or 15
        local instCap = maxEq
        if PetEquipCmds and PetEquipCmds.GetInstanceEquipCap then
            local okCap, cap = pcall(PetEquipCmds.GetInstanceEquipCap)
            if okCap and type(cap) == "number" and cap > 0 then
                instCap = cap
            end
        end
        local teamTarget = math.max(1, math.floor(math.min(maxEq, instCap)))

        local equippedByUid = {}
        local totalEquipped = 0
        if PetCmds and PetCmds.GetEquippedItems then
            local okEq, items = pcall(PetCmds.GetEquippedItems)
            if okEq and type(items) == "table" then
                for _, item in ipairs(items) do
                    local uid = item and ((item.GetUID and item:GetUID()) or item._uid)
                    if uid ~= nil then
                        local k = tostring(uid)
                        equippedByUid[k] = (equippedByUid[k] or 0) + 1
                        totalEquipped = totalEquipped + 1
                    end
                end
            end
        end

        return teamTarget, totalEquipped, equippedByUid
    end

    local function getStationInventorySnapshot(protectTeam)
        local M = Net.Mod
        local Inv = M.InventoryCmds
        local StationsUtil = M.Util_ChristmasRngStations
        local DmgMod = M.RngInstanceDamage
        if not Inv or not Inv.Container or not StationsUtil or not StationsUtil.CanStation then
            return nil
        end
        local container = Inv.Container()
        if not container then return nil end

        local bestRefDmg = (StationsUtil.BestDamage and StationsUtil.BestDamage(LocalPlayer)) or 0
        local dmgMult = math.max(1e-9, tonumber(Net.GetFFlag("ChristmasRng_DamageMult", 1)) or 1)
        local floorRank = 1
        if DmgMod and DmgMod.DamageAtRank and DmgMod.Ladder then
            local okL, lad = pcall(DmgMod.Ladder)
            if okL and type(lad) == "table" and #lad > 0 then
                local okR, rDmg = pcall(DmgMod.DamageAtRank, #lad)
                if okR and type(rDmg) == "number" then floorRank = rDmg end
            end
        end

        local teamTarget, totalEquipped, equippedByUid = getTeamEquipState()
        local allPets = {}
        local totalBagUnits = 0

        for uid, item in pairs(container:All() or {}) do
            if item.IsA and item:IsA("Pet") then
                local uidStr = tostring(uid)
                local amt = math.max(1, math.floor(tonumber(item.GetAmount and item:GetAmount() or 1) or 1))
                totalBagUnits = totalBagUnits + amt

                local okC, canSt = pcall(StationsUtil.CanStation, item)
                local eqCount = equippedByUid[uidStr] or 0
                local excl = (item.GetExclusiveLevel and item:GetExclusiveLevel()) or 0
                local isChase = (item.IsHuge and item:IsHuge() == true)
                    or (item.IsTitanic and item:IsTitanic() == true)
                    or (item.IsGargantuan and item:IsGargantuan() == true)
                    or (excl >= 4)

                local combatDmg = 1
                local dmgZero = 1
                if DmgMod and DmgMod.Compute then
                    local okD, d = pcall(DmgMod.Compute, item, bestRefDmg)
                    if okD and type(d) == "number" then combatDmg = d end
                    local okZ, dz = pcall(DmgMod.Compute, item, 0)
                    if okZ and type(dz) == "number" then dmgZero = dz end
                end

                local stationDmg = math.max(dmgZero, floorRank) / dmgMult
                if excl == 4 and bestRefDmg > 0 then
                    stationDmg = math.max(stationDmg, (bestRefDmg * (StationsUtil.HUGE_STATION_SHARE or 0.8)) / dmgMult)
                end

                table.insert(allPets, {
                    uid = uid,
                    uidStr = uidStr,
                    item = item,
                    amt = amt,
                    reserved = 0,
                    avail = amt,
                    eqCount = eqCount,
                    canSt = (okC and canSt == true),
                    combatDmg = combatDmg,
                    stationDmg = stationDmg,
                    excl = excl,
                    isChase = isChase == true,
                    locked = (item.IsLocked and item:IsLocked()) == true,
                })
            end
        end

        table.sort(allPets, function(a, b)
            if a.combatDmg ~= b.combatDmg then return a.combatDmg > b.combatDmg end
            if a.excl ~= b.excl then return a.excl > b.excl end
            return a.uidStr < b.uidStr
        end)

        -- Determine the N-th strongest combat pet damage in inventory (0 if bag has fewer than teamTarget units)
        local weakestTopTeamDmg = 0
        local running = 0
        for _, pet in ipairs(allPets) do
            running = running + pet.amt
            if running >= teamTarget then
                weakestTopTeamDmg = pet.combatDmg
                break
            end
        end

        if protectTeam then
            local totalReservedForTeam = 0
            -- 1. Never pull any unit currently equipped in Takımın
            for _, pet in ipairs(allPets) do
                if pet.eqCount > 0 then
                    pet.reserved = math.min(pet.amt, pet.eqCount)
                    totalReservedForTeam = totalReservedForTeam + pet.reserved
                end
            end

            -- 2. Reserve top combat pets for any missing team slots (e.g. while recovering < teamTarget)
            local missingSlots = math.max(0, teamTarget - totalReservedForTeam)
            if missingSlots > 0 then
                for _, pet in ipairs(allPets) do
                    local freeUnits = math.max(0, pet.amt - pet.reserved)
                    if freeUnits > 0 then
                        local take = math.min(missingSlots, freeUnits)
                        pet.reserved = pet.reserved + take
                        missingSlots = missingSlots - take
                        if missingSlots <= 0 then break end
                    end
                end
            end

            -- 3. Keep 1 copy of the #1 non-Chase BestDamage anchor pet in bag so BestDamage never drops
            for _, pet in ipairs(allPets) do
                if not pet.isChase and pet.combatDmg > 1 then
                    pet.reserved = math.min(pet.amt, math.max(pet.reserved, 1))
                    break
                end
            end
        end

        local stationPets = {}
        for _, pet in ipairs(allPets) do
            pet.avail = math.max(0, pet.amt - pet.reserved)
            if pet.canSt and pet.avail > 0 then
                table.insert(stationPets, pet)
            end
        end

        return {
            bestRefDmg = bestRefDmg,
            teamTarget = teamTarget,
            totalEquipped = totalEquipped,
            totalBagUnits = totalBagUnits,
            weakestTopTeamDmg = weakestTopTeamDmg,
            stationPets = stationPets,
        }
    end

    local function pickBestForZone(zone, stationPets, StationsUtil, excludeUidSet)
        local bestCand = nil
        local bestFactor = -1
        for _, cand in ipairs(stationPets) do
            if cand.avail > 0 and not (excludeUidSet and excludeUidSet[cand.uidStr]) then
                local f = computeStationFactorForDamage(cand.stationDmg, zone, StationsUtil)
                local better = false
                if f > bestFactor + 1e-6 then
                    better = true
                elseif math.abs(f - bestFactor) <= 1e-6 and bestCand then
                    -- Tied on factor (e.g. both hit 2.00x cap): keep Huges/stronger stat pets out of lower zones
                    if cand.isChase ~= bestCand.isChase then
                        better = (not cand.isChase)
                    elseif cand.stationDmg ~= bestCand.stationDmg then
                        better = cand.stationDmg < bestCand.stationDmg
                    elseif cand.locked ~= bestCand.locked then
                        better = (not cand.locked)
                    end
                end
                if better then
                    bestCand = cand
                    bestFactor = f
                end
            end
        end
        return bestCand, bestFactor
    end

    local function inspectStationedEntry(entry, bestRefDmg, M, DmgMod)
        local entryCombatDmg = 0
        local entryIsChase = false
        if entry and type(entry.Pet) == "table" then
            if M.ItemsTypes and M.ItemsTypes.From and DmgMod and DmgMod.Compute then
                local okObj, dmg, chase = pcall(function()
                    local petObj = M.ItemsTypes.From("Pet", table.clone(entry.Pet))
                    if petObj then
                        local d = tonumber(DmgMod.Compute(petObj, bestRefDmg)) or 0
                        local isC = (petObj.IsHuge and petObj:IsHuge() == true)
                            or (petObj.IsTitanic and petObj:IsTitanic() == true)
                            or (petObj.IsGargantuan and petObj:IsGargantuan() == true)
                            or ((petObj.GetExclusiveLevel and petObj:GetExclusiveLevel() or 0) >= 4)
                        return d, isC == true
                    end
                    return nil
                end)
                if okObj and dmg ~= nil then
                    return dmg, chase == true
                end
            end
            if type(entry.Pet.id) == "string" then
                local dirPet = M.Directory and M.Directory.Pets and M.Directory.Pets[entry.Pet.id]
                entryIsChase = (dirPet and (dirPet.huge == true or (dirPet.exclusiveLevel or 0) >= 4)) == true
                    or entry.Pet.id:sub(1, 5) == "Huge "
                    or entry.Pet.id:sub(1, 8) == "Titanic "
                if entryIsChase and bestRefDmg > 0 then
                    entryCombatDmg = bestRefDmg * 1.25
                end
            end
        end
        return entryCombatDmg, entryIsChase
    end

    local function moveAndInvokeStation(z, World, remoteName, arg2)
        local model = Net.GetChristmasRngModel()
        local st = model and World and World.StationName and model:FindFirstChild(World.StationName(z), true)
        local stPos = Utils.getInstancePos(st)
        if stPos then
            if not moveToChristmasZone(z, stPos, 18.0, function() return not States.ChristmasRng.AutoPlaceBestPetsInStations end) then
                return false
            end
        end
        Cooldowns.LastStationPutAt = os.clock()
        return Net.InvokeChristmasRngCustom(remoteName, z, arg2) == true
    end

    --------------------------------------------------------------------
    -- 11. Auto Place Best Pets In Stations
    --------------------------------------------------------------------
    function XR.TryPlaceBestPetsInStations()
        if not States.ChristmasRng.AutoPlaceBestPetsInStations or not Net.IsInChristmasRng() then
            return false
        end
        if Net.GetFFlag("ChristmasRng_StationsEnabled", true) ~= true then
            return false
        end
        local now = os.clock()
        if now - (Cooldowns.LastStationPutAt or 0) < (CONFIG.StationPutCooldown or 3.0) then
            return false
        end

        local M = Net.Mod
        local StationsUtil = M.Util_ChristmasRngStations
        local DmgMod = M.RngInstanceDamage
        local PetCmds = M.PetCmds
        local save = Net.GetSave()
        if not StationsUtil or not save or type(save.ChristmasRng) ~= "table" then
            return false
        end
        local stationsSave = type(save.ChristmasRng.Stations) == "table" and save.ChristmasRng.Stations or {}
        local protectTeam = (States.ChristmasRng.ProtectTeamPetsForStations ~= false)
        local snap = getStationInventorySnapshot(protectTeam)
        if not snap then return false end

        local World = getWorldMod()
        local bestRefDmg = snap.bestRefDmg

        -- Pass 1 (ProtectTeam): Pull stationed pets that are stronger than the weakest top-N bag pet
        -- (or any stationed pet if total bag units < teamTarget) starting from lowest zone (2..5).
        if protectTeam then
            local canRecoverEmptyTeam = (snap.totalEquipped < snap.teamTarget and snap.totalBagUnits < snap.teamTarget)
            for z = 2, 5 do
                if isZoneUnlocked(z) then
                    local rec = stationsSave[StationsUtil.Key(z)]
                    if rec and type(rec.Entries) == "table" then
                        local pullId = nil
                        local pullBestCombat = 0
                        for entryId, entry in pairs(rec.Entries) do
                            if type(entry) == "table" then
                                local eDmg = inspectStationedEntry(entry, bestRefDmg, M, DmgMod)
                                if (eDmg > snap.weakestTopTeamDmg + 0.5 or canRecoverEmptyTeam) and eDmg >= pullBestCombat then
                                    pullBestCombat = eDmg
                                    pullId = entryId
                                end
                            end
                        end
                        if pullId then
                            if moveAndInvokeStation(z, World, "ChristmasRng_StationPull", pullId) then
                                task.wait(0.2)
                                if PetCmds and PetCmds.EquipBest and ((PetCmds.IsAutoEquipEnabled and PetCmds.IsAutoEquipEnabled()) or snap.totalEquipped < snap.teamTarget) then
                                    pcall(PetCmds.EquipBest)
                                end
                                ctx.Runtime.Status.Event = string.format("Takım koruması: Zone %d istasyondan güçlü pet geri çekildi", z)
                                return true
                            end
                            return false
                        end
                    end
                end
            end
        end

        -- Pass 2: Fill empty unlocked Station slots from highest zone (5 -> 4 -> 3 -> 2)
        if #snap.stationPets > 0 then
            for z = 5, 2, -1 do
                if isZoneUnlocked(z) then
                    local rec = stationsSave[StationsUtil.Key(z)]
                    local maxSlots = StationsUtil.Slots(LocalPlayer, z)
                    local usedSlots = StationsUtil.Used(rec)
                    local freeSlots = math.max(0, maxSlots - usedSlots)
                    if freeSlots > 0 then
                        local uidsToPut = {}
                        local batchSeenUid = {}
                        while freeSlots > 0 do
                            local cand = pickBestForZone(z, snap.stationPets, StationsUtil, batchSeenUid)
                            if not cand then break end
                            table.insert(uidsToPut, cand.uid)
                            batchSeenUid[cand.uidStr] = true
                            cand.avail = cand.avail - 1
                            freeSlots = freeSlots - 1
                        end
                        if #uidsToPut > 0 then
                            if moveAndInvokeStation(z, World, "ChristmasRng_StationPut", uidsToPut) then
                                if protectTeam and snap.totalEquipped < snap.teamTarget and PetCmds and PetCmds.EquipBest and (not PetCmds.IsAutoEquipEnabled or PetCmds.IsAutoEquipEnabled()) then
                                    task.wait(0.15)
                                    pcall(PetCmds.EquipBest)
                                end
                                ctx.Runtime.Status.Event = string.format("Placed %d Pet(s) in Zone %d Station!", #uidsToPut, z)
                                return true
                            end
                            return false
                        end
                    end
                end
            end
        end

        -- Pass 3: Upgrade weaker stationed pets OR free wasted Chase/Huge pets in lower zones
        -- when an unreserved non-Chase bag pet hits at least the same PetFactor (e.g. 2.00x in Zone 2/3)
        if States.ChristmasRng.AutoSwapWeakerStationPets and #snap.stationPets > 0 then
            for z = 5, 2, -1 do
                if isZoneUnlocked(z) then
                    local rec = stationsSave[StationsUtil.Key(z)]
                    local cand, candFactor = pickBestForZone(z, snap.stationPets, StationsUtil, nil)
                    if cand and rec and type(rec.Entries) == "table" then
                        local weakestEntry = nil
                        local weakestFactor = math.huge
                        local chaseEntry = nil
                        local chaseFactor = math.huge

                        for entryId, entry in pairs(rec.Entries) do
                            if type(entry) == "table" then
                                local f = StationsUtil.PetFactor(entry.Pet, z, bestRefDmg)
                                if f < weakestFactor then
                                    weakestFactor = f
                                    weakestEntry = { id = entryId, factor = f }
                                end
                                local _, isC = inspectStationedEntry(entry, bestRefDmg, M, DmgMod)
                                if isC and f < chaseFactor then
                                    chaseFactor = f
                                    chaseEntry = { id = entryId, factor = f }
                                end
                            end
                        end

                        local targetPull = nil
                        local pullReason = nil
                        if weakestEntry and candFactor > weakestEntry.factor + 0.05 then
                            targetPull = weakestEntry.id
                            pullReason = string.format("Pulled weaker Zone %d Station pet for upgrade", z)
                        elseif protectTeam and chaseEntry and not cand.isChase and candFactor >= chaseEntry.factor - 0.01 then
                            targetPull = chaseEntry.id
                            pullReason = string.format("Pulled Zone %d Huge (non-Huge hits %.2fx)", z, candFactor)
                        end

                        if targetPull then
                            if moveAndInvokeStation(z, World, "ChristmasRng_StationPull", targetPull) then
                                ctx.Runtime.Status.Event = pullReason
                                return true
                            end
                            return false
                        end
                    end
                end
            end
        end

        -- Final safeguard: if AutoEquip is enabled and team still has empty slots with pets waiting in bag, equip best
        -- (throttled to 30s so we do not spam MN_Tune when the server itself stops equipping below client teamTarget)
        if protectTeam and snap.totalEquipped < snap.teamTarget and snap.totalBagUnits > snap.totalEquipped then
            if (now - (Cooldowns.LastEquipBestRecoveryAt or 0)) >= 30.0 then
                if PetCmds and PetCmds.EquipBest and (not PetCmds.IsAutoEquipEnabled or PetCmds.IsAutoEquipEnabled()) then
                    Cooldowns.LastEquipBestRecoveryAt = now
                    Cooldowns.LastStationPutAt = now
                    pcall(PetCmds.EquipBest)
                end
            end
        end
        return false
    end

    --------------------------------------------------------------------
    -- 12. Auto Claim Stations
    --------------------------------------------------------------------
    function XR.TryClaimStations()
        if not States.ChristmasRng.AutoClaimStations or not Net.IsInChristmasRng() then
            return false
        end
        if Net.GetFFlag("ChristmasRng_StationsEnabled", true) ~= true then
            return false
        end
        local now = os.clock()
        if now - (Cooldowns.LastStationClaimAt or 0) < (CONFIG.StationClaimCooldown or 6.0) then
            return false
        end

        local M = Net.Mod
        local StationsUtil = M.Util_ChristmasRngStations
        local save = Net.GetSave()
        if not StationsUtil or not save or type(save.ChristmasRng) ~= "table" then
            return false
        end
        local stationsSave = type(save.ChristmasRng.Stations) == "table" and save.ChristmasRng.Stations or {}
        local serverNow = workspace:GetServerTimeNow()
        local minItems = math.max(1, tonumber(States.ChristmasRng.StationClaimMinItems) or 1)
        local curZone = Net.GetChristmasRngZone()

        -- Prefer claiming current zone first to minimize travel, then unlocked zones 2..5
        local zoneOrder = {}
        if curZone >= 2 and curZone <= 5 then
            table.insert(zoneOrder, curZone)
        end
        for z = 2, 5 do
            if z ~= curZone then
                table.insert(zoneOrder, z)
            end
        end

        local World = getWorldMod()
        local model = Net.GetChristmasRngModel()

        for _, z in ipairs(zoneOrder) do
            if isZoneUnlocked(z) then
                local rec = stationsSave[StationsUtil.Key(z)]
                if rec then
                    local okI, ing, rolls = pcall(StationsUtil.Integrate, rec, StationsUtil.Rates(LocalPlayer, rec, z), serverNow)
                    if okI and (math.floor(ing or 0) >= minItems or math.floor(rolls or 0) >= minItems) then
                        local st = model and World and World.StationName and model:FindFirstChild(World.StationName(z), true)
                        local pad = st and World.COLLECT_PAD and st:FindFirstChild(World.COLLECT_PAD)
                        local targetPos = Utils.getInstancePos(pad) or Utils.getInstancePos(st)
                        if targetPos then
                            if not moveToChristmasZone(z, targetPos, 10.0, function() return not States.ChristmasRng.AutoClaimStations end) then
                                return false
                            end
                        end
                        Cooldowns.LastStationClaimAt = os.clock()
                        local resOk = Net.InvokeChristmasRngCustom("ChristmasRng_StationClaim", z)
                        if resOk == true then
                            ctx.Runtime.Telemetry.StationsClaimed = (ctx.Runtime.Telemetry.StationsClaimed or 0) + 1
                            ctx.Runtime.Status.Event = string.format("Claimed Zone %d Station!", z)
                            return true
                        end
                    end
                end
            end
        end
        return false
    end

    --------------------------------------------------------------------
    -- 13. Auto Craft Christmas Potions
    --------------------------------------------------------------------
    function XR.TryCraftChristmasPotions()
        if not States.ChristmasRng.AutoCraftChristmasPotions or not Net.IsInChristmasRng() then
            return false
        end
        local now = os.clock()
        if now - (Cooldowns.LastPotionCraftAt or 0) < (CONFIG.PotionCraftCooldown or 1.4) then
            return false
        end

        local M = Net.Mod
        local Directory = M.Directory
        local TreeCmds = M.ChristmasRngTreeCmds
        local FFlags = M.FFlags
        local HttpService = ctx.Roblox.HttpService
        local dirMachine = Directory and Directory.HalloweenCraftingMachines and rawget(Directory.HalloweenCraftingMachines, "ChristmasRngPotions")
        if not dirMachine or type(dirMachine.Recipes) ~= "table" then return false end

        local World = getWorldMod()
        local potPos = World and World.MACHINE and getMachinePos(World.MACHINE.Potions)

        -- 1. Check queue for ready crafts to claim
        if not XR._craftQueueCache or (now - XR._craftQueueAt) >= 1.5 then
            local qRes = Net.NetworkInvoke("HalloweenCraftingMachine_GetQueue")
            if type(qRes) == "table" then
                XR._craftQueueCache = qRes
                XR._craftQueueAt = now
            end
        end

        local queue = XR._craftQueueCache or {}
        local queuedRecipes = {}
        for _, q in ipairs(queue) do
            if type(q) == "table" and q.MachineId == dirMachine._id then
                if q.RecipeIndex then
                    queuedRecipes[q.RecipeIndex] = true
                end
                if (tonumber(q.Remaining) or 1) <= 0 and q.UID then
                    if potPos and not moveToChristmasZone(1, potPos, 16.0, function() return not States.ChristmasRng.AutoCraftChristmasPotions end) then
                        return false
                    end
                    Cooldowns.LastPotionCraftAt = os.clock()
                    local clOk = Net.NetworkInvoke("HalloweenCraftingMachine_Claim", q.UID)
                    if clOk == true then
                        XR._craftQueueAt = 0
                        ctx.Runtime.Status.Event = "Claimed crafted Christmas Potion!"
                        return true
                    end
                end
            end
        end

        -- 2. Start highest-tier unlocked craft for selected potion perks (T3 -> T2 -> T1)
        local selectedPerks = Utils.arrayToSet(States.ChristmasRng.SelectedCraftPotions or {})
        local Types = M.ChristmasRng_Types
        local perkByItemId = {}
        if Types and Types.PERK_POTIONS then
            for perkName, pId in pairs(Types.PERK_POTIONS) do
                perkByItemId[pId] = perkName
            end
        end

        local craftRatio = { 3, 4, 5 }
        local rawRatio = Net.GetFFlag("ChristmasRng_CraftRatio", "[3,4,5]")
        if type(rawRatio) == "string" then
            local okD, dec = pcall(HttpService.JSONDecode, HttpService, rawRatio)
            if okD and type(dec) == "table" and #dec >= 3 then craftRatio = dec end
        end

        local batchCap = 1
        if dirMachine.Batch then
            local okB, b = pcall(dirMachine.Batch, nil)
            if okB and type(b) == "number" and b >= 1 then
                batchCap = math.floor(b)
            end
        end

        -- Build candidates sorted highest Tier first (so Tier 3 crafts before Tier 2 before Tier 1)
        local candidates = {}
        for idx, rec in ipairs(dirMachine.Recipes) do
            if not queuedRecipes[idx] and rec.Result and rec.Ingredients then
                local rId = rec.Result:GetId()
                local perkName = perkByItemId[rId]
                local tier = (rec.Result.GetTier and rec.Result:GetTier()) or 1
                if not perkName or selectedPerks[perkName] then
                    local unlocked = (rec.RequiredUpgradeId == nil) or (TreeCmds and TreeCmds.IsUnlocked and TreeCmds.IsUnlocked(rec.RequiredUpgradeId))
                    if unlocked then
                        table.insert(candidates, { idx = idx, rec = rec, tier = tier, perkName = perkName or rId })
                    end
                end
            end
        end
        table.sort(candidates, function(a, b)
            if a.tier ~= b.tier then return a.tier > b.tier end
            return a.idx < b.idx
        end)

        for _, c in ipairs(candidates) do
            local maxBatch = batchCap
            local okReady = true
            for _, ing in ipairs(c.rec.Ingredients) do
                local reqAmt = tonumber(ing.Amount) or 1
                if ing.AmountIndex and craftRatio[ing.AmountIndex] then
                    reqAmt = tonumber(craftRatio[ing.AmountIndex]) or reqAmt
                elseif ing.FFlag then
                    reqAmt = Net.GetNumberFFlag(ing.FFlag, reqAmt)
                end
                reqAmt = math.max(1, math.ceil(reqAmt))
                if not c.rec.DisableUpgradesEffectPrice and not ing.NoDiscount and dirMachine.IngredientAmount then
                    local okIA, discAmt = pcall(dirMachine.IngredientAmount, nil, reqAmt)
                    if okIA and type(discAmt) == "number" and discAmt > 0 then
                        reqAmt = math.max(1, math.ceil(discAmt))
                    end
                end
                local cloned = ing.Item:Clone()
                local have = (cloned.CountAny and cloned:CountAny()) or 0
                if have < reqAmt then
                    okReady = false
                    break
                end
                maxBatch = math.min(maxBatch, math.floor(have / reqAmt))
            end

            if okReady and maxBatch >= 1 then
                if potPos and not moveToChristmasZone(1, potPos, 16.0, function() return not States.ChristmasRng.AutoCraftChristmasPotions end) then
                    return false
                end
                Cooldowns.LastPotionCraftAt = os.clock()
                local batchArg = (maxBatch > 1) and maxBatch or nil
                local stOk = Net.NetworkInvoke("HalloweenCraftingMachine_StartCraft", dirMachine._id, c.idx, batchArg)
                if stOk == true then
                    XR._craftQueueAt = 0
                    ctx.Runtime.Status.Event = string.format("Crafting %dx %s T%d", maxBatch, c.perkName, c.tier)
                    return true
                end
            end
        end
        return false
    end

    --------------------------------------------------------------------
    -- 14. Auto Use Christmas Potions (Skips When Current Zone Weather Is Stronger!)
    --------------------------------------------------------------------
    function XR.TryUseChristmasPotions()
        if not States.ChristmasRng.AutoUseChristmasPotions or not Net.IsInChristmasRng() then
            return false
        end
        local now = os.clock()
        if now - (Cooldowns.LastPotionUseAt or 0) < (CONFIG.PotionUseCooldown or 2.0) then
            return false
        end

        local M = Net.Mod
        local Perks = M.Util_ChristmasRngPerks
        local Types = M.ChristmasRng_Types
        local ConsumableItem = M.ConsumableItem
        local ConsumableCmds = M.ConsumableCmds
        local Inv = M.InventoryCmds
        if not Perks or not Types or not Types.PERK_POTIONS or not ConsumableItem or not ConsumableCmds or not Inv then
            return false
        end

        local container = Inv.Container and Inv.Container()
        if not container then return false end

        local selectedUse = Utils.arrayToSet(States.ChristmasRng.SelectedUsePotions or {})
        local skipWeather = (States.ChristmasRng.SkipPotionDuringStrongerWeather ~= false)

        for _, perkName in ipairs(PERK_LIST) do
            if selectedUse[perkName] then
                local itemId = Types.PERK_POTIONS[perkName]
                local activeTier = 0
                if Perks.PotionTier then
                    local okT, t = pcall(Perks.PotionTier, LocalPlayer, perkName)
                    if okT and type(t) == "number" then activeTier = t end
                end

                if activeTier == 0 then
                    -- Find best available tier in inventory (3 -> 2 -> 1)
                    local bestItem, bestTier = nil, 0
                    for _, item in pairs(container:All() or {}) do
                        if item.IsA and item:IsA("Consumable") and item:GetId() == itemId then
                            local tr = (item.GetTier and item:GetTier()) or 1
                            local unlocked = true
                            local nId = Perks.Node and Perks.Node(perkName, tr)
                            if nId and M.ChristmasRngTreeCmds and M.ChristmasRngTreeCmds.IsUnlocked then
                                unlocked = M.ChristmasRngTreeCmds.IsUnlocked(nId) == true
                            end
                            if unlocked and tr > bestTier then
                                bestTier = tr
                                bestItem = item
                            end
                        end
                    end

                    if bestItem then
                        local weatherStronger = false
                        if skipWeather and Perks.Weather and Perks.Power then
                            local okW, wMult = pcall(Perks.Weather, LocalPlayer, perkName)
                            local okP, pMult = pcall(Perks.Power, perkName, bestTier)
                            if okW and okP and type(wMult) == "number" and type(pMult) == "number" and wMult >= pMult and wMult > 1 then
                                weatherStronger = true
                            end
                        end

                        if not weatherStronger then
                            Cooldowns.LastPotionUseAt = os.clock()
                            local okUse, usedOk = pcall(ConsumableCmds.Consume, bestItem, 1)
                            if okUse and usedOk == true then
                                ctx.Runtime.Status.Event = string.format("Used %s (Tier %d)", tostring(itemId), bestTier)
                                return true
                            end
                        end
                    end
                end
            end
        end
        return false
    end

    --------------------------------------------------------------------
    -- 15. Auto Sell Pets To Pet Merchant (Within 20 Studs + Reserves Best Pets!)
    --------------------------------------------------------------------
    function XR.TrySellPetsMerchant()
        if not States.ChristmasRng.AutoSellPetsMerchant or not Net.IsInChristmasRng() then
            return false
        end
        if Net.GetFFlag("ChristmasRng_PetMerchantEnabled", true) ~= true then
            return false
        end
        local now = os.clock()
        local minCD = math.max(CONFIG.MerchantSellCooldown or 6.4, Net.GetNumberFFlag("ChristmasRng_SellCooldown", 6) + 0.4)
        if now - (Cooldowns.LastMerchantSellAt or 0) < minCD then
            return false
        end

        local M = Net.Mod
        local MerchantUtil = M.Util_ChristmasRngMerchant
        local Inv = M.InventoryCmds
        local DmgMod = M.RngInstanceDamage
        if not MerchantUtil or not Inv or not Inv.Container then return false end
        local container = Inv.Container()
        if not container then return false end

        local StationsUtil = M.Util_ChristmasRngStations
        local bestRefDmg = (StationsUtil and StationsUtil.BestDamage and StationsUtil.BestDamage(LocalPlayer)) or 0
        local rankedChristmas = {}
        local hasAnySellable = false

        for uid, item in pairs(container:All() or {}) do
            if item.IsA and item:IsA("Pet") then
                local petId = item.GetId and item:GetId() or nil
                local oneIn = (petId and MerchantUtil.OneIn and MerchantUtil.OneIn(petId)) or nil
                if oneIn then
                    local amt = (item.GetAmount and item:GetAmount()) or 1
                    local isChase = (item.IsHuge and item:IsHuge()) or (item.IsTitanic and item:IsTitanic()) or (item.IsGargantuan and item:IsGargantuan())
                    local isLocked = item.IsLocked and item:IsLocked() or false
                    local isRb = item.IsRainbow and item:IsRainbow() or false
                    local isSh = item.IsShiny and item:IsShiny() or false
                    local dmg = 0
                    if DmgMod and DmgMod.Compute then
                        local okD, d = pcall(DmgMod.Compute, item, bestRefDmg)
                        if okD and type(d) == "number" then dmg = d end
                    end

                    local okRef, refusal = pcall(MerchantUtil.Refusal, item)
                    local okP, priceEach = pcall(MerchantUtil.Price, item)
                    local isSellable = (not isChase) and (not isLocked) and okRef and (refusal == nil) and okP and type(priceEach) == "number" and priceEach > 0
                    if isSellable then
                        hasAnySellable = true
                    end

                    table.insert(rankedChristmas, {
                        uid = uid,
                        id = petId,
                        item = item,
                        amt = amt,
                        oneIn = oneIn,
                        isRareHard = (oneIn >= 50000) or (isRb and isSh),
                        isRareSpecies = (oneIn >= 250),
                        price = (isSellable and priceEach) or 0,
                        dmg = dmg,
                        sellable = isSellable,
                    })
                end
            end
        end

        if not hasAnySellable or #rankedChristmas == 0 then return false end

        -- Rank strictly among Christmas RNG pets so Huges/non-event pets never steal the top-N slots
        -- and BestDamage(lp) (anchor for all Huges & Station factors) stays maxed.
        table.sort(rankedChristmas, function(a, b)
            if a.dmg ~= b.dmg then return a.dmg > b.dmg end
            if a.oneIn ~= b.oneIn then return a.oneIn > b.oneIn end
            return a.price > b.price
        end)

        local unlockedStationSlots = 0
        if StationsUtil and StationsUtil.Slots then
            for z = 2, 5 do
                if isZoneUnlocked(z) then
                    unlockedStationSlots = unlockedStationSlots + (StationsUtil.Slots(LocalPlayer, z) or 0)
                end
            end
        end

        local mode = States.ChristmasRng.SellPetsMode or "Akıllı (En Güçlü 32 Pet + Nadir Koru)"
        local protectRares = false
        local reserveUnits = 32
        if mode == "En Güçlü 8 Peti Koru (Agresif)" then
            reserveUnits = 8
        elseif mode == "En Güçlü 16 Peti Koru" then
            reserveUnits = 16
        elseif mode == "Hepsini Sat (Sadece Kilitsiz Çantadakiler)" then
            reserveUnits = 0
        else
            protectRares = true
            reserveUnits = math.max(tonumber(States.ChristmasRng.ReserveBestPetUnits) or 32, unlockedStationSlots + 8)
        end

        local sellPayload = {}
        local sellCoinEst = 0
        local sellTotalUnits = 0
        local maxCoinsPerMinute = Net.GetNumberFFlag("ChristmasRng_SellPerMinute", 10000000)
        local keptSoFar = 0
        local keptRareSpecies = {}

        for _, rec in ipairs(rankedChristmas) do
            local qty = rec.amt
            if keptSoFar < reserveUnits then
                local needReserve = reserveUnits - keptSoFar
                if qty <= needReserve then
                    keptSoFar = keptSoFar + qty
                    qty = 0
                else
                    keptSoFar = reserveUnits
                    qty = qty - needReserve
                end
            end

            local alreadyKeptForRow = rec.amt - qty
            if rec.isRareSpecies and alreadyKeptForRow > 0 then
                keptRareSpecies[rec.id] = (keptRareSpecies[rec.id] or 0) + alreadyKeptForRow
            end

            if protectRares and qty > 0 then
                if rec.isRareHard then
                    qty = 0
                elseif rec.isRareSpecies then
                    local haveSpecies = keptRareSpecies[rec.id] or 0
                    if haveSpecies < 2 then
                        local extraKeep = math.min(qty, 2 - haveSpecies)
                        keptRareSpecies[rec.id] = haveSpecies + extraKeep
                        qty = qty - extraKeep
                    end
                end
            end

            if rec.sellable and qty > 0 then
                local maxByRate = math.floor(math.max(0, maxCoinsPerMinute - sellCoinEst) / math.max(1, rec.price))
                local take = math.min(qty, maxByRate)
                if take >= 1 then
                    sellPayload[rec.uid] = take
                    sellTotalUnits = sellTotalUnits + take
                    sellCoinEst = sellCoinEst + take * rec.price
                end
            end
        end

        if sellTotalUnits <= 0 or not next(sellPayload) then
            return false
        end

        local World = getWorldMod()
        local merchPos = World and World.MACHINE and getMachinePos(World.MACHINE.PetMerchant)
        local range = math.max(8, Net.GetNumberFFlag("ChristmasRng_SellRange", 20) - 4)

        local _, hrp = Utils.getCharacterParts()
        local alreadyNearMerchant = (merchPos == nil)
            or (Net.GetChristmasRngZone() == 1 and hrp and Utils.flatDist(hrp.Position, merchPos) <= range)

        if not alreadyNearMerchant then
            local userMinBatch = math.max(1, tonumber(States.ChristmasRng.MinSellPetBatch) or 25)
            local requiredBatch = userMinBatch
            if Move.GetMode and Move.GetMode() == "Legit Walk" then
                requiredBatch = math.max(requiredBatch, 30)
            end

            -- Preserve active 2x/3x Weather uptime in unlocked Zones 2..5 before leaving for Hub Pet Merchant
            local curZone = Net.GetChristmasRngZone()
            if curZone >= 2 and M.Util_ChristmasRngPerks and M.Util_ChristmasRngPerks.Weather then
                for _, perkName in ipairs(PERK_LIST) do
                    local okW, wMult = pcall(M.Util_ChristmasRngPerks.Weather, LocalPlayer, perkName, curZone)
                    if okW and type(wMult) == "number" and wMult > 1 then
                        requiredBatch = math.max(requiredBatch, 50)
                        break
                    end
                end
            end

            -- Smart exceptions so zero-to-max progression never waits on a batch:
            local coinsNow = Net.GetChristmasRngCoins()
            local _, nextZonePrice = getNextLockedZone()
            local unlocksGate = nextZonePrice and coinsNow < nextZonePrice and (coinsNow + sellCoinEst) >= nextZonePrice
            local TreeCmds = M.ChristmasRngTreeCmds
            local inEarlyBootstrap = (not TreeCmds) or (not TreeCmds.IsUnlocked) or (not TreeCmds.IsUnlocked(5)) or (not TreeCmds.IsUnlocked(8))
            local fastBootstrapReady = inEarlyBootstrap and sellTotalUnits >= math.min(requiredBatch, 6)
            local highValueBatch = sellCoinEst >= math.max(1500, requiredBatch * 40)

            if sellTotalUnits < requiredBatch and not unlocksGate and not fastBootstrapReady and not highValueBatch then
                return false
            end
        end

        if merchPos then
            if not moveToChristmasZone(1, merchPos, range, function() return not States.ChristmasRng.AutoSellPetsMerchant end) then
                return false
            end
        end

        Cooldowns.LastMerchantSellAt = os.clock()
        local resOk = Net.InvokeChristmasRngCustom("ChristmasRng_SellPets", sellPayload)
        if resOk == true then
            ctx.Runtime.Telemetry.PetsSold = (ctx.Runtime.Telemetry.PetsSold or 0) + sellTotalUnits
            ctx.Runtime.Status.Event = string.format("Sold %d Pets (+%s Coins)!", sellTotalUnits, Utils.formatCompact(sellCoinEst))
            return true
        end
        return false
    end

    --------------------------------------------------------------------
    -- 16. Auto Teleport To Best Christmas Area (Weather-Aware Idle)
    --------------------------------------------------------------------
    function XR.TryTeleportBestArea()
        if not States.ChristmasRng.AutoTeleportBestArea or not Net.IsInChristmasRng() then
            return false
        end
        local now = os.clock()
        if now - (Cooldowns.LastTeleportBestAt or 0) < (CONFIG.TeleportBestCooldown or 2.0) then
            return false
        end

        local M = Net.Mod
        local Weather = M.Util_ChristmasRngWeather
        local mode = States.ChristmasRng.BestAreaMode or "Weather Akıllı (En İyi Açık)"
        local targetZone = 1

        if mode == "Hub (Bölge 1 / Makineler)" then
            targetZone = 1
        elseif mode == "Bölge 2 (2x Roll Speed)" then
            targetZone = isZoneUnlocked(2) and 2 or getHighestUnlockedZone()
        elseif mode == "Bölge 3 (3x Coins)" then
            targetZone = isZoneUnlocked(3) and 3 or getHighestUnlockedZone()
        elseif mode == "Bölge 4 (3x Gold/RB)" then
            targetZone = isZoneUnlocked(4) and 4 or getHighestUnlockedZone()
        elseif mode == "Bölge 5 (3x Shiny)" then
            targetZone = isZoneUnlocked(5) and 5 or getHighestUnlockedZone()
        elseif mode == "En Yüksek Açık Bölge" then
            targetZone = getHighestUnlockedZone()
        else
            -- Weather Akıllı: obeys user's AllowedWeathers filter and WeatherPriority order!
            local serverNow = workspace:GetServerTimeNow()
            local activeWeatherZone = nil
            if Weather and Weather.Active then
                local prio = States.ChristmasRng.WeatherPriority or "Akıllı Gelişim (Coins/Roll -> Nadir)"
                local order
                if prio == "3x Coins (Bölge 3) Öncelikli" then
                    order = { 3, 2, 4, 5 }
                elseif prio == "2x Roll Speed (Bölge 2) Öncelikli" then
                    order = { 2, 3, 4, 5 }
                elseif prio == "3x Gold & Rainbow (Bölge 4) Öncelikli" then
                    order = { 4, 5, 3, 2 }
                elseif prio == "3x Shiny (Bölge 5) Öncelikli" then
                    order = { 5, 4, 3, 2 }
                else
                    local highestZ = getHighestUnlockedZone()
                    local treeOwned = (M.ChristmasRngTreeCmds and M.ChristmasRngTreeCmds.GetUnlockedCount and M.ChristmasRngTreeCmds.GetUnlockedCount()) or 0
                    if highestZ < 5 or treeOwned < 78 then
                        order = { 3, 2, 4, 5 }
                    else
                        order = { 5, 4, 2, 3 }
                    end
                end

                local allowedList = States.ChristmasRng.AllowedWeathers
                local allowedSet = (type(allowedList) == "table") and Utils.arrayToSet(allowedList) or nil
                local zonesMeta = M.ChristmasRng_Types and M.ChristmasRng_Types.ZONES or {}
                local defaultPerks = { [2] = "RollFaster", [3] = "MoreCoins", [4] = "GoldRainbow", [5] = "Shiny" }

                for _, z in ipairs(order) do
                    if isZoneUnlocked(z) then
                        local perkName = (zonesMeta[z] and zonesMeta[z].Perk) or defaultPerks[z]
                        if (not allowedSet) or (perkName and allowedSet[perkName]) then
                            local okW, isAct = pcall(Weather.Active, z, serverNow)
                            if okW and isAct then
                                activeWeatherZone = z
                                break
                            end
                        end
                    end
                end
            end
            targetZone = activeWeatherZone or getHighestUnlockedZone()
        end

        local targetPos = getZoneSafePos(targetZone)
        if not targetPos then return false end

        local _, hrp = Utils.getCharacterParts()
        if Net.GetChristmasRngZone() == targetZone and hrp and Utils.flatDist(hrp.Position, targetPos) <= 14.0 then
            ctx.Runtime.Status.Event = string.format("At Best Area (Zone %d)", targetZone)
            return false
        end

        Cooldowns.LastTeleportBestAt = now
        if moveToChristmasZone(targetZone, targetPos, 10.0, function() return not States.ChristmasRng.AutoTeleportBestArea end) then
            ctx.Runtime.Status.Event = string.format("Moved to Best Area (Zone %d)", targetZone)
            return true
        end
        return false
    end

    XR.GetHighestUnlockedZone = getHighestUnlockedZone
    XR.GetNextLockedZone = getNextLockedZone
    XR.IsZoneUnlocked = isZoneUnlocked

    ctx.ChristmasRng = XR
    return XR
end

return ChristmasRngSystem
