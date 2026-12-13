-- src/UI/Tabs/ChristmasRngTab.lua
-- Güncel Etkinlik (Christmas RNG!) - Rayfield Gen2 Kontrol Sekmesi

local ChristmasRngTab = {}

function ChristmasRngTab.Init(ctx)
    local Window = ctx.Window
    local UI = ctx.UI
    local XR = ctx.States.ChristmasRng
    local Opt = ctx.States.Optimization
    local Move = ctx.States.Movement

    local Tab = Window:CreateTab({
        name = "Güncel Etkinlik",
        icon = 102758002017593,
    })
    UI.ChristmasRngTab = Tab

    --------------------------------------------------------------------
    -- 1. Canlı Özet, Optimizasyon & Hareket Ayarı
    --------------------------------------------------------------------
    Tab:CreateSection({ name = "Christmas RNG — Canlı Özet & Hareket" })

    local statsRow = Tab:CreateGroup({ direction = "row" })
    UI.XRStatZone = statsRow:CreateStat({
        name = "Açık Bölge",
        value = 1,
        numberEasing = false,
    })
    UI.XRStatCoins = statsRow:CreateStat({
        name = "RNG Coin",
        value = 0,
        numberEasing = false,
    })
    UI.XRStatRolls = statsRow:CreateStat({
        name = "Toplam Roll",
        value = 0,
        numberEasing = false,
    })

    UI.XRStatusText = Tab:CreateText({
        name = "Etkinlik Durumu",
        text = tostring(ctx.Runtime.Status.Event or "Christmas RNG etkinliği bekleniyor..."),
    })

    UI.XRDetailText = Tab:CreateText({
        name = "Bölge, Zar, Hava & Elf Özeti",
        text = "Veriler yükleniyor...",
    })

    UI.AutoEnterEventWorldToggle = UI.createBoundToggle(Tab, {
        name = "Auto Event World (Otomatik Gir)",
        flag = "XRAutoEnterEventWorld",
        value = XR.AutoEnterEventWorld,
        description = "Etkinlik dünyasında değilsen otomatik olarak Christmas RNG etkinliğine ışınlanır",
    }, function()
        return XR.AutoEnterEventWorld
    end, function(v)
        XR.AutoEnterEventWorld = (v == true)
    end)

    UI.OptimizeXRToggle = UI.createBoundToggle(Tab, {
        name = "Optimize Christmas RNG",
        flag = "XROptimize",
        value = XR.OptimizeChristmasRng,
        description = "Christmas RNG gereksiz süsleri, kar fırtınasını, ışık efektlerini ve diğer oyuncuları gizleyerek FPS/RAM kurtarır",
    }, function()
        return XR.OptimizeChristmasRng
    end, function(v)
        local enabled = (v == true)
        XR.OptimizeChristmasRng = enabled
        if Opt then
            Opt.OptimizeChristmasRng = enabled
        end
    end, function(v)
        if ctx.Optimizer and ctx.Optimizer.SetEnabled then
            ctx.Optimizer.SetEnabled(v == true)
        end
        if UI.OptOptimizeXRToggle and UI.OptOptimizeXRToggle.Set then
            pcall(function()
                UI.OptOptimizeXRToggle:Set(v == true, true)
            end)
        end
    end)

    UI.createBoundDropdown(Tab, {
        name = "Movement Mode",
        flag = "XRMovementMode",
        options = { "Teleport", "Legit Walk" },
        labels = {
            ["Teleport"] = "Teleport (Hızlı Işınlanma)",
            ["Legit Walk"] = "Legit Walk (Güvenli Yürüme)",
        },
        value = Move.Mode,
        description = "Tüm Christmas RNG özellikleri için Teleport veya Legit Walk hareket modunu seçer",
    }, function()
        return Move.Mode
    end, function(v)
        Move.Mode = v
    end)

    Tab:CreateDivider()

    --------------------------------------------------------------------
    -- 2. Hızlı Başlangıç Preseti & Bölge Kontrolleri
    --------------------------------------------------------------------
    Tab:CreateSection({ name = "Hızlı Kurulum & Bölgeler" })

    Tab:CreateButton({
        name = "Hızlı Kurulum: Sıfırdan Zirveye Akıllı Otomasyon",
        callback = function()
            local preset = {
                AutoEnterEventWorld = true,
                OptimizeChristmasRng = true,
                BestAreaMode = "Weather Akıllı (En İyi Açık)",
                AutoTeleportBestArea = true,
                AutoBuyNextArea = true,
                AutoBuyUpgradeTree = true,
                UpgradeStrategy = "Akıllı Progression Sırası (Önerilen)",
                ReserveCoinsForAreas = true,
                AutoBuySeasonPassRewards = true,
                AutoRollDice = true,
                UseNativeHideRolls = true,
                AutoUseLuckyDice = true,
                SelectedUseDice = { "Lucky Dice V3", "Lucky Dice II V3", "Mega Lucky Dice V3", "Mega Lucky Dice II V3" },
                UseMegaDiceOnlyWhenEmpty = true,
                AutoCraftLuckyDice = true,
                SelectedCraftDice = { "Lucky Dice II V3", "Mega Lucky Dice V3", "Mega Lucky Dice II V3" },
                AutoBuyDice = true,
                SkipMegaMerchantIfSavingArea = true,
                AutoBreakMegaChest = true,
                AutoBreakLuckChests = true,
                AutoFindElf = true,
                AutoPlaceBestPetsInStations = true,
                ProtectTeamPetsForStations = true,
                AutoSwapWeakerStationPets = true,
                AutoClaimStations = true,
                AutoCraftChristmasPotions = true,
                SelectedCraftPotions = { "RollFaster", "MoreCoins", "GoldRainbow", "Shiny" },
                AutoUseChristmasPotions = true,
                SelectedUsePotions = { "RollFaster", "MoreCoins", "GoldRainbow", "Shiny" },
                SkipPotionDuringStrongerWeather = true,
                AutoSellPetsMerchant = true,
                SellPetsMode = "Akıllı (En Güçlü 32 Pet + Nadir Koru)",
            }
            for k, v in pairs(preset) do
                XR[k] = (type(v) == "table") and ctx.Utils.deepCopyTable(v) or v
            end
            if Opt then Opt.OptimizeChristmasRng = true end
            if ctx.Optimizer and ctx.Optimizer.SetEnabled then
                ctx.Optimizer.SetEnabled(true)
            end
            if ctx.ConfigManager then
                ctx.ConfigManager:SyncUI()
                ctx.ConfigManager:Save()
            end
            if UI.safeNotify then
                UI.safeNotify({
                    title = "Christmas RNG",
                    content = "Sıfırdan Zirveye Akıllı Otomasyon uygulandı ve kaydedildi!",
                    duration = 3,
                    force = true,
                })
            end
        end,
    })

    UI.AutoTeleportBestAreaToggle = UI.createBoundToggle(Tab, {
        name = "Auto Teleport To Best Christmas Area",
        flag = "XRAutoBestArea",
        value = XR.AutoTeleportBestArea,
        description = "Boştayken karakteri seçili en iyi Christmas RNG bölgesine taşır",
    }, function()
        return XR.AutoTeleportBestArea
    end, function(v)
        XR.AutoTeleportBestArea = (v == true)
    end)

    UI.createBoundDropdown(Tab, {
        name = "En İyi Bölge Seçim Mantığı",
        flag = "XRBestAreaMode",
        options = {
            "Weather Akıllı (En İyi Açık)",
            "En Yüksek Açık Bölge",
            "Bölge 5 (3x Shiny)",
            "Bölge 4 (3x Gold/RB)",
            "Bölge 3 (3x Coins)",
            "Bölge 2 (2x Roll Speed)",
            "Hub (Bölge 1 / Makineler)",
        },
        value = XR.BestAreaMode or "Weather Akıllı (En İyi Açık)",
        description = "Boşta gidilecek bölgeyi belirler (Weather Akıllı seçiliyse aşağıdaki önceliği kullanır)",
    }, function()
        return XR.BestAreaMode
    end, function(v)
        XR.BestAreaMode = v
    end)

    UI.createBoundDropdown(Tab, {
        name = "Weather Önceliği (Çakışırsa)",
        flag = "XRWeatherPriority",
        options = {
            "Akıllı Gelişim (Coins/Roll -> Nadir)",
            "3x Coins (Bölge 3) Öncelikli",
            "2x Roll Speed (Bölge 2) Öncelikli",
            "3x Gold & Rainbow (Bölge 4) Öncelikli",
            "3x Shiny (Bölge 5) Öncelikli",
        },
        value = XR.WeatherPriority or "Akıllı Gelişim (Coins/Roll -> Nadir)",
        description = "Aynı anda birden fazla Weather aktif olursa hangisinin tercih edileceğini belirler",
    }, function()
        return XR.WeatherPriority
    end, function(v)
        XR.WeatherPriority = v
    end)

    UI.createBoundDropdown(Tab, {
        name = "Takip Edilecek Weather'lar",
        flag = "XRAllowedWeathers",
        options = { "MoreCoins", "RollFaster", "GoldRainbow", "Shiny" },
        labels = {
            ["MoreCoins"] = "Bölge 3: 3x RNG Coins",
            ["RollFaster"] = "Bölge 2: 2x Roll Speed",
            ["GoldRainbow"] = "Bölge 4: 3x Gold & Rainbow",
            ["Shiny"] = "Bölge 5: 3x Shiny",
        },
        value = XR.AllowedWeathers or { "MoreCoins", "RollFaster", "GoldRainbow", "Shiny" },
        multiSelect = true,
        description = "Weather Akıllı modunun hangi aktif hava durumlarına gideceğini seçer",
    }, function()
        return XR.AllowedWeathers
    end, function(v)
        XR.AllowedWeathers = v
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Buy Next Christmas Area",
        flag = "XRAutoBuyArea",
        value = XR.AutoBuyNextArea,
        description = "RNG Coin yettiğinde sıradaki bölge kapısını (Bölge 2..5: 45K -> 1.1M) otomatik açar",
    }, function()
        return XR.AutoBuyNextArea
    end, function(v)
        XR.AutoBuyNextArea = (v == true)
    end)

    Tab:CreateDivider()

    --------------------------------------------------------------------
    -- 3. Upgrade Tree & Season Pass
    --------------------------------------------------------------------
    Tab:CreateSection({ name = "Upgrade Tree & Season Pass" })

    UI.createBoundToggle(Tab, {
        name = "Auto Buy Upgrade Tree",
        flag = "XRAutoBuyUpgradeTree",
        value = XR.AutoBuyUpgradeTree,
        description = "Upgrade Tree yükseltmelerini sıfırdan en hızlı ROI sırasıyla otomatik alır",
    }, function()
        return XR.AutoBuyUpgradeTree
    end, function(v)
        XR.AutoBuyUpgradeTree = (v == true)
    end)

    UI.createBoundDropdown(Tab, {
        name = "Upgrade Tree Stratejisi",
        flag = "XRUpgradeStrategy",
        options = { "Akıllı Progression Sırası (Önerilen)", "En Ucuzundan Hepsini Al" },
        value = XR.UpgradeStrategy or "Akıllı Progression Sırası (Önerilen)",
        description = "Önce Roll Speed / AutoRoll / HideRolls / Merchant / Luck / Station sırasıyla geliştirir",
    }, function()
        return XR.UpgradeStrategy
    end, function(v)
        XR.UpgradeStrategy = v
    end)

    UI.createBoundToggle(Tab, {
        name = "Bölge İçin Coin Rezervi (İsraf Önle)",
        flag = "XRReserveCoins",
        value = XR.ReserveCoinsForAreas,
        description = "Sıradaki bölgeye yaklaşırken gereksiz pahalı yükseltmelere coin harcamayı durdurur",
    }, function()
        return XR.ReserveCoinsForAreas
    end, function(v)
        XR.ReserveCoinsForAreas = (v == true)
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Buy Season Pass Rewards",
        flag = "XRAutoBuyPass",
        value = XR.AutoBuySeasonPassRewards,
        description = "Winter 2026 Season Pass yıldızlarıyla açılan ödülleri otomatik satın alır",
    }, function()
        return XR.AutoBuySeasonPassRewards
    end, function(v)
        XR.AutoBuySeasonPassRewards = (v == true)
    end)

    Tab:CreateDivider()

    --------------------------------------------------------------------
    -- 4. Zar, Roll & Zar Tüccarı
    --------------------------------------------------------------------
    Tab:CreateSection({ name = "Christmas Dice, Zar Üretimi & Zar Tüccarı" })

    UI.AutoRollDiceToggle = UI.createBoundToggle(Tab, {
        name = "Auto Roll Christmas Dice",
        flag = "XRAutoRoll",
        value = XR.AutoRollDice,
        description = "Süresi geldikçe Christmas RNG yumurtasını otomatik atar (Hide Rolls destekli)",
    }, function()
        return XR.AutoRollDice
    end, function(v)
        XR.AutoRollDice = (v == true)
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Use Lucky Dice",
        flag = "XRAutoUseDice",
        value = XR.AutoUseLuckyDice,
        description = "Seçili Lucky Dice ve Mega Dice bufflarını boşa harcamadan otomatik kullanır",
    }, function()
        return XR.AutoUseLuckyDice
    end, function(v)
        XR.AutoUseLuckyDice = (v == true)
    end)

    UI.createBoundDropdown(Tab, {
        name = "Kullanılacak Lucky Zarlar",
        flag = "XRSelectedUseDice",
        options = { "Lucky Dice V3", "Lucky Dice II V3", "Mega Lucky Dice V3", "Mega Lucky Dice II V3" },
        labels = {
            ["Lucky Dice V3"] = "Lucky Dice",
            ["Lucky Dice II V3"] = "Lucky Dice II",
            ["Mega Lucky Dice V3"] = "Mega Lucky Dice",
            ["Mega Lucky Dice II V3"] = "Mega Lucky Dice II",
        },
        value = XR.SelectedUseDice,
        multiSelect = true,
        description = "Otomatik aktif edilecek zarları seçer (süre bitince 1 adet yeniler; üst üste saatlerce yığmaz)",
    }, function()
        return XR.SelectedUseDice
    end, function(v)
        XR.SelectedUseDice = v
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Craft Lucky Dice",
        flag = "XRAutoCraftDice",
        value = XR.AutoCraftLuckyDice,
        description = "Dice Table makinesine gidip seçili üst seviye zarları güvenli hızda üretir",
    }, function()
        return XR.AutoCraftLuckyDice
    end, function(v)
        XR.AutoCraftLuckyDice = (v == true)
    end)

    UI.createBoundDropdown(Tab, {
        name = "Üretilecek Lucky Zarlar",
        flag = "XRSelectedCraftDice",
        options = { "Lucky Dice II V3", "Mega Lucky Dice V3", "Mega Lucky Dice II V3" },
        labels = {
            ["Lucky Dice II V3"] = "Lucky Dice II (5 LD1 + 100c)",
            ["Mega Lucky Dice V3"] = "Mega Lucky Dice (500 LD2 + 1Mc)",
            ["Mega Lucky Dice II V3"] = "Mega Lucky Dice II (3 Mega1 + 3Mc)",
        },
        value = XR.SelectedCraftDice,
        multiSelect = true,
        description = "Öncelik sırası Mega II -> Mega -> LD II şeklindedir",
    }, function()
        return XR.SelectedCraftDice
    end, function(v)
        XR.SelectedCraftDice = v
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Buy Dice",
        flag = "XRAutoBuyDice",
        value = XR.AutoBuyDice,
        description = "Ağaçtaki Auto Dice Buy'ı açar; açılmadan önce de Zar Tüccarından zarları satın alır",
    }, function()
        return XR.AutoBuyDice
    end, function(v)
        XR.AutoBuyDice = (v == true)
    end)

    Tab:CreateDivider()

    --------------------------------------------------------------------
    -- 5. Sandıklar & Günlük Elf
    --------------------------------------------------------------------
    Tab:CreateSection({ name = "Sandıklar & Günlük Elf" })

    UI.createBoundToggle(Tab, {
        name = "Auto Break Mega Chest",
        flag = "XRAutoMegaChest",
        value = XR.AutoBreakMegaChest,
        description = "Hub'da Mega RNG Sandığı çıktığında çemberin içine girer, pet + tıklama ile kırar",
    }, function()
        return XR.AutoBreakMegaChest
    end, function(v)
        XR.AutoBreakMegaChest = (v == true)
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Break Luck Chests",
        flag = "XRAutoLuckChests",
        value = XR.AutoBreakLuckChests,
        description = "Açık bölgelerde (2..5) çıkan Luck Sandıklarını menzil + çember içinde güvenli kırar",
    }, function()
        return XR.AutoBreakLuckChests
    end, function(v)
        XR.AutoBreakLuckChests = (v == true)
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Find Elf",
        flag = "XRAutoFindElf",
        value = XR.AutoFindElf,
        description = "Günlük Elf aktifse noktasını bulup yanına gider ve ödülü toplar",
    }, function()
        return XR.AutoFindElf
    end, function(v)
        XR.AutoFindElf = (v == true)
    end)

    Tab:CreateDivider()

    --------------------------------------------------------------------
    -- 6. İstasyonlar, İksirler & Pet Satışı
    --------------------------------------------------------------------
    Tab:CreateSection({ name = "İstasyonlar, İksirler & Pet Tüccarı" })

    UI.createBoundToggle(Tab, {
        name = "Auto Place Best Pets In Stations",
        flag = "XRAutoPlaceStations",
        value = XR.AutoPlaceBestPetsInStations,
        description = "Açık bölge istasyonlarına en yüksek güç çarpanlı petleri yerleştirir",
    }, function()
        return XR.AutoPlaceBestPetsInStations
    end, function(v)
        XR.AutoPlaceBestPetsInStations = (v == true)
    end)

    UI.createBoundToggle(Tab, {
        name = "Takım Petlerini İstasyona Koyma (Koru)",
        flag = "XRProtectTeamStations",
        value = XR.ProtectTeamPetsForStations,
        description = "Aktif takımdaki ve en güçlü takım slotundaki petleri istasyona koymaz; eksildiyse istasyondan geri çekip takımı tamamlar",
    }, function()
        return XR.ProtectTeamPetsForStations
    end, function(v)
        XR.ProtectTeamPetsForStations = (v == true)
    end)

    UI.createBoundToggle(Tab, {
        name = "İstasyon Petini Otomatik Yükselt",
        flag = "XRSwapWeakStationPets",
        value = XR.AutoSwapWeakerStationPets,
        description = "Slotlar doluyken çantada daha güçlü pet çıkarsa zayıf olanı geri çekip yenisini koyar",
    }, function()
        return XR.AutoSwapWeakerStationPets
    end, function(v)
        XR.AutoSwapWeakerStationPets = (v == true)
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Claim Stations",
        flag = "XRAutoClaimStations",
        value = XR.AutoClaimStations,
        description = "İstasyonlarda biriken malzeme ve drop eşyaları otomatik gidip toplar",
    }, function()
        return XR.AutoClaimStations
    end, function(v)
        XR.AutoClaimStations = (v == true)
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Craft Christmas Potions",
        flag = "XRAutoCraftPotions",
        value = XR.AutoCraftChristmasPotions,
        description = "Bölge malzemeleriyle iksir üretir ve bitenleri Potion makinesinden otomatik alır",
    }, function()
        return XR.AutoCraftChristmasPotions
    end, function(v)
        XR.AutoCraftChristmasPotions = (v == true)
    end)

    UI.createBoundDropdown(Tab, {
        name = "Üretilecek İksirler",
        flag = "XRSelectedCraftPotions",
        options = { "RollFaster", "MoreCoins", "GoldRainbow", "Shiny" },
        labels = {
            ["RollFaster"] = "RNG Roll Potion",
            ["MoreCoins"] = "RNG Coins Potion",
            ["GoldRainbow"] = "RNG Rarity Potion",
            ["Shiny"] = "RNG Shiny Potion",
        },
        value = XR.SelectedCraftPotions,
        multiSelect = true,
        description = "Üretilecek iksir türlerini seçer (Tier 3 -> 2 -> 1 öncelikli)",
    }, function()
        return XR.SelectedCraftPotions
    end, function(v)
        XR.SelectedCraftPotions = v
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Use Christmas Potions",
        flag = "XRAutoUsePotions",
        value = XR.AutoUseChristmasPotions,
        description = "Seçili iksirleri süre bittikçe içer (daha güçlü Weather varsa israfı önler)",
    }, function()
        return XR.AutoUseChristmasPotions
    end, function(v)
        XR.AutoUseChristmasPotions = (v == true)
    end)

    UI.createBoundDropdown(Tab, {
        name = "Kullanılacak İksirler",
        flag = "XRSelectedUsePotions",
        options = { "RollFaster", "MoreCoins", "GoldRainbow", "Shiny" },
        labels = {
            ["RollFaster"] = "RNG Roll Potion",
            ["MoreCoins"] = "RNG Coins Potion",
            ["GoldRainbow"] = "RNG Rarity Potion",
            ["Shiny"] = "RNG Shiny Potion",
        },
        value = XR.SelectedUsePotions,
        multiSelect = true,
        description = "Otomatik kullanılacak iksir türleri",
    }, function()
        return XR.SelectedUsePotions
    end, function(v)
        XR.SelectedUsePotions = v
    end)

    UI.createBoundToggle(Tab, {
        name = "Güçlü Weather'da İksiri Beklet",
        flag = "XRSkipPotionWeather",
        value = XR.SkipPotionDuringStrongerWeather,
        description = "İksirle hava durumu birleşmediği için bulunduğun bölgenin Weather etkisi daha güçlüyse iksir içmez",
    }, function()
        return XR.SkipPotionDuringStrongerWeather
    end, function(v)
        XR.SkipPotionDuringStrongerWeather = (v == true)
    end)

    UI.createBoundToggle(Tab, {
        name = "Auto Sell Pets To Pet Merchant",
        flag = "XRAutoSellMerchant",
        value = XR.AutoSellPetsMerchant,
        description = "Güçlü istasyon petlerini koruyup fazla etkinlik petlerini Pet Tüccarına güvenli aralıkla satar",
    }, function()
        return XR.AutoSellPetsMerchant
    end, function(v)
        XR.AutoSellPetsMerchant = (v == true)
    end)

    UI.createBoundDropdown(Tab, {
        name = "Pet Satış Stratejisi",
        flag = "XRSellPetsMode",
        options = {
            "Akıllı (En Güçlü 32 Pet + Nadir Koru)",
            "En Güçlü 16 Peti Koru",
            "En Güçlü 8 Peti Koru (Agresif)",
            "Hepsini Sat (Sadece Kilitsiz Çantadakiler)",
        },
        value = XR.SellPetsMode or "Akıllı (En Güçlü 32 Pet + Nadir Koru)",
        description = "İstasyon ve hasar için tutulan en güçlü pet sayısını belirler (Huge/Titanic/Garg hiçbir zaman satılmaz)",
    }, function()
        return XR.SellPetsMode
    end, function(v)
        XR.SellPetsMode = v
    end)

    UI.createBoundSlider(Tab, {
        name = "Toplu Satış İçin Min. Pet",
        flag = "XRMinSellBatch",
        range = { 1, 150 },
        increment = 1,
        suffix = " pet",
        value = tonumber(XR.MinSellPetBatch) or 25,
        description = "Sürekli tüccara gidip gelmemek için kaç fazla pet birikince satış yapılacağını belirler (Bölge kapısı açılacaksa veya değerliyse hemen satar)",
    }, function()
        return tonumber(XR.MinSellPetBatch) or 25
    end, function(v)
        XR.MinSellPetBatch = math.max(1, math.floor(tonumber(v) or 25))
    end)

    return ChristmasRngTab
end

return ChristmasRngTab
