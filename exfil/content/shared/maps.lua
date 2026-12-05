local Maps = {
    zastava = {
        id = "zastava",
        name = "Застава",
        title = "ЗАСТАВА",
        scene = "game/scenes/zastava.scene.json",
        raidMinutes = 30,
        extracts = {
            { x = 0.0, z = -150.2, radius = 4.5, name = "Бункер возврата" },
        },
        zones = {
            { id = "bunker",       name = "БУНКЕР ВЫСАДКИ",          x =    0.0, z = -150.0, r = 18.0 },
            { id = "gas_station",  name = "ЮЖНАЯ ЗАПРАВКА",          x =   26.0, z =  -88.0, r = 24.0 },
            { id = "village",      name = "ЦЕНТРАЛЬНАЯ ДЕРЕВНЯ",     x =    0.0, z =   -4.0, r = 46.0 },
            { id = "cemetery",     name = "КЛАДБИЩЕ НА ХОЛМЕ",       x =  -95.0, z =   55.0, r = 34.0 },
            { id = "farm",         name = "ВОСТОЧНЫЙ ХУТОР",         x =   94.0, z =  -62.0, r = 32.0 },
            { id = "town",         name = "СЕВЕРО-ВОСТОЧНЫЙ ГОРОДОК", x =  90.0, z =   84.0, r = 42.0 },
            { id = "checkpoint",   name = "СЕВЕРНЫЙ БЛОКПОСТ",       x =    0.0, z =  126.0, r = 32.0 },
            { id = "west_forest",  name = "ЗАПАДНЫЙ ЛЕС",            x = -114.0, z =  -25.0, r = 52.0 },
        },
    },
    zavod = {
        id = "zavod",
        name = "Завод",
        title = "ЗАВОД",
        scene = "game/scenes/zavod.scene.json",
        raidMinutes = 30,
        extracts = {
            { x = -98.0, z = -94.0, radius = 4.5, name = "Бункер возврата" },
        },
        zones = {
            { id = "bunker",          name = "БУНКЕР ВЫСАДКИ",          x = -98.0, z = -94.0, r = 18.0 },
            { id = "sw_checkpoint",   name = "ЮГО-ЗАПАДНЫЙ БЛОКПОСТ",   x = -62.0, z = -62.0, r = 22.0 },
            { id = "terminal",        name = "КОНТЕЙНЕРНЫЙ ТЕРМИНАЛ",   x =  64.0, z = -58.0, r = 34.0 },
            { id = "settlement",      name = "РАБОЧИЙ ПОСЁЛОК",         x = -66.0, z =  62.0, r = 34.0 },
            { id = "factory",         name = "ЦЕНТРАЛЬНЫЙ ЗАВОД",       x =   2.0, z =   6.0, r = 48.0 },
            { id = "north_wasteland", name = "СЕВЕРНЫЙ ПУСТЫРЬ",         x =  28.0, z =  84.0, r = 34.0 },
        },
    },
}
return Maps
