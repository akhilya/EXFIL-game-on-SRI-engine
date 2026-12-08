local UiCfg = {}

UiCfg.SlotCount = 24
UiCfg.PreviewSpinInterval = 0.08
UiCfg.HoverSfxCooldown = 0.065
UiCfg.DoubleClickWindow = 0.36
UiCfg.OpenActionGuard = 0.18

UiCfg.SlotLabels = {
    primary = "[1] ОСНОВНОЕ",
    secondary = "[2] ВТОРОЕ",
    armor = "БРОНЯ",
}

UiCfg.ItemTypeLabels = {
    weapon = "Оружие",
    ammo = "Патроны",
    medical = "Медицина",
    armor = "Броня",
    valuable = "Ценность",
}

UiCfg.RaidEndTitles = {
    extracted = "ЭВАКУАЦИЯ УСПЕШНА",
    dead = "ВЫ ПОГИБЛИ",
    mia = "ПРОПАЛ БЕЗ ВЕСТИ",
}

UiCfg.RaidEndSubs = {
    extracted = "Весь лут и экипировка доставлены в схрон",
    dead = "Снаряжение и собранный лут потеряны",
    mia = "Время рейда истекло — лут потерян",
}

UiCfg.EndHints = {
    extracted = "НАЖМИТЕ «ДАЛЕЕ» ИЛИ ENTER — ВЕРНУТЬСЯ В УБЕЖИЩЕ",
    dead = "НАЖМИТЕ «В УБЕЖИЩЕ» ИЛИ ENTER — ПОПРОБОВАТЬ СНОВА",
    mia = "НАЖМИТЕ «В УБЕЖИЩЕ» ИЛИ ENTER — ПОПРОБОВАТЬ СНОВА",
}

UiCfg.SettingsBounds = {
    sensitivity = { 0.3, 2.5 },
    fov = { 0.85, 1.2 },
    volume = { 0.0, 1.0 },
    musicVolume = { 0.0, 1.0 },
    sfxVolume = { 0.0, 1.0 },
}

UiCfg.MarkerLimits = {
    enemyMaxDist = 26.0,
    enemyLosDist = 22.0,
    beaconMaxDist = 65.0,
    beaconFullDist = 36.0,
    doorMaxDist = 7.5,
    doorFadeDist = 2.8,
    lootMaxDist = 8.5,
    lootFadeDist = 3.4,
    losDist = 2.2,
}

UiCfg.BannerTiming = {
    level = { fadeIn = 0.55, hold = 2.15, fadeOut = 0.90, sfx = "banner_level.wav", vol = 0.70, scope = "session" },
    interior = { fadeIn = 0.42, hold = 1.65, fadeOut = 0.72, sfx = "banner_interior.wav", vol = 0.62 },
    zone = { fadeIn = 0.42, hold = 1.55, fadeOut = 0.72, sfx = "banner_zone.wav", vol = 0.60 },
}

UiCfg.HubWings = {
    { id = "range", name = "СТРЕЛЬБИЩЕ", check = function(p) return p.x >= 4.7 end },
    { id = "arsenal", name = "АРСЕНАЛ И СХРОН", check = function(p) return p.x <= -4.4 end },
    { id = "lounge", name = "ЖИЛАЯ ЗОНА", check = function() return true end },
}

return UiCfg
