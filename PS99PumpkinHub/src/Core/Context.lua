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
        LevelBuyCooldown = 0.65,
        BoxLockCooldown = 0.45,
        CombineCooldown = 0.75,
        DecorBuyCooldown = 0.45,
        DecorPlaceCooldown = 0.55,
        UpgradeCooldown = 0.45,
        GiftOpenCooldown = 1.0,
        BoostCheckInterval = 2.5,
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
            ToggleAutoStock = "None",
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

        SquishyTrading = {
            AutoEnterEventWorld = false,
            OptimizeSquishyTrading = false,
            StrategyPreset = "Titanic + Gargantuan (Mythical Odaklı)",

            AutoTeleportBestArea = false,
            AutoBuyNextArea = false,
            AutoStockBooth = false,
            AutoFilterStockBoxes = true,
            SelectedStockBoxes = { "Mythical Box" },
            AutoUnstockFiltered = true,

            AutoUnlockSelectedBoxes = false,
            SelectedUnlockBoxes = { "Mythical Box" },

            AutoCombineSelectedBoxes = false,
            SelectedCombineBoxes = { "Basic Box", "Rare Box", "Epic Box", "Legendary Box" },

            AutoBuySelectedDecor = false,
            SmartDecorOnly = true,
            SelectedDecorTiers = { "Basic", "Rare", "Epic", "Legendary", "Mythical" },
            AutoPlaceBestDecor = false,

            AutoBuySelectedUpgrades = false,
            SelectedUpgrades = { "BoothSlots", "PadSpeed", "BoxDrops", "CoinYield", "CustomerFlow" },

            AutoUseSelectedBoosts = false,
            SelectedBoosts = { "CustomerRarity", "BoxDrops" },

            AutoOpenGifts = false,
            GiftOpenBatch = 8,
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
            OptimizeSquishyTrading = false,
            UltraCpuMode = false,
            Disable3DRendering = false,
            FpsCap = 0,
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
            Event = "Squishy Trading mağazasına girilmesi bekleniyor...",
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
            LastLevelBuyAt = 0,
            LastAreaBuyAt = 0,
            LastLockCheckAt = 0,
            LastStockCheckAt = 0,
            LastCombineAt = 0,
            LastDecorBuyAt = 0,
            LastDecorPlaceAt = 0,
            LastUpgradeAt = 0,
            LastGiftOpenAt = 0,
            LastBoostCheckAt = 0,
            LastTeleportBestAt = 0,
            LastEventEnterAt = 0,
        },
        Telemetry = {
            LevelsBought = 0,
            BoxesUnlocked = 0,
            BoxesCombined = 0,
            DecorBought = 0,
            GiftsOpened = 0,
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
