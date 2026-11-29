-- src/UI/Tabs/SquishyTradingTab.lua
-- Güncel Etkinlik (Squishy Trading!) - Kontrol Sekmesi

local SquishyTradingTab = {}

function SquishyTradingTab.Init(ctx)
    local Window = ctx.Window
    local UI = ctx.UI
    local ST = ctx.States.SquishyTrading
    local Opt = ctx.States.Optimization
    local Move = ctx.States.Movement

    local Tab = Window:CreateTab({
        name = "Güncel Etkinlik",
        icon = 102758002017593,
    })
    UI.SquishyTradingTab = Tab

    --------------------------------------------------------------------
    -- 1. Canlı Özet & Hareket Ayarı
    --------------------------------------------------------------------
    Tab:CreateSection({ name = "Squishy Trading — Canlı Özet & Hareket" })

    local statsRow = Tab:CreateGroup({ direction = "row" })
    UI.SquishyStatLevel = statsRow:CreateStat({
        name = "Mağaza Sv.",
        value = 1,
        numberEasing = false,
    })
    UI.SquishyStatCoins = statsRow:CreateStat({
        name = "Store Coin",
        value = 0,
        numberEasing = false,
    })
    UI.SquishyStatBoxes = statsRow:CreateStat({
        name = "Kutu Sayısı",
        value = 0,
        numberEasing = false,
    })

    UI.SquishyStatusText = Tab:CreateText({
        name = "Etkinlik Durumu",
        text = tostring(ctx.Runtime.Status.Event or "Squishy Trading mağazası bekleniyor..."),
    })

    UI.SquishyDetailText = Tab:CreateText({
        name = "Stand, Şans & Çanta Özeti",
        text = "Rarity: 0% | Celeb: ? | Stand & Çanta bekleniyor...",
    })

    UI.AutoEnterEventWorldToggle = UI.createBoundToggle(Tab, {
        name = "Auto Event World (Otomatik Etkinliğe Gir)",
        flag = "STAutoEnterEventWorld",
        value = ST.AutoEnterEventWorld,
        description = "Etkinlik dünyasında değilsen otomatik olarak Squishy Trading mağazasına girer",
    }, function()
        return ST.AutoEnterEventWorld
    end, function(v)
        ST.AutoEnterEventWorld = (v == true)
    end)

    UI.OptimizeSTToggle = UI.createBoundToggle(Tab, {
        name = "Alanı Optimize Et (RAM / FPS)",
        flag = "STOptimize",
        value = ST.OptimizeSquishyTrading,
        description = "Etkinlikteki gereksiz lambaları, su katmanlarını ve diğer oyuncuların stand efektlerini gizler",
    }, function()
        return ST.OptimizeSquishyTrading
    end, function(v)
        local enabled = (v == true)
        ST.OptimizeSquishyTrading = enabled
        if Opt then
            Opt.OptimizeSquishyTrading = enabled
        end
    end, function(v)
        if ctx.Optimizer and ctx.Optimizer.SetEnabled then
            ctx.Optimizer.SetEnabled(v == true)
        end
        if UI.OptOptimizeSTToggle and UI.OptOptimizeSTToggle.Set then
            pcall(function()
                UI.OptOptimizeSTToggle:Set(v == true, true)
            end)
        end
    end)

    UI.createBoundDropdown(Tab, {
        name = "Hareket Modu (Movement Mode)",
        flag = "STMovementMode",
        options = { "Teleport", "Legit Walk" },
        labels = {
            ["Teleport"] = "Işınlanma (Teleport)",
            ["Legit Walk"] = "Yürüyerek (Legit Walk)",
        },
        value = Move.Mode,
        description = "Tüm Squishy Trading özellikleri için ışınlanma veya normal yürüme modunu seçer",
    }, function()
        return Move.Mode
    end, function(v)
        Move.Mode = v
    end)

    Tab:CreateDivider()

    --------------------------------------------------------------------
    -- 2. Alan, Stand & Kutu Yönetimi
    --------------------------------------------------------------------
    Tab:CreateSection({ name = "Alanlar, Stand & Kutular" })

    local BASE_PRESET = {
        AutoTeleportBestArea = true,
        AutoBuyNextArea = true,
        AutoStockBooth = true,
        AutoFilterStockBoxes = true,
        AutoUnstockFiltered = true,
        AutoUnlockSelectedBoxes = false,
        AutoCombineSelectedBoxes = true,
        AutoBuySelectedDecor = true,
        SmartDecorOnly = true,
        SelectedDecorTiers = { "Basic", "Rare", "Epic", "Legendary", "Mythical" },
        AutoPlaceBestDecor = true,
        AutoBuySelectedUpgrades = true,
        SelectedUpgrades = { "BoothSlots", "BoxDrops", "CoinYield", "CustomerFlow", "PadSpeed" },
        AutoUseSelectedBoosts = true,
        SelectedBoosts = { "CustomerRarity", "BoxDrops" },
        AutoOpenGifts = true,
    }

    local PRESET_OVERRIDES = {
        ["Titanic + Gargantuan (Mythical Odaklı)"] = {
            SelectedStockBoxes = { "Mythical Box" },
            SelectedCombineBoxes = { "Basic Box", "Rare Box", "Epic Box", "Legendary Box" },
        },
        ["Titanic Ağırlıklı (Legendary + Mythical)"] = {
            SelectedStockBoxes = { "Mythical Box", "Legendary Box" },
            SelectedCombineBoxes = { "Basic Box", "Rare Box", "Epic Box" },
        },
        ["Huge + Genel Farm (Epic / Leg / Mythical)"] = {
            SelectedStockBoxes = { "Mythical Box", "Legendary Box", "Epic Box" },
            SelectedCombineBoxes = { "Basic Box", "Rare Box" },
        },
    }

    UI.createBoundDropdown(Tab, {
        name = "Hazır Strateji Modu (Preset)",
        flag = "STStrategyPreset",
        options = {
            "Titanic + Gargantuan (Mythical Odaklı)",
            "Titanic Ağırlıklı (Legendary + Mythical)",
            "Huge + Genel Farm (Epic / Leg / Mythical)",
        },
        value = ST.StrategyPreset or "Titanic + Gargantuan (Mythical Odaklı)",
        description = "Hedefine göre tek tuşla optimal stand, birleştirme, dekor ve yükseltme ayarlarını seçer",
    }, function()
        return ST.StrategyPreset
    end, function(v)
        ST.StrategyPreset = v
    end)

    Tab:CreateButton({
        name = "Seçili Strateji Modunu Uygula",
        callback = function()
            local presetName = ST.StrategyPreset or "Titanic + Gargantuan (Mythical Odaklı)"
            local overrides = PRESET_OVERRIDES[presetName]
            if not overrides then return end
            for k, v in pairs(BASE_PRESET) do
                ST[k] = (type(v) == "table") and ctx.Utils.deepCopyTable(v) or v
            end
            for k, v in pairs(overrides) do
                ST[k] = (type(v) == "table") and ctx.Utils.deepCopyTable(v) or v
            end
            if ctx.ConfigManager then
                ctx.ConfigManager:SyncUI()
                ctx.ConfigManager:Save()
            end
            if UI.safeNotify then
                UI.safeNotify({
                    title = "Squishy Trading",
                    content = presetName .. " uygulandı ve kaydedildi!",
                    duration = 3,
                    force = true,
                })
            end
        end,
    })

    UI.AutoTeleportBestAreaToggle = UI.createBoundToggle(Tab, {
        name = "Auto Teleport To Best Squishy Area",
        flag = "STAutoBestArea",
        value = ST.AutoTeleportBestArea,
        description = "Boştayken karakteri mağazanın BreakArea farm bölgesine götürür",
    }, function()
        return ST.AutoTeleportBestArea
    end, function(v)
        ST.AutoTeleportBestArea = (v == true)
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Buy Next Squishy Area",
        flag = "STAutoBuyArea",
        value = ST.AutoBuyNextArea,
        description = "Store Coin yettikçe sonraki mağaza seviyesini (Lv 2..5) otomatik satın alır",
    }, function()
        return ST.AutoBuyNextArea
    end, function(v)
        ST.AutoBuyNextArea = (v == true)
    end)

    UI.AutoStockBoothToggle = UI.createBoundToggle(Tab, {
        name = "Auto Stock Squishy Booth",
        flag = "STAutoStockBooth",
        value = ST.AutoStockBooth,
        description = "Standda boş yer varken ve açık kutun bulunduğunda StockPad üzerine geçip standı doldurur",
    }, function()
        return ST.AutoStockBooth
    end, function(v)
        ST.AutoStockBooth = (v == true)
    end)

    UI.createBoundToggle(Tab, {
        name = "Stok Kutusu Filtresi (Seçilmeyenleri Kilitle)",
        flag = "STAutoFilterStockBoxes",
        value = ST.AutoFilterStockBoxes,
        description = "Aktifken sadece aşağıda seçilen kutuların kilidini açar, diğer Rare..Mythical kutuları otomatik kilitler (Basic Box oyun gereği hep açıktır)",
    }, function()
        return ST.AutoFilterStockBoxes
    end, function(v)
        ST.AutoFilterStockBoxes = (v == true)
    end)

    UI.createBoundDropdown(Tab, {
        name = "Stoklanacak Kutular (Auto Stock)",
        flag = "STSelectedStockBoxes",
        options = { "Mythical Box", "Legendary Box", "Epic Box", "Rare Box", "Basic Box" },
        labels = {
            ["Mythical Box"] = "Mythical Box (Lv.5 — Celebrity: Titanic + Garg)",
            ["Legendary Box"] = "Legendary Box (Lv.4 — BigSpender: Titanic)",
            ["Epic Box"] = "Epic Box (Lv.3 — Collector: Huge)",
            ["Rare Box"] = "Rare Box (Lv.2 — Shopper)",
            ["Basic Box"] = "Basic Box (Lv.1 — Oyun Zorunlu Açık)",
        },
        value = ST.SelectedStockBoxes,
        multiSelect = true,
        description = "Sadece seçili kutular açık kalır (oyun gereği Rare..Mythical kutular yalnızca isteyen müşteri geldiğinde standa koyulur; seçilmeyenler kilitlenip birleştirilir)",
    }, function()
        return ST.SelectedStockBoxes
    end, function(v)
        ST.SelectedStockBoxes = v
    end)

    UI.createBoundToggle(Tab, {
        name = "Seçilmeyen Kutuları Standdan Geri Çek",
        flag = "STAutoUnstockFiltered",
        value = ST.AutoUnstockFiltered,
        description = "Seçilmeyen Rare..Mythical kutuları ve 5+'ya tamamlanan / yer kaplayan Basic Box'ları birleştirmek için geri çeker",
    }, function()
        return ST.AutoUnstockFiltered
    end, function(v)
        ST.AutoUnstockFiltered = (v == true)
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Unlock Selected Boxes",
        flag = "STAutoUnlockBoxes",
        value = ST.AutoUnlockSelectedBoxes,
        description = "Seçilen kutuların kilidini (Epic / Legendary / Mythical vb.) otomatik açar",
    }, function()
        return ST.AutoUnlockSelectedBoxes
    end, function(v)
        ST.AutoUnlockSelectedBoxes = (v == true)
    end)

    UI.createBoundDropdown(Tab, {
        name = "Kilidi Açılacak Kutular (Unlock Boxes)",
        flag = "STSelectedUnlockBoxes",
        options = { "Rare Box", "Epic Box", "Legendary Box", "Mythical Box" },
        labels = {
            ["Rare Box"] = "Rare Box (Lv.2)",
            ["Epic Box"] = "Epic Box (Lv.3)",
            ["Legendary Box"] = "Legendary Box (Lv.4)",
            ["Mythical Box"] = "Mythical Box (Lv.5)",
        },
        value = ST.SelectedUnlockBoxes,
        multiSelect = true,
        description = "Seçili kutular standda satılabilmesi için otomatik olarak kilitli olmaktan çıkarılır",
    }, function()
        return ST.SelectedUnlockBoxes
    end, function(v)
        ST.SelectedUnlockBoxes = v
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Combine Selected Boxes",
        flag = "STAutoCombineBoxes",
        value = ST.AutoCombineSelectedBoxes,
        description = "5 adet biriken seçili kutuları otomatik bir üst kutuya birleştirir",
    }, function()
        return ST.AutoCombineSelectedBoxes
    end, function(v)
        ST.AutoCombineSelectedBoxes = (v == true)
    end)

    UI.createBoundDropdown(Tab, {
        name = "Birleştirilecek Kutular (Combine Boxes)",
        flag = "STSelectedCombineBoxes",
        options = { "Basic Box", "Rare Box", "Epic Box", "Legendary Box" },
        labels = {
            ["Basic Box"] = "Basic Box -> Rare",
            ["Rare Box"] = "Rare Box -> Epic",
            ["Epic Box"] = "Epic Box -> Legendary",
            ["Legendary Box"] = "Legendary Box -> Mythical",
        },
        value = ST.SelectedCombineBoxes,
        multiSelect = true,
        description = "Seçili kutular her 5'e tamamlandığında bir üst seviyeye birleştirilir",
    }, function()
        return ST.SelectedCombineBoxes
    end, function(v)
        ST.SelectedCombineBoxes = v
    end)

    Tab:CreateDivider()

    --------------------------------------------------------------------
    -- 3. Dekor, Yükseltmeler, Boostlar & Hediyeler
    --------------------------------------------------------------------
    Tab:CreateSection({ name = "Dekor, Yükseltme, Boost & Hediyeler" })

    UI.createBoundToggle(Tab, {
        name = "Auto Buy Selected Decor",
        flag = "STAutoBuyDecor",
        value = ST.AutoBuySelectedDecor,
        description = "Decor Merchant'ta stokta olan seçili nadirlikteki dekorları otomatik satın alır",
    }, function()
        return ST.AutoBuySelectedDecor
    end, function(v)
        ST.AutoBuySelectedDecor = (v == true)
    end)

    UI.createBoundToggle(Tab, {
        name = "Sadece Güçlendirme Dekoru Al (Akıllı Filtre)",
        flag = "STSmartDecorOnly",
        value = ST.SmartDecorOnly ~= false,
        description = "Kaidelerdeki mevcut dekorları geçemeyecek düşük tier dekorları almayarak Store Coin tasarrufu yapar (Cap: %300)",
    }, function()
        return ST.SmartDecorOnly ~= false
    end, function(v)
        ST.SmartDecorOnly = (v == true)
    end)

    UI.createBoundDropdown(Tab, {
        name = "Alınacak Dekor Nadirlikleri (Decor Merchant)",
        flag = "STSelectedDecorTiers",
        options = { "Basic", "Rare", "Epic", "Legendary", "Mythical" },
        labels = {
            Basic = "Basic — Shopping Basket (200K)",
            Rare = "Rare — Velvet Rope (2M)",
            Epic = "Epic — Showcase Dome (20M)",
            Legendary = "Legendary — Star Stack (150M)",
            Mythical = "Mythical — Royal Crown (500M)",
        },
        value = ST.SelectedDecorTiers,
        multiSelect = true,
    }, function()
        return ST.SelectedDecorTiers
    end, function(v)
        ST.SelectedDecorTiers = v
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Place Best Decor",
        flag = "STAutoPlaceBestDecor",
        value = ST.AutoPlaceBestDecor,
        description = "Envanterindeki en yüksek seviye dekorları boş veya düşük tier kaidelere yerleştirir",
    }, function()
        return ST.AutoPlaceBestDecor
    end, function(v)
        ST.AutoPlaceBestDecor = (v == true)
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Buy Selected Squishy Upgrades",
        flag = "STAutoBuyUpgrades",
        value = ST.AutoBuySelectedUpgrades,
        description = "Seçili Squishy Store yükseltmelerini Store Coin yettikçe otomatik satın alır",
    }, function()
        return ST.AutoBuySelectedUpgrades
    end, function(v)
        ST.AutoBuySelectedUpgrades = (v == true)
    end)

    UI.createBoundDropdown(Tab, {
        name = "Alınacak Squishy Yükseltmeleri",
        flag = "STSelectedUpgrades",
        options = { "BoothSlots", "PadSpeed", "BoxDrops", "CoinYield", "CustomerFlow" },
        labels = {
            BoothSlots = "Booth Slots (Stand Slotu)",
            PadSpeed = "Pad Speed (Stoklama Hızı)",
            BoxDrops = "Box Drops (Kutu Düşme Şansı)",
            CoinYield = "Coin Bonus (Mağaza Coin Artışı)",
            CustomerFlow = "More Customers (Müşteri Hızı)",
        },
        value = ST.SelectedUpgrades,
        multiSelect = true,
    }, function()
        return ST.SelectedUpgrades
    end, function(v)
        ST.SelectedUpgrades = v
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Use Selected Squishy Boosts",
        flag = "STAutoUseBoosts",
        value = ST.AutoUseSelectedBoosts,
        description = "Süresi biten seçili Customer Rarity ve Box Drops boostlarını otomatik kullanır",
    }, function()
        return ST.AutoUseSelectedBoosts
    end, function(v)
        ST.AutoUseSelectedBoosts = (v == true)
    end)

    UI.createBoundDropdown(Tab, {
        name = "Kullanılacak Squishy Boostları",
        flag = "STSelectedBoosts",
        options = { "CustomerRarity", "BoxDrops" },
        labels = {
            CustomerRarity = "Customer Rarity Boost",
            BoxDrops = "Box Drops Boost",
        },
        value = ST.SelectedBoosts,
        multiSelect = true,
    }, function()
        return ST.SelectedBoosts
    end, function(v)
        ST.SelectedBoosts = v
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Open Squishy Gifts",
        flag = "STAutoOpenGifts",
        value = ST.AutoOpenGifts,
        description = "Envanterindeki Squishy Gift paketlerini otomatik toplu olarak açar",
    }, function()
        return ST.AutoOpenGifts
    end, function(v)
        ST.AutoOpenGifts = (v == true)
    end)

    UI.createBoundSlider(Tab, {
        name = "Tek Seferde Açılacak Squishy Gift",
        flag = "STGiftBatch",
        range = { 1, 8 },
        increment = 1,
        suffix = " adet",
        value = ST.GiftOpenBatch,
    }, function()
        return ST.GiftOpenBatch
    end, function(v)
        ST.GiftOpenBatch = v
    end)

    return SquishyTradingTab
end

return SquishyTradingTab
