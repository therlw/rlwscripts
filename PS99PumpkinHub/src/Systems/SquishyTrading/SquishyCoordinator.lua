-- src/Systems/SquishyTrading/SquishyCoordinator.lua
-- Unified Priority Coordinator, Auto Enter Event World, Status Translation & Live UI Summary

local SquishyCoordinator = {}

function SquishyCoordinator.Init(ctx)
    local Lifecycle = ctx.Lifecycle
    local Net = ctx.Net
    local Utils = ctx.Utils
    local States = ctx.States

    local Coordinator = {}

    function Coordinator.TryEnterEventWorld()
        local ST = States.SquishyTrading
        if not ST.AutoEnterEventWorld then
            return false
        end
        if Net.IsInMysteryStore() then
            return false
        end

        local M = Net.Mod
        local Instancing = M.InstancingCmds
        if not Instancing or not Instancing.Travel then
            ctx.Runtime.Status.Event = "InstancingCmds bekleniyor..."
            return false
        end
        if Net.GetFFlag("Instance_Global", true) ~= true then
            ctx.Runtime.Status.Event = "Etkinlik girişi sunucu FFlag ile kapalı"
            return false
        end
        if Instancing.IsBusy and Instancing.IsBusy() then
            ctx.Runtime.Status.Event = "Dünya geçişi sürüyor..."
            return true
        end

        local instanceId = (M.MS_Types and M.MS_Types.INSTANCE_ID) or "MysteryStore"
        if Instancing.DoesMeetRequirement and not Instancing.DoesMeetRequirement(instanceId) then
            local msg = Instancing.GetRequirementMessage and Instancing.GetRequirementMessage(instanceId)
            ctx.Runtime.Status.Event = tostring(msg or "Etkinlik giriş gereksinimi karşılanmıyor")
            return false
        end

        local now = os.clock()
        if now - (ctx.Runtime.Cooldowns.LastEventEnterAt or 0) < 12 then
            ctx.Runtime.Status.Event = "Squishy Trading mağazasına geçiş bekleniyor..."
            return true
        end

        ctx.Runtime.Cooldowns.LastEventEnterAt = now
        ctx.Runtime.Status.Event = "Squishy Trading mağazasına giriliyor..."
        task.spawn(function()
            local ok, err = pcall(Instancing.Travel, instanceId)
            if not ok then
                Utils.debugWarn("AutoEnterEventWorld", err)
            end
        end)
        return true
    end

    function Coordinator.StepOnce()
        if not Net.IsInMysteryStore() then
            if Coordinator.TryEnterEventWorld() then
                return
            end
            ctx.Runtime.Status.Event = "Squishy Trading mağazasına girilmesi bekleniyor..."
            return
        end

        local Store = ctx.SquishyStore
        if not Store then return end

        -- Pause BreakArea farming while combining+stocking selected boxes cleanly onto open booth slots
        local activelyStocking = Store.IsActivelyStocking and Store.IsActivelyStocking()
        local shouldPauseFarm = activelyStocking or (Store.ShouldPauseFarmForStock and Store.ShouldPauseFarmForStock())
        ctx.Runtime._pauseBreakFarmingForStock = (shouldPauseFarm == true)
        if activelyStocking then
            Store.TryStockBooth()
            return
        end

        -- 1. Sync stock lock policy, combine bag stacks first, recall filtered/excess booth boxes & unlock
        if Store.TrySyncStockLocks() then return end
        if Store.TryUnlockSelectedBoxes() then return end
        if Store.TryCombineSelectedBoxes() then return end
        if Store.TryUnstockFiltered() then return end

        -- 2. Upgrade store level (Squishy Area) & stock selected boxes onto Booth
        if Store.TryBuyNextArea() then return end
        if Store.TryStockBooth() then
            Store.TryOpenSquishyGifts()
            Store.TryUseSelectedBoosts()
            return
        end

        -- 3. Decor buying/placing, Store upgrades, Boosts & Gifts
        if Store.TryBuySelectedDecor() then return end
        if Store.TryPlaceBestDecor() then return end
        if Store.TryBuySelectedUpgrades() then return end
        Store.TryUseSelectedBoosts()
        if Store.TryOpenSquishyGifts() then return end

        -- 4. Stay inside best Squishy farming area (BreakArea)
        if Store.TryTeleportBestArea() then return end
        ctx.Runtime.Status.Event = "Squishy Trading mağazası hazır (beklemede)"
    end

    local STATUS_EXACT = {
        ["None"] = "Yok",
        ["Disabled"] = "Kapalı",
        ["Squishy Trading mağazası hazır (beklemede)"] = "Squishy Trading mağazası hazır (beklemede)",
        ["Stocking Squishy Booth..."] = "Squishy Standı Stoklanıyor...",
        ["At Squishy BreakArea"] = "Squishy Farm Alanında",
        ["Auto Tap off"] = "Oto Tıklama kapalı",
        ["Auto Tap idle"] = "Oto Tıklama beklemede",
        ["Auto Tap: scanning breakables in reach..."] = "Oto Tıklama: menzilde hedef aranıyor...",
        ["Main features idle"] = "Genel özellikler beklemede",
        ["Egg & Pet machines idle"] = "Yumurta & Pet makineleri beklemede",
        ["Automatic consumables idle"] = "Otomatik tüketim beklemede",
        ["Fishing Event idle"] = "Balıkçılık etkinliği beklemede",
        ["Waiting: Enter Fishing Event instance"] = "Balıkçılık Etkinliği alanına girmen bekleniyor",
        ["Enabled Game Event Autofish"] = "Oyun İçi Oto-Balık aktif",
        ["Cast rod at nearby water"] = "Yakındaki suya olta atıldı",
        ["Used Bucket O' Chum"] = "Yem Kovası (Bucket O' Chum) kullanıldı",
        ["Farming World idle"] = "Çiftlik Dünyası beklemede",
        ["Claimed Farm Storage!"] = "Çiftlik deposu toplandı!",
        ["Redeemed Farming Quests Reward!"] = "Çiftlik görev ödülleri alındı!",
        ["Mailbox idle"] = "Posta kutusu beklemede",
        ["Webhook listener active"] = "Webhook dinleyicisi aktif",
        ["Checked / Claimed Rank Rewards"] = "Rütbe ödülleri kontrol edildi / alındı",
        ["Claimed Default Forever Pack Free Gift!"] = "Forever Pack ücretsiz hediyesi alındı!",
        ["Left Stairway To Heaven"] = "Stairway To Heaven alanından çıkıldı",
        ["Unlocked Crystal Key Castle Chest"] = "Crystal Key Kalesi sandığı açıldı",
        ["Bulk Upgraded Potions!"] = "İksirler topluca yükseltildi!",
        ["Bulk Upgraded Enchants!"] = "Büyüler topluca yükseltildi!",
    }

    local function translateStatus(raw)
        local s = tostring(raw or "")
        if STATUS_EXACT[s] then
            return STATUS_EXACT[s]
        end

        local uBox = s:match("^Unlocked box: (.+)$")
        if uBox then return "Kutu kilidi açıldı: " .. uBox end
        local lBox = s:match("^Locked box %(off booth%): (.+)$")
        if lBox then return "Kutu kilitlendi (stand dışı): " .. lBox end
        local rBox = s:match("^Recalled box from booth: (.+)$")
        if rBox then return "Standdan geri çekildi: " .. rBox end
        local lvlN, lvlP = s:match("^Bought Squishy Area Level (%d+) %(%$(.+)%)$")
        if lvlN then return string.format("Mağaza Seviye %s alındı (%s)", lvlN, lvlP) end
        local cTot, cName, cPlus = s:match("^Combined (%d+)x (.+) %(%+(%d+)%)$")
        if cTot then return string.format("%sx %s birleştirildi (+%s)", cTot, cName, cPlus) end
        local decBuy = s:match("^Bought Decor: (.+)$")
        if decBuy then return "Dekor satın alındı: " .. decBuy end
        local decPlace, decSlot = s:match("^Placed (.+) %(Slot (%d+)%)$")
        if decPlace then return string.format("Dekor yerleştirildi: %s (Slot %s)", decPlace, decSlot) end
        local upgSlot, upgName = s:match("^Upgraded Plinth (%d+) %-> (.+)$")
        if upgSlot then return string.format("Slot %s yükseltildi -> %s", upgSlot, upgName) end
        local upgT, upgC = s:match("^Upgraded (.+) %(%$(.+)%)$")
        if upgT then return string.format("%s yükseltildi (%s Coin)", upgT, upgC) end
        local bName, bTier = s:match("^Used (.+) Tier (%d+)$")
        if bName then return string.format("Boost kullanıldı: %s (Sv. %s)", bName, bTier) end
        local oCnt, oId = s:match("^Opened (.+)x (.+)$")
        if oCnt then return string.format("Hediye açıldı: %sx %s", oCnt, oId) end
        local fUid, fCps = s:match("^Tapping UID (.+) %((.+) cps%)$")
        if fUid then return string.format("Hedef %s vuruluyor (%s/sn)", fUid, fCps) end
        local fishSold = s:match("^Sold (%d+) Event Fish!$")
        if fishSold then return fishSold .. " etkinlik balığı satıldı!" end
        local mSent = s:match("^Claimed (%d+) Mailbox items!$")
        if mSent then return mSent .. " posta eşyası alındı!" end

        return s
    end

    local uiTextCache = {}
    local uiStatCache = {}

    local function safeStat(key, statEl, value)
        local num = tonumber(value) or 0
        if uiStatCache[key] == num then return end
        if statEl and statEl.Set then
            uiStatCache[key] = num
            pcall(function() statEl:Set(num) end)
        end
    end

    function Coordinator.UpdateStatusUI()
        local UI = ctx.UI
        if not UI then return end

        local M = Net.Mod
        local plot = Net.GetPlot()
        local curLevel = 1
        local totalBoxes = 0
        local bagByIdx = { 0, 0, 0, 0, 0 }
        local boothByIdx = { 0, 0, 0, 0, 0 }
        local boothUsed = 0

        if plot and M.MS_Types and M.Util_Buttons then
            local okL, l = pcall(M.Util_Buttons.Level, plot:Save(M.MS_Types.VAR.Level))
            if okL and type(l) == "number" then curLevel = l end
        end
        if plot and M.MS_Types and M.MS_Boxes then
            local boothSave = plot:Save(M.MS_Types.VAR.Booth)
            if type(boothSave) == "table" then
                for k, entry in pairs(boothSave) do
                    if M.MS_Types.SlotIndex(tostring(k)) and type(entry) == "table" and type(entry.Id) == "string" then
                        boothUsed = boothUsed + 1
                        local idx = M.MS_Boxes.Index and M.MS_Boxes.Index(entry.Id)
                        if type(idx) == "number" and idx >= 1 and idx <= 5 then
                            boothByIdx[idx] = boothByIdx[idx] + 1
                        end
                    end
                end
            end
        end
        if M.MS_Boxes and M.LootboxItem then
            for i = 1, (M.MS_Boxes.Count and M.MS_Boxes.Count() or 5) do
                local def = M.MS_Boxes.Box(i)
                if def then
                    local okC, c = pcall(function() return M.LootboxItem(def.Id):CountAny() end)
                    if okC and type(c) == "number" then
                        bagByIdx[i] = c
                        totalBoxes = totalBoxes + c
                    end
                end
            end
        end

        safeStat("SquishyLevel", UI.SquishyStatLevel, curLevel)
        safeStat("SquishyCoins", UI.SquishyStatCoins, math.floor(tonumber(Net.GetMysteryStoreCoins()) or 0))
        safeStat("SquishyBoxes", UI.SquishyStatBoxes, totalBoxes)

        if UI.SquishyDetailText and UI.SquishyDetailText.Set then
            local rarPct = 0
            local decPct = 0
            local bstPct = 0
            if plot and M.Util_Rarity then
                local okR, rp = pcall(M.Util_Rarity.Percent, plot)
                if okR and type(rp) == "number" then rarPct = rp end
                local okB, brk = pcall(M.Util_Rarity.Breakdown, plot)
                if okB and type(brk) == "table" then
                    decPct = brk.decor or 0
                    bstPct = brk.boost or 0
                end
            end
            local celebStr = "?"
            if plot and M.Util_Schedule and M.Util_Schedule.OneIn then
                local okO, oneIn = pcall(M.Util_Schedule.OneIn, plot, 5, "ordinary")
                if okO and type(oneIn) == "number" and oneIn > 0 and oneIn < math.huge then
                    celebStr = string.format("1/%.0f", oneIn)
                end
            end
            local detailStr = string.format(
                "Rarity: %d%% (%d%%+%d%%) | Celeb: %s | Stand: M%d/L%d/E%d/R%d/B%d (%d) | Çanta: M%d L%d E%d",
                math.floor(rarPct + 0.5), math.floor(decPct + 0.5), math.floor(bstPct + 0.5),
                celebStr,
                boothByIdx[5], boothByIdx[4], boothByIdx[3], boothByIdx[2], boothByIdx[1], boothUsed,
                bagByIdx[5], bagByIdx[4], bagByIdx[3]
            )
            if uiTextCache["SquishyDetail"] ~= detailStr then
                uiTextCache["SquishyDetail"] = detailStr
                pcall(function() UI.SquishyDetailText:Set(detailStr) end)
            end
        end

        local pairsToUpdate = {
            { "Event", UI.SquishyStatusText, ctx.Runtime.Status.Event },
            { "Farm", UI.FarmStatusText, ctx.Runtime.Status.Farm },
            { "Main", UI.MainStatusText, ctx.Runtime.Status.Main },
            { "Egg", UI.EggStatusText, ctx.Runtime.Status.Egg },
            { "Automatic", UI.AutomaticStatusText, ctx.Runtime.Status.Automatic },
            { "Fishing", UI.FishingStatusText, ctx.Runtime.Status.Fishing },
            { "Farming", UI.FarmingStatusText, ctx.Runtime.Status.Farming },
            { "Mailbox", UI.MailboxStatusText, ctx.Runtime.Status.Mailbox },
            { "Webhook", UI.WebhookStatusText, ctx.Runtime.Status.Webhook },
            { "Movement", UI.MovementStatusText, ctx.Runtime.Status.Movement },
        }

        for _, row in ipairs(pairsToUpdate) do
            local key, el, rawVal = row[1], row[2], row[3]
            if el and el.Set then
                local val = translateStatus(rawVal)
                if uiTextCache[key] ~= val then
                    uiTextCache[key] = val
                    pcall(function() el:Set(val) end)
                end
            end
        end
    end

    function SquishyCoordinator.Start()
        Lifecycle.RegisterCleanup(function()
            ctx.Runtime._pauseBreakFarmingForStock = false
        end)

        if ctx.SquishyStore and ctx.SquishyStore.BindMerchantListener then
            ctx.SquishyStore.BindMerchantListener()
        end

        Lifecycle.SpawnLoop("SquishyCoordinator", function()
            return ctx.Config.MainWorkerInterval or 0.35
        end, Coordinator.StepOnce)

        Lifecycle.SpawnLoop("UIStatusRefresher", function()
            return 0.6
        end, Coordinator.UpdateStatusUI)
    end

    ctx.SquishyCoordinator = Coordinator
    ctx.API.getCurrentStatus = function()
        return ctx.Runtime.Status
    end
    return Coordinator
end

return SquishyCoordinator
