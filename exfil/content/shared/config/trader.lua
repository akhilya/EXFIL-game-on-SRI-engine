local TraderCfg = {}

TraderCfg.GunsmithStock = {
    { id = "pm", count = 1 },
    { id = "smg", count = 1 },
    { id = "shotgun", count = 1 },
    { id = "carbine", count = 1 },
    { id = "ak", count = 1 },
    { id = "armor_light", count = 1 },
    { id = "armor_kevlar", count = 1 },
    { id = "armor_heavy", count = 1 },
    { id = "ammo_918", count = 30 },
    { id = "ammo_545", count = 30 },
    { id = "ammo_12k", count = 12 },
}

TraderCfg.VendingStock = {
    { id = "bandage", count = 1 },
    { id = "tourniquet", count = 1 },
    { id = "painkillers", count = 1 },
    { id = "ai2", count = 1 },
    { id = "medkit", count = 1 },
    { id = "morphine", count = 1 },
    { id = "water_flask", count = 1 },
    { id = "energy_drink", count = 1 },
    { id = "val_food", count = 1 },
    { id = "ammo_918", count = 15 },
    { id = "ammo_545", count = 15 },
    { id = "ammo_12k", count = 6 },
}

TraderCfg.SellMultiplier = 0.6

TraderCfg.HubStations = {
    StationStash = { hint = "[E] Хранилище", action = "inventory" },
    StationInventory = { hint = "[E] Снаряжение", action = "inventory" },
    StationTrader = { hint = "[E] Торговец", action = "trader", mode = "gunsmith" },
    StationVending = { hint = "[E] Автомат с припасами", action = "trader", mode = "vending" },
    StationDeploy = { hint = "[E] В рейд", action = "deploy" },
    StationSettings = { hint = "[E] Настройки", action = "settings" },
    StationPause = { hint = "[E] Пауза / Выход", action = "pause" },
    StationMed = { hint = "[E] Медпункт", action = "med" },
    StationBed = { hint = "[E] Отдохнуть на койке", action = "bed" },
    StationRangeReset = { hint = "[E] Поднять мишени", action = "range_reset" },
}

return TraderCfg
