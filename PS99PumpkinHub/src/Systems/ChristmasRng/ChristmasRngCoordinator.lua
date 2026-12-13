-- src/Systems/ChristmasRng/ChristmasRngCoordinator.lua
-- Unified Priority Coordinator for Christmas RNG:
--   1. Dedicated fast ticker (0.16s) for Auto Roll & Chest Tapping (never throttled by slow movement tasks!)
--   2. Main priority movement/economy worker (0.35s) for Areas, Upgrade Tree, Season Pass,
--      Elf, Mega Chest, Luck Chests, Dice Craft/Use/Buy, Stations, Potions, Merchant & Best Area.
--   3. Live Turkish UI Status & Stats Refresher across all tabs.

local ChristmasRngCoordinator = {}

function ChristmasRngCoordinator.Init(ctx)
    local LocalPlayer = ctx.Roblox.LocalPlayer
    local Lifecycle = ctx.Lifecycle
    local Net = ctx.Net
    local Utils = ctx.Utils
    local States = ctx.States

    local Coordinator = {}

    function Coordinator.TryEnterEventWorld()
        local XR = States.ChristmasRng
        if not XR.AutoEnterEventWorld then
            return false
        end
        if Net.IsInChristmasRng and Net.IsInChristmasRng() then
            return false
        end

        local M = Net.Mod
        local Instancing = M.InstancingCmds
        if not Instancing or not Instancing.Travel then
            ctx.Runtime.Status.Event = "InstancingCmds bekleniyor..."
            return false
        end
        if Net.GetFFlag("Instance_ChristmasRng", true) ~= true then
            ctx.Runtime.Status.Event = "Christmas RNG FFlag ile sunucuda kapalı"
            return false
        end
        if Instancing.IsBusy and Instancing.IsBusy() then
            ctx.Runtime.Status.Event = "Dünya geçişi sürüyor..."
            return true
        end

        local instanceId = (M.ChristmasRng_Types and M.ChristmasRng_Types.INSTANCE) or "ChristmasRng"
        if Instancing.DoesMeetRequirement and not Instancing.DoesMeetRequirement(instanceId) then
            local msg = Instancing.GetRequirementMessage and Instancing.GetRequirementMessage(instanceId)
            ctx.Runtime.Status.Event = tostring(msg or "Christmas RNG giriş gereksinimi karşılanmıyor")
            return false
        end

        local now = os.clock()
        if now - (ctx.Runtime.Cooldowns.LastEventEnterAt or 0) < 12 then
            ctx.Runtime.Status.Event = "Christmas RNG etkinliğine geçiş bekleniyor..."
            return true
        end

        ctx.Runtime.Cooldowns.LastEventEnterAt = now
        ctx.Runtime.Status.Event = "Christmas RNG etkinliğine giriliyor..."
        task.spawn(function()
            local ok, err = pcall(Instancing.Travel, instanceId)
            if not ok then
                Utils.debugWarn("AutoEnterChristmasRng", err)
            end
        end)
        return true
    end

    -- Fast non-blocking worker: Rolling & active in-range chest tapping run independently of slow walking tasks
    function Coordinator.FastStepOnce()
        if not Net.IsInChristmasRng or not Net.IsInChristmasRng() then
            return
        end
        local Sys = ctx.ChristmasRng
        if not Sys then return end

        Sys.TryRollChristmasDice()

        -- Tap active chests immediately whenever already in range (even while main worker runs)
        local chest = (States.ChristmasRng.AutoBreakMegaChest and Sys.FindActiveMegaChest())
            or (States.ChristmasRng.AutoBreakLuckChests and Sys.FindBestActiveLuckChest())
        if chest then
            local M = Net.Mod
            local ca = type(chest.clientAttributes) == "table" and chest.clientAttributes or {}
            local reach = tonumber(ca.ChristmasRngReach) or 16
            local chestPos = chest.position or Utils.getInstancePos(chest.model)
            local _, hrp = Utils.getCharacterParts()
            if hrp and chestPos and Utils.flatDist(hrp.Position, chestPos) <= (reach + 1.5) then
                local cps = 8
                if M.EnchantCmds and M.EnchantCmds.GetPower then
                    local okS, swift = pcall(M.EnchantCmds.GetPower, "Swift Taps")
                    if okS and type(swift) == "number" and swift > 0 then
                        cps = math.min(8 * (1 + swift / 100), 16)
                    end
                end
                local now = os.clock()
                if now - (ctx.Runtime.Cooldowns.LastChestTapAt or 0) >= (1 / cps) then
                    ctx.Runtime.Cooldowns.LastChestTapAt = now
                    if not Net.SignalFire("AutoClicker_Nearby", chest.uid) then
                        Net.NetworkUnreliableFire("Breakables_PlayerDealDamage", chest.uid)
                    end
                end
            end
        end
    end

    -- Main priority progression & movement coordinator
    function Coordinator.StepOnce()
        if not Net.IsInChristmasRng or not Net.IsInChristmasRng() then
            if Coordinator.TryEnterEventWorld() then
                return
            end
            ctx.Runtime.Status.Event = "Christmas RNG etkinliğine girilmesi bekleniyor..."
            return
        end

        local Sys = ctx.ChristmasRng
        if not Sys then return end

        -- 1. Non-movement instant economy actions (zero walking needed!)
        if Sys.TryBuyNextArea() then return end
        if Sys.TryBuyUpgradeTree() then return end
        if Sys.TryBuySeasonPassRewards() then return end
        if Sys.TryUseLuckyDice() then return end
        if Sys.TryUseChristmasPotions() then return end

        -- 2. Limited / Daily / Timed high-value world events (Elf -> Mega Chest -> Luck Chests)
        if Sys.TryFindElf() then return end
        if Sys.TryBreakMegaChest() then return end
        if Sys.TryBreakLuckChests() then return end

        -- 3. Station & Economy machine actions (Stations -> Dice Craft/Buy -> Potion Craft -> Pet Sell)
        if Sys.TryPlaceBestPetsInStations() then return end
        if Sys.TryClaimStations() then return end
        if Sys.TryCraftLuckyDice() then return end
        if Sys.TryBuyDice() then return end
        if Sys.TryCraftChristmasPotions() then return end
        if Sys.TrySellPetsMerchant() then return end

        -- 4. Idle best-zone positioning (e.g. active unlocked Weather zone!)
        if Sys.TryTeleportBestArea() then return end

        if States.ChristmasRng.AutoRollDice then
            ctx.Runtime.Status.Event = "Christmas RNG zar atılıyor (aktif)..."
        else
            ctx.Runtime.Status.Event = "Christmas RNG hazır (beklemede)"
        end
    end

    local STATUS_EXACT = {
        ["None"] = "Yok",
        ["Disabled"] = "Kapalı",
        ["Christmas RNG etkinliğine girilmesi bekleniyor..."] = "Christmas RNG etkinliğine girilmesi bekleniyor...",
        ["Christmas RNG etkinliğine giriliyor..."] = "Christmas RNG etkinliğine giriliyor...",
        ["Christmas RNG etkinliğine geçiş bekleniyor..."] = "Christmas RNG etkinliğine geçiş bekleniyor...",
        ["Christmas RNG zar atılıyor (aktif)..."] = "Christmas RNG zar atılıyor (aktif)...",
        ["Christmas RNG hazır (beklemede)"] = "Christmas RNG hazır (beklemede)",
        ["Breaking Mega RNG Chest!"] = "Mega RNG Sandığı kırılıyor!",
        ["Claimed crafted Christmas Potion!"] = "Üretilen Christmas İksiri alındı!",
        ["Auto Dice Buy toggled ON!"] = "Oyun içi Oto Zar Alma açıldı!",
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

        local bz, _ = s:match("^Breaking Zone (%d+) Luck Chest!$")
        if bz then return string.format("Bölge %s Luck Sandığı kırılıyor!", bz) end
        local mz = s:match("^At Best Area %(Zone (%d+)%)$")
        if mz then return string.format("En İyi Bölgede (Bölge %s)", mz) end
        local mvz = s:match("^Moved to Best Area %(Zone (%d+)%)$")
        if mvz then return string.format("En İyi Bölgeye geçildi (Bölge %s)", mvz) end
        local bzn = s:match("^Bought Christmas Zone (%d+)!$")
        if bzn then return string.format("Bölge %s satın alındı!", bzn) end
        local upg = s:match("^Upgraded: (.+)$")
        if upg then return "Ağaç yükseltildi: " .. upg end
        local sp = s:match("^Season Pass Reward Bought: (.+)$")
        if sp then return "Season Pass ödülü alındı: " .. sp end
        local elf = s:match("^Found Daily Elf %(Spot #(%d+)%)!$")
        if elf then return string.format("Günlük Elf bulundu (Nokta #%s)!", elf) end
        local dcA, dcN = s:match("^Crafted (%d+)x (.+)$")
        if dcA then return string.format("%sx %s üretildi", dcA, dcN) end
        local duA, duN = s:match("^Used (%d+)x (.+)$")
        if duA then return string.format("%sx %s kullanıldı", duA, duN) end
        local db = s:match("^Bought Dice: (.+)$")
        if db then return "Zar satın alındı: " .. db end
        local plcA, plcZ = s:match("^Placed (%d+) Pet%(s%) in Zone (%d+) Station!$")
        if plcA then return string.format("Bölge %s İstasyonuna %s pet yerleştirildi!", plcZ, plcA) end
        local clZ = s:match("^Claimed Zone (%d+) Station!$")
        if clZ then return string.format("Bölge %s İstasyonu toplandı!", clZ) end
        local pCnt, pT = s:match("^Sold (%d+) Pets %(%+(.+) Coins%)!$")
        if pCnt then return string.format("%s Pet satıldı (+%s Coin)!", pCnt, pT) end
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
        local Sys = ctx.ChristmasRng
        local curZone = Net.GetChristmasRngZone()
        local highestUnlocked = (Sys and Sys.GetHighestUnlockedZone and Sys.GetHighestUnlockedZone()) or 1
        local coins = math.floor(tonumber(Net.GetChristmasRngCoins()) or 0)
        local save = Net.GetSave()
        local xrSave = (save and type(save.ChristmasRng) == "table") and save.ChristmasRng or {}
        local rolls = tonumber(xrSave.Rolls) or 0

        safeStat("XRZone", UI.XRStatZone, highestUnlocked)
        safeStat("XRCoins", UI.XRStatCoins, coins)
        safeStat("XRRolls", UI.XRStatRolls, rolls)

        if UI.XRDetailText and UI.XRDetailText.Set then
            local treeOwned = (M.ChristmasRngTreeCmds and M.ChristmasRngTreeCmds.GetUnlockedCount and M.ChristmasRngTreeCmds.GetUnlockedCount()) or 0
            local treeTotal = (M.ChristmasRngTreeCmds and M.ChristmasRngTreeCmds.GetTotal and M.ChristmasRngTreeCmds.GetTotal()) or 0

            local ld1 = Net.GetMiscCount("Lucky Dice V3")
            local ld2 = Net.GetMiscCount("Lucky Dice II V3")
            local m1 = Net.GetMiscCount("Mega Lucky Dice V3")
            local m2 = Net.GetMiscCount("Mega Lucky Dice II V3")

            local weatherTxt = "Yok"
            if M.Util_ChristmasRngWeather and M.Util_ChristmasRngWeather.Active then
                local sNow = workspace:GetServerTimeNow()
                local activeList = {}
                for z = 2, 5 do
                    local okW, act = pcall(M.Util_ChristmasRngWeather.Active, z, sNow)
                    if okW and act then
                        table.insert(activeList, "B" .. tostring(z))
                    end
                end
                if #activeList > 0 then
                    weatherTxt = table.concat(activeList, "+")
                end
            end

            local elfDone = (M.XR_Elf and M.XR_Elf.FoundToday and M.XR_Elf.FoundToday()) and "Bulundu" or "Bekliyor"
            local megaAlive = (Sys and Sys.FindActiveMegaChest and Sys.FindActiveMegaChest()) and "AKTİF" or "Bekliyor"

            local detailStr = string.format(
                "Bölge: %d (Açık:%d) | Ağaç: %d/%d | Zar: D1=%d D2=%d M1=%d M2=%d | Hava: %s | Elf: %s | Mega: %s",
                curZone, highestUnlocked, treeOwned, treeTotal,
                ld1, ld2, m1, m2,
                weatherTxt, elfDone, megaAlive
            )
            if uiTextCache["XRDetail"] ~= detailStr then
                uiTextCache["XRDetail"] = detailStr
                pcall(function() UI.XRDetailText:Set(detailStr) end)
            end
        end

        local pairsToUpdate = {
            { "Event", UI.XRStatusText, ctx.Runtime.Status.Event },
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

    function ChristmasRngCoordinator.Start()
        if ctx.ChristmasRng and ctx.ChristmasRng.BindListeners then
            ctx.ChristmasRng.BindListeners()
        end

        Lifecycle.SpawnLoop("ChristmasRngFastWorker", function()
            return 0.14
        end, Coordinator.FastStepOnce)

        Lifecycle.SpawnLoop("ChristmasRngCoordinator", function()
            return ctx.Config.MainWorkerInterval or 0.35
        end, Coordinator.StepOnce)

        Lifecycle.SpawnLoop("UIStatusRefresher", function()
            return 0.6
        end, Coordinator.UpdateStatusUI)
    end

    ctx.Coordinator = Coordinator
    ctx.API.getChristmasRngStatus = function()
        local save = Net.GetSave()
        return {
            inEvent = Net.IsInChristmasRng and Net.IsInChristmasRng() or false,
            zone = Net.GetChristmasRngZone(),
            coins = Net.GetChristmasRngCoins(),
            xmasSave = save and save.ChristmasRng or nil,
        }
    end
    return Coordinator
end

return ChristmasRngCoordinator
