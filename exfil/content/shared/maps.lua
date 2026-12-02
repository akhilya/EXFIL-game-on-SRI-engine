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
    },
}
return Maps
