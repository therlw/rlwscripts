-- src/UI/Tabs/OptimizationTab.lua
-- Performans, FPS ve Bellek (RAM) Optimizasyonu Sekmesi

local OptimizationTab = {}

function OptimizationTab.Init(ctx)
    local Window = ctx.Window
    local UI = ctx.UI
    local Opt = ctx.States.Optimization
    local ST = ctx.States.SquishyTrading

    local Tab = Window:CreateTab({
        name = "Optimizasyon",
        icon = 93364949241311,
    })
    UI.OptimizationTab = Tab

    Tab:CreateSection({ name = "Ultra CPU & Çoklu Hesap Tasarrufu" })

    UI.createBoundToggle(Tab, {
        name = "Ultra CPU Tasarruf Modu (Sadece Event)",
        flag = "OptUltraCpuMode",
        value = Opt.UltraCpuMode,
        description = "Event dışı harita, 300+ gereksiz LocalScript, 85+ RenderStepped/Heartbeat bağlantısı, diğer oyuncular ve gereksiz GUI'leri kapatır (~%60+ CPU tasarrufu)",
    }, function()
        return Opt.UltraCpuMode
    end, function(v)
        Opt.UltraCpuMode = (v == true)
    end, function(v)
        if ctx.Optimizer and ctx.Optimizer.SetUltraCpuMode then
            ctx.Optimizer.SetUltraCpuMode(v == true)
        end
    end)

    UI.createBoundToggle(Tab, {
        name = "3D Render Kapat (Siyah Ekran / Min CPU)",
        flag = "OptDisable3DRendering",
        value = Opt.Disable3DRendering,
        description = "3D dünya çizimini tamamen kapatır; Hub arayüzü ve tüm farm/event işlemleri çalışmaya devam eder",
    }, function()
        return Opt.Disable3DRendering
    end, function(v)
        Opt.Disable3DRendering = (v == true)
    end, function(v)
        if ctx.Optimizer and ctx.Optimizer.SetDisable3DRendering then
            ctx.Optimizer.SetDisable3DRendering(v == true)
        end
    end)

    UI.createBoundDropdown(Tab, {
        name = "FPS Limiti (CPU Tasarrufu)",
        flag = "OptFpsCap",
        options = { "0", "10", "8", "6", "5", "3" },
        labels = {
            ["0"] = "Kapalı (Oyun Varsayılanı)",
            ["10"] = "10 FPS (Dengeli Çoklu Hesap)",
            ["8"] = "8 FPS (Düşük CPU)",
            ["6"] = "6 FPS (Çok Düşük CPU)",
            ["5"] = "5 FPS (Ultra Tasarruf — Önerilen)",
            ["3"] = "3 FPS (Ekstrem Tasarruf)",
        },
        value = tostring(Opt.FpsCap or 0),
        description = "setfpscap ile kare hızını düşürerek çoklu hesaplarda CPU yükünü ciddi oranda azaltır",
    }, function()
        return tostring(Opt.FpsCap or 0)
    end, function(v)
        Opt.FpsCap = tonumber(v) or 0
    end, function(v)
        if ctx.Optimizer and ctx.Optimizer.SetFpsCap then
            ctx.Optimizer.SetFpsCap(tonumber(v) or 0)
        end
    end)

    Tab:CreateDivider()
    Tab:CreateSection({ name = "Performans & Bellek Tasarrufu" })

    UI.OptOptimizeSTToggle = UI.createBoundToggle(Tab, {
        name = "Squishy Trading Alanını Optimize Et",
        flag = "OptOptimizeST",
        value = Opt.OptimizeSquishyTrading or ST.OptimizeSquishyTrading,
        description = "Etkinlikteki lambalar, su katmanları, diğer oyuncuların standları ve fazla efektleri temizler",
    }, function()
        return Opt.OptimizeSquishyTrading or ST.OptimizeSquishyTrading
    end, function(v)
        local enabled = (v == true)
        Opt.OptimizeSquishyTrading = enabled
        ST.OptimizeSquishyTrading = enabled
    end, function(v)
        if ctx.Optimizer and ctx.Optimizer.SetEnabled then
            ctx.Optimizer.SetEnabled(v == true)
        end
        if UI.OptimizeSTToggle and UI.OptimizeSTToggle.Set then
            pcall(function()
                UI.OptimizeSTToggle:Set(v == true, true)
            end)
        end
    end)

    UI.createBoundToggle(Tab, {
        name = "Kırılabilir Modelleri Gizle (Breakables)",
        flag = "OptDisableBreakables",
        value = Opt.DisableBreakablesModel,
        description = "Yerdeki paraların/sandıkların 3D modellerini gizler (farm çalışmaya devam eder)",
    }, function()
        return Opt.DisableBreakablesModel
    end, function(v)
        Opt.DisableBreakablesModel = (v == true)
    end, function(v)
        if ctx.Optimizer and ctx.Optimizer.SetDisableBreakablesModel then
            ctx.Optimizer.SetDisableBreakablesModel(v == true)
        end
    end)

    UI.createBoundToggle(Tab, {
        name = "Pet Modellerini Gizle (Pets)",
        flag = "OptDisablePets",
        value = Opt.DisablePetsRendering,
        description = "Sadece görsel petleri gizleyerek CPU ve GPU yükünü azaltır",
    }, function()
        return Opt.DisablePetsRendering
    end, function(v)
        Opt.DisablePetsRendering = (v == true)
    end, function(v)
        if ctx.Optimizer and ctx.Optimizer.SetDisablePetsRendering then
            ctx.Optimizer.SetDisablePetsRendering(v == true)
        end
    end)

    UI.createBoundToggle(Tab, {
        name = "Konfeti & Partikül Efektlerini Kapat",
        flag = "OptDisableConfetti",
        value = Opt.DisableConfettiRendering,
        description = "Kutu açılışı ve patlamalardaki konfeti/partikül efektlerini engeller",
    }, function()
        return Opt.DisableConfettiRendering
    end, function(v)
        Opt.DisableConfettiRendering = (v == true)
    end, function(v)
        if ctx.Optimizer and ctx.Optimizer.SetDisableConfettiRendering then
            ctx.Optimizer.SetDisableConfettiRendering(v == true)
        end
    end)

    UI.createBoundToggle(Tab, {
        name = "Genel Oyun Optimizasyonu (Potato Modu)",
        flag = "OptOptimizeGame",
        value = Opt.OptimizeGame,
        description = "Gölge, su yansıması ve PostEffect grafiklerini kapatıp maksimum FPS sağlar",
    }, function()
        return Opt.OptimizeGame
    end, function(v)
        Opt.OptimizeGame = (v == true)
    end, function(v)
        if ctx.Optimizer and ctx.Optimizer.SetOptimizeGame then
            ctx.Optimizer.SetOptimizeGame(v == true)
        end
    end)

    UI.createBoundToggle(Tab, {
        name = "Makine & Tüccar GUI'lerini Gizle",
        flag = "OptHideMachineGuis",
        value = Opt.HideMachineGuis ~= false,
        description = "Gidilen makine, tüccar, kakao ve yükseltme pencerelerinin ekranda açılmasını engeller",
    }, function()
        return Opt.HideMachineGuis ~= false
    end, function(v)
        Opt.HideMachineGuis = (v == true)
    end, function(v)
        if ctx.Optimizer and ctx.Optimizer.SetHideMachineGuis then
            ctx.Optimizer.SetHideMachineGuis(v == true)
        end
    end)

    return OptimizationTab
end

return OptimizationTab
