-- src/Core/Context.lua
-- Dependency Injection Container, Event/Farm CONFIG & All Feature State Tables

local Context = {}

function Context.New(opts)
    opts = opts or {}

    local HttpService = game:GetService("HttpService")
    local Players = game:GetService("Players")
    local ReplicatedStorage = game:GetService("ReplicatedStorage")
    local RunService = game:GetService("RunService")
    local TweenService = game:GetService("TweenService")
    local UserInputService = game:GetService("UserInputService")
    local PathfindingService = game:GetService("PathfindingService")
    local Lighting = game:GetService("Lighting")

    local LocalPlayer = Players.LocalPlayer
    local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

    local CONFIG = {
        -- Rate-limit & server-safe timing floors
        AreaBuyCooldown = 1.5,
        UpgradeCooldown = 0.55,
        PassBuyCooldown = 1.1,
        DiceCraftCooldown = 2.3,        -- Server limit: 30/min -> >=2.2s safe margin
        DiceUseCooldown = 1.4,
        DiceBuyCooldown = 1.5,
        PotionCraftCooldown = 1.4,
        PotionUseCooldown = 2.0,
        StationPutCooldown = 3.0,
        StationClaimCooldown = 6.0,
        MerchantSellCooldown = 6.4,     -- Server FFlag: ChristmasRng_SellCooldown = 6
        ElfCheckCooldown = 5.0,
        TeleportBestCooldown = 2.0,
        MainWorkerInterval = 0.35,

        DefaultMaxClickDist = 150,      -- Auto Tapper AutoTapMaxDistance

        Notifications = {
            Enabled = true,
            RareSpawns = true,
            RebirthAlerts = true,
        },

        Debug = {
            DebugMode = false,
        },

        Persistence = {
            AutoSave = true,
            AutoLoad = true,
            FileName = "PS99PumpkinHub/config.json",
        },

        Hotkeys = {
            ToggleUI = "RightShift",
            ToggleAutoTap = "None",
            ToggleAutoBestArea = "None",
            ToggleAutoRollChristmas = "None",
        },
    }

    local States = {
        Movement = {
            Mode = "Teleport", -- "Teleport" or "Legit Walk"
            WalkTimeout = 18,
        },

        Main = {
            AntiAFK = true,
            AutoClaimFreeGifts = false,
            AutoClaimRankRewards = false, -- Rank Rewards only (no Auto Rank Quests)
            AutoClaimForeverPack = false,
            AutoPopBalloons = false,
            AutoLeaveStairway = false,
            AutoTreehouseMerchant = false,
            AutoCrystalKeyCastle = false,
        },

        ChristmasRng = {
            AutoEnterEventWorld = false,
            OptimizeChristmasRng = false,

            BestAreaMode = "Weather Akıllı (En İyi Açık)",
            WeatherPriority = "Akıllı Gelişim (Coins/Roll -> Nadir)",
            AllowedWeathers = { "MoreCoins", "RollFaster", "GoldRainbow", "Shiny" },
            AutoTeleportBestArea = false,
            AutoBuyNextArea = false,

            AutoBuyUpgradeTree = false,
            UpgradeStrategy = "Akıllı Progression Sırası (Önerilen)",
            ReserveCoinsForAreas = true,
            AutoBuySeasonPassRewards = false,

            AutoRollDice = false,
            UseNativeHideRolls = true,
            AutoUseLuckyDice = false,
            SelectedUseDice = { "Lucky Dice V3", "Lucky Dice II V3", "Mega Lucky Dice V3", "Mega Lucky Dice II V3" },
            UseMegaDiceOnlyWhenEmpty = true,

            AutoCraftLuckyDice = false,
            SelectedCraftDice = { "Lucky Dice II V3", "Mega Lucky Dice V3", "Mega Lucky Dice II V3" },
            AutoBuyDice = false,
            SkipMegaMerchantIfSavingArea = true,

            AutoBreakMegaChest = false,
            AutoBreakLuckChests = false,
            AutoFindElf = false,

            AutoPlaceBestPetsInStations = false,
            ProtectTeamPetsForStations = true,
            AutoSwapWeakerStationPets = true,
            AutoClaimStations = false,
            StationClaimMinItems = 1,

            AutoCraftChristmasPotions = false,
            SelectedCraftPotions = { "RollFaster", "MoreCoins", "GoldRainbow", "Shiny" },
            AutoUseChristmasPotions = false,
            SelectedUsePotions = { "RollFaster", "MoreCoins", "GoldRainbow", "Shiny" },
            SkipPotionDuringStrongerWeather = true,

            AutoSellPetsMerchant = false,
            SellPetsMode = "Akıllı (En Güçlü 32 Pet + Nadir Koru)",
            ReserveBestPetUnits = 32,
            MinSellPetBatch = 25,
        },

        Farm = {
            AutoTap = false,
            TapTargetMode = "Best / Chest Priority",
            TapRateScale = 1.0,
            InfinitePetSpeed = false,
            PetSpeedMult = 25,
            AutoEfficientFarm = false,
            AutoCollectOrbs = false,
            AutoUseUltimate = false,
            AutoTeleportBestArea = false,
            AutoBuyNextArea = false,
            AutoCompleteGateQuest = false,
            AutoAreaQuest = false,
            AutoRebirth = false,
            AutoTeleportBestWorld = false,
            AutoUseMiscItems = false,
            AutoUseSprinkler = false,
            AutoUseTNTCrate = false,
            AutoBuyPetEquipSlots = false,
            AutoBuyEggBundleSlots = false,
        },

        Egg = {
            AutoBuyEgg = false,
            TargetEggMode = "Best Unlocked", -- "Best Unlocked", "Nearest Unlocked", or explicit egg name
            SelectedEggName = "Best Unlocked",
            HatchAmount = "Max",
            GoldenHatch = false,
            ChargedHatch = false,
            StayInBreakableZone = true,
            DisableEggAnimation = false,
            AutoMakeGold = false,
            AutoMakeRainbow = false,
            AutoFusePets = false,
            FuseMinCount = 12,
            AutoCharmPets = false,
            PreferredCharms = { "Royalty", "Overload", "Glittering", "Strength", "Agility", "TNT", "Coins", "Criticals" },
        },

        Automatic = {
            AutoBuyBoosts = false,
            AutoBuyWingsUpgrades = false,
            AutoEatFruits = false,
            EatShinyFruits = true,
            AutoUseToys = false,
            AutoUsePotions = false,
            PotionMinTier = 1,
            AutoOpenGifts = false,
            AutoOpenLootboxes = false,
            AutoCombineKeys = false,
            AutoOpenChests = false,
            AutoSpinWheels = false,
            AutoUpgradeFruits = false,
            AutoUpgradePotions = false,
            AutoUpgradeEnchants = false,
        },

        FishingWorld = {
            AutoBuyNearestEgg = false,
            EggAmount = "Max",
            AutoEventFishing = false,
            FishingMode = "Game Autofish + Cast", -- "Game Autofish", "Auto Cast & Reel", "Game Autofish + Cast"
            AutoSellEventFish = false,
            AutoBuyNextRod = false,
            AutoUseScrolls = false,
            SelectedScrolls = { "Fishing Luck Scroll", "Fishing Speed Scroll", "Fishing XP Scroll" },
            AutoUseBucketOfChum = false,
        },

        FarmingWorld = {
            AutoBuyFarmEgg = false,
            AutoPlaceFarmEgg = false,
            AutoHarvestFarmEgg = false,
            AutoBuyFarmSupply = false,
            AutoFeedFarmPets = false,
            AutoSellFarmPets = false,
            AutoCraftItemsPets = false,
            AutoClaimFarmStorage = false,
            AutoClaimFarmingQuestRewards = false,
            AutoCompleteFarmingQuest = false,
            AutoBuyFarmPetSlot = false,
            AutoBuyFarmStorageSlot = false,
            AutoMailPixelRainbowItems = false,
            PixelMailUsername = "",
        },

        Mailbox = {
            AutoClaimMailbox = false,
            AutoMailPets = false,
            MailUsername = "",
            MailRarityFilter = "Exclusive / Huge+", -- "All Unlocked", "Mythical+", "Exclusive / Huge+", "Huge / Titanic+"
            MailMessage = "PS99 Hub Mail",
        },

        Optimization = {
            OptimizeChristmasRng = false,
            DisableBreakablesModel = false,
            DisablePetsRendering = false,
            DisableConfettiRendering = false,
            OptimizeGame = false,
            HideMachineGuis = true,
        },

        Webhook = {
            Url = "",
            NotifyTitanic = true,
            NotifyHuge = true,
            NotifyExclusive = false,
        },
    }

    local Runtime = {
        Generation = 0,
        Status = {
            Event = "Christmas RNG etkinliğine girilmesi bekleniyor...",
            Movement = "Beklemede",
            Farm = "Oto Tıklama beklemede",
            Main = "Genel özellikler beklemede",
            Egg = "Yumurta & Pet makineleri beklemede",
            Automatic = "Otomatik tüketim beklemede",
            Fishing = "Balıkçılık etkinliği beklemede",
            Farming = "Çiftlik Dünyası beklemede",
            Mailbox = "Posta kutusu beklemede",
            Webhook = "Webhook dinleyicisi aktif",
        },
        Cooldowns = {
            LastEventEnterAt = 0,
            LastAreaBuyAt = 0,
            LastUpgradeAt = 0,
            LastPassBuyAt = 0,
            LastRollAt = 0,
            LastDiceUseAt = 0,
            LastDiceCraftAt = 0,
            LastDiceBuyAt = 0,
            LastElfCheckAt = 0,
            LastStationPutAt = 0,
            LastStationClaimAt = 0,
            LastPotionCraftAt = 0,
            LastPotionUseAt = 0,
            LastMerchantSellAt = 0,
            LastTeleportBestAt = 0,
            LastChestTapAt = 0,
            LastChestJoinAt = 0,
        },
        Telemetry = {
            RollsPerformed = 0,
            UpgradesBought = 0,
            AreasBought = 0,
            ChestsBroken = 0,
            StationsClaimed = 0,
            PetsSold = 0,
            WebhooksSent = 0,
            PetsMailed = 0,
            FishCaught = 0,
        },
        RayfieldUnload = nil,
    }

    local ctx = {
        Version = opts.Version or "1.0",
        LoaderMeta = opts.LoaderMeta or {},
        Generation = 0,
        Roblox = {
            HttpService = HttpService,
            Players = Players,
            ReplicatedStorage = ReplicatedStorage,
            RunService = RunService,
            TweenService = TweenService,
            UserInputService = UserInputService,
            PathfindingService = PathfindingService,
            Lighting = Lighting,
            LocalPlayer = LocalPlayer,
            PlayerGui = PlayerGui,
        },
        Config = CONFIG,
        States = States,
        Runtime = Runtime,
        Connections = {},
        CleanupCallbacks = {},
        LoadedModules = {},
        API = {},
        UI = {},
        Net = nil,
        Lifecycle = nil,
        Utils = nil,
        ConfigManager = nil,
        Movement = nil,
        Optimizer = nil,
    }

    return ctx
end

return Context
