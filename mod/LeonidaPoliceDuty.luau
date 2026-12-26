
-- LPD CENTRAL TICK MANAGER 0132

local LPD_handlers = {}
local LPD_tickErrors = {}
-- LPD FRAME CACHE 0250 : joueur et position lus une seule fois par image.
local LPD_frame = {learn = 0,
    set = {place = 1, refuse = 1, crime = 1, calls = 2, mute = true, hints = true, mph = false, bind = true, hands = 1, lapi = true, truck = "choix", voice = 1}}

local function LPD_register_tick(callback)
    if type(callback) == "function" then
        table.insert(LPD_handlers, callback)
    end
end

-- LPD UNLOAD MANAGER 0211 : VISE limite le nombre de nettoyages par mod.
local LPD_unloaders = {}
local function LPD_register_unload(callback)
    table.insert(LPD_unloaders, 1, callback)
end
vise.on_unload(function(reason)
    LPD_frame.ped, LPD_frame.x = nil, nil
    for _, callback in ipairs(LPD_unloaders) do
        local ok, err = pcall(callback, reason)
        if not ok then vise.log("[LPD 0211] Nettoyage : " .. tostring(err)) end
    end
end)
local LPD_KEYS = {
    Menu = "F5",
    Partner = "F3",
    Duty = "F4",
    Radio = "F8",
    Talk = "F1",
    Vehicle = "F2",
    Garage = "F12",
    Dismiss = "F11"
}
-- LPD INPUT 0260 : clavier, souris et toutes les manettes lues par VISE.
local LPD_pad = {
    kind = "clavier", action = "DPAD_RIGHT", menu = "DPAD_LEFT", key = "E",
    hold = {}, last = {}, wait = {}, scan = 0, guard = 0, age = 0
}
do
    local ok, saved = pcall(vise.storage.get, "commandes_0260")
    if ok and type(saved) == "table" then
        for _, name in ipairs({"action", "menu", "key"}) do
            if type(saved[name]) == "string" then LPD_pad[name] = saved[name] end
        end
    end
end
-- Nom du bouton selon la manette branchee.
function LPD_pad.label(button)
    local family = LPD_pad.family
    local sony = family == "dualsense" or family == "dualshock"
    local names = {
        DPAD_RIGHT = "Croix droite", DPAD_LEFT = "Croix gauche",
        DPAD_UP = "Croix haut", DPAD_DOWN = "Croix bas",
        BACK = if family == "dualsense" then "Create" elseif sony then "Share" elseif family == "nintendo" then "Moins" else "Affichage",
        LS = if sony then "L3" else "Stick gauche", RS = if sony then "R3" else "Stick droit",
        A = if sony then "Croix" elseif family == "nintendo" then "B" else "A",
        B = if sony then "Rond" elseif family == "nintendo" then "A" else "B"
    }
    return names[button] or button
end
function LPD_pad.actionName()
    return if LPD_pad.kind == "manette" then LPD_pad.label(LPD_pad.action) else LPD_pad.key
end
function LPD_pad.help()
    if LPD_pad.kind == "manette" then
        return "Croix : choisir | " .. LPD_pad.label("A") .. " : valider | " .. LPD_pad.label("B") .. " : retour"
    end
    return "Fleches | Entree | Retour | " .. LPD_KEYS.Menu
end
-- Vrai une seule fois quand le bouton est maintenu assez longtemps.
function LPD_pad.held(name, down, dt)
    if not down then
        LPD_pad.hold[name] = nil
        return false
    end
    local before = LPD_pad.hold[name] or 0
    LPD_pad.hold[name] = before + dt
    return before < 0.45 and before + dt >= 0.45
end
-- Appui, puis repetition si le bouton reste enfonce.
function LPD_pad.tap(button, dt, again)
    local down = vise.input.pad_is_down(button)
    local before = LPD_pad.last[button]
    LPD_pad.last[button] = down
    if not down then return false end
    if before == false then
        LPD_pad.wait[button] = 0.4
        return true
    end
    if before == nil or not again then return false end
    LPD_pad.wait[button] = (LPD_pad.wait[button] or 0.4) - dt
    if LPD_pad.wait[button] > 0 then return false end
    LPD_pad.wait[button] = 0.12
    return true
end
-- Dernier appareil utilise, controle 5 fois par seconde.
function LPD_pad.detect(dt)
    LPD_pad.scan += dt
    if LPD_pad.scan < 0.2 then return end
    LPD_pad.scan = 0
    LPD_pad.present = vise.input.pad_connected()
    local used = false
    if LPD_pad.present then
        for _, axis in ipairs({"LX", "LY", "RX", "RY", "LT", "RT"}) do
            if math.abs(vise.input.pad_axis(axis)) > 0.3 then used = true break end
        end
        if not used then
            for _, button in ipairs({"A", "B", "X", "Y", "DPAD_UP", "DPAD_DOWN", "DPAD_LEFT", "DPAD_RIGHT"}) do
                if vise.input.pad_is_down(button) then used = true break end
            end
        end
    end
    if used then
        LPD_pad.family = vise.input.pad_type()
        LPD_pad.kind = "manette"
        return
    end
    for _, key in ipairs({"W", "A", "S", "D", "Z", "Q", "UP", "DOWN", "ENTER", LPD_KEYS.Menu, LPD_KEYS.Duty, LPD_pad.key}) do
        if vise.input.is_down(key) then
            LPD_pad.kind = "clavier"
            return
        end
    end
end
-- Menu ouvert a la manette : le jeu ne recoit plus saut, melee, telephone...
-- Deplacement, camera, conduite et arme restent actifs.
local LPD_PAD_BLOCK = {
    0x4CF871D0, 0x0F39B3D4, 0x972F8D1E, 0xE8342FF2, 0x580C4473, 0xF1301666,
    0xD9D0E1C0, 0x8FFC75D6, 0xB2F377E8, 0xE30CD707, 0x06052D11, 0x7DCA9C75,
    0xB73BCA77, 0xF19BE385, 0x22E0F7E7, 0x9785CE13
}
function LPD_pad.block(dt, open)
    -- Saut et plongeon coupes menu ouvert, puis 0,3 s apres la fermeture.
    LPD_pad.jump = if open then 0.3 else (LPD_pad.jump or 0) - dt
    if LPD_pad.jump > 0 and vise.native.available() then
        for group = 0, 2 do
            pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", group, 0xD9D0E1C0, false)
            pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", group, 0x06052D11, false)
            pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", group, 0xDB096B85, false)
        end
    end
    if open and LPD_pad.kind == "manette" then LPD_pad.guard = 0.3 end
    if LPD_pad.guard <= 0 then return end
    LPD_pad.guard -= dt
    if not vise.native.available() then return end
    for _, action in ipairs(LPD_PAD_BLOCK) do
        if not pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, action, false) then return end
    end
end
local ui = vise.ui
local GameUI = require("game_ui")
local duty = false
local opened = false
local page = "main"
local selected = 1
local incident = nil
local status = "Hors service"
local completed = tonumber(vise.storage.get("completed")) or 0
local seconds = tonumber(vise.storage.get("service_seconds")) or 0
local nearest = nil
local nearestDistance = math.huge
local playerPosition = nil
local elapsed = 0
local mapRetry = 5
local mapReady = false

local mainRows = {
    {"Central radio", true},
    {"Patrouilles et interventions", true},
    {"Controles d'identite", false},
    {"Interpellations", false},
    {"Demande de renforts", false},
    {"Garage de police", false},
    {"Vestiaire", false},
    {"Commissariats et GPS", true},
    {"Rapports de service", true},
    {"Carriere et statistiques", true},
    {"Fin de service", true}
}

local function notify(message)
    status = message
    vise.log("[LPD] " .. message)
    -- Sous-titres centralises dans policeRadio
end

local function position()
    if LPD_frame.x then
        return {x=LPD_frame.x, y=LPD_frame.y, z=LPD_frame.z}
    end
    if not vise.native.available() then return nil end

    local ped = LPD_frame.ped
    if not ped then
        local ok, result = pcall(vise.native.call,
            "PLAYER::PLAYER_PED_ID", "->h")
        if not ok or not vise.native.handle_valid(result) then
            return nil
        end
        ped = result
        LPD_frame.ped = ped
    end

    local success, x, y, z = pcall(vise.native.call,
        "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)

    if success and type(x) == "number"
        and type(y) == "number"
        and type(z) == "number" then
        LPD_frame.x, LPD_frame.y, LPD_frame.z = x, y, z
        return {x=x, y=y, z=z}
    end

    return nil
end

local function dist(a,b)
    return math.sqrt(
        (a.x-b.x)^2 +
        (a.y-b.y)^2 +
        (a.z-b.z)^2
    )
end

local builtinStations = {
    {id=1,name="Key Lento Police Department",kind="police",coords={x=-2770.49,y=-6238.07,z=3.83}},
    {id=2,name="Southwind Coast Guard",kind="police",coords={x=-6233.28,y=-6804.36,z=3.03}},
    {id=3,name="Watson Bay Police Department",kind="police",coords={x=-4980.97,y=-3367.13,z=4.10}},
    {id=4,name="Mariana County Sheriff",kind="sheriff",coords={x=-3979.07,y=-2426.96,z=26.52}},
    {id=5,name="Hamlet Police Department",kind="police",coords={x=-2662.40,y=-3541.31,z=10.45}},
    {id=6,name="Vice City Police Department",kind="police",coords={x=-1258.06,y=-1411.74,z=5.77}},
    {id=7,name="Vice Beach Police Department",kind="police",coords={x=1365.71,y=2570.95,z=2.76}},
    {id=8,name="Vice Dale Police Department",kind="police",coords={x=-789.94,y=805.98,z=5.73}},
    {id=9,name="Capri Police Department",kind="police",coords={x=-7016.44,y=198.65,z=9.41}},
    {id=10,name="Port Gellhorn Police Department",kind="police",coords={x=-6223.21,y=3121.08,z=6.24}},
    {id=11,name="Ambrosia Police Department",kind="police",coords={x=-2829.43,y=4280.30,z=23.83}},
    {id=12,name="Leonard County Sheriff",kind="sheriff",coords={x=144.16,y=4118.10,z=4.77}},
    {id=13,name="Leonida Highway Patrol",kind="police",coords={x=-2528.60,y=7932.30,z=25.18}}
}

local stationBlips = {}
local stationRetry = 0
local stationLooks = {attempted = false}
local function stationStyle(kind)
    if not stationLooks.attempted then
        stationLooks.attempted = true
        local g = vise.gameui
        local bridge = type(g) == "table" and g.map or nil
        local function say(msg)
            vise.log("[LPD 131 MAP] "..msg)
        end
        if type(g) == "table" and type(g.status) == "function" then
            local ok, status = pcall(g.status)
            say("Status="..tostring(status))
        end
        if type(bridge) ~= "table" then
            say("API native map absente")
            return nil
        end
        stationLooks.bridge = bridge
        local function request(fn, name, opts, label)
            if type(fn) ~= "function" then
                say(label.." : fonction absente")
                return nil
            end
            local ok, value, err = pcall(fn, name, opts)
            say(label.." : "..tostring(value).." / "..tostring(err))
            if ok and type(value) == "number" and value ~= 0 then return value end
            return nil
        end
        local star = {
            ".......#.......", ".......#.......", "......###......",
            "......###......", ".....#####.....", "###############",
            ".#############.", "..###########..", "...#########...",
            "....#######....", "....#######....", "...#########...",
            "...###...###...", "..##.......##..", "..#.........#.."
        }
        local function make(kindName, r, g, b, rim)
            local pixels = {}
            local dark = string.char(r,g,b,255)
            local light = string.char(247,221,145,255)
            for _, row in ipairs(star) do
                local line = {}
                for i = 1, #row do
                    line[i] = string.rep(if string.sub(row,i,i) == "#" then light else dark,4)
                end
                pixels[#pixels+1] = string.rep(table.concat(line),4)
            end
            local name = "lpd_131_"..kindName
            local rgba = table.concat(pixels)
            local sprite = request(bridge.sprite_add, name, {
                rgba=rgba, width=60, height=60, shape="shield",
                fit="inside", rim=8, rim_color=rim, ground=r*65536+g*256+b
            },kindName.." sprite")
            if not sprite then return nil end
            local style = request(bridge.style_add, name, {
                parent=0x85C4987B, sprite=sprite, sprite_color=0xFFFFFF
            },kindName.." style")
            if not style then
                style = request(bridge.style_add, name, {
                    parent=0xFA79D23F, sprite=sprite, sprite_color=0xFFFFFF
                },kindName.." style secours")
            end
            return {sprite=sprite, style=style}
        end
        stationLooks.police = make("police",20,42,76,0xC2D8F3)
        stationLooks.sheriff = make("sheriff",49,60,37,0xDBB96D)
        say("Ecussons police="..tostring(stationLooks.police~=nil)
            .." sheriff="..tostring(stationLooks.sheriff~=nil))
    end
    return stationLooks[kind]
end
LPD_register_unload(function(reason)
    if reason == "shutdown" then return end
    for id, blip in pairs(stationBlips) do
        pcall(GameUI.remove_blip, blip)
        stationBlips[id] = nil
    end
    local bridge = stationLooks.bridge
    if bridge then
        for _, kind in ipairs({"police","sheriff"}) do
            local look = stationLooks[kind]
            if look then
                if look.style then pcall(bridge.style_remove, look.style) end
                if look.sprite then pcall(bridge.sprite_remove, look.sprite) end
            end
        end
    end
end)

local function stations()
    return builtinStations
end

local function initMap()
    if not vise.native.available() then return end
    local count = 0
    -- Icone choisie dans les reglages : un symbole du jeu, sans image ajoutee.
    if stationLooks.own == nil then
        local ok, saved = pcall(vise.storage.get, "icone_143")
        stationLooks.own = if ok and type(saved) == "table" and (type(saved.style) == "number" or type(saved.sprite) == "number") then saved else false
    end
    local own = stationLooks.own or nil
    for _, s in ipairs(builtinStations) do
        if not stationBlips[s.id] then
            local look = if own then nil else stationStyle(s.kind)
            local ok, id, err
            local mode = "style"
            if look and look.style then
                ok, id, err = pcall(GameUI.blip, {coords=s.coords, style=look.style})
            end
            if (not ok or type(id)~="number" or id==0) and look and look.sprite then
                mode = "sprite"
                ok, id, err = pcall(GameUI.blip, {coords=s.coords, style=0x85C4987B, sprite=look.sprite})
            end
            if not ok or type(id)~="number" or id==0 then
                mode = if own then "choisie" else "ancien"
                ok, id, err = pcall(GameUI.blip, {
                    coords=s.coords, style=if own and own.style then own.style else 0x85C4987B,
                    sprite=if own then own.sprite else nil,
                    color=if own and own.style then nil elseif s.kind=="sheriff" then 0x96085F9C else 0x41DD2EAF, scale=1.0
                })
                if own and (not ok or type(id)~="number" or id==0) then own, stationLooks.own = nil, false end
            end
            if ok and type(id)=="number" and id~=0 then
                stationBlips[s.id] = id
                vise.log("[LPD 131 MAP] "..s.name.." mode="..mode)
            else
                vise.log("[LPD MAP] ERROR: "..s.name.." "..tostring(err or id))
            end
        end
        if stationBlips[s.id] then count += 1 end
    end
    mapReady = count == #builtinStations
    vise.log("[LPD MAP] Stations: "..count.."/13")
end
local function updateNearest()
    playerPosition = position()
    nearest = nil
    nearestDistance = math.huge

    if not playerPosition then return end

    for _, station in ipairs(stations()) do
        local d = dist(playerPosition, station.coords)

        if d < nearestDistance then
            nearest = station
            nearestDistance = d
        end
    end
end

local function startDuty()
    if duty then return end

    updateNearest()

    if not nearest or nearestDistance > 15 then
        pcall(vise.subtitle.show,"LPD : rejoignez l'icone verte d'un commissariat",5000)
        notify("Rejoignez un commissariat enregistre")
        return
    end

    duty = true
    opened = true
    page = "main"
    selected = 1

    notify("Prise de service - Officier LPD-001")
end

local function saveStats()
    vise.storage.set("completed", completed)
    vise.storage.set("service_seconds", seconds)
end

local function endDuty()
    duty = false
    opened = false
    incident = nil
    saveStats()
    notify("Fin de service")
end

local function newPatrol()
    if incident then
        notify("Une intervention est deja active")
        return
    end

    local p = position()
    if not p then return end

    incident = {
        x=p.x+150,
        y=p.y+100,
        z=p.z
    }

    local ok, err = GameUI.map.destination.set_coords(incident)

    if ok then
        notify("Patrouille : destination GPS definie")
    else
        notify("Patrouille : GPS indisponible")
        vise.log(tostring(err))
    end
end

local function finishPatrol()
    local p = position()

    if incident and p and dist(p,incident) < 25 then
        completed += 1
        incident = nil
        saveStats()
        notify("Intervention terminee")
    else
        notify("Rejoignez le secteur indique")
    end
end

local function rows()
    if page == "main" then
        return mainRows
    elseif page == "radio" then
        return {
            {"Disponible pour intervention", true},
            {"Demander une patrouille", true},
            {"Retour", true}
        }
    elseif page == "patrol" then
        return {
            {"Nouvelle intervention", true},
            {"Terminer intervention", true},
            {"Retour", true}
        }
    elseif page == "stations" then
        local result = {}
        for _, station in ipairs(stations()) do
            table.insert(result,{station.name,true})
        end
        table.insert(result,{"Retour",true})
        return result
    elseif page == "reports" then
        return {
            {"Interventions terminees : "..completed,false},
            {"Temps de service : "..math.floor(seconds/60).." min",false},
            {"Retour",true}
        }
    elseif page == "career" then
        return {
            {"Matricule : LPD-001",false},
            {"Grade : Officier I",false},
            {"Interventions : "..completed,false},
            {"Retour",true}
        }
    end
    return mainRows
end

local function changePage(name)
    page = name
    selected = 1
end

local function activate()
    local current = rows()[selected]
    if not current or not current[2] then return end

    if current[1] == "Retour" then
        changePage("main")
        return
    end

    if page == "main" then
        if selected == 1 then changePage("radio")
        elseif selected == 2 then changePage("patrol")
        elseif selected == 8 then changePage("stations")
        elseif selected == 9 then changePage("reports")
        elseif selected == 10 then changePage("career")
        elseif selected == 11 then endDuty()
        end
    elseif page == "radio" then
        if selected == 1 then
            notify("Officier disponible")
        elseif selected == 2 then
            newPatrol()
        end
    elseif page == "patrol" then
        if selected == 1 then newPatrol()
        elseif selected == 2 then finishPatrol()
        end
    elseif page == "stations" then
        local station = stations()[selected]
        if station and duty then
            local ok, err =
                GameUI.map.destination.set_coords(station.coords)

            if ok then
                notify("GPS : "..station.name)
            else
                notify("GPS indisponible")
                vise.log(tostring(err))
            end
        end
    end
end

-- Deplace le curseur en sautant les lignes inactives.
function LPD_pad.move(step)
    local list = rows()
    if #list == 0 then return end
    for _ = 1, #list do
        selected = (selected - 1 + step) % #list + 1
        if list[selected][2] then return end
    end
end

LPD_register_tick(function(dt)
    stationRetry += dt
    if not mapReady and stationRetry >= 10 then
        stationRetry = 0
        if position() then
            initMap()
        end
    end

    if mapReady then
        GameUI.update()
    end

    

    if vise.input.just_pressed(LPD_KEYS.Duty) then
        startDuty()
    end

    LPD_pad.detect(dt)
    if duty then LPD_pad.block(dt, opened) end

    local padMenu = duty and LPD_pad.present and vise.input.pad_is_down(LPD_pad.menu)
    if (vise.input.just_pressed(LPD_KEYS.Menu) or LPD_pad.held("menu", padMenu == true, dt)) and duty then
        opened = not opened
        LPD_pad.last = {}
    end

    if duty and opened then
        local padUp, padDown, padOk, padBack = false, false, false, false
        if LPD_pad.present then
            padUp = LPD_pad.tap("DPAD_UP", dt, true)
            padDown = LPD_pad.tap("DPAD_DOWN", dt, true)
            padOk = LPD_pad.tap("A", dt)
            padBack = LPD_pad.tap("B", dt)
        end

        if vise.input.just_pressed("UP") or padUp then
            LPD_pad.move(-1)
        elseif vise.input.just_pressed("DOWN") or padDown then
            LPD_pad.move(1)
        elseif vise.input.just_pressed("ENTER") or padOk then
            activate()
        elseif vise.input.just_pressed("BACKSPACE") or padBack then
            if page == "main" then
                opened = false
            else
                changePage(LPD_pad.parent and LPD_pad.parent[page] or "main")
            end
        end
    end

    elapsed += dt

    if elapsed >= 1 then
        if duty then seconds += elapsed end
        elapsed = 0
        updateNearest()
    end
end)

local function text(x,y,value,r,g,b)
    ui.draw_text(x,y,tostring(value),r,g,b,1)
end

local LPD_panel = {time = 0}
ui.on_hud(function()
    if duty and not opened and LPD_frame.hint then
        ui.draw_rect(25,635,650,32,0.06,0.04,0.10,0.80)
        ui.draw_rect(25,635,4,32,0.47,0.90,0.77,1)
        ui.draw_text(40,642,LPD_frame.hint,1,1,1,1)
    end
    if not duty or not opened then return end

    local now = vise.time.clock()
    if not LPD_panel.list or LPD_panel.page ~= page or LPD_pad.refresh or now - LPD_panel.time > 0.2 then
        LPD_pad.refresh = false
        LPD_panel.list, LPD_panel.page, LPD_panel.time = rows(), page, now
    end
    local list = LPD_panel.list
    local first = math.max(1, selected-9)
    local last = math.min(#list,first+9)

    local x,y,w = 25,70,410
    local height = 220+(last-first+1)*29

    ui.draw_rect(x,y,w,height,0.07,0.04,0.11,0.96)

    ui.draw_rect(x,y,w/3,5,1,0.68,0.51,1)
    ui.draw_rect(x+w/3,y,w/3,5,1,0.42,0.65,1)
    ui.draw_rect(x+2*w/3,y,w/3,5,0.65,0.48,0.96,1)

    text(x+18,y+20,"LEONIDA POLICE DUTY",1,0.48,0.68)
    text(x+18,y+43,"BETA 1.4.11 | PATROUILLE",1,0.68,0.51)

    ui.draw_rect(x+12,y+68,w-24,53,0.17,0.10,0.23,1)

    text(x+22,y+76,"LPD-001 | " .. (LPD_frame.grade or "OFFICIER I"),1,1,1)
    text(x+22,y+99,"EN SERVICE",0.47,0.90,0.77)

    text(x+18,y+132,string.sub(status,1,55),1,0.68,0.51)

    for i=first,last do
        local row = list[i]
        local ry = y+160+(i-first)*29

        if i == selected then
            ui.draw_rect(x+12,ry,w-24,26,1,0.55,0.73,1)
            text(x+23,ry+5,"> "..row[1],0.10,0.05,0.15)
        else
            ui.draw_rect(x+12,ry,w-24,26,0.14,0.09,0.20,1)

            if row[2] then
                text(x+23,ry+5,row[1],0.92,0.86,1)
            else
                text(x+23,ry+5,row[1].." [--]",0.46,0.42,0.52)
            end
        end
    end

    text(x+18,y+height-42,
        LPD_pad.help(),0.70,0.55,1)

    text(x+18,y+height-20,
        "BY VICELAGON",1,0.48,0.68)
end)

vise.log("[LPD] Alpha 0.9 Police Stations chargee")





-- LPD SAFE ZONES 010

local safeRadius = 50
local safeTimer = 0
local safeActive = false

local radioEnabled = true
local radioMessage = nil
local radioDuration = 0
local radioHistory = {}

local subtitle0173 = nil

local function policeRadio(message)
    if not duty then
        radioMessage = nil
        radioDuration = 0
        return
    end
    if radioEnabled then

        if subtitle0173 then
            pcall(vise.subtitle.clear,subtitle0173)
        end

        local ok,id = pcall(
            vise.subtitle.show,
            "CENTRAL LPD : " .. message,5000)

        if ok and type(id) == "number" and id ~= 0 then
            subtitle0173 = id
        else
            subtitle0173 = nil
        end
    end
    radioMessage = message
    radioDuration = 7

    table.insert(radioHistory, message)

    if #radioHistory > 30 then
        table.remove(radioHistory, 1)
    end

    vise.log("[LPD RADIO FR] " .. message)
end

local originalNotify = notify

notify = function(message)
    originalNotify(message)
    policeRadio(message)
end

LPD_register_tick(function(dt)
    radioDuration = math.max(0, radioDuration-dt)

    if vise.input.just_pressed(LPD_KEYS.Radio) then
        radioEnabled = not radioEnabled

        if not radioEnabled then
            radioMessage = nil
            radioDuration = 0

            if subtitle0173 then
                pcall(vise.subtitle.clear,subtitle0173)
                subtitle0173 = nil
            end
        end

        vise.log("[LPD RADIO] Active: " ..
            tostring(radioEnabled))
    end

    safeTimer += dt

    if safeTimer < 0.5 then return end
    safeTimer = 0

    if not vise.native.available() then return end

    local p = position()
    if not p then return end

    local station = nil

    for _, s in ipairs(builtinStations) do
        if dist(p,s.coords) <= safeRadius then
            station = s
            break
        end
    end

    if station and duty then
        local ok, ped = pcall(
            vise.native.call,
            "PLAYER::PLAYER_PED_ID", "->h")

        if not ok or not vise.native.handle_valid(ped) then
            return
        end

        local cleared, err = pcall(
            vise.native.call,
            "PLAYER::CLEAR_PLAYER_WANTED_LEVEL",
            "h->", ped)

        if not cleared then
            if not safeActive then
                vise.log("[LPD SAFE] " .. tostring(err))
            end
            return
        end

        if not safeActive then
            safeActive = true

            policeRadio(
                "Central : vous entrez dans une zone securisee.")

            vise.log("[LPD SAFE] " .. station.name)
        end

    elseif safeActive then
        safeActive = false

        policeRadio(
            "Central : vous quittez la zone securisee.")
    end
end)

ui.on_hud(function()
    if not duty or not radioEnabled then return end
    if radioDuration <= 0 then return end
    if not radioMessage then return end

    local x,y,w = 25,560,650

    ui.draw_rect(x,y,w,65,0.06,0.04,0.10,0.88)
    ui.draw_rect(x,y,4,65,1,0.45,0.68,1)

    ui.draw_text(
        x+15,y+9,
        "CENTRAL RADIO - LEONIDA",
        1,0.72,0.48,1)

    ui.draw_text(
        x+15,y+35,
        radioMessage,
        1,1,1,1)
end)

policeRadio("Central LPD : systeme radio operationnel.")

vise.log("[LPD] Alpha 0.10.1 Radio FR chargee")


-- ALPHA 0.11 EXPERIMENTAL LOCKER

local originalPed = nil
local originalMale = nil
local returnTicks = 0
local morphDisabled = false
local closestBuffer = buffer.create(16)

local function currentPed()
    if LPD_frame.ped then return LPD_frame.ped end
    local ok, ped = pcall(vise.native.call,
        "PLAYER::PLAYER_PED_ID", "->h")

    if ok and vise.native.handle_valid(ped) then
        LPD_frame.ped = ped
        return ped
    end
    return nil
end

local function pedMale(ped)
    local ok, male = pcall(vise.native.call,
        "PED::IS_PED_MALE", "h->b", ped)

    if ok and type(male) == "boolean" then
        return male
    end
    return nil
end

local function atStation()
    updateNearest()
    return nearest ~= nil and nearestDistance <= 25
end

local function switchPed(ped)
    local ok, result = pcall(vise.native.call,
        "PLAYER::_CHANGE_PLAYER_TO_PED",
        "i32,h,b,b,b->b",
        0, ped, false, false, false)
    LPD_frame.ped, LPD_frame.x = nil, nil

    vise.log("[LPD PED] " .. tostring(result))

    return ok and result == true
end

local function findOfficer(me)
    local p = position()
    if not p then return nil end

    for i = 0, 7 do
        local angle = i * math.pi / 4
        local x = p.x + math.cos(angle)*5
        local y = p.y + math.sin(angle)*5

        buffer.fill(closestBuffer,0,0)

        local ok, found = pcall(vise.native.call,
            "PED::GET_CLOSEST_PED",
            "v3,f32,b,b,buf,b,b,b,i32->b",
            x,y,p.z,4,
            true,false,closestBuffer,
            false,false,true,6)

        if not ok then
            morphDisabled = true
            vise.log("[LPD PED] " .. tostring(found))
            return nil
        end

        if found == true then
            local ped = buffer.readstring(
                closestBuffer,0,16)

            if ped ~= me and ped ~= LPD_frame.preview and
                vise.native.handle_valid(ped) then

                local copOk, cop = pcall(
                    vise.native.call,
                    "PED::_IS_PED_A_COP",
                    "h->b",ped)

                if copOk and cop == true and
                    pedMale(ped) == originalMale then
                    return ped
                end
            end
        end
    end

    return nil
end

local function equipOfficer()
    if morphDisabled or originalPed then
        notify("Transformation indisponible")
        return
    end

    if not atStation() then
        notify("Rejoignez le vestiaire du commissariat")
        return
    end

    local me = currentPed()
    if not me or originalMale == nil then
        notify("Personnage non reconnu")
        return
    end

    if pedMale(me) ~= originalMale then
        notify("Personnage different de la prise de service")
        return
    end

    local cop = findOfficer(me)

    if not cop then
        notify("Aucun policier compatible a proximite")
        return
    end

    local ok1 = pcall(vise.native.call,
        "ENTITY::SET_ENTITY_AS_MISSION_ENTITY",
        "h,b,b->",me,true,true)

    local ok2 = pcall(vise.native.call,
        "ENTITY::SET_ENTITY_AS_MISSION_ENTITY",
        "h,b,b->",cop,true,true)

    if not ok1 or not ok2 then
        notify("Protection des personnages impossible")
        return
    end

    originalPed = me

    if switchPed(cop) then
        notify("PED policier actif - Ne sauvegardez pas")
    else
        morphDisabled = true
        notify("Echec du changement - Rechargez la partie")
    end
end

local function restoreOfficer()
    if not originalPed then return end
    if returnTicks > 0 then return end

    if not vise.native.handle_valid(originalPed) then
        notify("Retour impossible - Rechargez la sauvegarde")
        return
    end

    if currentPed() == originalPed then
        originalPed = nil
        return
    end

    local p = position()
    if not p then return end

    local ok = pcall(vise.native.call,
        "ENTITY::SET_ENTITY_COORDS_NO_OFFSET",
        "h,v3,b,b,b,f32->",
        originalPed,p.x,p.y,p.z+0.05,
        false,false,false,0.0)

    if not ok then
        notify("Restauration impossible")
        return
    end

    returnTicks = 3
end

local previousStart = startDuty

startDuty = function()
    if duty then return end

    local ped = currentPed()

    originalMale = if ped then pedMale(ped) else nil

    previousStart()
end

local previousEnd = endDuty

endDuty = function()
    if originalPed then
        restoreOfficer()
        notify("Restauration en cours - Revalidez la fin de service")
        return
    end

    previousEnd()
    originalMale = nil
end

mainRows[7][2] = true

local previousRows = rows

rows = function()
    if page == "locker" then
        return {
            {"VESTIAIRE DU PERSONNEL",false},
            {"PED policier masculin",
                originalMale == true and
                originalPed == nil and not morphDisabled},
            {"PED policier feminin",
                originalMale == false and
                originalPed == nil and not morphDisabled},
            {"Restaurer le personnage original",
                originalPed ~= nil},
            {"Retour",true}
        }
    end

    return previousRows()
end

local previousActivate = activate

activate = function()
    if page == "main" and selected == 7 then
        changePage("locker")
        return
    end

    if page == "locker" then
        local row = rows()[selected]

        if not row or not row[2] then return end

        if selected == 2 or selected == 3 then
            equipOfficer()
        elseif selected == 4 then
            restoreOfficer()
        elseif selected == 5 then
            changePage("main")
        end

        return
    end

    previousActivate()
end

LPD_register_tick(function()
    if returnTicks <= 0 then return end

    returnTicks -= 1

    if returnTicks == 0 and originalPed then
        if vise.native.handle_valid(originalPed)
            and switchPed(originalPed) then

            originalPed = nil
            notify("Personnage original restaure")
        else
            notify("Retour impossible - Rechargez la sauvegarde")
        end
    end
end)

vise.log("[LPD] Alpha 0.11.0 Vestiaire experimental charge")




-- LPD ALPHA 0.12.2

morphDisabled = false

local phoneError = false

table.insert(mainRows, {
    "Protection du mode histoire", true
})

local oldRows0122 = rows

rows = function()
    if page == "protection0122" then
        return {
            {"Telephone : blocage experimental",false},
            {"Sauvegarde auto : autorisee",false},
            {"Sauvegarde manuelle : autorisee",false},
            {"PED policier : disponible",false},
            {"Retour",true}
        }
    end

    return oldRows0122()
end

local oldActivate0122 = activate

activate = function()
    if page == "main" then
        local row = rows()[selected]

        if row and row[1] == "Protection du mode histoire" then
            changePage("protection0122")
            return
        end
    end

    if page == "protection0122" then
        local row = rows()[selected]

        if row and row[1] == "Retour" then
            changePage("main")
        end

        return
    end

    oldActivate0122()
end

-- Telephone et selection du personnage

LPD_register_tick(function()
    if not duty then return end
    if not vise.native.available() then return end

    local ok, err = pcall(function()
        for group = 0, 2 do
            vise.native.call(
                "PAD::DISABLE_CONTROL_ACTION",
                "i32,u32,b->",
                group,0x4CF871D0,false
            )

            vise.native.call(
                "PAD::DISABLE_CONTROL_ACTION",
                "i32,u32,b->",
                group,0x972F8D1E,false
            )
        end
    end)

    if not ok and not phoneError then
        phoneError = true
        vise.log("[LPD PHONE] " .. tostring(err))
        notify("Protection telephone indisponible")
    end
end)

vise.log("[LPD] Alpha 0.12.2 chargee")
vise.log("[LPD] PED autorises selon personnage")
vise.log("[LPD] Sauvegardes non verrouillees")


-- LPD PARTNER 0123

local partner = nil
local partnerGroup = nil
local partnerLeader = nil
local partnerWaiting = false
local partnerTimer = 0

local function partnerCall(name, sig, ...)
    local ok, result = pcall(
        vise.native.call,name,sig,...)

    if not ok then
        vise.log("[LPD PARTNER] " ..
            name .. ": " .. tostring(result))
    end

    return ok,result
end

local function dismissPartner()
    if not partner then return end

    if vise.native.handle_valid(partner) then
        local ok = partnerCall(
            "PED::REMOVE_PED_FROM_GROUP",
            "h->",partner)

        if not ok then
            notify("Impossible de liberer le collegue")
            return
        end
    end

    partner = nil
    partnerGroup = nil
    partnerLeader = nil
    partnerWaiting = false

    notify("Collegue : bonne fin de service.")
end

local function recruitPartner()
    if not duty then return end

    if partner then
        notify("Vous avez deja un collegue")
        return
    end

    local me = currentPed()
    if not me then return end

    local cop = findOfficer(me)

    if not cop or cop == originalPed then
        notify("Aucun officier compatible a proximite")
        return
    end

    local ok,group = partnerCall(
        "PED::GET_PED_GROUP_INDEX",
        "h->h",me)

    if not ok or not vise.native.handle_valid(group) then
        notify("Groupe du joueur indisponible")
        return
    end

    local existsOk,exists = partnerCall(
        "PED::DOES_GROUP_EXIST",
        "h->b",group)

    if not existsOk or exists ~= true then
        notify("Groupe de patrouille indisponible")
        return
    end

    local joined = partnerCall(
        "PED::SET_PED_AS_GROUP_MEMBER",
        "h,h->",cop,group)

    if not joined then
        notify("Recrutement impossible")
        return
    end

    partner = cop
    partnerGroup = group
    partnerLeader = me
    partnerWaiting = false

    notify("Collegue : je suis pret a patrouiller.")
end

local function waitPartner()
    if not partner then return end

    local ok = partnerCall(
        "PED::REMOVE_PED_FROM_GROUP",
        "h->",partner)

    if ok then
        partnerWaiting = true
        notify("Collegue : je reste ici.")
    end
end

local function followPartner()
    if not partner then return end

    if not vise.native.handle_valid(partner) then
        dismissPartner()
        return
    end

    local ok = partnerCall(
        "PED::SET_PED_AS_GROUP_MEMBER",
        "h,h->",partner,partnerGroup)

    if ok then
        partnerWaiting = false
        notify("Collegue : compris, je te suis.")
    end
end

table.insert(mainRows,{
    "Coequipier de patrouille",true
})

local partnerRowsPrevious = rows

rows = function()
    if page == "partner0123" then
        return {
            {
                if partner then
                    "Collegue : recrute"
                else
                    "Collegue : aucun",
                false
            },
            {"Recruter un officier",partner == nil},
            {"Patrouiller ensemble",partner ~= nil},
            {"Attendre ici",partner ~= nil and not partnerWaiting},
            {"Reprendre la patrouille",partner ~= nil and partnerWaiting},
            {"Discuter avec le collegue",partner ~= nil},
            {"Renvoyer le collegue",partner ~= nil},
            {"Microphone : non integre",false},
            {"Retour",true}
        }
    end

    return partnerRowsPrevious()
end

local partnerActivatePrevious = activate

activate = function()
    local row = rows()[selected]

    if page == "main" and row and
        row[1] == "Coequipier de patrouille" then

        changePage("partner0123")
        return
    end

    if page == "partner0123" then
        if not row or not row[2] then return end

        if selected == 2 then
            recruitPartner()
        elseif selected == 3 then
            followPartner()
        elseif selected == 4 then
            waitPartner()
        elseif selected == 5 then
            followPartner()
        elseif selected == 6 then
            local replies = {
                "Collegue : secteur calme pour le moment.",
                "Collegue : restons vigilants.",
                "Collegue : je surveille les alentours.",
                "Collegue : pret pour le prochain appel."
            }

            notify(replies[math.random(1,#replies)])
        elseif selected == 7 then
            dismissPartner()
        elseif selected == 9 then
            changePage("main")
        end

        return
    end

    partnerActivatePrevious()
end

local partnerEndPrevious = endDuty

endDuty = function()
    if partner then
        dismissPartner()
        if partner then return end
    end

    partnerEndPrevious()
end

local partnerEquipPrevious = equipOfficer

equipOfficer = function()
    if partner then
        notify("Renvoyez votre collegue avant de changer de PED")
        return
    end

    partnerEquipPrevious()
end

LPD_register_tick(function(dt)
    if duty and false then
        recruitPartner()
    end

    partnerTimer += dt

    if partnerTimer < 0.5 then return end
    partnerTimer = 0

    if not partner then return end

    if not vise.native.handle_valid(partner) then
        partner = nil
        partnerGroup = nil
        partnerLeader = nil
        partnerWaiting = false

        notify("Collegue perdu")
        return
    end

    if not duty or currentPed() ~= partnerLeader then
        dismissPartner()
    end
end)

vise.log("[LPD] Alpha 0.12.3 Partner Update chargee")


-- LPD CUMULATIVE 0125

local taskTimer = 0
local orderTimer = 0
local talkTimer = 0
local talkDelay = 45
local talkEnabled = true
local accessEnabled = true
local lastOrder = ""
local nativeErrors = {}

local function patrolCall(name,sig,...)
    if nativeErrors[name] then
        return false,nil
    end

    local ok,result = pcall(
        vise.native.call,name,sig,...)

    if not ok then
        nativeErrors[name] = true
        vise.log("[LPD 0125] " ..
            name .. " : " .. tostring(result))
    end

    return ok,result
end

local function valid0125(entity)
    return entity ~= nil and
        vise.native.handle_valid(entity)
end

local function partnerConversation()
    if not duty or not partner then return end

    local messages = {
        "Collegue : je surveille les alentours.",
        "Collegue : secteur calme pour le moment.",
        "Collegue : restons vigilants.",
        "Collegue : on continue notre patrouille.",
        "Collegue : je reste avec toi.",
        "Collegue : disponibles pour le central."
    }

    notify(messages[math.random(1,#messages)])
end

local function updatePatrolPartner()
    if not partner or partnerWaiting then
        lastOrder = ""
        return
    end

    if not valid0125(partner) then return end

    local me = currentPed()

    if not valid0125(me) then return end
    if me ~= partnerLeader then return end

    local ok,vehicle = patrolCall(
        "PED::GET_VEHICLE_PED_IS_USING",
        "h,b->h",me,false)

    local pok,pvehicle = patrolCall(
        "PED::GET_VEHICLE_PED_IS_USING",
        "h,b->h",partner,false)

    if not ok or not pok then return end

    if valid0125(vehicle) then

        if pvehicle == vehicle then
            lastOrder = "passenger"
            return
        end

        local order = "enter:" .. tostring(vehicle)

        if lastOrder ~= order or orderTimer >= 15 then

            local seatOk,free = patrolCall(
                "VEHICLE::IS_VEHICLE_SEAT_FREE",
                "h,i32->b",vehicle,0)

            if seatOk and free == true then

                local sent = patrolCall(
                    "TASK::TASK_ENTER_VEHICLE",
                    "h,h,i32,i32,f32,i32->",
                    partner,vehicle,15000,0,
                    2.0,1)

                if sent then
                    lastOrder = order
                    orderTimer = 0
                    notify("Collegue : je monte avec toi.")
                end
            end
        end

    elseif valid0125(pvehicle) then

        if lastOrder ~= "leave" or orderTimer >= 10 then

            lastOrder = "leave"
        end

    else

        local p = position()

        local posOk,x,y,z = pcall(
            vise.native.call,
            "ENTITY::GET_ENTITY_COORDS",
            "h,b->v3",partner,true)

        if not p or not posOk then return end

        if type(x) ~= "number" or
           type(y) ~= "number" or
           type(z) ~= "number" then return end

        local distance = dist(p,{x=x,y=y,z=z})

        if distance > 4 then

            if lastOrder ~= "follow" or orderTimer >= 8 then

                local sent = patrolCall(
                    "TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY",
                    "h,h,v3,f32,i32,f32,b,b,b,b,b->",
                    partner,me,
                    1.0,-2.0,0.0,
                    2.0,-1,2.0,true,false,false,false,false)

                if sent then
                    lastOrder = "follow"
                    orderTimer = 0
                end
            end

        else
            lastOrder = ""
        end
    end
end

local function unlockPatrolVehicle()
    if not accessEnabled then return end

    local p = position()
    if not p then return end

    local ok,vehicle = patrolCall(
        "VEHICLE::GET_CLOSEST_VEHICLE",
        "v3,f32,u32,i32->h",
        p.x,p.y,p.z,8.0,0,70)

    if not ok or not valid0125(vehicle) then
        return
    end

    local classOk,class = patrolCall(
        "VEHICLE::GET_VEHICLE_CLASS",
        "h->i32",vehicle)

    if not classOk or class ~= 18 then
        return
    end

    patrolCall(
        "VEHICLE::SET_VEHICLE_DOORS_LOCKED",
        "h,i32->",vehicle,1)

    patrolCall(
        "VEHICLE::SET_VEHICLE_DOORS_LOCKED_FOR_ALL_PLAYERS",
        "h,b->",vehicle,false)

    local playerOk,player = patrolCall(
        "PLAYER::PLAYER_ID","->i32")

    if playerOk then
        patrolCall(
            "VEHICLE::SET_VEHICLE_DOORS_LOCKED_FOR_PLAYER",
            "h,i32,b->",vehicle,player,false)
    end
end

table.insert(mainRows,{
    "Options de patrouille",true
})

local previousRows0125 = rows

rows = function()
    if page == "patrol0125" then
        return {
            {
                "Conversations : " ..
                (if talkEnabled then "ON" else "OFF"),
                true
            },
            {
                "Acces vehicules : " ..
                (if accessEnabled then "ON" else "OFF"),
                true
            },
            {"Discuter avec le collegue",partner ~= nil},
            {"Retour",true}
        }
    end

    return previousRows0125()
end

local previousActivate0125 = activate

activate = function()
    local row = rows()[selected]

    if page == "main" and row and
        row[1] == "Options de patrouille" then

        changePage("patrol0125")
        return
    end

    if page == "patrol0125" then
        if not row or not row[2] then return end

        if selected == 1 then
            talkEnabled = not talkEnabled
        elseif selected == 2 then
            accessEnabled = not accessEnabled
        elseif selected == 3 then
            partnerConversation()
        elseif selected == 4 then
            changePage("main")
        end

        return
    end

    previousActivate0125()
end

LPD_register_tick(function(dt)
    if not duty then
        taskTimer = 0
        orderTimer = 0
        talkTimer = 0
        lastOrder = ""
        return
    end

    if not vise.native.available() then return end

    taskTimer += dt
    orderTimer += dt

    if taskTimer >= 0.5 then
        taskTimer = 0

        updatePatrolPartner()
        -- Ancien acces remplace par 0172
    end

    if partner and talkEnabled then
        talkTimer += dt

        if talkTimer >= talkDelay then
            talkTimer = 0
            talkDelay = math.random(40,90)
            partnerConversation()
        end
    end

    if partner and vise.input.just_pressed(LPD_KEYS.Talk) then
        partnerConversation()
    end
end)

vise.log("[LPD] Alpha 0.12.5 cumulative chargee")


-- LPD VEHICLE ACCESS 0126

local assignedVehicle = nil

local function accessCall(name,sig,...)
    local ok,result = pcall(
        vise.native.call,name,sig,...)

    if not ok then
        vise.log("[LPD ACCESS] " ..
            name .. " : " .. tostring(result))
    end

    return ok,result
end

local function assignPoliceVehicle()
    if not duty then return end

    local me = currentPed()
    local p = position()

    if not me or not p then return end

    local ok,car = accessCall(
        "VEHICLE::GET_CLOSEST_VEHICLE",
        "v3,f32,u32,i32->h",
        p.x,p.y,p.z,5.0,0,70)

    if not ok or not valid0125(car) then
        notify("Aucun vehicule disponible")
        return
    end

    local classOk,class = accessCall(
        "VEHICLE::GET_VEHICLE_CLASS",
        "h->i32",car)

    if not classOk or class ~= 18 then
        notify("Vehicule de service non reconnu")
        return
    end

    local seatOk,free = accessCall(
        "VEHICLE::IS_VEHICLE_SEAT_FREE",
        "h,i32,b->b",car,-1,false)

    if not seatOk or free ~= true then
        notify("Place conducteur indisponible")
        return
    end

    accessCall(
        "VEHICLE::SET_VEHICLE_DOORS_LOCKED",
        "h,i32->",car,1)

    local entered = accessCall(
        "PED::SET_PED_INTO_VEHICLE",
        "h,h,i32->",me,car,-1)

    if not entered then
        notify("Acces au vehicule impossible")
        return
    end

    local checkOk,currentVehicle = accessCall(
        "PED::GET_VEHICLE_PED_IS_USING",
        "h,b->h",me,false)

    if checkOk and currentVehicle == car then
        assignedVehicle = car

        notify("Central : vehicule de service attribue.")

        lastOrder = ""
        orderTimer = 15
    else
        notify("Attribution non confirmee")
    end
end

-- Disable the previous automatic unlocking
-- of nearby emergency vehicles.

unlockPatrolVehicle = function()
end

table.insert(mainRows,{
    "Attribution vehicule de service",true
})

local accessActivatePrevious = activate

activate = function()
    local row = rows()[selected]

    if page == "main" and row and
        row[1] == "Attribution vehicule de service" then

        assignPoliceVehicle()
        return
    end

    accessActivatePrevious()
end

LPD_register_tick(function()
    if not duty then
        assignedVehicle = nil
        return
    end

    if vise.input.just_pressed(LPD_KEYS.Vehicle) then
        assignPoliceVehicle()
    end
end)

vise.log("[LPD] Alpha 0.12.6 Police Vehicle Access chargee")


-- LPD GARAGE 0130

local garageCatalog = {
    {
        name = "Vapid Stanier G2 Police",
        model = "0xBF0A70C52349C98F",
        preset = 0x8BDE041C,
        category = "Berline de patrouille"
    },
    {
        name = "Vapid Montagne Police",
        model = "0xAB8A9425D879B1C4",
        preset = 0x38332F67,
        category = "SUV de patrouille"
    },
    {
        name = "Bravado Buffalo Police",
        model = "0x006FB8715D528CAE",
        preset = 0x845C4327,
        category = "Interception rapide"
    },
    {
        name = "Declasse Granger Police",
        model = "0x1226EFAFEE3CCE80",
        preset = 0xF6263CCA,
        category = "SUV tout-terrain"
    },
    {
        name = "Bravado Buffalo Classic Police",
        model = "0x4A107770FE63D53A",
        preset = 0x1FD2CC6C,
        category = "Patrouille classique"
    }
}

local garagePending = nil
local garageTimer = 0

local function garageCall(name,sig,...)
    local ok,result = pcall(
        vise.native.call,name,sig,...)

    if not ok then
        vise.log("[LPD GARAGE] " ..
            name .. " : " .. tostring(result))
    end

    return ok,result
end

local function requestGarageVehicle(offer)
    if not duty then return end
    if garagePending then return end

    updateNearest()

    if not nearest or nearestDistance > 50 then
        notify("Rejoignez le garage du commissariat")
        return
    end

    if assignedVehicle and
        vise.native.handle_valid(assignedVehicle) then

        notify("Un vehicule est deja attribue")
        return
    end

    local me = currentPed()
    local p = position()

    if not me or not p then return end

    local ok,fx,fy,fz = pcall(
        vise.native.call,
        "ENTITY::GET_ENTITY_FORWARD_VECTOR",
        "h->v3",me)

    if not ok or type(fx) ~= "number"
        or type(fy) ~= "number" then

        notify("Position de garage indisponible")
        return
    end

    local spot = {
        x = p.x + fx*7,
        y = p.y + fy*7,
        z = p.z + 0.3
    }

    local requested = garageCall(
        "STREAMING::REQUEST_MODEL",
        "u64->",offer.model)

    if not requested then
        notify("Chargement du modele impossible")
        return
    end

    garagePending = {
        offer = offer,
        spot = spot,
        elapsed = 0
    }

    notify("Garage : chargement du vehicule")
end

local function processGarage(dt)
    if not garagePending then return end

    local job = garagePending

    if not duty then
        garagePending = nil
        return
    end

    job.elapsed += dt

    if job.elapsed > 20 then
        garagePending = nil
        notify("Garage : delai de chargement depasse")
        return
    end

    garageTimer += dt

    if garageTimer < 0.25 then return end
    garageTimer = 0

    local ok,loaded = garageCall(
        "STREAMING::HAS_MODEL_LOADED",
        "u64->b",job.offer.model)

    if not ok or loaded ~= true then return end

    garagePending = nil

    local p = job.spot

    local clearOk,nearby = garageCall(
        "VEHICLE::GET_CLOSEST_VEHICLE",
        "v3,f32,u32,i32->h",
        p.x,p.y,p.z,5.0,0,70)

    if not clearOk then
        notify("Verification du parking impossible")
        return
    end

    if nearby and vise.native.handle_valid(nearby) then
        notify("Garage : emplacement occupe")
        return
    end

    local created,result = garageCall(
        "VISE::_CREATE_VEHICLE",
        "u64,v3,f32->i32",
        job.offer.model,p.x,p.y,p.z,0.0)

    if not created then
        notify("Creation du vehicule indisponible")
        return
    end

    vise.log("[LPD GARAGE] Creation : " ..
        tostring(result))

    notify("Creation demandee : " .. job.offer.name)
    notify("Configuration police non encore confirmee")
end

mainRows[6][2] = true

local garageRowsPrevious = rows

rows = function()
    if page == "garage0130" then
        local list = {}

        for _,offer in ipairs(garageCatalog) do
            table.insert(list,{
                offer.name,
                garagePending == nil
            })
        end

        table.insert(list,{"Retour",true})
        return list
    end

    return garageRowsPrevious()
end

local garageActivatePrevious = activate

activate = function()
    if page == "main" and selected == 6 then
        changePage("garage0130")
        return
    end

    if page == "garage0130" then
        local offer = garageCatalog[selected]

        if offer then
            requestGarageVehicle(offer)
        else
            changePage("main")
        end

        return
    end

    garageActivatePrevious()
end

LPD_register_tick(function(dt)
    if duty and
        false then

        opened = true
        changePage("garage0130")
    end

    processGarage(dt)
end)

vise.log("[LPD] Alpha 0.13.0 Garage experimental")


-- LPD PARTNER HOTFIX 0131

local dismissCooldown = 0

local function quickDismiss()
    if not duty then return end

    if not partner then
        notify("Aucun coequipier actif")
        return
    end

    if dismissCooldown > 0 then return end
    dismissCooldown = 2

    dismissPartner()

    if not partner then
        lastOrder = ""
        orderTimer = 0
        talkTimer = 0

        notify("Central : patrouille individuelle.")
    else
        notify("Impossible de renvoyer le collegue")
    end
end

LPD_register_tick(function(dt)
    dismissCooldown = math.max(
        0,dismissCooldown-dt)

    if duty and
        vise.input.just_pressed(LPD_KEYS.Dismiss) then

        quickDismiss()
    end
end)

local rowsBefore0131 = rows

rows = function()
    local list = rowsBefore0131()

    if page == "partner0123" then
        if list[7] then
            list[7][1] =
                "Renvoyer le collegue [" ..
                LPD_KEYS.Dismiss .. "]"
        end
    end

    return list
end

local activateBefore0131 = activate

activate = function()
    if page == "partner0123" and selected == 7 then
        quickDismiss()
        return
    end

    activateBefore0131()
end

vise.log("[LPD] Alpha 0.13.1 Partner Hotfix chargee")



-- LPD IMMERSIVE 0142

do
    local candidate = nil
    local scanTimer = 0
    local spawnJob = nil
    local selectedOffer = nil
    local variantIndex = 1

    local variants = {
        ["0xBF0A70C52349C98F"] = {
            0x8BDE041C,0x2CA274DE,
            0x7F8AE636,0xD75192A7
        },
        ["0xAB8A9425D879B1C4"] = {
            0x38332F67,0x9C9F68DE
        },
        ["0x006FB8715D528CAE"] = {
            0x845C4327,0x84F29776,0x6FCFC207
        },
        ["0x1226EFAFEE3CCE80"] = {
            0xF6263CCA
        },
        ["0x4A107770FE63D53A"] = {
            0x1FD2CC6C
        }
    }

    local function valid(ent)
        return ent ~= nil and
            vise.native.handle_valid(ent)
    end

    local function native(name,sig,...)
        local ok,result = pcall(
            vise.native.call,name,sig,...)

        if not ok then
            vise.log("[LPD 0142] " ..
                name .. ": " .. tostring(result))
        end

        return ok,result
    end

    local function releaseModel(job)
        native(
            "STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED",
            "u64->",job.offer.model)
    end

    local function cancelGarage(message)
        if spawnJob then
            releaseModel(spawnJob)
        end

        spawnJob = nil
        notify(message)
    end

    local function nearbyVehicle(spot,radius)
        return native(
            "VEHICLE::GET_CLOSEST_VEHICLE",
            "v3,f32,u32,i32->h",
            spot.x,spot.y,spot.z,
            radius,0,70)
    end

    -- Replacement for the incomplete garage.

    requestGarageVehicle = function(offer)
        if not duty or spawnJob then return end

        updateNearest()

        if not nearest or nearestDistance > 50 then
            notify("Rejoignez le parking du commissariat")
            return
        end

        if valid(assignedVehicle) then
            notify("Un vehicule est deja attribue")
            return
        end

        local me = currentPed()
        local p = position()

        if not valid(me) or not p then return end

        local ok,fx,fy,fz = pcall(
            vise.native.call,
            "ENTITY::GET_ENTITY_FORWARD_VECTOR",
            "h->v3",me)

        if not ok or type(fx) ~= "number"
            or type(fy) ~= "number" then
            notify("Position indisponible")
            return
        end

        local spot = {
            x = p.x + fx*8,
            y = p.y + fy*8,
            z = p.z + 0.3
        }

        local clearOk,existing =
            nearbyVehicle(spot,5.0)

        if not clearOk or valid(existing) then
            notify("Emplacement occupe ou non verifie")
            return
        end

        local requested = native(
            "STREAMING::REQUEST_MODEL",
            "u64->",offer.model)

        if not requested then
            notify("Modele indisponible")
            return
        end

        spawnJob = {
            offer = offer,
            spot = spot,
            preset = offer.preset,
            phase = "loading",
            elapsed = 0,
            poll = 0,
            car = nil
        }

        notify("Garage : preparation du vehicule")
    end

    processGarage = function(dt)
        local job = spawnJob

        if not job then return end

        if not duty then
            cancelGarage("Garage annule")
            return
        end

        job.elapsed += dt
        job.poll += dt

        if job.elapsed > 20 then
            cancelGarage("Garage : delai depasse")
            return
        end

        if job.poll < 0.25 then return end
        job.poll = 0

        if job.phase == "loading" then
            local ok,loaded = native(
                "STREAMING::HAS_MODEL_LOADED",
                "u64->b",job.offer.model)

            if not ok then
                cancelGarage("Chargement impossible")
                return
            end

            if loaded ~= true then return end

            local clearOk,existing =
                nearbyVehicle(job.spot,5.0)

            if not clearOk or valid(existing) then
                cancelGarage("Parking occupe")
                return
            end

            local p = job.spot

            local created,result = native(
                "VISE::_CREATE_VEHICLE",
                "u64,v3,f32->i32",
                job.offer.model,
                p.x,p.y,p.z,0.0)

            if created and result == 0 then
                return
            end

            if not created or result ~= 1 then
                cancelGarage("Creation refusee")
                return
            end

            job.phase = "find"
            job.elapsed = 0

        elseif job.phase == "find" then

            local ok,car =
                nearbyVehicle(job.spot,3.0)

            if not ok or not valid(car) then return end

            local modelOk,model = native(
                "ENTITY::GET_ENTITY_MODEL",
                "h->u64",car)

            if not modelOk or type(model) ~= "string" then
                return
            end

            if string.lower(model) ~=
                string.lower(job.offer.model) then
                return
            end

            local seatOk,free = native(
                "VEHICLE::IS_VEHICLE_SEAT_FREE",
                "h,i32,b->b",car,-1,false)

            if not seatOk or free ~= true then
                cancelGarage("Vehicule occupe")
                return
            end

            job.car = car
            job.phase = "preset"
            job.elapsed = 0

        elseif job.phase == "preset" then

            if job.elapsed < 0.5 then return end

            if not valid(job.car) then
                cancelGarage("Vehicule perdu")
                return
            end

            local applied = native(
                "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH",
                "h,u32->",job.car,job.preset)

            if not applied then
                cancelGarage("Configuration police refusee")
                return
            end

            job.phase = "settle"
            job.elapsed = 0

        elseif job.phase == "settle" then

            if job.elapsed < 1.0 then return end

            if not valid(job.car) then
                cancelGarage("Vehicule perdu")
                return
            end

            native(
                "VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY",
                "h,b,i32,b->b",
                job.car,false,0,false)

            local verified = false

            for _,slot in ipairs({
                0x805D8F10,0x3B15E7E2,
                0x290F4879,0x3DF45510,
                0x6BB95519,0xC8027E7E
            }) do

                local ok,item = native(
                    "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE",
                    "h,u32->u32",job.car,slot)

                if ok and type(item) == "number"
                    and item ~= 0
                    and item ~= 0xFFFFFFFF then

                    verified = true
                    break
                end
            end

            if not verified then
                cancelGarage("Equipement police non confirme")
                return
            end

            local unlocked = native(
                "VEHICLE::SET_VEHICLE_DOORS_LOCKED",
                "h,i32->",job.car,1)

            if not unlocked then
                cancelGarage("Deverrouillage refuse")
                return
            end

            assignedVehicle = job.car
            releaseModel(job)
            spawnJob = nil

            notify("Central : " ..
                job.offer.name .. " attribue.")
        end
    end

    -- Select a vehicle and its police preset.

    local previousRows = rows

    rows = function()
        if page == "garage0142variants"
            and selectedOffer then

            local list = {}
            local presets =
                variants[selectedOffer.model] or
                {selectedOffer.preset}

            for i,_ in ipairs(presets) do
                table.insert(list,{
                    "Configuration police " .. i,
                    spawnJob == nil
                })
            end

            table.insert(list,{"Retour",true})
            return list
        end

        return previousRows()
    end

    local previousActivate = activate

    activate = function()
        if page == "garage0130" then

            local offer = garageCatalog[selected]

            if offer then
                selectedOffer = offer
                changePage("garage0142variants")
                return
            end

        elseif page == "garage0142variants" then

            local presets =
                variants[selectedOffer.model] or
                {selectedOffer.preset}

            local preset = presets[selected]

            if preset then
                requestGarageVehicle({
                    name = selectedOffer.name,
                    model = selectedOffer.model,
                    preset = preset
                })
            else
                changePage("garage0130")
            end

            return
        end

        previousActivate()
    end

    -- Contextual recruitment.

    LPD_register_tick(function(dt)
        if not duty or partner or opened then
            candidate = nil
            return
        end

        scanTimer += dt

        if scanTimer >= 0.5 then
            scanTimer = 0
            candidate = nil

            local me = currentPed()

            if valid(me) then
                local ok,cop = pcall(findOfficer,me)

                if ok and valid(cop) and cop ~= me then

                    local p = position()

                    local posOk,x,y,z = pcall(
                        vise.native.call,
                        "ENTITY::GET_ENTITY_COORDS",
                        "h,b->v3",cop,true)

                    if p and posOk
                        and type(x) == "number"
                        and type(y) == "number"
                        and type(z) == "number"
                        and dist(p,{x=x,y=y,z=z}) <= 3 then

                        candidate = cop
                    end
                end
            end
        end

        if valid(candidate) and
            vise.input.just_pressed("ENTER") then

            recruitPartner()
            candidate = nil
        end
    end)

    ui.on_hud(function()
        if not duty or opened or partner then return end
        if not valid(candidate) then return end

        ui.draw_rect(
            25,480,385,75,
            0.07,0.04,0.11,0.94)

        ui.draw_rect(
            25,480,385,4,
            1.0,0.45,0.68,1.0)

        ui.draw_text(
            40,495,"OFFICIER A PROXIMITE",
            1.0,0.68,0.51,1.0)

        ui.draw_text(
            40,525,(if LPD_pad.kind == "manette" then "Maintenir " .. LPD_pad.actionName() else "ENTREE") .. " - Proposer une patrouille",
            1.0,1.0,1.0,1.0)
    end)

end

vise.log("[LPD] Alpha 0.14.2 Immersive Patrol chargee")


-- Ancien module vehicule 0144 retire

-- LPD PARTNER AI 0145

do
    local tracked = nil
    local marker = nil
    local elapsed = 0
    local oldRelationship = nil
    local groupFailures = 0
    local configured = false

    local function valid(h)
        return h ~= nil and
            vise.native.handle_valid(h)
    end

    local function call(name,sig,...)
        local ok,result = pcall(
            vise.native.call,name,sig,...)

        if not ok then
            vise.log("[LPD PARTNER 0145] " ..
                name .. " : " .. tostring(result))
        end

        return ok,result
    end

    local function flag(ped,id,value)
        return call(
            "PED::SET_PED_CONFIG_FLAG",
            "h,i32,b->",ped,id,value)
    end

    local function removeMarker()
        if marker ~= nil then
            pcall(GameUI.remove_blip,marker)
            marker = nil
        end
    end

    local function cleanup()
        removeMarker()

        if valid(tracked) then
            flag(tracked,222,false)

            call(
                "PED::REMOVE_PED_FROM_GROUP",
                "h->",tracked)

            if oldRelationship ~= nil then
                call(
                    "PED::SET_PED_RELATIONSHIP_GROUP_DEFAULT_HASH",
                    "h,u32->",tracked,oldRelationship)

                call(
                    "PED::SET_PED_RELATIONSHIP_GROUP_HASH",
                    "h,u32->",tracked,oldRelationship)
            end
        end

        tracked = nil
        oldRelationship = nil
        configured = false
        groupFailures = 0
    end

    local function configure(me,cop)
        local ok,group = call(
            "PED::GET_PED_GROUP_INDEX",
            "h->h",me)

        if not ok or not valid(group) then
            notify("Groupe du joueur indisponible")
            return false
        end

        local existsOk,exists = call(
            "PED::DOES_GROUP_EXIST",
            "h->b",group)

        if not existsOk or exists ~= true then
            return false
        end

        local relOk,rel = call(
            "PED::GET_PED_RELATIONSHIP_GROUP_HASH",
            "h->u32",cop)

        if relOk then oldRelationship = rel end

        local myOk,myRel = call(
            "PED::GET_PED_RELATIONSHIP_GROUP_HASH",
            "h->u32",me)

        call(
            "ENTITY::SET_ENTITY_AS_MISSION_ENTITY",
            "h,b,b->",cop,true,true)

        call(
            "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS",
            "h,b->",cop,false)

        call(
            "PED::SET_GROUP_SEPARATION_RANGE",
            "h,f32->",group,150.0)

        call(
            "PED::SET_GROUP_FORMATION",
            "h,i32->",group,0)

        local joined = call(
            "PED::SET_PED_AS_GROUP_MEMBER",
            "h,h->",cop,group)

        if not joined then return false end

        if myOk and type(myRel) == "number"
            and myRel ~= 0 then

            call(
                "PED::SET_PED_RELATIONSHIP_GROUP_DEFAULT_HASH",
                "h,u32->",cop,myRel)

            call(
                "PED::SET_PED_RELATIONSHIP_GROUP_HASH",
                "h,u32->",cop,myRel)
        end

        flag(cop,7,true)
        flag(cop,31,true)
        flag(cop,33,false)
        flag(cop,41,false)
        flag(cop,51,true)
        flag(cop,222,true)

        call(
            "PED::SET_PED_COMBAT_ATTRIBUTES",
            "h,i32,b->",cop,19,false)

        local carOk,car = call(
            "PED::GET_VEHICLE_PED_IS_USING",
            "h,b->h",cop,false)

        if carOk and not valid(car) then
            call(
                "TASK::CLEAR_PED_TASKS_IMMEDIATELY",
                "h,b,b->",cop,false,false)
        end

        partnerGroup = group
        partnerLeader = me

        vise.log("[LPD PARTNER] Group AI configured")

        return true
    end

    local function updateMarker(cop)
        local ok,x,y,z = pcall(
            vise.native.call,
            "ENTITY::GET_ENTITY_COORDS",
            "h,b->v3",cop,true)

        if not ok or type(x) ~= "number"
            or type(y) ~= "number"
            or type(z) ~= "number" then
            return
        end

        if marker == nil then
            local made,id = pcall(
                GameUI.blip,{
                    coords={x=x,y=y,z=z},
                    style=0x85C4987B,
                    color=0x41DD2EAF
                })

            if made then marker = id end
        else
            call(
                "MAP::SET_BLIP_COORDS",
                "i32,v3->b",marker,x,y,z)
        end
    end

    -- Stop the old conflicting manual tasks.
    -- Suivi de patrouille reactive en 0173

    local oldDismiss = dismissPartner

    dismissPartner = function()
        cleanup()
        oldDismiss()
    end

    LPD_register_tick(function(dt)
        elapsed += dt

        if elapsed < 0.25 then return end
        elapsed = 0

        if not duty or not valid(partner) then
            if tracked ~= nil then cleanup() end
            return
        end

        local me = currentPed()
        if not valid(me) then return end

        if tracked ~= partner then
            cleanup()
            tracked = partner
            configured = configure(me,partner)

            if not configured then
                notify("Configuration IA non confirmee")
            end
        end

        updateMarker(partner)

        if not configured or partnerWaiting then
            return
        end

        local ok,group = call(
            "PED::GET_PED_GROUP_INDEX",
            "h->h",partner)

        if ok and group == partnerGroup then
            groupFailures = 0
        elseif ok then
            groupFailures += 1

            if groupFailures == 4 then
                call(
                    "PED::SET_PED_AS_GROUP_MEMBER",
                    "h,h->",partner,partnerGroup)

                flag(partner,222,true)

                vise.log("[LPD PARTNER] Group rejoin")
            elseif groupFailures >= 12 then
                configured = false

                notify("Le collegue ne rejoint pas le groupe")
            end
        end
    end)

end

vise.log("[LPD] Alpha 0.14.5 Partner AI chargee")


-- LPD REMOVE GARAGE 0150

do
    requestGarageVehicle = function()
        notify("Utilisez les vehicules policiers en circulation")
    end

    processGarage = function()
    end

    local oldRows = rows
    local oldActivate = activate

    rows = function()
        local list = oldRows()

        if page ~= "main" then
            return list
        end

        local filtered = {}

        for i,item in ipairs(list) do
            if i ~= 6 then
                table.insert(filtered,item)
            end
        end

        return filtered
    end

    activate = function()
        if page == "main" then
            local index = selected

            if index >= 6 then
                selected = index + 1
            end

            oldActivate()

            if page == "main" then
                selected = index
            end

            return
        end

        oldActivate()
    end
end

vise.log("[LPD] Garage desactive - Alpha 0.15.0")



-- LPD AUTHORITY 0173

do
    local savedCap = nil
    local protectedPed = nil
    local grace = 0
    local timer = 0
    local errors = {}

    local function valid(ped)
        return ped ~= nil and
            vise.native.handle_valid(ped)
    end

    local function call(name,sig,...)
        local ok,result = pcall(
            vise.native.call,name,sig,...)

        if not ok and not errors[name] then
            errors[name] = true
            vise.log("[LPD 0173 AUTHORITY] " ..
                name .. " : " .. tostring(result))
        end

        return ok,result
    end

    local zoneProtection = {}

    local function pedProtection(ped,enabled)
        if not valid(ped) then return end

        call(
            "PLAYER::SET_POLICE_IGNORE_PLAYER",
            "h,b->",ped,enabled)

        -- Les cinq autres protections sont gerees par shieldPed.
        call("LAW::_SET_LAW_IGNORE_PED","h,b->",ped,enabled)

        local inPoliceZone = enabled and duty

        if inPoliceZone then

            local applied = zoneProtection[ped] or {}

            for _,name in ipairs({
                "LAW::_SET_FORCE_LAW_IGNORE_PED",
                "LAW::_SET_ALL_LAW_IGNORE_PED"
            }) do

                if not applied[name] and not errors[name] then
                    local ok = call(name,"h,b->",ped,true)

                    if ok then
                        applied[name] = true
                    end
                end
            end

            zoneProtection[ped] = applied

        elseif zoneProtection[ped] then

            for name,_ in pairs(zoneProtection[ped]) do
                call(name,"h,b->",ped,false)
            end

            zoneProtection[ped] = nil
        end
    end

    -- LPD PARKING CAMERAS 0180

    local LAW_FACTION = vise.joaat("law")
    local NO_ENTITY = string.rep("\0",16)
    local shielded = {}
    local failed0180 = {}
    local ignoredPed = nil
    local wipeTimer = 0
    local alertOpen = false

    local function call0180(name,sig,...)
        if failed0180[name] then return false,nil end

        local ok,result = pcall(
            vise.native.call,name,sig,...)

        if not ok then
            failed0180[name] = true
            vise.log("[LPD 0180] " ..
                name .. " : " .. tostring(result))
        end

        return ok,result
    end

    local function exists0180(ped)
        if not valid(ped) then return false end

        local ok,result = call0180(
            "ENTITY::DOES_ENTITY_EXIST","h->b",ped)

        return ok and result == true
    end

    -- Temoins, cameras et police n'enregistrent plus rien sur ce PED.
    local function shieldPed(ped,enabled)
        for _,name in ipairs({
            "LAW::_SET_WANTED_ACTION_IGNORED_FOR_PED",
            "LAW::_SET_ALL_PEDS_IGNORE_PED_CRIMES",
            "LAW::_SET_ALL_POLICE_IGNORE_PED",
            "LAW::_SUPPRESS_LAW_REACTIONS_TO_PED",
            "LAW::_SUPPRESS_LAW_DETECTION_FOR_PED",
            "LAW::_SUPPRESS_WITNESS_REPORTS_FOR_PED",
            "LAW::_SUPPRESS_WITNESSES_FOR_PED"
        }) do
            call0180(name,"h,b->",ped,enabled)
        end

        if enabled ~= (shielded[ped] == true) then
            call0180(
                "LAW::_BLOCK_ENTITY_CRIMES_FOR_FACTION",
                "h,u32,b->",ped,LAW_FACTION,enabled)
        end

        shielded[ped] = enabled and true or nil
    end

    -- Efface les preuves deja enregistrees, images de camera comprises.
    local function wipeEvidence(ped)
        call0180("LAW::_CLEAR_CRIME_RECORD_FOR_PED",
            "h,b->",ped,true)
        call0180("LAW::_ABSOLVE_PED_CRIMES",
            "h,i32,h->",ped,0,NO_ENTITY)
        call0180("LAW::_ABSOLVE_PED_FROM_WITNESSES",
            "h,i32,b->",ped,0,true)
        call0180("LAW::_ABSOLVE_PED_RECOGNITION",
            "h,u32,h->",ped,LAW_FACTION,NO_ENTITY)
        call0180("PLAYER::CLEAR_PLAYER_WANTED_LEVEL",
            "h->",ped)
    end

    -- Gardiens et chiens du commissariat : seulement pres d'une station.
    local heavy, heavyTimer = true, 0
    local function updateStationIgnore(ped)
        local target = nil

        if nearest and nearestDistance <= 80 then
            target = ped
        end

        if ignoredPed and ignoredPed ~= target then
            if exists0180(ignoredPed) then
                call0180("PLAYER::SET_EVERYONE_IGNORE_PLAYER",
                    "h,b->",ignoredPed,false)
            end
            ignoredPed = nil
        end

        if target and (heavy or ignoredPed ~= target) then
            call0180("PLAYER::SET_EVERYONE_IGNORE_PLAYER",
                "h,b->",target,true)
            ignoredPed = target
        end
    end

    local function shield0180(ped, step)
        local keep = {[ped]=true}

        if originalPed and originalPed ~= ped
            and exists0180(originalPed) then
            keep[originalPed] = true
        end

        local stale = {}

        for old in pairs(shielded) do
            if not keep[old] then table.insert(stale,old) end
        end

        for _,old in ipairs(stale) do
            if exists0180(old) then shieldPed(old,false) end
            shielded[old] = nil
        end

        for current in pairs(keep) do
            local first = shielded[current] ~= true
            if first then wipeEvidence(current) end
            if first or heavy then shieldPed(current,true) end
        end

        updateStationIgnore(ped)

        local wantedOk,wanted = call0180(
            "PLAYER::GET_PLAYER_WANTED_LEVEL","h->i32",ped)
        local incidentOk,incident0180 = call0180(
            "LAW::_GET_WANTED_INCIDENT_FOR_PED",
            "h,i32,b->i32",ped,0,false)

        local alert = (wantedOk and type(wanted) == "number"
                and wanted > 0)
            or (incidentOk and type(incident0180) == "number"
                and incident0180 > 0)

        call0180("LAW::_SET_FORCE_SUPPRESS_INCIDENTS","b->",true)

        -- Un signalement ouvert doit pouvoir se terminer : on ne gele
        -- les enquetes que lorsqu'il n'en reste aucun.
        call0180("LAW::_SET_INVESTIGATIONS_SUPPRESSED",
            "b->",not alert)

        wipeTimer += step

        if alert then
            if not alertOpen then
                local p = position()
                vise.log(string.format(
                    "[LPD 0180] Signalement annule - Etoiles=%s Incident=%s Position=%.1f %.1f %.1f",
                    tostring(wanted),tostring(incident0180),
                    p and p.x or 0,p and p.y or 0,p and p.z or 0))
            end

            if not alertOpen or wipeTimer >= 1 then
                wipeTimer = 0
                wipeEvidence(ped)
            end
        end

        alertOpen = alert
        return wantedOk, wanted
    end

    -- Ces deux protections sont a renouveler a chaque image.
    local function frame0180()
        local ped = currentPed()
        if not valid(ped) then return end

        call0180("LAW::_DISABLE_INCIDENTS_THIS_FRAME","->")
        call0180("LAW::_SET_WANTED_ACTION_IGNORED_FOR_PED",
            "h,b->",ped,true)
    end

    local function release0180()
        local peds = {}
        for ped in pairs(shielded) do table.insert(peds,ped) end

        for _,ped in ipairs(peds) do
            if exists0180(ped) then shieldPed(ped,false) end
        end

        shielded = {}

        if ignoredPed and exists0180(ignoredPed) then
            call0180("PLAYER::SET_EVERYONE_IGNORE_PLAYER",
                "h,b->",ignoredPed,false)
        end
        ignoredPed = nil

        call0180("LAW::_SET_FORCE_SUPPRESS_INCIDENTS","b->",false)
        call0180("LAW::_SET_INVESTIGATIONS_SUPPRESSED","b->",false)

        alertOpen = false
        wipeTimer = 0
    end

    local function protect(step)
        if savedCap == nil then return end

        local ped = currentPed()

        if not valid(ped) then return end

        step = step or 0
        heavyTimer += step
        heavy = protectedPed ~= ped or heavyTimer >= 0.5
        if heavy then heavyTimer = 0 end

        if protectedPed ~= ped then

            if valid(protectedPed) then
                pedProtection(protectedPed,false)
            end

            protectedPed = ped
        end

        call(
            "LAW::_SET_WANTED_SUPPRESSED",
            "b->",true)

        call(
            "PLAYER::SET_MAX_WANTED_LEVEL",
            "i32->",0)

        if heavy then pedProtection(ped,true) end
        local ok,wanted = shield0180(ped, step)

        -- Relecture uniquement en cas d'alerte ou d'echec du premier appel.
        if not ok or (type(wanted) == "number" and wanted > 0) then
            ok,wanted = call("PLAYER::GET_PLAYER_WANTED_LEVEL","h->i32",ped)
        end

        if ok and type(wanted) == "number" and wanted > 0 then

            call(
                "PLAYER::CLEAR_PLAYER_WANTED_LEVEL",
                "h->",ped)

            call(
                "PLAYER::SET_PLAYER_WANTED_LEVEL",
                "h,i32->",ped,0)
        end
    end

    local function restore()
        if savedCap == nil then return end

        pedProtection(protectedPed,false)
        release0180()

        call(
            "LAW::_SET_WANTED_SUPPRESSED",
            "b->",false)

        call(
            "PLAYER::SET_MAX_WANTED_LEVEL",
            "i32->",savedCap)

        protectedPed = nil
        savedCap = nil
        grace, timer, heavyTimer = 0, 0, 0
        heavy = true

        vise.log("[LPD 0173] Protection terminee")
    end

    local oldStart = startDuty

    startDuty = function()
        if duty then return end

        if savedCap == nil then
            local ok,cap = call(
                "PLAYER::GET_MAX_WANTED_LEVEL",
                "->i32")

            if not ok or type(cap) ~= "number"
                or cap < 0 or cap > 6 then

                notify("Protection policiere indisponible")
                return
            end

            -- 0 = plafond laisse par un rechargement en service
            savedCap = if cap < 1 then 6 else cap
        end

        oldStart()

        if duty then
            grace = 0
            protect()
            vise.log("[LPD 0173] Autorite active")
        elseif grace <= 0 then
            restore()
        end
    end

    local oldEnd = endDuty

    endDuty = function()
        local wasOnDuty = duty

        oldEnd()

        if wasOnDuty and not duty then

            updateNearest()

            if nearest and nearestDistance <= 80 then
                grace = 30
                protect()

                notify("Service termine - Quittez la zone securisee")
            else
                restore()
            end
        end
    end

    LPD_register_tick(function(dt)
        if savedCap == nil then return end

        if not vise.native.available() then return end

        if not duty then

            grace = math.max(0,grace-dt)

            if grace <= 0 then
                restore()
                return
            end
        end

        frame0180()

        timer += dt

        if timer >= 0.1 then
            local step = timer
            timer = 0

            if not duty then
                updateNearest()

                if not nearest or nearestDistance > 80 then
                    restore()
                    return
                end
            end

            protect(step)
        end
    end)

    LPD_register_unload(function(reason)
        if reason ~= "shutdown" then restore() end
    end)

    vise.log("[LPD 121] Autorite : protections existantes mutualisees")
end

-- LPD CHARACTER SYSTEM 0152

do
    local loaded, NPC = pcall(require,"npc_director")

    if loaded then

        local director = NPC.Director.new({
            auto_cleanup_on_unload = false,
            prune_dead_on_tick = false
        })

        local pending = false
        local generatedOfficer = nil

        local uniforms = {
            [1] = {
                m="0x48FA43A3052A9F80",
                f="0x36CB5213A45139F9"
            },
            [5] = {
                m="0x14D45C85EF35F23E",
                f="0xCD6DE0990EEE91C2"
            },
            [6] = {
                m="0x905A787467808668",
                f="0xD7514B926F90F07D"
            },
            [7] = {
                m="0x94158A5F6B0C450A",
                f="0x1A9F44711FCC6BCE"
            },
            [8] = {
                m="0x201899B2A249F0FC",
                f="0x1DBEF8DDE258D670"
            },
            [9] = {
                m="0x350EEC4E368CD615",
                f="0x9FE46B49F4D9A5EA"
            },
            [10] = {
                m="0xABF1E9208E7F21EA",
                f="0x21ADA89B44B3B02C"
            },
            [11] = {
                m="0xFB38739E1536B27F",
                f="0xE0D227A44387B3E9"
            },
            [12] = {
                m="0xB626FC185E068812",
                f="0x51E85DCDE2E476A1"
            }
        }

        local function valid(ped)
            return ped ~= nil and
                vise.native.handle_valid(ped)
        end

        local function transform(me,cop)
            if not duty or partner then return false end

            if not valid(me) or not valid(cop) then
                return false
            end

            if currentPed() ~= me then return false end

            local ok = pcall(
                vise.native.call,
                "ENTITY::SET_ENTITY_AS_MISSION_ENTITY",
                "h,b,b->",me,true,true)

            if not ok then return false end

            originalPed = originalPed or me

            if switchPed(cop) then
                notify("Officier actif - Ne sauvegardez pas")
                return true
            end

            notify("Transformation refusee - Rechargez la partie")
            return false
        end

        equipOfficer = function()

            if not duty or pending or returnTicks > 0
                or morphDisabled then return end

            if partner then
                notify("Renvoyez votre collegue")
                return
            end

            if not atStation() then
                notify("Rejoignez le commissariat")
                return
            end

            local me = currentPed()
            local p = position()

            if not valid(me) or not p then return end

            if not originalPed and (originalMale == nil
                or pedMale(me) ~= originalMale) then

                notify("Personnage original non reconnu")
                return
            end

            -- Generation exclusive du PED de service.

            local uniform =
                uniforms[nearest.id] or uniforms[6]

            local model = LPD_frame.outfit or (if originalMale
                then uniform.m else uniform.f)

            pending = true

            notify("Vestiaire : preparation de l'officier")

            local request = director:spawn_async({
                model = model,
                x = p.x + 1.5,
                y = p.y,
                z = p.z,
                heading = 0.0,
                snap_ground = true,
                visible = true,
                mission_entity = true,
                block_non_temp_events = false,
                invincible = false,
                behavior = "none",
                search_radius = 3.0,
                timeout_ms = 8000,
                loadout = NPC.LOADOUTS.POLICE_OFFICER,
                tag = "lpd_uniform"
            },function(cop,err)

                pending = false

                if not valid(cop) then
                    notify("Generation impossible")
                    vise.log("[LPD 0152] " .. tostring(err))
                    return
                end

                if not duty or currentPed() ~= me
                    or partner or not atStation() then

                    director:release_all()
                    return
                end

                local previous = generatedOfficer
                generatedOfficer = cop

                if transform(me,cop) and valid(previous) and previous ~= cop then
                    pcall(function() director:delete(previous) end)
                end

            end)

            if request == 0 then
                pending = false
                notify("Modele policier indisponible")
            end
        end

        LPD_register_tick(function(dt)

            if pending and not duty then
                director:release_all()
                pending = false
            end

            if pending then
                director:tick(dt)
            end

            -- LPD CLEANUP 0171
            if generatedOfficer ~= nil
                and originalPed == nil then

                local active = currentPed()

                if valid(active)
                    and active ~= generatedOfficer then

                    local removed = false

                    if valid(generatedOfficer) then
                        local ok,result = pcall(
                            function()
                                return director:delete(
                                    generatedOfficer)
                            end)

                        removed = ok and result == true
                    else
                        removed = true
                    end

                    if removed then
                        generatedOfficer = nil

                        vise.log(
                            "[LPD 0171] PED temporaire supprime")
                    else
                        vise.log(
                            "[LPD 0171] Suppression non confirmee")
                    end
                end
            end
        end)

        local previousEnd0152 = endDuty

        endDuty = function()
            if pending then
                director:release_all()
                pending = false
            end

            previousEnd0152()
        end

        vise.log("[LPD] Alpha 0.15.2 Character System")
    else
        vise.log("[LPD 0152] NPC Director unavailable: "
            .. tostring(NPC))
    end
end


-- LPD SERVICE SYSTEM 0160

do
    local ending = false
    local endingTimer = 0
    local expectedOriginal = nil

    local previousSwitch0160 = switchPed

    switchPed = function(ped)
        if not ped then return false end

        if not vise.native.handle_valid(ped) then
            return false
        end

        local result = previousSwitch0160(ped)

        if currentPed() == ped then
            vise.log("[LPD 0160] Player PED verified")
            return true
        end

        vise.log("[LPD 0160] Player switch not verified")
        return false
    end

    local previousRecruit0160 = recruitPartner

    recruitPartner = function()
        if not duty or ending then return end

        if not originalPed then
            notify("Equipez votre tenue de service")
            return
        end

        previousRecruit0160()
    end

    local previousEquip0160 = equipOfficer

    equipOfficer = function()
        if ending then
            notify("Fin de service en cours")
            return
        end

        previousEquip0160()
    end

    local previousEnd0160 = endDuty

    endDuty = function()
        if ending then
            notify("Restauration en cours")
            return
        end

        if not duty then return end

        if originalPed then
            expectedOriginal = originalPed
            ending = true
            endingTimer = 0
            opened = false

            previousEnd0160()

            vise.log("[LPD 0160] Restoration requested")
        else
            previousEnd0160()
        end
    end

    LPD_register_tick(function(dt)
        if not ending then return end

        endingTimer += dt

        if not duty then
            ending = false
            expectedOriginal = nil
            return
        end

        if originalPed == nil
            and expectedOriginal ~= nil
            and currentPed() == expectedOriginal then

            ending = false
            expectedOriginal = nil

            previousEnd0160()

            if not duty then
                notify("Central : fin de service confirmee")
                vise.log("[LPD 0160] Service completed")
            end

            return
        end

        if endingTimer >= 12 then
            ending = false
            expectedOriginal = nil

            notify("Restauration non confirmee - Ne sauvegardez pas")
            vise.log("[LPD 0160] Restoration timeout")
        end
    end)
end

vise.log("[LPD] Alpha 0.16.0 Service System loaded")


-- LPD SERVICE HOTFIX 0162

do
    local ending0162 = false
    local vehicleTimer = 0
    local wantedTimer = 0
    local errors0162 = {}

    local function valid0162(entity)
        return entity ~= nil and
            vise.native.handle_valid(entity)
    end

    local function native0162(name,sig,...)
        if errors0162[name] then
            return false,nil
        end

        local ok,result = pcall(
            vise.native.call,name,sig,...)

        if not ok then
            errors0162[name] = true
            vise.log("[LPD 0162] " ..
                name .. " : " .. tostring(result))
        end

        return ok,result
    end

    -- Attribution sans teleportation.

    assignPoliceVehicle = function()
        if not duty or ending0162 then return end

        local p = position()

        if not p then return end

        local ok,car = native0162(
            "VEHICLE::GET_CLOSEST_VEHICLE",
            "v3,f32,u32,i32->h",
            p.x,p.y,p.z,5.0,0,70)

        if not ok or not valid0162(car) then
            notify("Aucun vehicule disponible")
            return
        end

        local classOk,class = native0162(
            "VEHICLE::GET_VEHICLE_CLASS",
            "h->i32",car)

        if not classOk or class ~= 18 then
            notify("Vehicule de service non reconnu")
            return
        end

        local seatOk,free = native0162(
            "VEHICLE::IS_VEHICLE_SEAT_FREE",
            "h,i32,b->b",car,-1,false)

        if not seatOk or free ~= true then
            notify("Vehicule occupe")
            return
        end

        assignedVehicle = car

        notify("Central : autorisation demandee")
    end

    -- Maintien de l'autorisation du vehicule attribue.

    local function updateVehicle0162()
        if not valid0162(assignedVehicle) then
            return
        end

        local car = assignedVehicle

        local classOk,class = native0162(
            "VEHICLE::GET_VEHICLE_CLASS",
            "h->i32",car)

        if not classOk or class ~= 18 then
            return
        end

        native0162(
            "VEHICLE::SET_VEHICLE_DOORS_LOCKED",
            "h,i32->",car,1)

        native0162(
            "VEHICLE::_SET_VEHICLE_NEEDS_KEYS",
            "h,b->",car,false)
    end

    -- Fin de service depuis le menu principal.

    local previousActivate0162 = activate

    activate = function()
        local row = rows()[selected]

        if duty and page == "main" and row
            and string.lower(row[1]) == "fin de service" then

            if ending0162 then return end

            ending0162 = true

            incident = nil
            opened = false

            if partner then
                dismissPartner()
            end

            endDuty()

            return
        end

        previousActivate0162()
    end

    LPD_register_tick(function(dt)
        if not duty then
            ending0162 = false
            vehicleTimer = 0
            wantedTimer = 0
            return
        end

        if not vise.native.available() then
            return
        end

        -- Protection policiere plus reactive.

        wantedTimer += dt

        if false then
            wantedTimer = 0

            local ped = currentPed()

            if valid0162(ped) then

                local ok,wanted = native0162(
                    "PLAYER::GET_PLAYER_WANTED_LEVEL",
                    "h->i32",ped)

                if ok and type(wanted) == "number"
                    and wanted > 0 then

                    native0162(
                        "PLAYER::CLEAR_PLAYER_WANTED_LEVEL",
                        "h->",ped)

                    native0162(
                        "PLAYER::SET_PLAYER_WANTED_LEVEL",
                        "h,i32->",ped,0)
                end
            end
        end

        if ending0162 then return end

        vehicleTimer += dt

        if vehicleTimer >= 0.5 then
            vehicleTimer = 0
            -- Ancien maintien remplace par 0172
        end
    end)
end

vise.log("[LPD] Alpha 0.16.2 Service Hotfix loaded")


-- LPD IMMERSION 0170

do
    local timer = 0
    local wasOnDuty = false
    local errors = {}

    local function valid(entity)
        return entity ~= nil
            and vise.native.handle_valid(entity)
    end

    local function native(name,sig,...)
        if errors[name] then
            return false,nil
        end

        local ok,result = pcall(
            vise.native.call,name,sig,...)

        if not ok then
            errors[name] = true
            vise.log("[LPD 0170] " ..
                name .. " : " .. tostring(result))
        end

        return ok,result
    end

    -- Attribution du vehicule existant.
    -- Aucun spawn et aucune teleportation.

    -- LPD VEHICLE FIX 0172

    local trackedCar = nil
    local trackedPed = nil
    local originalLock = nil
    local originalPedLock = nil
    local keyChanged = false

    local function restoreVehicle0172()
        if valid(trackedCar) then
            if keyChanged then
                native(
                    "VEHICLE::_SET_VEHICLE_NEEDS_KEYS",
                    "h,b->",trackedCar,true)
            end

            if originalLock ~= nil then
                native(
                    "VEHICLE::SET_VEHICLE_DOORS_LOCKED",
                    "h,i32->",trackedCar,originalLock)
            end

            if valid(trackedPed) and originalPedLock ~= nil then
                native(
                    "VEHICLE::_SET_VEHICLE_DOORS_LOCKED_FOR_PED",
                    "h,h,b->",trackedCar,trackedPed,originalPedLock)
            end
        end

        trackedCar = nil
        trackedPed = nil
        originalLock = nil
        originalPedLock = nil
        keyChanged = false
        assignedVehicle = nil
    end

    local function isPoliceVehicle0172(car)
        if not valid(car) then return false end

        local ok,result = native(
            "VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE",
            "h->b",car)

        if ok and result == true then
            return true
        end

        local modelOk,model = native(
            "ENTITY::GET_ENTITY_MODEL",
            "h->u64",car)

        if modelOk and type(model) == "string" then
            for _,entry in ipairs(garageCatalog) do
                if string.upper(model) ==
                    string.upper(entry.model) then
                    return true
                end
            end
        end

        return false
    end

    local function authorizeNearby(manual)
        if not duty then return end

        if not accessEnabled then
            if trackedCar then restoreVehicle0172() end
            return
        end

        local me = currentPed()
        local p = position()

        if not valid(me) or not p then return end

        local inOk,inside = native(
            "PED::IS_PED_IN_ANY_VEHICLE",
            "h,b,b,b->b",me,false,false,false)

        if not inOk or inside == true then return end

        local car = nil

        local enteringOk,entering = native(
            "PED::GET_VEHICLE_PED_IS_ENTERING",
            "h,b->h",me,false)

        if enteringOk and isPoliceVehicle0172(entering) then
            car = entering
        end

        if not valid(car) then

            local ok,nearby = native(
                "VEHICLE::GET_CLOSEST_VEHICLE",
                "v3,f32,u64,i32->h",
                p.x,p.y,p.z,7.0,
                "0x0000000000000000",70)

            if ok and isPoliceVehicle0172(nearby) then
                car = nearby
            end
        end

        if not valid(car) then
            local best = 7.0

            for _,entry in ipairs(garageCatalog) do

                local ok,candidate = native(
                    "VEHICLE::GET_CLOSEST_VEHICLE",
                    "v3,f32,u64,i32->h",
                    p.x,p.y,p.z,7.0,
                    entry.model,70)

                if ok and isPoliceVehicle0172(candidate) then

                    local posOk,x,y,z = pcall(
                        vise.native.call,
                        "ENTITY::GET_ENTITY_COORDS",
                        "h,b->v3",candidate,true)

                    if posOk and type(x) == "number"
                        and type(y) == "number"
                        and type(z) == "number" then

                        local distance = dist(
                            p,{x=x,y=y,z=z})

                        if distance < best then
                            best = distance
                            car = candidate
                        end
                    end
                end
            end
        end

        if not valid(car) then
            if trackedCar then
                restoreVehicle0172()
            end
            return
        end

        local seatOk,free = native(
            "VEHICLE::IS_VEHICLE_SEAT_FREE",
            "h,i32->b",car,-1)

        if not seatOk or free ~= true then return end

        if trackedCar ~= car or trackedPed ~= me then
            restoreVehicle0172()

            local lockOk,lock = native(
                "VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS",
                "h->i32",car)

            local pedLockOk,pedLock = native(
                "VEHICLE::_GET_VEHICLE_DOORS_LOCKED_FOR_PED",
                "h,h->b",car,me)

            trackedCar = car
            trackedPed = me

            originalLock = nil
            originalPedLock = nil

            if lockOk and type(lock) == "number" then
                originalLock = lock
            end

            if pedLockOk and type(pedLock) == "boolean" then
                originalPedLock = pedLock
            end

            local keyOk,locked = native(
                "VEHICLE::_VEHICLE_IS_KEY_LOCKED",
                "h->b",car)

            if keyOk and locked == true then
                keyChanged = native(
                    "VEHICLE::_SET_VEHICLE_NEEDS_KEYS",
                    "h,b->",car,false)
            end

            vise.log("[LPD 0172] Vehicule policier reconnu")
        end

        assignedVehicle = car

        local accessGranted = false

        if originalLock ~= nil then
            local ok = native(
                "VEHICLE::SET_VEHICLE_DOORS_LOCKED",
                "h,i32->",car,1)

            accessGranted = accessGranted or ok
        end

        if originalPedLock ~= nil then
            local ok = native(
                "VEHICLE::_SET_VEHICLE_DOORS_LOCKED_FOR_PED",
                "h,h,b->",car,me,false)

            accessGranted = accessGranted or ok
        end

        if manual then
            if accessGranted or keyChanged then
                notify("Central : acces au vehicule autorise")
            else
                notify("Central : verrou incompatible")
            end
        end
    end

    assignPoliceVehicle = function()
        if duty then authorizeNearby(true) end
    end

    local function cleanupService()
        restoreVehicle0172()
        incident = nil
        opened = false
        page = "main"
        selected = 1

        radioMessage = nil
        radioDuration = 0
        radioHistory = {}
        safeActive = false

        if partner then
            dismissPartner()
        end

        assignedVehicle = nil
        lastOrder = ""
        orderTimer = 0
        talkTimer = 0

        vise.log("[LPD 0170] Nettoyage du service")
    end

    LPD_register_tick(function(dt)
        if not duty then

            if wasOnDuty then
                cleanupService()
                wasOnDuty = false
            end

            radioMessage = nil
            radioDuration = 0

            timer = 0
            return
        end

        wasOnDuty = true

        if not vise.native.available() then
            return
        end

        timer += dt

        if timer >= 0.5 then
            timer = 0

            if not opened then
                authorizeNearby()
            end
        end
    end)
end

vise.log("[LPD] Alpha 0.17.0 Immersion Update loaded")


do
    local patrolDestination = nil

    local previousPatrol0171 = newPatrol

    newPatrol = function()
        local before = incident

        previousPatrol0171()

        if incident and incident ~= before then
            patrolDestination = incident
        end
    end

    local function clearPatrolGPS()
        if not patrolDestination then return end

        local ok,current = pcall(
            GameUI.map.destination.get)

        if ok and current
            and type(current.x) == "number"
            and type(current.y) == "number"
            and type(current.z) == "number" then

            if dist(current,patrolDestination) < 10 then
                pcall(GameUI.map.destination.clear)
            end
        end

        patrolDestination = nil
    end

    local previousEnd0171 = endDuty

    endDuty = function()
        if duty then
            clearPatrolGPS()
        end

        previousEnd0171()

        if not duty then
            radioMessage = nil
            radioDuration = 0
            opened = false
        end
    end

    local previousFinish0171 = finishPatrol

    finishPatrol = function()
        previousFinish0171()

        if incident == nil then
            clearPatrolGPS()
        end
    end
end

vise.log("[LPD] Alpha 0.17.1 Cleanup Hotfix")

-- LPD CHARACTER SEPARATION 0173

do
    local timer = 0
    local parkedPed = nil

    local function valid(ped)
        return ped ~= nil and
            vise.native.handle_valid(ped)
    end

    LPD_register_tick(function(dt)
        if not duty or not valid(originalPed) then
            parkedPed = nil
            timer = 0
            return
        end

        local me = currentPed()

        if not valid(me) or me == originalPed then
            return
        end

        timer += dt

        if timer < 2.0 and parkedPed == originalPed then
            return
        end

        timer = 0

        local ok,group = pcall(
            vise.native.call,
            "PED::GET_PED_GROUP_INDEX",
            "h->h",me)

        if ok and valid(group) then

            local checked,member = pcall(
                vise.native.call,
                "PED::IS_PED_GROUP_MEMBER",
                "h,h,b->b",originalPed,group,false)

            if checked and member == true then
                pcall(
                    vise.native.call,
                    "PED::REMOVE_PED_FROM_GROUP",
                    "h->",originalPed)
            end
        end

        pcall(
            vise.native.call,
            "TASK::TASK_STAND_STILL",
            "h,i32->",originalPed,3000)

        if parkedPed ~= originalPed then
            parkedPed = originalPed
            vise.log("[LPD 0173] Personnage original separe")
        end
    end)
end


-- LPD STABILITY 0174A

do
    local previousDuty = false

    LPD_register_tick(function(dt)
        if duty then
            previousDuty = true
            return
        end

        if previousDuty then
            previousDuty = false

            radioMessage = nil
            radioDuration = 0
            opened = false

            if subtitle0173 then
                pcall(vise.subtitle.clear,subtitle0173)
                subtitle0173 = nil
            end

            vise.log("[LPD 0174A] Interface nettoyee")
        end
    end)
end


-- LPD SECURE ACCESS 0174B

do
    local function readNative(name,sig,...)

        local ok,value = pcall(
            vise.native.call,name,sig,...)

        if not ok then
            vise.log("[LPD 0174B] " ..
                name .. " : " .. tostring(value))
            return nil
        end

        return value
    end

    local function diagnostic()

        local ped = currentPed()
        local p = position()

        if not p or not ped
            or not vise.native.handle_valid(ped) then
            return
        end

        updateNearest()

        local wanted = readNative(
            "PLAYER::GET_PLAYER_WANTED_LEVEL",
            "h->i32",ped)

        local cap = readNative(
            "PLAYER::GET_MAX_WANTED_LEVEL",
            "->i32")

        vise.log("[LPD 0174B] Service=" ..
            tostring(duty) ..
            " Wanted=" .. tostring(wanted) ..
            " Cap=" .. tostring(cap))

        vise.log(string.format(
            "[LPD 0174B] Position %.3f %.3f %.3f",
            p.x,p.y,p.z))

        if nearest then
            vise.log("[LPD 0174B] Station=" ..
                nearest.name ..
                " Distance=" .. tostring(nearestDistance))
        end

        if not duty then return end

        if not nearest or nearestDistance > 80 then
            return
        end

        local target = readNative(
            "PLAYER::_GET_PROMPT_TARGET_ENTITY",
            "->h")

        if not target
            or not vise.native.handle_valid(target) then

            vise.log("[LPD 0174B] Aucun objet cible")
            return
        end

        local exists = readNative(
            "ENTITY::DOES_ENTITY_EXIST",
            "h->b",target)

        if exists ~= true then return end

        local model = readNative(
            "ENTITY::GET_ENTITY_MODEL",
            "h->u64",target)

        local door = readNative(
            "OBJECT::_IS_PROP_A_DOOR",
            "h->b",target)

        vise.log("[LPD 0174B] Modele=" ..
            tostring(model) ..
            " Porte=" .. tostring(door))
    end

    LPD_register_tick(function()

        if not vise.native.available() then
            return
        end

        if vise.input.is_down("CTRL")
            and vise.input.just_pressed("F7") then

            diagnostic()

            vise.log("[LPD 0174B] Diagnostic termine")
        end
    end)
end

vise.log("[LPD] Alpha 0.17.4B Secure Access chargee")


-- LPD SERVICE ACCESS 0177

do
    local gate = nil
    local elapsed = 0

    local storageKey = "police_gates_0177"

    local loaded,registry = pcall(
        vise.storage.get,storageKey)

    if not loaded or type(registry) ~= "table" then
        registry = {}
    end

    local seed = {id="0x60DE1756B27AC83D",station="Vice Dale Police Department",coords={x=-817.371,y=824.426,z=3.215},direction=1}

    if seed and not registry[seed.id] then
        registry[seed.id] = seed
    end

    local function validEntry(entry)
        return type(entry) == "table"
            and type(entry.id) == "string"
            and #entry.id == 18
            and string.match(entry.id,"^0x%x+$") ~= nil
            and type(entry.coords) == "table"
            and type(entry.coords.x) == "number"
            and type(entry.coords.y) == "number"
            and type(entry.coords.z) == "number"
    end

    local function call(name,sig,...)
        local ok,result = pcall(vise.native.call,name,sig,...)

        if not ok then
            vise.log("[LPD 0177 GATE] " ..
                name .. " : " .. tostring(result))
        end

        return ok,result
    end

    local function ready(id)
        local ok,registered = call(
            "OBJECT::_HAS_DOOR_BEEN_REGISTERED",
            "u64->b",id)

        if not ok or registered ~= true then
            return false
        end

        local loaded,physics = call(
            "OBJECT::DOOR_SYSTEM_GET_IS_PHYSICS_LOADED",
            "u64->b",id)

        return loaded and physics == true
    end

    local function gateContext()
        if not duty then return nil end

        updateNearest()

        local p = position()

        if not p or not nearest
            or nearestDistance > 80 then
            return nil
        end

        return {
            station=nearest.name,
            coords={x=p.x,y=p.y,z=p.z}
        }
    end

    vise.exports.provide(
        "lpd.0177.context",gateContext)

    local function calibrate()
        local ctx = gateContext()
        if not ctx then return end

        if gate and gate.phase ~= "idle" then return end

        local candidate = nil

        if vise.exports.has("lpd.0177.candidate") then
            local ok,result = pcall(
                vise.exports.call,
                "lpd.0177.candidate")

            if ok then candidate = result end
        end

        if not validEntry(candidate) then
            if ctx.station == "Vice Dale Police Department"
                and not registry["0x60DE1756B27AC83D"] then

                candidate = {
                    id="0x60DE1756B27AC83D",
                    station=ctx.station,
                    coords=ctx.coords,
                    direction=1
                }
            else
                notify("Central : portail deja connu ou captures requises")
                return
            end
        end

        if candidate.station ~= ctx.station
            or dist(ctx.coords,candidate.coords) > 4 then

            notify("Central : rapprochez-vous du portail capture")
            return
        end

        if not ready(candidate.id) then
            notify("Central : portail indisponible")
            return
        end

        registry[candidate.id] = candidate

        local ok,saved = pcall(
            vise.storage.set,storageKey,registry)

        if not ok or saved ~= true then
            notify("Central : portail enregistre pour cette session")
        else
            notify("Central : portail memorise")
        end

        vise.log("[LPD 0177 GATE] REGISTER " ..
            candidate.station .. " " .. candidate.id)
    end

    local function updateGate()
        local p = position()
        if not p then return end

        if not gate or gate.phase == "idle" then
            if not duty then
                gate = nil
                return
            end

            local best = nil
            local distanceMin = 5.0

            for _,entry in pairs(registry) do
                if validEntry(entry) then
                    local d = dist(p,entry.coords)

                    if d < distanceMin then
                        best = entry
                        distanceMin = d
                    end
                end
            end

            if not best then
                gate = nil
                return
            end

            gate = {
                id=best.id,
                coords=best.coords,
                direction=best.direction == -1 and -1 or 1,
                phase="idle"
            }
        end

        local distance = dist(p,gate.coords)

        if gate.phase == "idle" then
            if not duty or distance > 5 then return end
            if not ready(gate.id) then return end

            local lockOk,locked = call(
                "OBJECT::_IS_LOCKED_DOOR",
                "u64->b",gate.id)

            local ratioOk,ratio = call(
                "OBJECT::_GET_DOOR_OPEN_RATIO",
                "u64->f32",gate.id)

            if not lockOk or type(locked) ~= "boolean"
                or not ratioOk or type(ratio) ~= "number" then
                return
            end

            gate.oldLock = locked
            gate.oldRatio = ratio

            if locked then
                local requested = call(
                    "OBJECT::_REQUEST_SET_DOOR_FLAGS",
                    "u64,b,i32,i32,i32->",
                    gate.id,true,1,0,0)

                if not requested then return end
            end

            gate.phase = "unlock"

        elseif gate.phase == "unlock" then

            if distance > 8 or not duty then
                gate.phase = "restore"
                return
            end

            if not ready(gate.id) then return end

            local ok,locked = call(
                "OBJECT::_IS_LOCKED_DOOR",
                "u64->b",gate.id)

            if ok and locked == false then
                local opened = call(
                    "OBJECT::_SET_DOOR_OPEN_RATIO",
                    "u64,f32,b,i32->",
                    gate.id,gate.direction or 1.0,false,2)

                if opened then
                    gate.phase = "open"
                end
            end

        elseif gate.phase == "open" then

            if distance > 8 then
                gate.phase = "restore"
            end

        elseif gate.phase == "restore" then

            if distance <= 8 then return end
            if not ready(gate.id) then return end

            local ok = call(
                "OBJECT::_SET_DOOR_OPEN_RATIO",
                "u64,f32,b,i32->",
                gate.id,gate.oldRatio,false,2)

            if ok then
                gate.phase = "closing"
            end

        elseif gate.phase == "closing" then

            if distance <= 8 then return end
            if not ready(gate.id) then return end

            local ok,ratio = call(
                "OBJECT::_GET_DOOR_OPEN_RATIO",
                "u64->f32",gate.id)

            if not ok or type(ratio) ~= "number" then return end

            if math.abs(ratio-gate.oldRatio) > 0.08 then
                return
            end

            if gate.oldLock then
                local requested = call(
                    "OBJECT::_REQUEST_SET_DOOR_FLAGS",
                    "u64,b,i32,i32,i32->",
                    gate.id,true,1,1,0)

                if not requested then return end
                gate.phase = "relock"
            else
                gate.phase = "idle"
            end

        elseif gate.phase == "relock" then

            if not ready(gate.id) then return end

            local ok,locked = call(
                "OBJECT::_IS_LOCKED_DOOR",
                "u64->b",gate.id)

            if ok and locked == true then
                gate.phase = "idle"
            end
        end
    end

    -- LPD GATES 0190
    local GATES, PRIVATE = {}, {}
    for name in string.gmatch([[
        gate_chainlink_01a_l gate_chainlink_03a_l gate_chainlink_03a_r gate_chainlink_06a_l
        gate_chainlink_06a_r gate_chainlink_07a_r gate_comms_01a gate_compound_02a
        gate_compound_02b_l gate_compound_02b_r gate_dn_06_01b gate_fence_wire_02a
        gate_fence_wire_03a_l gate_fence_wire_03a_r gate_fencechainlink_01d gate_fencechainlink_01e
        gate_fencechainlink_02a gate_fencechainlink_04a gate_fencechainlink_06a gate_fencechainlink_06a_nc
        gate_fencechainlink_06a_pi_nc gate_fencechainlink_06b gate_fencechainlink_06c gate_fencechainlink_07a
        gate_fencechainlink_10b gate_fencewire_01a gate_fencewire_01c gate_fencewire_01d_l
        gate_fencewire_01d_r gate_hydraulichanger_01a gate_military_01a gate_nuclearpowerstation_01a
        gate_prison_03a gate_retail_04b gate_security_04a gate_security_06a gate_substation_01a_r
        gate_tw2_20_01a gate_tw2_pi_01a_nc gate_yard_03a_l fence_rail_gate_02a
        barrier_manual_mar03_01a barrier_mechanical_01a barrier_mechanical_01b barrier_mechanical_02b
        barrier_mechanical_03a barrier_mechanical_03b barrier_mechanical_03c barrier_mechanical_04a
    ]], "%S+") do
        table.insert(GATES, vise.mm3_64("prop_am_" .. name))
    end
    -- Portails et garages de particuliers : jamais ouverts.
    for name in string.gmatch([[
        door_gar_03a_3m5x3m5x4m5 door_gar_03a_3m5x3mx4m5 door_gar_03a_6mx2m6x4m5 door_gar_03a_7mx3mx3m6
        door_res_hangar_01a_16m5x5m door_res_hangar_01a_16m6x10m door_res_sliding_03a_l
        door_roller_02a_3m5x3m5xm5 door_roller_02a_3m5x3mxm5 door_roller_02a_3m5x4mxm5
        door_roller_02a_3mx2m7xm5 door_roller_02a_3mx2m7xm5_pl door_roller_02a_3mx3m5xm5 door_roller_02a_3mx3mxm5
        gate_farm_04a gate_fencewood_04a gate_fencewood_18a gate_fencewood_res_01a gate_fencewood_res_02a
        gate_motel_01a gate_res_01a_l gate_res_01a_r gate_res_02a_l gate_res_02a_r gate_res_04d_r
        gate_res_06a_l gate_res_06a_r gate_res_17a gate_res_18a gate_res_21b_l gate_res_21b_r
        gate_res_25a_l gate_res_25a_r gate_res_26a_l gate_res_26a_r gate_res_27c gate_res_31b_r
        gate_res_35a_l gate_res_42a gate_res_42b gate_res_46a gate_res_51a gate_res_55a_l
        gate_res_55a_r gate_res_59a
    ]], "%S+") do
        PRIVATE[vise.mm3_64("prop_am_" .. name)] = true
    end
    local gates0190, widths, modelIndex, probe = {}, {}, 0, nil

    local function addGate(id, coords)
        if type(id) ~= "string" or id == "0x0000000000000000" or gates0190[id] or not coords then return end
        gates0190[id] = {id = id, coords = coords, phase = "idle", direction = 1, time = 0}
    end

    local function addObject(object, anyWide)
        if not object or not vise.native.handle_valid(object) then return end
        local doorOk, isDoor = call("OBJECT::_IS_PROP_A_DOOR", "h->b", object)
        if not doorOk or isDoor ~= true then return end
        if anyWide then
            local ok, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", object)
            if not ok or type(model) ~= "string" or PRIVATE[model] then return end
            if widths[model] == nil then
                local low, high = buffer.create(32), buffer.create(32)
                local sizeOk = call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, low, high)
                widths[model] = if sizeOk then math.max(
                    buffer.readf32(high, 0) - buffer.readf32(low, 0),
                    buffer.readf32(high, 4) - buffer.readf32(low, 4)) else 0
            end
            if not (widths[model] >= 2.2) then return end
        end
        local ok, id = call("OBJECT::_GET_DOOR_FROM_ENTITY", "h->u64", object)
        local posOk, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", object, true)
        if ok and posOk and type(x) == "number" then addGate(id, {x = x, y = y, z = z}) end
    end

    local function probeAhead(me, p, radius)
        if probe then
            local hit, entity = buffer.create(16), buffer.create(16)
            local ok, state = call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32",
                probe, hit, buffer.create(32), buffer.create(32), entity, false)
            if ok and state == 1 then return end
            probe = nil
            if ok and state == 2 and buffer.readu8(hit, 0) ~= 0 then
                addObject(buffer.readstring(entity, 0, 16), true)
            end
            return
        end
        local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
            "h,v3->v3", me, 0, radius, 0.2)
        if not ok or type(x) ~= "number" then return end
        local carOk, car = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", me, false)
        local ignored = if carOk and car and vise.native.handle_valid(car) then car else me
        local started, handle = call("SHAPETEST::START_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32",
            p.x, p.y, p.z + 0.2, x, y, z, -1, ignored, 7)
        if started and type(handle) == "number" and handle ~= 0 then probe = handle end
    end

    local function doorRatio(id)
        local ok, ratio = call("OBJECT::_GET_DOOR_OPEN_RATIO", "u64->f32", id)
        return if ok and type(ratio) == "number" then ratio else nil
    end
    local function doorLocked(id)
        local ok, locked = call("OBJECT::_IS_LOCKED_DOOR", "u64->b", id)
        return if ok and type(locked) == "boolean" then locked else nil
    end
    local function setRatio(id, ratio)
        call("OBJECT::_SET_DOOR_OPEN_RATIO", "u64,f32,b,i32->", id, ratio, false, 2)
    end
    local function setLock(id, locked)
        call("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", id, true, 1, if locked then 1 else 0, 0)
    end
    local function setPhase(e, phase)
        vise.log("[LPD 0190 PORTAIL] " .. e.id .. " " .. e.phase .. " -> " .. phase)
        e.phase, e.time = phase, 0
    end

    -- Renvoie true quand le portail n'a plus besoin de suivi.
    local function stepGate(e, distance, radius, dt)
        e.time += dt
        local wantOpen = duty and distance <= radius + 6
        if e.phase == "idle" then
            if not wantOpen then return true end
            if distance > radius or not ready(e.id) then return false end
            local locked, ratio = doorLocked(e.id), doorRatio(e.id)
            if locked == nil or ratio == nil or math.abs(ratio) > 0.5 then return false end
            e.oldLock, e.oldRatio = locked, ratio
            if locked then setLock(e.id, false) end
            setPhase(e, "unlock")
        elseif e.phase == "unlock" then
            if not wantOpen then
                setPhase(e, "restore")
            elseif ready(e.id) and doorLocked(e.id) == false then
                setRatio(e.id, e.direction)
                setPhase(e, "opening")
            elseif e.time > 4 then
                setPhase(e, "refused")
            end
        elseif e.phase == "opening" then
            local ratio = doorRatio(e.id)
            if not wantOpen then
                setPhase(e, "restore")
            elseif ratio and math.abs(ratio) > 0.5 then
                setPhase(e, "open")
            elseif e.time > 4 and e.direction == 1 and ratio and math.abs(ratio - e.oldRatio) < 0.05 then
                e.direction, e.time = -1, 0
                setRatio(e.id, -1)
            elseif e.time > 12 then
                setPhase(e, "refused")
            end
        elseif e.phase == "open" or e.phase == "refused" then
            if not wantOpen then setPhase(e, "restore") end
        elseif e.phase == "restore" then
            if distance < 3 or not ready(e.id) then return false end
            setRatio(e.id, e.oldRatio)
            setPhase(e, "closing")
        elseif e.phase == "closing" then
            if not ready(e.id) then return false end
            local ratio = doorRatio(e.id)
            if e.time < 15 and (not ratio or math.abs(ratio - e.oldRatio) > 0.08) then return false end
            if e.oldLock then setLock(e.id, true) end
            setPhase(e, "idle")
            return true
        end
        return false
    end

    local function updateGates0190(dt)
        if not duty and not next(gates0190) then
            probe = nil
            return
        end
        local p, me = position(), currentPed()
        if not p or not me then return end
        local inOk, inside = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", me, false, false, false)
        local radius = if inOk and inside == true then 20 else 8
        if duty then
            for _, entry in pairs(registry) do
                if validEntry(entry) and dist(p, entry.coords) <= radius then
                    addGate(entry.id, entry.coords)
                    local e = gates0190[entry.id]
                    if e and entry.direction == -1 and e.phase == "idle" then e.direction = -1 end
                end
            end
            for _ = 1, 3 do
                modelIndex = modelIndex % #GATES + 1
                local ok, object = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b->h",
                    p.x, p.y, p.z, radius, GATES[modelIndex], false, false)
                if ok then addObject(object, false) end
            end
            probeAhead(me, p, radius)
        else
            probe = nil
        end
        local finished = {}
        for id, e in pairs(gates0190) do
            if stepGate(e, dist(p, e.coords), radius, dt) then table.insert(finished, id) end
        end
        for _, id in ipairs(finished) do gates0190[id] = nil end
    end

    LPD_register_unload(function(reason)
        if reason == "shutdown" then return end
        for id, e in pairs(gates0190) do
            if e.phase ~= "idle" then
                setRatio(id, e.oldRatio)
                if e.oldLock then setLock(id, true) end
            end
        end
    end)

    LPD_register_tick(function(dt)
        if not vise.native.available() then return end

        if vise.input.is_down("CTRL")
            and vise.input.just_pressed("F6") then
            calibrate()
        end

        elapsed += dt

        if elapsed < 0.3 then return end
        updateGates0190(elapsed)
        elapsed = 0

        local before = gate and gate.phase or "none"

        local after = gate and gate.phase or "none"

        if before ~= after then
            vise.log("[LPD 0177 GATE] " ..
                before .. " -> " .. after)
        end
    end)
end

vise.log("[LPD] Alpha 0.17.7 Universal Police Access")

-- LPD RESTRICTED AREA DIAGNOSTIC 0179D

do
    local timer = 0
    local remaining = 0
    local capture = 0
    local previousKey = false

    local function read(name,sig,...)
        local ok,result = pcall(vise.native.call,name,sig,...)
        if ok then return tostring(result) end
        return "ERROR"
    end

    local function inspect(label,ped)
        if not ped or not vise.native.handle_valid(ped) then
            return
        end

        local wanted = read(
            "PLAYER::GET_PLAYER_WANTED_LEVEL",
            "h->i32",ped)

        local score = read(
            "LAW::GET_WANTED_SCORE",
            "h->i32",ped)

        local threat = read(
            "LAW::_GET_THREAT_STATE_OF_PED",
            "h->i32",ped)

        local aware = read(
            "LAW::_ARE_ANY_LAW_PEDS_AWARE_OF_PED",
            "h->b",ped)

        local pursuers = read(
            "LAW::_GET_NUM_LAW_PURSUERS",
            "h->u32",ped)

        local incidents = {}

        for slot = 0,2 do
            table.insert(incidents,read(
                "LAW::_GET_WANTED_INCIDENT_FOR_PED",
                "h,i32,b->i32",ped,slot,false))
        end

        vise.log(
            "[LPD 0179D] Capture=" .. tostring(capture) ..
            " PED=" .. label ..
            " Wanted=" .. wanted ..
            " Score=" .. score ..
            " Threat=" .. threat ..
            " Aware=" .. aware ..
            " Pursuers=" .. pursuers ..
            " Incidents=" .. table.concat(incidents,",")
        )
    end

    table.insert(LPD_handlers,1,function(dt)
        if not vise.native.available() then return end

        local key = vise.input.is_key_down(0x11)
            and vise.input.is_key_down(0x78)

        if key and not previousKey then
            capture += 1
            remaining = 5
            timer = 0

            vise.log("[LPD 0179D] DEBUT CAPTURE " ..
                tostring(capture))
        end

        previousKey = key

        if remaining <= 0 then return end

        remaining -= dt
        timer += dt

        if timer >= 0.5 then
            timer = 0

            inspect("ACTIF",currentPed())

            if originalPed and originalPed ~= currentPed() then
                inspect("ORIGINAL",originalPed)
            end
        end

        if remaining <= 0 then
            vise.log("[LPD 0179D] FIN CAPTURE " ..
                tostring(capture))
        end
    end)

    vise.log("[LPD 0179D] Diagnostic charge - CTRL+F9")
end

-- LPD SERVICE 0190
do
    local KEY = "duty_points_0190"
    local loaded, points = pcall(vise.storage.get, KEY)
    if not loaded or type(points) ~= "table" then points = {} end
    local defaults = {
        ["5"] = {x = -2644.80, y = -3518.20, z = 11.00},
        ["6"] = {x = -1276.30, y = -1414.80, z = 4.00},
        ["8"] = {x = -793.50, y = 804.20, z = 5.60}
    }
    for _, station in ipairs(builtinStations) do
        local key = tostring(station.id)
        local c = points[key]
        if type(c) ~= "table" or type(c.x) ~= "number" or type(c.y) ~= "number" or type(c.z) ~= "number" then
            c = defaults[key]
        end
        if c then station.coords = {x = c.x, y = c.y, z = c.z} end
    end

    local function say(message)
        vise.log("[LPD 0190] " .. message)
        pcall(vise.subtitle.show, message, 5000)
    end
    local function clearBlips()
        for id, blip in pairs(stationBlips) do
            pcall(GameUI.remove_blip, blip)
            stationBlips[id] = nil
        end
    end
    local function showBlips()
        mapReady = false
        stationRetry = 10
    end
    local function calibratePoint()
        if duty then return say("LPD : terminez votre service avant de deplacer l'icone") end
        updateNearest()
        local p = position()
        if not p or not nearest or nearestDistance > 150 then
            return say("LPD : aucun commissariat a moins de 150 m")
        end
        nearest.coords = {x = p.x, y = p.y, z = p.z}
        points[tostring(nearest.id)] = {x = p.x, y = p.y, z = p.z}
        local ok, saved = pcall(vise.storage.set, KEY, points)
        clearBlips()
        showBlips()
        say(if ok and saved == true then "LPD : prise de service placee ici - " .. nearest.name
            else "LPD : point garde pour cette session seulement")
    end

    local function native(name, sig, ...)
        local ok, result = pcall(vise.native.call, name, sig, ...)
        if not ok then vise.log("[LPD 0190] " .. name .. " : " .. tostring(result)) end
        return ok, result
    end

    -- Jason ou Lucia : invisible et intouchable pendant le service.
    local hiddenPed = nil
    local function setHidden(ped, hidden)
        native("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, not hidden)
        native("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, hidden)
        native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, hidden)
        if hidden then native("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true) end
        native("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ped, not hidden, not hidden, false)
        if not hidden then native("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false) end
    end
    local function updateHidden()
        local me = currentPed()
        if not me then return end
        local target = nil
        if duty and returnTicks <= 0 and originalPed and originalPed ~= me
            and vise.native.handle_valid(originalPed) then
            target = originalPed
        end
        if hiddenPed == target then return end
        if hiddenPed then setHidden(hiddenPed, false) end
        hiddenPed = target
        if hiddenPed then setHidden(hiddenPed, true) end
        vise.log("[LPD 0190] Personnage d'origine " .. (if hiddenPed then "masque" else "visible"))
    end

    -- Exemption de zone interdite, renouvelee pendant le service.
    local exemptPed, exemptTimer, lastZone = nil, 0, nil
    local function updateExemption(dt)
        if not duty then
            if exemptPed then native("LAW::_REVOKE_PED_TIMED_LAW_EXEMPTION", "h,u32->", exemptPed, 0) end
            exemptPed, exemptTimer, lastZone = nil, 0, nil
            return
        end
        exemptTimer -= dt
        local me = currentPed()
        if not me or (exemptTimer > 0 and exemptPed == me) then return end
        exemptTimer, exemptPed = 5, me
        native("LAW::_REVOKE_PED_TIMED_LAW_EXEMPTION", "h,u32->", me, 0)
        native("LAW::_SET_PED_TIMED_LAW_EXEMPTION", "h,u32,f32->", me, 0, 12)
        local ok, zone = native("LAW::_IS_TRESPASSING_IN_ANY_AREA", "h,i32->b", me, 7)
        local p = position()
        if ok and p and zone ~= lastZone then
            lastZone = zone
            vise.log(string.format("[LPD 0190 ZONE] Interdite=%s Position=%.1f %.1f %.1f",
                tostring(zone), p.x, p.y, p.z))
        end
    end

    local wasOnDuty, uniformDelay, promptShown = false, -1, false
    LPD_register_tick(function(dt)
        if not vise.native.available() then return end
        if vise.input.is_down("CTRL") and vise.input.just_pressed("F9") then
            local ok, err = pcall(function()
                local p = position()
                if not p then return notify("Scan : position indisponible") end
                local me = currentPed()
                local car
                if me then
                    local seated, inside = pcall(vise.native.call, "PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", me, false, false, false)
                    if seated and inside then
                        local found, v = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", me, false)
                        if found then car = v end
                    end
                end
                if not car or not vise.native.handle_valid(car) then
                    local found, v = pcall(vise.native.call, "VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u32,i32->h", p.x,p.y,p.z,8,0,70)
                    if found then car = v end
                end
                if not car or not vise.native.handle_valid(car) then
                    return notify("Scan : aucun vehicule proche")
                end
                local found, model = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", car)
                if not found or type(model) ~= "string" then
                    return notify("Scan : modele illisible")
                end
                vise.log("[LPD TOWSCAN] MODEL="..model)
                for _, slot in ipairs({0x1C9DD6FE,0x428C78D4,0xE8EA14FC,0xFDB508CB,0x96853611,0x5A3D8325,0x32A87BF6}) do
                    local read, item = pcall(vise.native.call, "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "h,u32->u32", car, slot)
                    if read and type(item) == "number" then
                        vise.log(string.format("[LPD TOWSCAN] SLOT=0x%08X ITEM=0x%08X",slot,item))
                    else
                        vise.log(string.format("[LPD TOWSCAN] SLOT=0x%08X unreadable",slot))
                    end
                end
                notify("Scan depanneuse termine : "..model)
            end)
            if not ok then vise.log("[LPD TOWSCAN] ERROR="..tostring(err)) end
        end
        if vise.input.is_down("CTRL") and vise.input.just_pressed("F10") then calibratePoint() end
        if duty and not wasOnDuty then
            wasOnDuty, uniformDelay = true, 0.3
        elseif not duty and wasOnDuty then
            wasOnDuty, uniformDelay = false, -1
            showBlips()
        end
        if duty then
            mapReady = true
            if next(stationBlips) then clearBlips() end
        end
        if uniformDelay > 0 then
            uniformDelay -= dt
            if uniformDelay <= 0 and duty and not originalPed then LPD_frame.choose = true end
        end
        updateHidden()
        updateExemption(dt)
        local close = not duty and nearest ~= nil and nearestDistance <= 10
        if close and not promptShown then say(if LPD_pad.kind == "manette"
            then "LPD : maintenez " .. LPD_pad.actionName() .. " pour prendre votre service"
            else "LPD : F4 pour prendre votre service") end
        promptShown = close
    end)

    LPD_register_unload(function(reason)
        if reason == "shutdown" then return end
        if exemptPed then native("LAW::_REVOKE_PED_TIMED_LAW_EXEMPTION", "h,u32->", exemptPed, 0) end
        if hiddenPed then setHidden(hiddenPed, false) end
        local me, p = currentPed(), position()
        if originalPed and me and p and originalPed ~= me and vise.native.handle_valid(originalPed) then
            native("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->",
                originalPed, p.x, p.y, p.z + 0.05, false, false, false, 0.0)
            switchPed(originalPed)
        end
    end)
end

vise.log("[LPD] Alpha 0.19.0 Entrees, personnage masque et portails")

-- LPD STATION ACCESS 0200
do
    local NO_HANDLE = string.rep("\0", 16)
    local COP_GROUP = 0xA49E591C
    local errors = {}
    local function native(name, sig, ...)
        local ok, result = pcall(vise.native.call, name, sig, ...)
        if not ok and not errors[name] then
            errors[name] = true
            vise.log("[LPD 0200] " .. name .. " : " .. tostring(result))
        end
        return ok, result
    end
    local function exists(entity)
        if type(entity) ~= "string" or entity == NO_HANDLE then return false end
        local ok, result = native("ENTITY::DOES_ENTITY_EXIST", "h->b", entity)
        return ok and result == true
    end
    local function coordsOf(entity)
        local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", entity, true)
        return if ok and type(x) == "number" then {x = x, y = y, z = z} else nil
    end

    -- Liste des PNG ou des vehicules proches (32 au maximum).
    local function nearby(name, sig, me, ...)
        local list, out = {}, buffer.create(16)
        if not native(name, sig, me, out, ...) then return list end
        local address = buffer.readu32(out, 0) + buffer.readu32(out, 4) * 4294967296
        if address == 0 then return list end
        local ok, data = pcall(vise.memory.read, address, 0x28 + 32 * 16)
        if not ok or typeof(data) ~= "buffer" then return list end
        for i = 0, math.min(buffer.readu32(data, 8), 32) - 1 do
            local entity = buffer.readstring(data, 0x28 + i * 16, 16)
            if entity ~= NO_HANDLE then table.insert(list, entity) end
        end
        return list
    end

    -- PORTES : deverrouillees dans tout le commissariat pendant le service.
    local DOORS = {}
    for name in string.gmatch([[
        com_01a com_02a com_03a com_03b com_03e com_03f com_04a com_05a com_06a com_06c com_06d
        com_07a_nrrw com_09a com_18a com_19a com_19a_nrrw com_23a com_26a com_sliding_01a
        comind_01a comind_02a comind_03a_nrrw comind_04a comind_05a comind_06a comind_07a
        comind_09a comind_10a comind_10b comind_11a
    ]], "%S+") do
        table.insert(DOORS, vise.mm3_64("prop_am_door_" .. name .. "_l"))
        table.insert(DOORS, vise.mm3_64("prop_am_door_" .. name .. "_r"))
    end
    local doors, closing, widths = {}, {}, {}
    local doorIndex, probe, side = 0, nil, 0

    local function doorLocked(id)
        local ok, locked = native("OBJECT::_IS_LOCKED_DOOR", "u64->b", id)
        return ok and locked == true
    end
    local function setLock(id, locked)
        native("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", id, true, 1, if locked then 1 else 0, 0)
    end
    local function setRatio(id, ratio)
        native("OBJECT::_SET_DOOR_OPEN_RATIO", "u64,f32,b,i32->", id, ratio, false, 2)
    end

    local function isWide(object)
        local ok, model = native("ENTITY::GET_ENTITY_MODEL", "h->u64", object)
        if not ok or type(model) ~= "string" then return false end
        if widths[model] == nil then
            local low, high = buffer.create(32), buffer.create(32)
            local sizeOk = native("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, low, high)
            widths[model] = if sizeOk then math.max(
                buffer.readf32(high, 0) - buffer.readf32(low, 0),
                buffer.readf32(high, 4) - buffer.readf32(low, 4)) else 0
        end
        return widths[model] >= 2.2
    end

    local function addDoor(object)
        if not vise.native.handle_valid(object) then return end
        local ok, isDoor = native("OBJECT::_IS_PROP_A_DOOR", "h->b", object)
        if not ok or isDoor ~= true then return end
        local idOk, id = native("OBJECT::_GET_DOOR_FROM_ENTITY", "h->u64", object)
        if not idOk or type(id) ~= "string" or id == "0x0000000000000000" or doors[id] then return end
        local coords = coordsOf(object)
        if not coords then return end
        -- Les grands portails sont laisses 6 s au module 0190.
        doors[id] = {coords = coords, wide = isWide(object), age = 0, tries = 0,
            unlocked = closing[id] ~= nil}
        closing[id] = nil
    end

    -- Regarde devant, puis de chaque cote du joueur.
    local function lookAround(me, p)
        if probe then
            local hit, entity = buffer.create(16), buffer.create(16)
            local ok, state = native("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32",
                probe, hit, buffer.create(32), buffer.create(32), entity, false)
            if ok and state == 1 then return end
            probe = nil
            if ok and state == 2 and buffer.readu8(hit, 0) ~= 0 then
                addDoor(buffer.readstring(entity, 0, 16))
            end
        end
        side = (side + 1) % 4
        local x = if side == 1 then 3 elseif side == 3 then -3 else 0
        local ok, tx, ty, tz = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
            "h,v3->v3", me, x, if x == 0 then 6 else 4, 0.2)
        if not ok or type(tx) ~= "number" then return end
        local started, handle = native("SHAPETEST::START_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32",
            p.x, p.y, p.z + 0.2, tx, ty, tz, -1, me, 7)
        if started and type(handle) == "number" and handle ~= 0 then probe = handle end
    end

    local function releaseDoors()
        for id, door in pairs(doors) do
            if door.unlocked then closing[id] = {coords = door.coords, time = 0, wide = door.wide} end
        end
        doors, probe = {}, nil
    end

    local function updateDoors(me, p, inStation, dt)
        if inStation then
            for _ = 1, 6 do
                doorIndex = doorIndex % #DOORS + 1
                local ok, object = native("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b->h",
                    p.x, p.y, p.z, 8, DOORS[doorIndex], false, false)
                if ok then addDoor(object) end
            end
            lookAround(me, p)
            for id, door in pairs(doors) do
                if dist(p, door.coords) <= 10 then
                    door.age += dt
                    if (not door.wide or door.age > 6) and door.tries < 10 and doorLocked(id) then
                        setLock(id, false)
                        door.tries += 1
                        if not door.unlocked then vise.log("[LPD 0200 PORTE] ouverte " .. id) end
                        if door.tries == 10 then vise.log("[LPD 0200 PORTE] refusee " .. id) end
                        door.unlocked = true
                    elseif door.wide and door.unlocked and not door.opened then
                        door.opened = true
                        setRatio(id, 1)
                    end
                end
            end
        elseif next(doors) then
            releaseDoors()
        end
        -- Fin de service ou depart : referme, puis reverrouille.
        for id, door in pairs(closing) do
            if dist(p, door.coords) > 2 then
                if door.time == 0 then setRatio(id, 0) end
                door.time += dt
                if door.time >= 3 then
                    setLock(id, true)
                    closing[id] = nil
                end
            end
        end
    end

    -- POLICIERS : ils te considerent comme un collegue.
    local calm, groupPed, oldGroup = {}, nil, nil
    local function setBlocked(ped, blocked)
        native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, blocked)
    end
    local function leaveGroup()
        if groupPed and oldGroup and exists(groupPed) then
            native("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", groupPed, oldGroup)
        end
        groupPed, oldGroup = nil, nil
    end
    local function releaseCops()
        for ped in pairs(calm) do
            if exists(ped) and ped ~= partner then setBlocked(ped, false) end
        end
        calm = {}
        leaveGroup()
    end
    local function updateCops(me, p, inStation)
        if groupPed and groupPed ~= me then leaveGroup() end
        local friend = inStation and not (LPD_frame.contact and LPD_frame.fugitive)
        if friend and not groupPed then
            local ok, group = native("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", me)
            if ok and type(group) == "number" and group ~= COP_GROUP then
                groupPed, oldGroup = me, group
                native("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", me, COP_GROUP)
            end
        elseif not friend then
            leaveGroup()
        end
        for _, ped in ipairs(if inStation then {} else nearby("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", me, -1)) do
            if ped ~= me and ped ~= partner and ped ~= originalPed and exists(ped) then
                native("LAW::_FORGET_PED_MEMORY_OF_ENTITY", "h,h->", ped, me)
                local ok, cop = native("PED::_IS_PED_A_COP", "h->b", ped)
                if ok and cop == true then
                    if inStation and not calm[ped] then
                        calm[ped] = true
                        setBlocked(ped, true)
                    end
                    local fightOk, fighting = native("PED::IS_PED_IN_COMBAT", "h,h->b", ped, me)
                    if fightOk and fighting == true then
                        native("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
                        vise.log("[LPD 0200] Policier calme")
                    end
                end
            end
        end
        local gone = {}
        for ped in pairs(calm) do
            local c = if exists(ped) then coordsOf(ped) else nil
            if not c or not inStation or dist(p, c) > 100 then table.insert(gone, ped) end
        end
        for _, ped in ipairs(gone) do
            if exists(ped) and ped ~= partner then setBlocked(ped, false) end
            calm[ped] = nil
        end
    end

    -- VEHICULES : tous les vehicules de police vides sont accessibles.
    local cars = {}
    local function unlockCar(car, me)
        local saved = cars[car]
        if not saved then
            local lockOk, lock = native("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", car)
            local keyOk, key = native("VEHICLE::_VEHICLE_IS_KEY_LOCKED", "h->b", car)
            saved = {lock = if lockOk and type(lock) == "number" then lock else 1, key = keyOk and key == true}
            cars[car] = saved
            native("VEHICLE::_SET_VEHICLE_CRIME_RESPONSE_DISABLED", "h,b->", car, true)
            vise.log("[LPD 0200] Vehicule de police accessible")
        end
        native("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car, 1)
        native("VEHICLE::_SET_VEHICLE_DOORS_LOCKED_FOR_PED", "h,h,b->", car, me, false)
        if saved.key then native("VEHICLE::_SET_VEHICLE_NEEDS_KEYS", "h,b->", car, false) end
        native("VEHICLE::SET_VEHICLE_ALARM", "h,b->", car, false)
    end
    local function releaseCars(me)
        local _, mine = native("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", me, false)
        for car, saved in pairs(cars) do
            if exists(car) then
                native("VEHICLE::_SET_VEHICLE_CRIME_RESPONSE_DISABLED", "h,b->", car, false)
                if car ~= mine then
                    native("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car, saved.lock)
                    if saved.key then native("VEHICLE::_SET_VEHICLE_NEEDS_KEYS", "h,b->", car, true) end
                end
            end
        end
        cars = {}
    end
    local function updateCars(me, p)
        for _, car in ipairs(nearby("PED::GET_PED_NEARBY_VEHICLES", "h,buf->", me)) do
            if exists(car) then
                local ok, police = native("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE", "h->b", car)
                local c = if ok and police == true then coordsOf(car) else nil
                if c and dist(p, c) <= 40 then
                    local seatOk, free = native("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", car, -1)
                    if seatOk and free == true then unlockCar(car, me) end
                end
            end
        end
    end

    local active, fast, slow = false, 0, 0
    LPD_register_tick(function(dt)
        if not vise.native.available() then return end
        fast += dt
        slow += dt
        if fast < 0.15 then return end
        fast = 0
        if not duty and not active then return end
        local me, p = currentPed(), position()
        if not me or not p then return end
        local inStation = duty and nearest ~= nil and nearestDistance <= 110
        if duty then
            active = true
            if slow >= 2 then
                slow = 0
                updateCops(me, p, inStation)
                updateCars(me, p)
            end
        elseif active then
            active = false
            releaseCops()
            releaseCars(me)
        end
    end)

    LPD_register_unload(function(reason)
        if reason == "shutdown" then return end
        releaseDoors()
        for id in pairs(closing) do
            setRatio(id, 0)
            setLock(id, true)
        end
        releaseCops()
        local me = currentPed()
        if me then releaseCars(me) end
    end)
end

vise.log("[LPD] Alpha 0.20.0 Acces commissariat et vehicules")

-- LPD DOORS 0230
-- Les portes d'un commissariat sont apprises une fois, avec un budget de
-- 1 ms par image, puis enregistrees. Ensuite : 0,3 ms au plus.
do
    local KEY = "doors_0230"
    local errors = {}
    local function native(name, sig, ...)
        local ok, result = pcall(vise.native.call, name, sig, ...)
        if not ok and not errors[name] then
            errors[name] = true
            vise.log("[LPD 0230] " .. name .. " : " .. tostring(result))
        end
        return ok, result
    end
    local credit, rate, spent, reads = 0, 1, 0, 0
    local function read(address, size)
        while credit <= 0 do vise.wait(0) end
        if address < 65536 or address > 0x7FFFFFFEFFFF then return nil end
        local start = vise.time.clock()
        local ok, data = pcall(vise.memory.read, address, size)
        local cost = math.max((vise.time.clock() - start) * 1000, 0.002)
        credit -= cost
        spent += cost
        LPD_frame.learn += cost
        reads += 1
        return if ok and typeof(data) == "buffer" then data else nil
    end
    local function pointer(data, offset)
        return buffer.readu32(data, offset) + buffer.readu32(data, offset + 4) * 4294967296
    end
    local function idAt(data, offset)
        return string.format("0x%08X%08X", buffer.readu32(data, offset + 4), buffer.readu32(data, offset))
    end

    local stored, saved = pcall(vise.storage.get, KEY)
    local memory = if stored and type(saved) == "table" then saved else {}
    if type(memory.stations) ~= "table" then memory.stations = {} end

    -- APPRENTISSAGE
    local image = nil
    local function header(address)
        local dos = read(address, 64)
        if not dos or buffer.readu16(dos, 0) ~= 0x5A4D then return "none" end
        local offset = buffer.readu32(dos, 0x3C)
        if offset < 64 or offset > 4096 then return "none" end
        local nt = read(address + offset, 96)
        if not nt or buffer.readu32(nt, 0) ~= 0x4550 then return "none" end
        return if buffer.readu32(nt, 8) == 0x6AF783D4
            and buffer.readu32(nt, 0x50) == 184995840 then "game" else "other"
    end
    local function findImage()
        for _, address in ipairs({memory.image or 0, 0x7FFCD2310000, 0x7FFCD4440000}) do
            if header(address) == "game" then return address end
        end
        for _, range in ipairs({{0x7FFC00000000, 0x7FFD00000000}, {0x7FF000000000, 0x7FFFFFFE0000}}) do
            local cursor = range[1]
            while cursor < range[2] do
                if read(cursor, 2) then
                    local walk = cursor - cursor % 65536
                    for _ = 0, 2830 do
                        local kind = header(walk)
                        if kind == "game" then return walk end
                        if kind == "other" then break end
                        walk -= 65536
                    end
                end
                cursor += 0xB000000
            end
        end
        return nil
    end

    local function coordsOf(handle, pool)
        local index = bit32.band(handle, 0x1FFFF)
        if index >= buffer.readu32(pool, 12) then return nil end
        local slot = read(pointer(pool, 0x28) + index * 4, 4)
        if not slot or bit32.band(buffer.readu32(slot, 0), 0x7FE0000) ~= bit32.band(handle, 0xFFFE0000) then
            return nil
        end
        local entity = read(pointer(pool, 0) + index * 0x110 + 0x70, 16)
        if not entity then return nil end
        return {
            x = buffer.readf32(entity, 0) + 32 * buffer.readi16(entity, 12),
            y = buffer.readf32(entity, 4) + 32 * buffer.readi16(entity, 14),
            z = buffer.readf32(entity, 8)
        }
    end

    -- Un passage complet sur le registre. Renvoie le nombre de portes nouvelles.
    local function learnPass(station, list)
        local head = read(image + 0x7C22880, 16)
        local link = read(image + 0xABBE2E8, 8)
        local pool = if link then read(pointer(link, 0), 0x38) else nil
        if not head or not pool or buffer.readu32(pool, 8) ~= 0x110 then return 0 end
        local groups, address = buffer.readu32(head, 0), pointer(head, 8)
        if groups < 1 or groups > 4096 or address == 0 then return 0 end

        local records = {}
        for first = 0, groups - 1, 15 do
            local count = math.min(15, groups - first)
            local data = read(address + first * 0x110, count * 0x110)
            if data then
                for g = 0, count - 1 do
                    local at = g * 0x110
                    for i = 0, 15 do
                        local control, slot = buffer.readu8(data, at + i), at + 16 + i * 16
                        if control < 128 and bit32.band(buffer.readu32(data, slot), 127) == control then
                            table.insert(records, {id = idAt(data, slot), at = pointer(data, slot + 8)})
                        end
                    end
                end
            end
        end
        table.sort(records, function(a, b) return a.at < b.at end)

        -- Les fiches voisines sont lues d'un seul coup.
        local fresh, i = 0, 1
        while i <= #records do
            local last = i
            while last < #records and records[last + 1].at + 0x30 - records[i].at <= 4096 do last += 1 end
            local data = read(records[i].at, records[last].at + 0x30 - records[i].at)
            if not data and last > i then
                last = i
                data = read(records[i].at, 0x30)
            end
            if data then
                for k = i, last do
                    local record = records[k]
                    local offset = record.at - records[i].at
                    local handle = buffer.readu32(data, offset + 0x2C)
                    if handle ~= 0 and handle ~= 0x1FFFF and not list[record.id]
                        and idAt(data, offset + 0x10) == record.id then
                        local c = coordsOf(handle, pool)
                        if c and c.x == c.x and dist(c, station.coords) <= 70 then
                            list[record.id] = {
                                math.floor(c.x * 100) / 100,
                                math.floor(c.y * 100) / 100,
                                math.floor(c.z * 100) / 100
                            }
                            fresh += 1
                        end
                    end
                end
            end
            i = last + 1
        end
        return fresh, #records
    end

    local current, wanted, learning, learnedAt = nil, nil, false, nil
    local function learn(station, list)
        rate = if memory.done and memory.done[tostring(station.id)] then 0.3 else 1
        if not image then
            image = findImage()
            if not image then
                vise.log("[LPD 0230] Registre des portes introuvable")
                return
            end
            memory.image = image
        end
        local calmPasses = 0
        while calmPasses < (if rate == 1 then 2 else 1) and current == station do
            spent, reads = 0, 0
            local fresh, total = learnPass(station, list)
            local count = 0
            for _ in pairs(list) do count += 1 end
            vise.log(string.format("[LPD 0230] %s : %d portes connues, %d nouvelles, registre %d, %d lectures, %.0f ms etales",
                station.name, count, fresh, total or 0, reads, spent))
            if fresh > 0 then
                calmPasses = 0
                pcall(vise.storage.set, KEY, memory)
            else
                calmPasses += 1
            end
        end
        if current == station and rate == 1 then
            if type(memory.done) ~= "table" then memory.done = {} end
            memory.done[tostring(station.id)] = true
            pcall(vise.storage.set, KEY, memory)
            pcall(vise.subtitle.show, "LPD : portes du commissariat reperees", 4000)
        end
    end

    -- Tache de fond separee : rend la main des que le budget est epuise.
    vise.on_tick(function()
        if not wanted or learning then return end
        local station = wanted
        wanted, learning = nil, true
        local ok, err = pcall(learn, station, memory.stations[tostring(station.id)])
        learning = false
        if not ok then vise.log("[LPD 0230] Apprentissage : " .. tostring(err)) end
    end)

    -- PORTES : seulement des appels legers, sur les portes proches.
    local doors, closing, watch, recalls = {}, {}, 0, 0
    local function isLocked(id)
        local ok, locked = native("OBJECT::_IS_LOCKED_DOOR", "u64->b", id)
        return ok and locked == true
    end
    local function isShut(id)
        local ok, ratio = native("OBJECT::_GET_DOOR_OPEN_RATIO", "u64->f32", id)
        return ok and type(ratio) == "number" and math.abs(ratio) < 0.125
    end
    local function unlock(id, method)
        if method == 1 then
            native("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", id, true, 1, 0, 0)
        elseif method == 2 then
            native("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", id, false, 1, 0, 0)
        elseif method == 3 then
            native("OBJECT::_SET_DOOR_FLAG_ENABLED", "u64,u64,b->", id, "0x0000000000000001", false)
        else
            native("OBJECT::_SET_DOOR_ACCESS_TYPE", "u64,u32->", id, 0xB2B8414B)
        end
    end
    local function relock(id, used)
        if used[4] then native("OBJECT::_RESET_DOOR_ACCESS_TYPE", "u64->", id) end
        if used[3] then native("OBJECT::_SET_DOOR_FLAG_ENABLED", "u64,u64,b->", id, "0x0000000000000001", true) end
        if used[2] then native("OBJECT::_CLEAR_DOOR_FLAGS_REQUEST", "u64,b->", id, false) end
        if used[1] then native("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", id, true, 1, 1, 0) end
    end
    local function setRatio(id, ratio)
        native("OBJECT::_SET_DOOR_OPEN_RATIO", "u64,f32,b,i32->", id, ratio, false, 2)
    end
    local function report(id, text)
        vise.log("[LPD 0230 PORTE] " .. id .. " " .. text)
    end
    local function stepDoor(id, d, p, dt)
        local door = doors[id]
        if d > 6 then
            if door and door.open > 0 then
                door.away += dt
                if door.away > 5 then
                    door.open, door.away = 0, 0
                    setRatio(id, 0)
                end
            end
            return
        end
        if not door then
            local ok, known = native("OBJECT::_HAS_DOOR_BEEN_REGISTERED", "u64->b", id)
            if not ok or known ~= true then return end
            door = {method = 0, used = {}, wait = 0, open = 0, away = 0}
            doors[id] = door
            closing[id] = nil
        end
        door.away = 0
        door.wait -= dt
        if door.wait > 0 then return end
        local locked, shut = isLocked(id), isShut(id)
        local front = d <= 2.8
        if locked and door.method < 4 then
            door.method += 1
            door.used[door.method] = true
            door.wait = 0.6
            unlock(id, door.method)
            report(id, string.format("deverrouillage %d a %.1f m", door.method, d))
        elseif not locked and front and shut and door.open < 2 then
            door.open += 1
            door.wait = 1.2
            report(id, "ouverture " .. door.open)
            if door.open == 1 then
                native("OBJECT::_SET_DOOR_RATIO_AWAY_FROM_POSITION", "u64,f32,b,v3,i32->",
                    id, 1, false, p.x, p.y, p.z, 2)
            else
                setRatio(id, 1)
            end
        elseif not locked and front and shut and not door.used[4] then
            door.used[4] = true
            door.open, door.wait = 0, 0.6
            unlock(id, 4)
            report(id, "changement d'acces")
        elseif (locked or (front and shut)) and not door.refused then
            door.refused = true
            report(id, "RESISTE verrouillee=" .. tostring(locked))
        elseif front and not shut and not door.passed then
            door.passed = true
            report(id, "OUVERTE")
        end
    end
    local function releaseDoors()
        for id, door in pairs(doors) do
            if next(door.used) or door.open > 0 then closing[id] = {used = door.used, time = 0} end
        end
        doors = {}
    end
    local function updateDoors(list, p, dt)
        watch += dt
        local best, bestD = nil, math.huge
        for id, c in pairs(list) do
            local dx, dy, dz = p.x - c[1], p.y - c[2], p.z - c[3]
            local d = math.sqrt(dx * dx + dy * dy + dz * dz)
            if d < bestD then best, bestD = id, d end
            if d <= 6 or doors[id] then stepDoor(id, d, p, dt) end
        end
        if watch >= 10 then
            watch = 0
            if best then
                vise.log(string.format("[LPD 0230] Porte la plus proche %s a %.1f m, verrouillee=%s, PNG recalmes=%d",
                    best, bestD, tostring(isLocked(best)), recalls))
                recalls = 0
            end
        end
    end
    local function updateClosing(dt)
        for id, door in pairs(closing) do
            if door.time == 0 then setRatio(id, 0) end
            door.time += dt
            if door.time >= 3 then
                relock(id, door.used)
                closing[id] = nil
            end
        end
    end

    -- LPD IGNORE 0240 : dans le commissariat, les policiers ignorent le joueur.
    local calm, order, turn, clock, noted = {}, {}, 0, 0, 0
    local function exists(ped)
        local ok, result = native("ENTITY::DOES_ENTITY_EXIST", "h->b", ped)
        return ok and result == true
    end
    local function yes(name, sig, ...)
        local ok, result = native(name, sig, ...)
        return ok and result == true
    end
    local function ignorePlayer(ped, cop, on)
        native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, on)
        if not cop then return end
        native("PED::_SET_SHOULD_PED_REACT_TO_EVENTS", "h,b->", ped, not on)
        native("PED::_DISABLE_PED_AMBIENT_INTERACTIONS", "h,i32->", ped, if on then 1 else 0)
        native("PED::SET_PED_CAN_USE_AUTO_CONVERSATION_LOOKAT", "h,b->", ped, not on)
        native("PED::_DONT_BLOCK_PED_AMBIENT_LOOK_AT", "h,b->", ped, not on)
        if on then native("TASK::TASK_CLEAR_LOOK_AT", "h->", ped) end
    end
    -- Releve des PNG proches : une seule lecture memoire toutes les 1,5 s.
    local function findPeople(me)
        local out = buffer.create(16)
        if not native("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", me, out, -1) then return end
        local ok, data = pcall(vise.memory.read, pointer(out, 0), 0x28 + 32 * 16)
        if not ok or typeof(data) ~= "buffer" then return end
        local cops, others = 0, 0
        for i = 0, math.min(buffer.readu32(data, 8), 32) - 1 do
            local ped = buffer.readstring(data, 0x28 + i * 16, 16)
            if vise.native.handle_valid(ped) and ped ~= me and ped ~= partner
                and ped ~= originalPed and not calm[ped] and exists(ped) then
                local cop = yes("PED::_IS_PED_A_COP", "h->b", ped)
                calm[ped] = {cop = cop, wait = 0}
                table.insert(order, ped)
                ignorePlayer(ped, cop, true)
                if cop then cops += 1 else others += 1 end
            end
        end
        if cops + others > 0 and noted < 40 then
            noted += 1
            vise.log(string.format("[LPD 0240] Nouveaux PNG : %d policiers, %d autres", cops, others))
        end
    end
    -- Un seul PNG verifie par image : cout constant.
    local function watchPeople(me)
        if #order == 0 then return end
        turn = turn % #order + 1
        local ped = order[turn]
        local info = calm[ped]
        if ped == partner or not info or not exists(ped) then
            calm[ped] = nil
            order[turn] = order[#order]
            table.remove(order)
            return
        end
        if clock < info.wait or ped == LPD_frame.contact
            or (LPD_frame.custody and LPD_frame.custody[ped]) then return end
        local reason = nil
        if yes("PED::IS_PED_FLEEING", "h->b", ped) then
            reason = "fuite"
        elseif info.cop and yes("PED::IS_PED_IN_COMBAT", "h,h->b", ped, me) then
            reason = "combat"
        elseif info.cop and yes("PED::IS_PED_RESPONDING_TO_THREAT", "h->b", ped) then
            reason = "menace"
        end
        if not reason then return end
        info.wait = clock + 2
        recalls += 1
        native("LAW::_FORGET_PED_MEMORY_OF_ENTITY", "h,h->", ped, me)
        native("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
        ignorePlayer(ped, info.cop, true)
        if info.reason ~= reason then
            info.reason = reason
            vise.log("[LPD 0240] " .. (if info.cop then "Policier" else "PNG") .. " calme : " .. reason)
        end
    end
    local function releasePeople()
        for ped, info in pairs(calm) do
            if ped ~= partner and exists(ped) then ignorePlayer(ped, info.cop, false) end
        end
        calm, order, turn = {}, {}, 0
    end

    local fast, slow = 0, 0
    LPD_register_tick(function(dt)
        if not vise.native.available() then return end
        local station = if duty and nearest and nearestDistance <= 90 then nearest else nil
        if station ~= current then
            releaseDoors()
            releasePeople()
            wanted, learnedAt = nil, nil
            current = station
            if station then native("EVENT::REMOVE_ALL_SHOCKING_EVENTS", "b->", false) end
        end
        fast += dt
        slow += dt
        if station then
            native("EVENT::SUPPRESS_AGITATION_EVENTS_NEXT_FRAME", "->")
            native("EVENT::SUPPRESS_SHOCKING_EVENTS_NEXT_FRAME", "->")
            local key = tostring(station.id)
            if type(memory.stations[key]) ~= "table" then memory.stations[key] = {} end
            local list = memory.stations[key]
            credit = math.min(credit + rate, rate)
            if fast >= 0.15 then
                local p = position()
                if p then
                    -- Un nouveau passage seulement quand le joueur a change d'endroit.
                    if not learning and not wanted and (not learnedAt
                        or dist(p, learnedAt) > (if memory.done and memory.done[key] then 20 else 12)) then
                        learnedAt, wanted = p, station
                    end
                    updateDoors(list, p, fast)
                end
            end
            clock += dt
            local me = currentPed()
            if me and slow >= 1.5 then
                slow = 0
                findPeople(me)
            elseif me then
                watchPeople(me)
            end
        end
        if fast >= 0.15 then
            updateClosing(fast)
            fast = 0
        end
    end)

    LPD_register_unload(function(reason)
        if reason == "shutdown" then return end
        releaseDoors()
        for id, door in pairs(closing) do
            setRatio(id, 0)
            relock(id, door.used)
        end
        releasePeople()
    end)
end

-- LPD CONTROLES A PIED 0260
-- Aucune recherche permanente : une cible n'est cherchee qu'au maintien de la touche.
do
    local PAGE, KEYS_PAGE = "controle0260", "commandes0260"
    local stats = {stops = 0, searches = 0, fines = 0, arrests = 0, road = 0, impounds = 0}
    local road = {}
    do
        local ok, saved = pcall(vise.storage.get, "controles_0260")
        if ok and type(saved) == "table" then
            for name in pairs(stats) do stats[name] = tonumber(saved[name]) or 0 end
        end
    end
    local function count(name)
        stats[name] += 1
        pcall(vise.storage.set, "controles_0260", stats)
    end
    LPD_frame.statsSnapshot = function()
        local result = {}
        for name, value in pairs(stats) do result[name]=value end
        return result
    end
    local errors = {}
    local function native(name, sig, ...)
        if errors[name] then return false, nil end
        local ok, result = pcall(vise.native.call, name, sig, ...)
        if not ok then
            errors[name] = true
            vise.log("[LPD 0260] " .. name .. " : " .. tostring(result))
        end
        return ok, result
    end
    local function yes(name, sig, ...)
        local ok, result = native(name, sig, ...)
        return ok and result == true
    end
    local function exists(ped)
        return ped ~= nil and vise.native.handle_valid(ped) and yes("ENTITY::DOES_ENTITY_EXIST", "h->b", ped)
    end
    local function coords(ped)
        local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
        return if ok and type(x) == "number" then {x = x, y = y, z = z} else nil
    end
    -- Paroles et consignes, sans le prefixe radio du central.
    local shown = nil
    local function tell(message)
        status = message
        vise.log("[LPD 0260] " .. message)
        if shown then pcall(vise.subtitle.clear, shown) end
        local ok, id = pcall(vise.subtitle.show, message, 5000)
        shown = if ok and type(id) == "number" and id ~= 0 then id else nil
    end
    local function pick(list) return list[math.random(1, #list)] end

    -- IDENTITES : entierement fictives.
    local MEN = {"Marcus", "Diego", "Tyler", "Andre", "Luis", "Kevin", "Omar", "Ryan", "Victor", "Caleb", "Rafael", "Dwayne"}
    local WOMEN = {"Sofia", "Kayla", "Maria", "Brianna", "Elena", "Jasmine", "Nicole", "Camila", "Tara", "Monica", "Alicia", "Renee"}
    local NAMES = {"Alvarez", "Boone", "Carter", "Delgado", "Ellis", "Fuentes", "Grady", "Hollis", "Ibarra", "Jensen",
        "Keller", "Landry", "Mercado", "Nolan", "Ortega", "Pruitt", "Quintero", "Ramsey", "Salazar", "Tucker", "Vance", "Whitlock"}
    local WANTED = {"vol a l'etalage", "defaut de comparution", "vol de vehicule", "violences", "cambriolage", "fraude"}
    local ILLEGAL = {"sachet de stupefiants", "arme de poing non declaree", "papiers au nom d'un tiers", "telephones voles", "outils de cambriolage"}
    local HARMLESS = {"cles et telephone", "portefeuille et chewing-gum", "ecouteurs et ticket de bus", "lunettes et creme solaire", "rien de particulier"}

    local function makeProfile(ped)
        local roll = math.random(1, 100)
        local mood = if roll <= 58 then "calme" elseif roll <= 78 then "nerveux" elseif roll <= 100 - 10 * LPD_frame.set.refuse then "menteur" else "fuyard"
        local risky = mood ~= "calme"
        local person = {
            name = pick(if yes("PED::IS_PED_MALE", "h->b", ped) then MEN else WOMEN) .. " " .. pick(NAMES),
            age = math.random(19, 71),
            number = string.format("LD-%03d-%04d", math.random(100, 999), math.random(0, 9999)),
            mood = mood,
            wanted = if math.random(1, 100) <= (if risky then 30 else 4) * LPD_frame.set.crime then pick(WANTED) else nil,
            illegal = if math.random(1, 100) <= (if risky then 40 else 6) * LPD_frame.set.crime then pick(ILLEGAL) else nil,
            belongings = pick(HARMLESS)
        }
        local card = math.random(1, 100)
        person.card = if card <= 78 then "valide" elseif card <= 92 then "expiree" else "absente"
        return person
    end

    local current, known, knownOrder = nil, {}, {}
    local function profileOf(ped)
        if known[ped] then return known[ped] end
        known[ped] = makeProfile(ped)
        table.insert(knownOrder, ped)
        if #knownOrder > 40 then known[table.remove(knownOrder, 1)] = nil end
        return known[ped]
    end

    local function openMenu(name)
        changePage(name)
        opened = true
        local list = rows()
        for i, row in ipairs(list) do
            if row[2] then selected = i break end
        end
    end
    local function closeMenu()
        if page == PAGE then
            changePage("main")
            opened = false
        end
    end

    local function freePed(ped)
        local handle = buffer.create(16)
        buffer.writestring(handle, 0, ped)
        native("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle)
    end
    local function uncuff(ped)
        native("TASK::UNCUFF_PED", "h->", ped)
        native("PED::SET_ENABLE_HANDCUFFS", "h,b,b->", ped, false, false)
    end
    -- GARDE 0280 : plusieurs personnes menottees a la fois.
    local held = {}
    LPD_frame.custody = {}
    local function everyone()
        local list = table.clone(held)
        if current then table.insert(list, current) end
        return list
    end
    local function forget(c)
        local index = table.find(held, c)
        if index then table.remove(held, index) end
        LPD_frame.custody[c.ped] = nil
    end
    local function release(keepStill, which)
        local c = which or current
        if not c then return end
        if c == current then
            current = nil
            LPD_frame.contact = nil
            closeMenu()
        end
        forget(c)
        if not exists(c.ped) then return end
        if not keepStill then
            if yes("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", c.ped, false, false, false) then
                native("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", c.ped)
            end
            if c.cuffed then uncuff(c.ped) end
            if road.back(c) then return end
            native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", c.ped, false)
            native("TASK::CLEAR_PED_TASKS", "h,b,b->", c.ped, false, false)
            native("TASK::TASK_WANDER_STANDARD", "h,f32,i32->", c.ped, 10, 10)
        end
        freePed(c.ped)
    end
    local function releaseAll()
        for _, c in ipairs(everyone()) do release(false, c) end
    end
    local function park()
        if not current then return end
        table.insert(held, current)
        LPD_frame.custody[current.ped] = true
        current, LPD_frame.contact = nil, nil
    end
    local function take(c)
        if c == current then return end
        if current then
            if current.cuffed then park() else release(false) end
        end
        forget(c)
        current, LPD_frame.contact = c, c.ped
    end
    local function inCar(ped)
        return yes("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false)
    end
    local function standHere(c)
        c.follow = false
        native("TASK::CLEAR_PED_TASKS", "h,b,b->", c.ped, false, false)
        native("TASK::TASK_STAND_STILL", "h,i32->", c.ped, -1)
    end

    local function hold(c)
        local me = currentPed()
        native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", c.ped, true)
        native("TASK::CLEAR_PED_TASKS", "h,b,b->", c.ped, false, false)
        if me then
            native("TASK::TASK_TURN_PED_TO_FACE_ENTITY", "h,h,i32,f32,f32,f32->", c.ped, me, 1500, 0, 0, 0)
        end
        c.phase, c.time, c.still, c.stun, c.shock = "stop", 0, false, nil, nil
        LPD_frame.fugitive = false
    end
    -- TASER 0310 : etat releve une fois par fuite, pour le journal.
    function road.taser(me)
        local ok, weapon = native("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", me)
        return ok and type(weapon) == "number" and weapon % 4294967296 == 0xF591E1D5
    end
    local function flee(c)
        local me = currentPed()
        if not me then return end
        vise.log("[LPD 0310] Fuite a pied : taser en main=" .. tostring(road.taser(me)) .. ", allie="
            .. tostring(yes("PED::_IS_FRIENDLY_WITH_PED", "h,h,b,b->b", c.ped, me, true, true)))
        LPD_frame.fugitive = true
        c.stun, c.shock, c.cool = nil, nil, nil
        native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", c.ped, false)
        native("PED::SET_PED_CAN_RAGDOLL", "h,b->", c.ped, true)
        native("PED::SET_ALLOW_LOCKON_TO_PED_IF_FRIENDLY", "h,b->", c.ped, true)
        c.phase, c.time, c.ran = "fuite", 0, true
        closeMenu()
        native("TASK::CLEAR_PED_TASKS", "h,b,b->", c.ped, false, false)
        native("TASK::TASK_FLEE_PED", "h,h,i32,u64->", c.ped, me, 4, "0x0000000000000000")
        tell("L'individu prend la fuite ! Rattrapez-le et maintenez " .. LPD_pad.actionName())
    end

    -- CIBLE : une seule lecture memoire, uniquement a l'appui.
    local function findTarget(me, p)
        local ok, fx, fy = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
            "h,v3->v3", me, 0, 1, 0)
        if not ok or type(fx) ~= "number" then return nil end
        fx, fy = fx - p.x, fy - p.y
        local out = buffer.create(16)
        if not native("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", me, out, -1) then return nil end
        local address = buffer.readu32(out, 0) + buffer.readu32(out, 4) * 4294967296
        local readOk, data = pcall(vise.memory.read, address, 0x28 + 32 * 16)
        if not readOk or typeof(data) ~= "buffer" then return nil end
        local best, bestScore, bestCop = nil, math.huge, false
        for i = 0, math.min(buffer.readu32(data, 8), 32) - 1 do
            local ped = buffer.readstring(data, 0x28 + i * 16, 16)
            if vise.native.handle_valid(ped) and ped ~= me and ped ~= originalPed and ped ~= LPD_frame.backup
                and not (LPD_frame.crew and LPD_frame.crew[ped]) and exists(ped) then
                local c = coords(ped)
                local d = if c then dist(p, c) else math.huge
                if d <= 7 and math.abs(c.z - p.z) < 2.5 then
                    local front = ((c.x - p.x) * fx + (c.y - p.y) * fy) / math.max(d, 0.1)
                    local score = d - front * 3
                    if (front > 0.5 or d < 1.5) and score < bestScore
                        and yes("PED::IS_PED_HUMAN", "h->b", ped)
                        and not yes("PED::IS_PED_DEAD_OR_DYING", "h,b->b", ped, true)
                        and not yes("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false) then
                        best, bestScore = ped, score
                        bestCop = yes("PED::_IS_PED_A_COP", "h->b", ped)
                    end
                end
            end
        end
        return best, bestCop
    end

    local function startStop(ped)
        local person = profileOf(ped)
        native("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        current = {ped = ped, person = person, time = 0, timer = 0, lines = {}}
        LPD_frame.contact = ped
        count("stops")
        road.drill(person, nil)
        if person.mood == "fuyard" and not person.caught then
            flee(current)
            return
        end
        hold(current)
        tell("Police ! Restez ou vous etes.")
        openMenu(PAGE)
    end

    -- Taser en main, touche Agir : tir vers le fuyard, a 12 m au plus et sans obstacle.
    function road.shock(c, me, p, q)
        if c.stun or (c.cool or 0) > c.time then return true end
        if not road.taser(me) then return false end
        local ok, clear = native("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", me, c.ped, false, false)
        if ok and clear == false then return false end
        local d = math.max(dist(p, q), 0.1)
        local x, y = (q.x - p.x) / d, (q.y - p.y) / d
        c.cool, c.shock = c.time + 3, 0.75
        native("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", "v3,v3,i32,b,u32,h,b,f32,b->",
            p.x + x * 0.8, p.y + y * 0.8, p.z + 0.5, q.x + x, q.y + y, q.z + 0.2, 1, true, 0xF591E1D5, me, true, -1, false)
        return true
    end
    local function actionPressed()
        if not vise.native.available() then return end
        if not duty then
            if nearest and nearestDistance <= 16 then
                startDuty()
                if duty and LPD_pad.kind == "manette" then opened = false end
            end
            return
        end
        local me, p = currentPed(), position()
        if not me or not p or LPD_frame.bind then return end
        if inCar(me) then
            road.fromCar(me, p)
            return
        end
        if current and current.phase == "fuite" then
            local c = coords(current.ped)
            if c and dist(p, c) <= 4 then
                current.person.caught = true
                hold(current)
                tell("Individu rattrape.")
                openMenu(PAGE)
            elseif not c or dist(p, c) > 12 or not road.shock(current, me, p, c) then
                tell("Rapprochez-vous a 4 m, ou a 12 m taser en main")
            end
            return
        end
        local ped, cop = findTarget(me, p)
        if (not ped or not road.stop or not road.stop.out) and road.near(p) then
            road.menu()
            return
        end
        for _, c in ipairs(everyone()) do
            if ped == c.ped then
                take(c)
                openMenu(PAGE)
                return
            end
        end
        if current and (not ped or not current.cuffed) then
            local c = coords(current.ped)
            if c and dist(p, c) <= 7 then openMenu(PAGE) else tell("Revenez pres de la personne controlee") end
            return
        end
        if current and ped ~= partner and not cop then
            if #held >= 3 then
                tell("Vous gardez deja quatre personnes")
                return
            end
            park()
        end
        if ped and ped == partner then
            openMenu("partner0123")
        elseif ped and cop then
            if partner then tell("Vous avez deja un collegue") else recruitPartner() end
        elseif ped then
            if yes("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", ped) then
                tell("Cette personne ne peut pas etre controlee")
            else
                startStop(ped)
            end
        else
            local ok, car = native("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u32,i32->h", p.x, p.y, p.z, 5, 0, 70)
            if ok and car and vise.native.handle_valid(car)
                and yes("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE", "h->b", car) then
                assignPoliceVehicle()
            elseif road.stop or not road.parked(me, p) then
                road.fromFoot(me, p)
            end
        end
    end

    -- ACTIONS DU CONTROLE
    local ANSWERS = {
        calme = {"Je rentre du travail, tout va bien.", "Je fais juste un tour.", "Bien sur, posez vos questions."},
        nerveux = {"Euh... je... je n'ai rien fait.", "Ca va durer longtemps ?", "Pourquoi moi ?"},
        menteur = {"J'etais chez ma mere. Enfin, mon cousin.", "Ce sac n'est pas a moi.", "Je m'appelle... attendez."},
        fuyard = {"Je n'ai rien a vous dire.", "Laissez-moi partir !"}
    }
    local function near(c, limit)
        local p, q = position(), coords(c.ped)
        if p and q and dist(p, q) <= limit then return true end
        tell("Approchez-vous de la personne")
        return false
    end
    local function mayFlee(c, chance)
        if c.cuffed or c.ran or c.person.mood == "calme" or math.random(1, 100) > chance * LPD_frame.set.refuse then return false end
        flee(c)
        return true
    end
    local function cuff(c)
        c.cuffed = true
        native("TASK::CLEAR_PED_TASKS", "h,b,b->", c.ped, false, false)
        native("PED::SET_ENABLE_HANDCUFFS", "h,b,b->", c.ped, true, false)
        native("TASK::_CUFF_PED", "h->", c.ped)
        c.checkCuffs = 1.5
    end
    -- MENOTTAGE 0500 : le suspect se retourne, l'officier vient derriere lui et passe les menottes.
    -- Tourne a chaque image uniquement pendant ces quelques secondes.
    function road.binding(c, after)
        if not LPD_frame.set.bind or LPD_frame.bind or c.seated then return false end
        local me, p, q = currentPed(), position(), coords(c.ped)
        if not me or not p or not q or inCar(me) then return false end
        local ok, heading = native("ENTITY::GET_ENTITY_HEADING", "h->f32", c.ped)
        if not ok or type(heading) ~= "number" then return false end
        c.binding, c.still, c.follow = true, true, false
        -- Dos au policier : meme direction que lui.
        local goal = math.atan2(p.x - q.x, q.y - p.y)
        local turn = (goal - heading + math.pi) % (2 * math.pi) - math.pi
        LPD_frame.bind = {c = c, me = me, step = "tourne", time = 0, from = heading, turn = turn, goal = goal, after = after}
        opened = false
        native("TASK::CLEAR_PED_TASKS", "h,b,b->", c.ped, false, false)
        native("TASK::TASK_STAND_STILL", "h,i32->", c.ped, 12000)
        if dist(p, q) > 1.1 then
            native("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", me, c.ped, 3000, 0.9, 1)
        end
        tell(if after == "libere" then "Ne bougez pas, je retire les menottes." else "Tournez-vous, mains dans le dos.")
        return true
    end
    -- Gestes a deux mains du jeu, a hauteur de taille. Le premier est le plus proche d'un menottage.
    road.HANDS = {0xF9EAE62C, 0x87E0781F, 0x821E9167, 0xA1784D18}
    function road.gesture(b, me)
        b.tries = (b.tries or 0) + 1
        b.hand = (LPD_frame.set.hands + b.tries - 2) % #road.HANDS + 1
        local heading = math.atan2(b.at.x - b.to.x, b.to.y - b.at.y) % (2 * math.pi)
        native("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", me, road.HANDS[b.hand], 4000, false, 0, heading, false)
    end
    local function bindEnd(b, done)
        LPD_frame.bind = nil
        b.c.binding = false
        if exists(b.me) then native("TASK::CLEAR_PED_TASKS", "h,b,b->", b.me, false, false) end
        if not done then
            tell("Menottage interrompu, restez pres de la personne")
            return
        end
        if b.after == "libere" then
            b.c.cuffed, b.c.arrested = false, false
            uncuff(b.c.ped)
            hold(b.c)
            tell("Menottes retirees")
        else
            cuff(b.c)
            tell("Menottes passees")
            if b.after == "arrest" then road.arrest(b.c) end
        end
        if current == b.c then openMenu(PAGE) end
    end
    function road.bindStep(dt)
        local b = LPD_frame.bind
        local me, p, q = currentPed(), position(), nil
        if exists(b.c.ped) then q = coords(b.c.ped) end
        if (b.c ~= current and not table.find(held, b.c)) or not duty then
            LPD_frame.bind = nil
            b.c.binding = false
            return
        end
        if not q or not p or me ~= b.me or dist(p, q) > 4.5 then
            bindEnd(b, false)
            return
        end
        b.time += dt
        if b.step == "tourne" then
            local part = math.min(1, b.time / 0.8)
            part = part * part * (3 - 2 * part)
            if not b.turned then
                native("ENTITY::SET_ENTITY_HEADING", "h,f32->", b.c.ped, (b.from + b.turn * part) % (2 * math.pi))
                b.turned = part >= 1
            end
            if b.turned and (dist(p, q) <= 1.3 or b.time >= 3.2) then
                b.step, b.time, b.poll, b.at, b.to = "geste", 0, 0, p, q
                native("TASK::CLEAR_PED_TASKS", "h,b,b->", me, false, false)
                native("ENTITY::SET_ENTITY_HEADING", "h,f32->", me, math.atan2(p.x - q.x, q.y - p.y) % (2 * math.pi))
                road.gesture(b, me)
            end
            return
        end
        b.poll += dt
        if b.poll < 0.1 then return end
        b.poll = 0
        -- Geste refuse par le jeu : le suivant de la liste est essaye une fois.
        if not b.live and b.time >= 0.6 then
            b.live = yes("PED::IS_PED_USING_SCENARIO_HASH", "h,u32->b", me, road.HANDS[b.hand])
            if b.live or b.tries >= 2 then
                vise.log("[LPD 0500] Geste " .. b.hand .. " : " .. (if b.live then "joue" else "non confirme"))
                b.live = true
            elseif b.time >= 1.1 then
                b.time = 0
                road.gesture(b, me)
            end
        end
        if b.time >= 2.8 then bindEnd(b, true) end
    end
    local actions = {}
    function road.arrest(c) actions.arrest(c) end
    function actions.papers(c)
        if not near(c, 6) then return end
        local person = c.person
        if mayFlee(c, 12) then return end
        c.papers = true
        if person.card == "absente" then
            c.lines.identity = "Identite declaree : " .. person.name .. ", " .. person.age .. " ans"
            tell("Je n'ai pas mes papiers sur moi. " .. person.name .. ".")
        else
            c.lines.identity = person.name .. ", " .. person.age .. " ans, piece " .. person.card
            tell("Papiers remis : " .. person.name .. ", no " .. person.number)
        end
    end
    function actions.central(c)
        c.lines.central = "Central : verification en cours..."
        c.timer = 2.5
        notify("Central, verification pour " .. c.person.name)
    end
    function actions.question(c)
        if not near(c, 6) or mayFlee(c, 10) then return end
        local person = c.person
        if person.witness then
            c.lines.statement = "Temoin : " .. person.witness
            tell(c.lines.statement)
            if LPD_frame.witnessDone then LPD_frame.witnessDone(person) end
            return
        end
        if not person.statement then person.statement = pick(ANSWERS[person.mood]) end
        c.lines.statement = "Reponse : " .. person.statement
        tell(c.lines.statement)
    end
    function actions.search(c)
        if not near(c, 3) or mayFlee(c, 25) then return end
        c.searched = true
        count("searches")
        c.lines.search = "Fouille : " .. (c.person.illegal or c.person.belongings)
        tell(c.lines.search)
    end
    function actions.cuffs(c)
        if c.cuffed then
            if near(c, 3) and road.binding(c, "libere") then return end
            c.cuffed, c.arrested, c.follow = false, false, false
            uncuff(c.ped)
            hold(c)
            tell("Menottes retirees")
        elseif near(c, 3) and not mayFlee(c, 20) then
            if road.binding(c, "menottes") then return end
            cuff(c)
            tell("Menottes passees")
        end
    end
    function actions.warn()
        tell("Avertissement donne. La personne peut repartir.")
        release(false)
    end
    function actions.fine(c)
        if not near(c,6) or c.fineIssued then return end
        local reason = if c.papers and c.person.card == "expiree" then "piece expiree"
            elseif c.person.offence then c.person.offence else nil
        if not reason then tell("Aucune infraction confirmee"); return end
        c.fineIssued = true
        count("fines")
        if LPD_frame.ticket then LPD_frame.ticket(c.person.name, "-", 100, reason) end
        tell("Amende de 100 $ : " .. c.person.name)
        release(false)
    end
    function actions.arrest(c)
        if not near(c, 3) or mayFlee(c, 30) then return end
        if not c.cuffed then
            if road.binding(c, "arrest") then return end
            cuff(c)
        end
        local reason = if c.person.wanted and c.verified then "recherche pour " .. c.person.wanted
            elseif c.person.illegal and c.searched then "possession : " .. c.person.illegal
            elseif c.person.offence then c.person.offence
            elseif c.ran then "refus d'obtemperer" else nil
        count("arrests")
        notify(if reason then "Arrestation : " .. reason .. ". Escortez ou embarquez la personne."
            else "Arrestation sans motif etabli, note au rapport.")
        c.arrested = true
    end
    function actions.rights(c)
        if not near(c, 6) then return end
        c.rights = true
        tell("Vous avez le droit de garder le silence et de demander un avocat.")
        LPD_frame.reward(5, "Droits lus a " .. c.person.name)
    end
    function actions.follow(c)
        if c.follow then
            standHere(c)
            tell("Restez ici.")
        elseif near(c, 7) then
            c.follow, c.order, c.still = true, 99, true
            tell("Avancez avec moi.")
        end
    end
    -- Vehicule libre le plus proche : une lecture memoire, uniquement a la demande.
    local function findCar(p, me)
        local out = buffer.create(16)
        if not native("PED::GET_PED_NEARBY_VEHICLES", "h,buf->", me, out) then return nil end
        local address = buffer.readu32(out, 0) + buffer.readu32(out, 4) * 4294967296
        local ok, data = pcall(vise.memory.read, address, 0x28 + 32 * 16)
        if not ok or typeof(data) ~= "buffer" then return nil end
        local best, bestSeat, bestD = nil, nil, 9
        for i = 0, math.min(buffer.readu32(data, 8), 32) - 1 do
            local car = buffer.readstring(data, 0x28 + i * 16, 16)
            if exists(car) then
                local q = coords(car)
                local d = if q then dist(p, q) else math.huge
                if d < bestD then
                    local maxOk, places = native("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", car)
                    for _, seat in ipairs({2, 1, 0}) do
                        if maxOk and type(places) == "number" and seat < places
                            and yes("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", car, seat) then
                            best, bestSeat, bestD = car, seat, d
                            break
                        end
                    end
                end
            end
        end
        return best, bestSeat
    end
    function actions.embark(c)
        if not near(c, 10) then return end
        local me, p = currentPed(), position()
        if not me or not p then return end
        local car, seat = findCar(p, me)
        if not car then
            tell("Aucun vehicule avec une place libre a proximite")
            return
        end
        c.car, c.seat, c.boarding, c.forced, c.follow, c.still = car, seat, 0, false, false, true
        native("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car, 1)
        native("TASK::CLEAR_PED_TASKS", "h,b,b->", c.ped, false, false)
        native("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", c.ped, car, 9000, seat, 1, 0)
        tell("Montez dans le vehicule.")
    end
    function actions.exit(c)
        local ok, car = native("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", c.ped, false)
        if not ok or not car or not vise.native.handle_valid(car) then return end
        c.leaving, c.forced = 0, false
        native("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->",
            c.ped, car, 0, string.rep("\0", 16), "0x0000000000000000", 0)
        tell("Descendez du vehicule.")
    end
    function actions.station(c)
        if LPD_frame.handoff then return LPD_frame.handoff(c) end
        notify("Point de remise indisponible")
        return false
    end
    function actions.unit(c)
        if c.seated then native("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", c.ped) end
        standHere(c)
        notify(c.person.name .. " est confie a une autre unite")
        release(true)
    end
    local CUSTODY = "gardes0280"
    local function custodyRows()
        local list = {}
        for _, c in ipairs(everyone()) do
            if c.cuffed then
                table.insert(list, {c.person.name .. (if c.seated then " - vehicule"
                    elseif c.follow then " - escorte" else " - sur place"), true, c})
            end
        end
        if #list == 0 then table.insert(list, {"Aucune personne menottee", false}) end
        table.insert(list, {"Retour", true})
        return list
    end

    -- CONTROLE ROUTIER 0300 : un seul vehicule suivi, 4 fois par seconde.
    -- Recherche uniquement a l'appui ; rien ne tourne sans controle en cours.
    local ROAD = "route0300"
    do
        local actions0300 = {}
        road.actions = actions0300
        local cars, carOrder = {}, {}
        local ZERO = string.rep("\0", 16)
        local function say(message)
            tell(message)
            LPD_pad.refresh = true
        end
        function road.name(avoid)
            local name = avoid
            while name == avoid do name = pick(if math.random(1, 2) == 1 then MEN else WOMEN) .. " " .. pick(NAMES) end
            return name
        end
        local function carInfo(car, person)
            if cars[car] and cars[car].person == person then return cars[car] end
            local risky = person ~= nil and person.mood ~= "calme"
            local stolen = math.random(1, 100) <= (if risky then 16 elseif person then 2 else 10) * LPD_frame.set.crime
            local a, b = math.random(1, 100), math.random(1, 100)
            local info = {
                plate = string.char(math.random(65, 90), math.random(65, 90), math.random(65, 90))
                    .. " " .. math.random(100, 999),
                person = person,
                stolen = stolen,
                owner = if stolen or not person then road.name(person and person.name) else person.name,
                fault = if person == nil and math.random(1, 100) <= 40
                    then pick({"duree depassee", "place reservee", "gene la circulation"}) else nil,
                insurance = if a <= 80 then "valide" elseif a <= 92 then "expiree" else "absente",
                illegal = if b <= (if risky then 30 else 4) * LPD_frame.set.crime then pick(ILLEGAL) else nil,
                trunk = pick({"courses et bouteilles d'eau", "roue de secours et cric", "sac de sport",
                    "materiel de peche", "coffre vide"})
            }
            road.file(car, info)
            if person and not person.permit then
                local c, d = math.random(1, 100), math.random(1, 100)
                person.permit = if c <= 80 then "valide" elseif c <= 89 then "expire"
                    elseif c <= 95 then "suspendu" else "absent"
                person.alcohol = if d <= (if risky then 30 else 8) * LPD_frame.set.crime then math.random(8, 21)
                    elseif d <= 45 then math.random(1, 6) else 0
            end
            if person and person.drugged == nil then
                person.drugged = math.random(1,100) <= (if risky then 15 else 3) * LPD_frame.set.crime
            end
            cars[car] = info
            table.insert(carOrder, car)
            if #carOrder > 30 then cars[table.remove(carOrder, 1)] = nil end
            return info
        end
        local function speedOf(car)
            local ok, value = native("ENTITY::GET_ENTITY_SPEED", "h->f32", car)
            return if ok and type(value) == "number" then value else 0
        end
        local function driverOf(car, me)
            local ok, ped = native("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", car, -1)
            if not ok or not ped or not exists(ped) or ped == me or ped == partner or ped == originalPed then return nil end
            if not yes("PED::IS_PED_HUMAN", "h->b", ped) or yes("PED::_IS_PED_A_COP", "h->b", ped)
                or yes("PED::IS_PED_DEAD_OR_DYING", "h,b->b", ped, true)
                or yes("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", ped) then return nil end
            return ped
        end
        -- Une seule lecture memoire, uniquement a l'appui.
        local function findRoadCar(me, p, range, angle)
            local ok, fx, fy = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
                "h,v3->v3", me, 0, 1, 0)
            if not ok or type(fx) ~= "number" then return nil end
            fx, fy = fx - p.x, fy - p.y
            local out = buffer.create(16)
            if not native("PED::GET_PED_NEARBY_VEHICLES", "h,buf->", me, out) then return nil end
            local address = buffer.readu32(out, 0) + buffer.readu32(out, 4) * 4294967296
            local readOk, data = pcall(vise.memory.read, address, 0x28 + 32 * 16)
            if not readOk or typeof(data) ~= "buffer" then return nil end
            local list = {}
            for i = 0, math.min(buffer.readu32(data, 8), 32) - 1 do
                local car = buffer.readstring(data, 0x28 + i * 16, 16)
                local q = if exists(car) then coords(car) else nil
                local d = if q then dist(p, q) else math.huge
                if q and d <= range and math.abs(q.z - p.z) < 6 then
                    local front = ((q.x - p.x) * fx + (q.y - p.y) * fy) / math.max(d, 0.1)
                    if front >= angle then table.insert(list, {car = car, score = d + (1 - front) * 60}) end
                end
            end
            table.sort(list, function(a, b) return a.score < b.score end)
            for _, item in ipairs(list) do
                if not yes("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE", "h->b", item.car)
                    and not yes("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", item.car) then
                    local driver = driverOf(item.car, me)
                    if driver then return item.car, driver end
                end
            end
            return nil
        end

        local function brake(s, ms)
            native("TASK::TASK_VEHICLE_TEMP_ACTION", "h,h,i32,i32->", s.driver, s.car, 27, ms)
        end
        local function phase(s, name)
            vise.log(string.format("[LPD 0300] Etape %s, %.1f m/s, %.0f m", name, speedOf(s.car), s.d))
            s.phase, s.time, s.slow, s.forced = name, 0, 0, false
            LPD_pad.refresh = true
        end
        local function muteSiren(s, muted)
            if s.siren and exists(s.mine) then
                native("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", s.mine, muted)
            end
        end
        -- Fin du controle. drive : le conducteur reprend sa route.
        function road.finish(drive)
            local s = road.stop
            if not s then return end
            road.stop = nil
            if page == ROAD then
                changePage("main")
                opened = false
            end
            if s.siren and exists(s.mine) then
                muteSiren(s, false)
                native("VEHICLE::SET_VEHICLE_SIREN", "h,b->", s.mine, false)
            end
            local here = exists(s.car)
            if here then native("VEHICLE::SET_VEHICLE_INDICATOR_LIGHTS", "h,b,b->", s.car, false, false) end
            if not s.out and exists(s.driver) then
                native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", s.driver, false)
                if here and inCar(s.driver) then
                    if drive then
                        native("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", s.car, true, true, false)
                        native("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", s.driver, s.car, 14, 0x104083, false)
                    end
                elseif s.phase ~= "sortie" then
                    native("TASK::TASK_WANDER_STANDARD", "h,f32,i32->", s.driver, 10, 10)
                end
                freePed(s.driver)
            end
            for _, ped in ipairs(s.others) do
                if exists(ped) then
                    native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, false)
                    if here and (s.out or s.impounded) and inCar(ped) then
                        native("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->",
                            ped, s.car, 0, ZERO, "0x0000000000000000", 0)
                    end
                end
            end
            if here then freePed(s.car) end
            LPD_pad.refresh = true
        end
        local function settle(s)
            phase(s, "arret")
            native("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", s.car, false, true, true)
            native("VEHICLE::SET_VEHICLE_INDICATOR_LIGHTS", "h,b,b->", s.car, false, true)
            brake(s, 600000)
            if LPD_frame.set.mute then muteSiren(s, true) end
            say("Vehicule arrete. Approchez a pied et appuyez sur " .. LPD_pad.actionName())
        end
        -- BAS-COTE 0310 : cherche le bord droit devant la voiture, une seule fois par essai.
        function road.on(x, y, z) return yes("PATH::IS_POINT_ON_ROAD", "v3->b", x, y, z) end
        -- Largeur de chaussee a droite d'un point, metre par metre.
        function road.width(s, x, y, z)
            local last = nil
            for right = 0, 13 do
                if not road.on(x + s.fy * right, y - s.fx * right, z) then break end
                last = right
            end
            return last
        end
        -- Distances visees : devant toi a pied, tout pres si tu as choisi l'endroit.
        function road.reach(s, q, speed)
            if s.here then return if speed > 11 then {24, 32, 20} else {15, 22, 30} end
            if s.mine or speed > 13 then return {40, 28, 55} end
            local p = position()
            local along = if p then (p.x - q.x) * s.fx + (p.y - q.y) * s.fy else 0
            return if along >= 10 and along <= 60 then {math.max(14, along), along + 10, 28} else {20, 28, 40}
        end
        local function roadEdge(s, q)
            local ok, ax, ay = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
                "h,v3->v3", s.car, 0, 10, 0)
            if not ok or type(ax) ~= "number" then return nil end
            local fx, fy = (ax - q.x) / 10, (ay - q.y) / 10
            local length = math.sqrt(fx * fx + fy * fy)
            if length < 0.1 then return nil end
            fx, fy = fx / length, fy / length
            s.fx, s.fy = fx, fy
            local headOk, heading = native("ENTITY::GET_ENTITY_HEADING", "h->f32", s.car)
            local speed = speedOf(s.car)
            if speed < 1 and (road.width(s, q.x, q.y, q.z) or 9) <= 1 then return nil, 0, "bord" end
            local reach = road.reach(s, q, speed)
            for _, far in ipairs(reach) do
                local x, y = q.x + fx * far, q.y + fy * far
                for way = 1, 2 do
                    local out, angle, found = buffer.create(16), buffer.create(16), false
                    if way == 1 and headOk and type(heading) == "number" then
                        found = yes("PATH::_GET_POSITION_BY_SIDE_OF_ROAD_USING_HEADING", "v3,f32,buf,buf->b", x, y, q.z, heading, out, angle)
                    elseif way == 2 then
                        found = yes("PATH::GET_POSITION_BY_SIDE_OF_ROAD", "v3,i32,buf->b", x, y, q.z, 0, out)
                    end
                    if found then
                        local g = {x = buffer.readf32(out, 0), y = buffer.readf32(out, 4), z = buffer.readf32(out, 8)}
                        local dx, dy = g.x - q.x, g.y - q.y
                        local ahead, right = dx * fx + dy * fy, dx * fy - dy * fx
                        if ahead >= 8 and ahead <= 70 and right >= 0.8 and right <= 11 and math.abs(g.z - q.z) < 6 then
                            -- Un trou dans la chaussee : c'est une autre route.
                            local joined = true
                            for k = 2, math.floor(right) - 1, 2 do
                                if not road.on(q.x + fx * ahead + fy * k, q.y + fy * ahead - fx * k, q.z) then joined = false break end
                            end
                            if joined then return g, right, "jeu" .. way end
                        end
                    end
                end
            end
            -- Sinon : dernier point encore sur la chaussee, metre par metre vers la droite.
            for _, far in ipairs(if s.here or not s.mine then reach else {28, 40}) do
                local x, y = q.x + fx * far, q.y + fy * far
                local last = road.width(s, x, y, q.z)
                if last and last < 13 then
                    return {x = x + fy * last, y = y - fx * last, z = q.z}, last, "sonde"
                end
            end
            return nil
        end
        local function pullOver(s)
            local q = coords(s.car)
            local g, right, from = nil, 0, ""
            if q then g, right, from = roadEdge(s, q) end
            if g then
                s.goal, s.right = g, right
                phase(s, "range")
                vise.log(string.format("[LPD 0310] Bas-cote (%s) a %.1f m sur la droite", from, right))
                native("TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,i32,i32,f32,f32->",
                    s.driver, s.car, g.x, g.y, g.z, math.clamp(speedOf(s.car), 7, 11), 0, 0, 0x104003, 1.5, 80)
                return
            end
            -- Carrefour ou pont : il roule encore un peu, puis nouvel essai.
            s.tries = (s.tries or 0) + 1
            if from ~= "bord" and s.tries < (if speedOf(s.car) < 1 then 2 else 5) then
                if s.missed then
                    native("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", s.driver, s.car, 9, 0x104083, false)
                end
                phase(s, "signal")
                s.time = -0.5
                return
            end
            vise.log("[LPD 0310] " .. (if from == "bord" then "Deja au bord, arret sur place" else "Aucun bas-cote trouve, arret sur place"))
            phase(s, "frein")
            brake(s, 8000)
        end
        -- LIEU D'ARRET 0400 : il roule au pas jusqu'a ce que tu choisisses l'endroit.
        function road.wait(s)
            phase(s, "attente")
            s.here, s.tries, s.missed = false, 0, nil
            native("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", s.car, true, true, false)
            native("VEHICLE::SET_VEHICLE_INDICATOR_LIGHTS", "h,b,b->", s.car, false, true)
            native("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", s.driver, s.car, 8, 0x104083, false)
        end
        function road.here(s)
            s.here, s.tries, s.missed = true, 0, nil
            say("Arretez-vous ici !")
            pullOver(s)
        end
        function road.speed(kmh)
            return if LPD_frame.set.mph then math.floor(kmh * 0.621371 + 0.5) .. " mph" else kmh .. " km/h"
        end
        local function escape(s, me)
            phase(s, "fuite")
            s.ran, s.close, s.limit = true, 0, math.random(20, 40)
            native("TASK::TASK_FLEE_PED", "h,h,i32,u64->", s.driver, me, 4, "0x0000000000000000")
            say("Refus d'obtemperer ! Suivez le vehicule de pres.")
        end
        -- Le conducteur redemarre pendant la verification de son vehicule vole.
        function road.bolt(s)
            local me = currentPed()
            if not me or not exists(s.driver) then return end
            native("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", s.car, true, true, false)
            native("VEHICLE::SET_VEHICLE_INDICATOR_LIGHTS", "h,b,b->", s.car, false, false)
            native("TASK::CLEAR_PED_TASKS", "h,b,b->", s.driver, false, false)
            muteSiren(s, false)
            if page == ROAD then
                changePage("main")
                opened = false
            end
            escape(s, me)
        end
        local function signal(car, driver, me, mine)
            local person = profileOf(driver)
            local s = {car = car, driver = driver, person = person, info = carInfo(car, person), mine = mine,
                timer = 0, d = 0, lines = {}, others = {}, kmh = math.floor(speedOf(car) * 3.6 + 0.5)}
            road.stop = s
            road.drill(person, s.info)
            native("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", car, true, true)
            native("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", driver, true, true)
            native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", driver, true)
            for seat = 0, 2 do
                local ok, ped = native("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", car, seat)
                if ok and ped and exists(ped) and ped ~= me and ped ~= partner then
                    native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
                    table.insert(s.others, ped)
                end
            end
            if mine and not yes("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", mine) then
                s.siren = true
                native("VEHICLE::SET_VEHICLE_SIREN", "h,b->", mine, true)
            end
            count("road")
            vise.log("[LPD 0300] Controle : " .. s.info.plate .. ", " .. s.kmh .. " km/h, conducteur " .. person.mood)
            if not person.caught and (person.mood == "fuyard" or (person.mood == "nerveux" and math.random(1, 100) <= 12 * LPD_frame.set.refuse)) then
                escape(s, me)
            elseif mine and LPD_frame.set.place == 1 then
                road.wait(s)
                say("Police ! Suivez-le, puis maintenez " .. LPD_pad.actionName() .. " la ou il doit s'arreter.")
            else
                phase(s, "signal")
                say("Police ! Rangez-vous sur le cote. (" .. road.speed(s.kmh) .. ")")
            end
        end
        function road.near(p)
            local s = road.stop
            if not s or s.phase ~= "arret" then return false end
            local q = coords(s.car)
            return q ~= nil and dist(p, q) <= 5
        end
        function road.menu() openMenu(ROAD) end
        function road.fromFoot(me, p)
            local s = road.stop
            if s and s.phase == "attente" then
                road.here(s)
                return
            end
            if s then
                -- Fuyard coince au volant : on le fait sortir.
                if s.phase == "fuite" and s.d <= 6 and speedOf(s.car) < 3 then
                    s.person.caught = true
                    say("Police ! Sortez du vehicule !")
                    s.after = "controle"
                    phase(s, "sortie")
                    native("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->",
                        s.driver, s.car, 0, ZERO, "0x0000000000000000", 0)
                else
                    say("Rapprochez-vous du vehicule controle")
                end
                return
            end
            local car, driver = findRoadCar(me, p, 40, 0.9)
            if car then signal(car, driver, me, nil) else tell("Personne a controler devant vous") end
        end
        function road.fromCar(me, p)
            -- Conducteur emmene et voiture laissee derriere : le controle suivant est permis.
            if road.stop and road.stop.out and road.stop.d > 12 then road.finish(false) end
            local s = road.stop
            if s then
                if s.phase == "attente" then road.here(s)
                elseif s.phase == "fuite" then say("Restez derriere lui, il finira par s'arreter.") else road.menu() end
                return
            end
            local ok, mine = native("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", me, false)
            if not ok or not mine or not vise.native.handle_valid(mine)
                or not yes("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE", "h->b", mine) then
                tell("Prenez un vehicule de police pour un controle routier")
                return
            end
            local car, driver = findRoadCar(me, p, 45, 0.9)
            if car then signal(car, driver, me, mine) else tell("Aucun vehicule a controler devant vous") end
        end
        -- Conducteur libere apres etre descendu : il remonte et repart.
        function road.back(c)
            local s = road.stop
            if not s or not s.out or c.ped ~= s.driver or c.phase ~= "stop" then return false end
            if s.impounded or c.person.offence or not exists(s.car)
                or not yes("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", s.car, -1) then
                road.finish(false)
                return false
            end
            s.out = false
            phase(s, "retour")
            native("TASK::CLEAR_PED_TASKS", "h,b,b->", s.driver, false, false)
            native("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", s.driver, s.car, 12000, -1, 1, 0)
            return true
        end

        local function close(s)
            if s.d <= 5 and s.foot then return true end
            say("Approchez a pied, pres du vehicule")
            return false
        end
        local function order(s, after)
            if after ~= "libre" and #held >= 3 and current then
                say("Vous gardez deja quatre personnes")
                return
            end
            s.after = after
            phase(s, "sortie")
            native("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->",
                s.driver, s.car, 0, ZERO, "0x0000000000000000", 0)
        end
        function actions0300.docs(s)
            if not close(s) then return end
            s.docs = true
            local person = s.person
            s.lines.docs = "Permis " .. person.permit .. " : " .. person.name .. ", " .. person.age .. " ans"
            s.lines.insurance = "Assurance " .. s.info.insurance .. " | plaque " .. s.info.plate
            if person.permit == "suspendu" then person.offence = person.offence or "conduite malgre un permis suspendu" end
            say("Voici mes papiers. " .. person.name .. ".")
        end
        function actions0300.breath(s)
            if not close(s) then return end
            local rate = s.person.alcohol
            s.tested = true
            s.lines.breath = string.format("Alcool : 0.%02d %% (limite 0.08) %s", rate,
                if rate >= 8 then "POSITIF" else "negatif")
            if rate >= 8 then s.person.offence = s.person.offence or "conduite en etat d'ivresse" end
            say(s.lines.breath)
        end
        function actions0300.drug(s)
            if not close(s) or s.drugTested then return end
            s.drugTested = true
            s.lines.drug = if s.person.drugged then "Depistage : POSITIF" else "Depistage : negatif"
            if s.person.drugged then s.person.offence = s.person.offence or "conduite sous stupefiants" end
            say(s.lines.drug)
        end
        function actions0300.trunk(s)
            if not close(s) then return end
            s.searched = true
            count("searches")
            s.lines.trunk = "Vehicule : " .. (s.info.illegal or s.info.trunk)
            if s.info.illegal then s.person.offence = s.person.offence or "possession : " .. s.info.illegal end
            say(s.lines.trunk)
        end
        function actions0300.out(s)
            if not close(s) then return end
            say("Descendez du vehicule.")
            order(s, "controle")
        end
        function actions0300.arrest(s)
            if not close(s) then return end
            say("Vous etes en etat d'arrestation. Descendez.")
            order(s, "arrestation")
        end
        function actions0300.warn()
            say("Avertissement donne. Le conducteur peut repartir.")
            road.finish(true)
        end
        function actions0300.fine(s)
            if not close(s) or s.fineIssued then return end
            local total, reasons = 0, {}
            local function add(amount, reason)
                total += amount
                table.insert(reasons, reason)
            end
            if s.docs and s.person.permit ~= "valide" then add(150,"permis "..s.person.permit) end
            if s.docs and s.info.insurance ~= "valide" then add(200,"assurance "..s.info.insurance) end
            if s.tested and s.person.alcohol >= 8 then add(500,"alcoolemie positive") end
            if s.drugTested and s.person.drugged then add(500,"depistage positif") end
            if total == 0 then
                say("Aucune infraction confirmee : controle ou avertissement")
                return
            end
            s.fineIssued = true
            count("fines")
            if LPD_frame.ticket then LPD_frame.ticket(s.person.name, s.info.plate, total, table.concat(reasons,", ")) end
            say("Amende de " .. total .. " $ dressee a " .. s.person.name)
            road.finish(true)
        end
        function actions0300.impound(s)
            if not close(s) then return end
            if not s.truck and road.choose(s.car, s.info, function(kind)
                if road.stop ~= s then return end
                s.truck = kind
                road.actions.impound(s)
                s.truck = nil
            end) then return end
            s.impounded = true
            count("impounds")
            native("VEHICLE::SET_VEHICLE_UNDRIVEABLE", "h,b->", s.car, true)
            say("Vehicule immobilise : " .. s.info.plate)
            road.tow(s.car, s.info, false, s.truck)
            if s.out then road.finish(false) else order(s, "libre") end
        end
        function actions0300.here(s)
            changePage("main")
            opened = false
            road.here(s)
        end
        function actions0300.move(s)
            changePage("main")
            opened = false
            muteSiren(s, false)
            road.wait(s)
            say("Avancez. Maintenez " .. LPD_pad.actionName() .. " la ou il doit s'arreter.")
        end
        function actions0300.leave()
            say("Controle routier termine")
            road.finish(true)
        end

        function road.rows()
            local s = road.stop
            if not s then return {{"Aucun controle routier en cours", false}, {"Retour", true}} end
            if s.phase == "attente" then
                return {{"Arreter le vehicule ici", true, "here"},
                    {"Abandonner le controle", true, "leave"}, {"Retour", true}}
            end
            if s.phase ~= "arret" then
                return {{"Vehicule " .. s.info.plate .. " : pas encore arrete", false},
                    {"Abandonner le controle", true, "leave"}, {"Retour", true}}
            end
            local list = {{"Vitesse relevee : " .. road.speed(s.kmh), false}}
            for _, name in ipairs({"docs", "insurance", "plate", "file", "vin", "owner", "breath", "drug", "trunk"}) do
                if s.lines[name] then table.insert(list, {s.lines[name], false}) end
            end
            if not s.out then
                table.insert(list, {"Demander permis et assurance", not s.docs, "docs"})
                table.insert(list, {"Test d'alcoolemie", not s.tested, "breath"})
                table.insert(list, {"Depistage de stupefiants", not s.drugTested, "drug"})
            end
            road.fileRows(s, list)
            table.insert(list, {"Fouiller le vehicule", not s.searched, "trunk"})
            if not s.out then
                table.insert(list, {"Faire descendre le conducteur", true, "out"})
                table.insert(list, {"Avertir et laisser partir", true, "warn"})
                table.insert(list, {"Verbaliser", s.docs == true, "fine"})
                table.insert(list, {"Arreter le conducteur", true, "arrest"})
                table.insert(list, {"Deplacer le vehicule plus loin", true, "move"})
            end
            table.insert(list, {"Mettre en fourriere (depanneuse)", true, "impound"})
            if s.out then table.insert(list, {"Terminer avec ce vehicule", true, "leave"}) end
            return list
        end

        -- Le conducteur est descendu : il rejoint les controles a pied et les menottes.
        local function handOver(s, me)
            local after = s.after
            phase(s, "arret")
            native("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", s.car, false, true, true)
            if after == "libre" then
                s.out = false
                road.finish(false)
                return
            end
            if current then
                if current.cuffed then park() else release(false) end
            end
            s.out = true
            current = {ped = s.driver, person = s.person, time = 0, timer = 0, lines = {}, ran = s.ran}
            LPD_frame.contact = s.driver
            if after == "fuite" then
                flee(current)
                return
            end
            hold(current)
            openMenu(PAGE)
            if after == "arrestation" then actions.arrest(current) end
        end
        road.cars, road.info = findRoadCar, carInfo
        function road.halt(s)
            s.person.caught = true
            phase(s, "frein")
            brake(s, 8000)
        end
        function road.track(step)
            local s = road.stop
            if not s then return end
            local q = if exists(s.car) then coords(s.car) else nil
            local me, p = currentPed(), position()
            if not me or not p then return end
            if not q or (not s.out and not exists(s.driver)) then
                road.finish(false)
                return
            end
            if not s.out and yes("PED::IS_PED_DEAD_OR_DYING", "h,b->b", s.driver, true) then
                say("Le conducteur est hors d'etat")
                road.finish(false)
                return
            end
            local was = s.phase
            s.time += step
            s.d, s.foot = dist(p, q), not inCar(me)
            if s.d > (if s.phase == "fuite" then 250 else 120) then
                say(if s.phase == "fuite" then "Vehicule perdu de vue" else "Controle routier abandonne")
                road.finish(true)
                return
            end
            LPD_frame.check(s, step)
            if s.phase ~= "arret" and s.phase ~= was then return end
            if s.phase == "sortie" then
                if not inCar(s.driver) then
                    handOver(s, me)
                elseif s.time >= 5 and not s.forced then
                    s.forced = true
                    native("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", s.driver)
                elseif s.time >= 7 then
                    phase(s, "arret")
                    say("Le conducteur ne peut pas descendre ici")
                end
                return
            elseif s.phase == "retour" then
                if inCar(s.driver) or s.time >= 14 then
                    road.finish(true)
                elseif s.time >= 12 and not s.forced then
                    s.forced = true
                    native("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", s.driver, s.car, -1)
                end
                return
            elseif s.out then
                return
            end
            local speed = speedOf(s.car)
            s.slow = if speed < 0.8 then s.slow + step else 0
            if s.phase == "signal" then
                if s.time >= 1 then pullOver(s) end
            elseif s.phase == "attente" then
                if s.time >= 60 then pullOver(s) end
            elseif s.phase == "range" then
                local left = (s.goal.x - q.x) * s.fx + (s.goal.y - q.y) * s.fy
                if left < 16 and not s.forced then
                    s.forced = true
                    native("TASK::SET_DRIVE_TASK_CRUISE_SPEED", "h,f32->", s.driver, 5)
                end
                -- Il a pris une autre route : nouvel essai depuis sa position.
                local side = math.abs((s.goal.x - q.x) * s.fy - (s.goal.y - q.y) * s.fx)
                if speed > 1 and (s.missed or 0) < 3 and (side > s.right + 5 or (side > 4 and (left < 2 or s.time >= 16))) then
                    vise.log(string.format("[LPD 0310] Trajet devie de %.1f m, nouvel essai", side))
                    s.missed, s.tries = (s.missed or 0) + 1, 0
                    pullOver(s)
                elseif left < 2 or dist(q, s.goal) < 2 or s.slow >= (if left < 5 then 1 else 6) or s.time >= 16 then
                    vise.log(string.format("[LPD 0310] Range : ecart au bas-cote %.1f m, reste %.1f m",
                        side, left))
                    phase(s, "frein")
                    brake(s, 8000)
                end
            elseif s.phase == "frein" then
                if speed < 0.5 then
                    settle(s)
                elseif s.time >= 4 and not s.forced then
                    s.forced = true
                    native("VEHICLE::BRING_VEHICLE_TO_HALT", "h,f32,i32,b,b->", s.car, 6, 2, false, false)
                elseif s.time >= 9 then
                    say("Le conducteur n'a pas pu s'arreter")
                    road.finish(true)
                end
            elseif s.phase == "arret" then
                if speed > 2 and s.time > 1 then
                    s.time = 0
                    brake(s, 600000)
                end
            elseif s.phase == "fuite" then
                if s.time >= 2 and not s.forced and speed < 3 then
                    s.forced = true
                    native("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", s.car, true, true, false)
                    native("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", s.driver, s.car, 32, 0x104003, false)
                end
                if s.d <= 45 or LPD_frame.unitNear then s.close += (if LPD_frame.unitNear then 2 * step else step) end
                if s.slow >= 3 and s.time >= 7 and s.d <= 20 then
                    s.person.caught = true
                    if math.random(1, 100) <= 45 then
                        say("Il abandonne le vehicule !")
                        order(s, "fuite")
                    else
                        settle(s)
                    end
                elseif s.close >= s.limit then
                    s.person.caught = true
                    say("Le conducteur renonce et se range.")
                    pullOver(s)
                end
            end
        end
    end

    -- Chaque decision est signalee a la carriere et aux appels.
    for _, list in ipairs({actions, road.actions}) do
        for _, name in ipairs({"warn", "fine", "arrest", "impound", "station", "unit"}) do
            local before = list[name]
            if before then
                list[name] = function(c)
                    local was, wasFine = c.arrested, c.fineIssued
                    if name == "station" then return before(c) end
                    before(c)
                    if name == "arrest" and (was or not c.arrested) then return end
                    if name == "impound" and not c.impounded then return end
                    if name == "fine" and (wasFine or not c.fineIssued) then return end
                    if LPD_frame.event then LPD_frame.event(name, c) end
                end
            end
        end
    end
    -- MENU
    for _, row in ipairs(mainRows) do
        if row[1] == "Controles d'identite" then row[2] = true end
    end
    table.insert(mainRows, {"Controle routier", true})
    table.insert(mainRows, {"Personnes menottees", true})
    table.insert(mainRows, {"Commandes clavier et manette", true})
    local ACTION_BUTTONS = {"DPAD_RIGHT", "DPAD_UP", "DPAD_DOWN", "LS", "RS"}
    local MENU_BUTTONS = {"DPAD_LEFT", "BACK", "DPAD_UP", "DPAD_DOWN"}
    local ACTION_KEYS = {"E", "G", "H", "K", "T"}
    local function nextOf(list, value, avoid)
        local index = table.find(list, value) or 0
        for _ = 1, #list do
            index = index % #list + 1
            if list[index] ~= avoid then return list[index] end
        end
        return value
    end

    local function arrestLabel(c)
        local known = c.person.offence or (c.person.wanted and c.verified) or (c.person.illegal and c.searched) or c.ran
        return if known then "Arreter (motif etabli)" else "Arreter (aucun motif etabli)"
    end
    local function controlRows()
        local c = current
        if not c or c.phase ~= "stop" then return {{"Aucun controle en cours", false}, {"Retour", true}} end
        if c.binding then return {{"Menottage en cours", false}, {"Retour", true}} end
        local list = {}
        for _, name in ipairs({"identity", "central", "search", "statement"}) do
            if c.lines[name] then table.insert(list, {c.lines[name], false}) end
        end
        if c.cuffed then
            if c.seated then
                table.insert(list, {"Faire descendre du vehicule", not c.leaving, "exit"})
            else
                table.insert(list, {if c.follow then "Arreter l'escorte (rester ici)" else "Escorter (me suivre)",
                    not c.boarding, "follow"})
                table.insert(list, {"Embarquer dans un vehicule", not c.boarding, "embark"})
            end
            if c.arrested then
                table.insert(list, {"Lire ses droits", not c.rights, "rights"})
                table.insert(list, {"Remettre au commissariat", LPD_frame.handoffReady == c, "station"})
                table.insert(list, {"Confier a une autre unite", true, "unit"})
            end
        end
        table.insert(list, {"Demander les papiers", not c.papers, "papers"})
        table.insert(list, {"Verifier au central", c.papers == true and not c.verified and c.timer <= 0, "central"})
        table.insert(list, {"Questionner", true, "question"})
        if c.seated then
            if not c.arrested then table.insert(list, {arrestLabel(c), true, "arrest"}) end
            return list
        end
        table.insert(list, {"Fouiller", not c.searched, "search"})
        table.insert(list, {if c.cuffed then "Retirer les menottes" else "Passer les menottes", not c.boarding, "cuffs"})
        if not c.arrested then
            table.insert(list, {"Avertir et laisser partir", true, "warn"})
            table.insert(list, {"Verbaliser", c.papers == true, "fine"})
            table.insert(list, {arrestLabel(c), true, "arrest"})
        end
        return list
    end

    local oldRows = rows
    rows = function()
        if page == PAGE then return controlRows() end
        if page == ROAD then return road.rows() end
        if page == CUSTODY then return custodyRows() end
        if page == KEYS_PAGE then
            return {
                {"Agir (manette) : maintenir " .. LPD_pad.label(LPD_pad.action), true},
                {"Menu (manette) : maintenir " .. LPD_pad.label(LPD_pad.menu), true},
                {"Agir (clavier) : maintenir " .. LPD_pad.key, true},
                {"Menu (clavier) : " .. LPD_KEYS.Menu .. " | Service : " .. LPD_KEYS.Duty, false},
                {"Retour", true}
            }
        end
        local list = oldRows()
        if page == "reports" then
            table.insert(list, #list, {"Controles : " .. stats.stops .. " | Fouilles : " .. stats.searches, false})
            table.insert(list, #list, {"Amendes : " .. stats.fines .. " | Arrestations : " .. stats.arrests, false})
            table.insert(list, #list, {"Controles routiers : " .. stats.road .. " | Immobilises : " .. stats.impounds, false})
        end
        return list
    end

    local oldActivate = activate
    activate = function()
        local row = rows()[selected]
        if not row or not row[2] then return end
        if page == PAGE or page == ROAD then
            local before = page
            local subject = if page == ROAD then road.stop else current
            local action = row[3] and (if page == ROAD then road.actions else actions)[row[3]]
            if action and subject then
                action(subject)
                -- Les lignes d'information decalent la liste : le curseur suit l'action.
                if page == before then
                    local list = rows()
                    for i, item in ipairs(list) do
                        if item[3] == row[3] then selected = i end
                    end
                    if not list[selected] or not list[selected][2] then LPD_pad.move(1) end
                end
            else
                changePage("main")
            end
            LPD_pad.refresh = true
        elseif page == KEYS_PAGE then
            if selected == 1 then LPD_pad.action = nextOf(ACTION_BUTTONS, LPD_pad.action, LPD_pad.menu)
            elseif selected == 2 then LPD_pad.menu = nextOf(MENU_BUTTONS, LPD_pad.menu, LPD_pad.action)
            elseif selected == 3 then LPD_pad.key = nextOf(ACTION_KEYS, LPD_pad.key)
            else
                changePage("main")
                return
            end
            LPD_pad.refresh = true
            pcall(vise.storage.set, "commandes_0260",
                {action = LPD_pad.action, menu = LPD_pad.menu, key = LPD_pad.key})
        elseif page == CUSTODY then
            if row[3] then
                take(row[3])
                openMenu(PAGE)
            else
                changePage("main")
            end
            LPD_pad.refresh = true
        elseif page == "main" and row[1] == "Personnes menottees" then
            changePage(CUSTODY)
        elseif page == "main" and row[1] == "Commandes clavier et manette" then
            changePage(KEYS_PAGE)
        elseif page == "main" and row[1] == "Controles d'identite" then
            opened = false
            actionPressed()
        elseif page == "main" and row[1] == "Controle routier" then
            opened = false
            local me, p = currentPed(), position()
            if not duty or not me or not p then return end
            if inCar(me) then road.fromCar(me, p)
            elseif road.near(p) then road.menu()
            else road.fromFoot(me, p) end
        else
            oldActivate()
        end
    end

    local oldEnd = endDuty
    endDuty = function()
        road.finish(true)
        releaseAll()
        oldEnd()
    end

    -- SUIVI : seulement les personnes controlees, 4 fois par seconde.
    local function track(c, step)
        if not exists(c.ped) then
            release(false, c)
            return
        end
        if yes("PED::IS_PED_DEAD_OR_DYING", "h,b->b", c.ped, true) then
            tell("La personne controlee est hors d'etat")
            release(true, c)
            return
        end
        c.time += step
        if c.binding then return end
        local me, p, q = currentPed(), position(), coords(c.ped)
        local d = if p and q then dist(p, q) else 0
        if c.phase == "fuite" then
            local stunned = yes("PED::IS_PED_BEING_STUNNED", "h,i32->b", c.ped, 0)
            if c.shock then
                c.shock -= step
                if stunned or c.shock <= 0 then
                    vise.log("[LPD 0310] Tir de taser : effet du jeu=" .. tostring(stunned))
                    c.shock, c.stun = nil, 0
                end
            elseif stunned and not c.stun then
                c.stun = 0
            end
            if c.stun then
                if c.stun == 0 then
                    c.person.caught = true
                    tell("Individu neutralise ! Approchez et maintenez " .. LPD_pad.actionName())
                    if not stunned then hold(c) return end
                end
                c.stun += step
                if (c.stun >= 2 and not stunned) or c.stun >= 8 then hold(c) end
                return
            end
            if d > 90 then
                tell("Individu perdu de vue")
                release(false, c)
            end
            return
        end
        if c.checkCuffs then
            c.checkCuffs -= step
            if c.checkCuffs <= 0 then
                c.checkCuffs = nil
                local ok, cuffed = native("TASK::IS_PED_CUFFED", "h->b", c.ped)
                vise.log("[LPD 0260] Menottes confirmees=" .. tostring(ok and cuffed == true))
            end
        end
        if not c.still and c.time >= 1.6 then
            c.still = true
            native("TASK::TASK_STAND_STILL", "h,i32->", c.ped, -1)
        end
        if c.timer > 0 then
            c.timer -= step
            if c.timer <= 0 then
                c.verified = true
                c.lines.central = if c.person.wanted then "Central : RECHERCHE, " .. c.person.wanted
                    else "Central : aucun mandat"
                notify(c.lines.central)
                LPD_pad.refresh = true
            end
        end
        if c.cuffed then
            c.renew = (c.renew or 0) + step
            if c.renew >= 3 then
                c.renew = 0
                native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", c.ped, true)
            end
        end
        if c.boarding then
            c.boarding += step
            if inCar(c.ped) then
                c.boarding, c.seated = nil, true
                tell(c.person.name .. " est dans le vehicule")
                LPD_pad.refresh = true
            elseif c.boarding >= 9 and not c.forced then
                c.forced = true
                native("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", c.ped, c.car, c.seat)
            elseif c.boarding >= 11 then
                c.boarding = nil
                standHere(c)
                tell("Embarquement impossible. Rapprochez le vehicule.")
            end
        elseif c.leaving then
            c.leaving += step
            if not inCar(c.ped) then
                c.leaving, c.seated = nil, false
                standHere(c)
                tell(c.person.name .. " est sorti du vehicule")
                LPD_pad.refresh = true
            elseif c.leaving >= 6 and not c.forced then
                c.forced = true
                native("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", c.ped)
            elseif c.leaving >= 8 then
                c.leaving = nil
                tell("Sortie impossible ici. Deplacez le vehicule.")
            end
        elseif c.seated then
            if not inCar(c.ped) then
                c.seated = false
                standHere(c)
            end
        elseif c.follow and me then
            c.order = (c.order or 0) + step
            if d > 3 and c.order >= 5 and not inCar(me) then
                c.order = 0
                native("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,b,b,b,b,b->",
                    c.ped, me, 0.7, -1.0, 0, 2, -1, 1.2, true, false, false, false, false)
            end
        end
        if d > (if c.seated then 300 elseif c.cuffed then 120 else 40) then
            tell(if c.cuffed then "Personne menottee perdue de vue" else "Controle abandonne")
            release(c.cuffed == true, c)
        end
    end

    LPD_pad.parent = LPD_pad.parent or {}
    LPD_frame.api = {road = road, native = native, yes = yes, exists = exists, coords = coords, profile = profileOf,
        free = freePed, keys = KEYS_PAGE, everyone = everyone, stand = standHere,
        give = function(c)
            if c == current then
                current, LPD_frame.contact = nil, nil
                closeMenu()
            end
            forget(c)
        end,
        cars = function(me)
            local out, list = buffer.create(16), {}
            if not native("PED::GET_PED_NEARBY_VEHICLES", "h,buf->", me, out) then return list end
            local address = buffer.readu32(out, 0) + buffer.readu32(out, 4) * 4294967296
            local ok, data = pcall(vise.memory.read, address, 0x28 + 32 * 16)
            if not ok or typeof(data) ~= "buffer" then return list end
            for i = 0, math.min(buffer.readu32(data, 8), 32) - 1 do
                local car = buffer.readstring(data, 0x28 + i * 16, 16)
                if vise.native.handle_valid(car) and exists(car) then table.insert(list, car) end
            end
            return list
        end, current = function() return current end,
        catch = function()
            if current and current.phase == "fuite" then
                current.person.caught = true
                hold(current)
            end
        end}
    local elapsed, wasDown = 0, false
    LPD_register_tick(function(dt)
        if LPD_frame.bind and vise.native.available() then road.bindStep(dt) end
        local free = not (opened and (page == PAGE or page == ROAD or string.sub(page, 1, 9) == "tenue0270"))
        local keyDown = free and vise.input.is_down(LPD_pad.key)
        local padDown = free and LPD_pad.present and vise.input.pad_is_down(LPD_pad.action)
        local down = (keyDown or padDown) == true
        local pressed = down and not wasDown
        wasDown = down
        if pressed and road.stop and road.stop.phase == "arret" and road.stop.foot
            and not (current and current.phase == "fuite") then
            -- Pres du vehicule arrete : un simple appui suffit.
            local p = position()
            if p and road.near(p) then
                LPD_pad.hold.action = 1
                actionPressed()
                return
            end
        end
        if LPD_pad.held("action", down, dt) and not (duty and LPD_frame.answer and LPD_frame.answer()) then actionPressed() end

        if not current and #held == 0 and not road.stop then return end
        elapsed += dt
        if elapsed < 0.25 then return end
        local step = elapsed
        elapsed = 0
        if not vise.native.available() then return end
        for _, c in ipairs(everyone()) do track(c, step) end
        road.track(step)
        -- La liste a pu changer : le curseur reste sur une ligne active.
        if opened and (page == PAGE or page == ROAD) then
            local row = rows()[selected]
            if not row then selected = 1 end
            if not row or not row[2] then LPD_pad.move(1) end
        end
    end)

    LPD_register_unload(function(reason)
        if reason ~= "shutdown" then
            road.finish(true)
            releaseAll()
        end
    end)
end

vise.log("[LPD] Alpha 0.26.0 Commandes manette et controles a pied")
vise.log("[LPD 0300] Controles routiers prets")

-- LPD TENUE ET EQUIPEMENT 0270
do
    local PAGE = "tenue0270"
    local UNITS = {
        {"vc", "Vice City", {
            {"H", "Patrouille", "0x905A787467808668"}, {"H", "Moto", "0xB16CFC6294DBBBDC"},
            {"H", "Helicoptere", "0x7D2042290C6283EF"}, {"F", "Patrouille", "0xD7514B926F90F07D"},
            {"F", "Moto", "0xDFF477347FAC5072"}}},
        {"vb", "Vice Beach", {
            {"H", "Patrouille", "0x94158A5F6B0C450A"}, {"H", "Proximite", "0x0BAF7D0D002F6FFE"},
            {"H", "Moto", "0x7B01DF1013D9F4D7"}, {"H", "Plage", "0x5E3EA50245DD7619"},
            {"F", "Patrouille", "0x1A9F44711FCC6BCE"}, {"F", "Proximite", "0x104FC936332E200B"},
            {"F", "Moto", "0xEF6B3FFB9C2FC569"}, {"F", "Plage", "0xF9F15F93B83EE75D"}}},
        {"vd", "Vice-Dale", {
            {"H", "Patrouille", "0x201899B2A249F0FC"}, {"H", "Moto", "0x72C8F87830F72363"},
            {"H", "Nautique", "0x2078E097D8983D22"}, {"H", "Aeroport", "0x0919D05FDCAF3819"},
            {"H", "Aeroport tactique", "0xA18BA334EBDA2C28"}, {"H", "Helicoptere", "0xE666670D0D0827CF"},
            {"F", "Patrouille", "0x1DBEF8DDE258D670"}, {"F", "Moto", "0x83D0A21E7FFBCD25"},
            {"F", "Nautique", "0xBFD119ED676ED92E"}, {"F", "Aeroport", "0x8D0AB576048238D2"}}},
        {"ha", "Hamlet", {
            {"H", "Patrouille", "0x14D45C85EF35F23E"}, {"H", "Proximite", "0xEAF0F93068C22048"},
            {"F", "Patrouille", "0xCD6DE0990EEE91C2"}, {"F", "Proximite", "0x2B13D818F3E5E50D"}}},
        {"kl", "Key Lento", {
            {"H", "Patrouille", "0x48FA43A3052A9F80"}, {"H", "Nautique", "0x22E42094ED6623D4"},
            {"F", "Patrouille", "0x36CB5213A45139F9"}, {"F", "Nautique", "0x771F3F79D38015C0"}}},
        {"ca", "Capri", {
            {"H", "Patrouille", "0x350EEC4E368CD615"}, {"H", "Proximite", "0x2E713F3A837DDE71"},
            {"H", "Nautique", "0xD65CE02A47B24B92"}, {"F", "Patrouille", "0x9FE46B49F4D9A5EA"},
            {"F", "Proximite", "0xED75019EC9F6E151"}, {"F", "Nautique", "0x9DF406F147147EED"}}},
        {"wb", "Watson Bay", {
            {"H", "Patrouille", "0xE91A0B195DB4537F"}, {"H", "Proximite", "0x0956BA27F24BBCB1"},
            {"F", "Patrouille", "0x72EAD83E260C5ACE"}, {"F", "Proximite", "0x2521655E94E6119F"}}},
        {"pg", "Port Gellhorn", {
            {"H", "Patrouille", "0xABF1E9208E7F21EA"}, {"H", "Proximite", "0x9A48388B0AD1E29F"},
            {"H", "Nautique", "0xDAAC0EF73E8C7CE7"}, {"F", "Patrouille", "0x21ADA89B44B3B02C"},
            {"F", "Proximite", "0x420981563ABB7F00"}, {"F", "Nautique", "0x76A541AB1FD878B1"}}},
        {"ab", "Ambrosia", {
            {"H", "Patrouille", "0xFB38739E1536B27F"}, {"H", "Nautique", "0xB6CC503E51E60839"},
            {"F", "Patrouille", "0xE0D227A44387B3E9"}, {"F", "Nautique", "0x5EAA8DB4E0D4C9EB"}}},
        {"lc", "Comte de Leonard", {
            {"H", "Patrouille", "0xB626FC185E068812"}, {"H", "Proximite", "0x95B5EA049863CC93"},
            {"H", "Nautique", "0x3242BDE393884576"}, {"H", "Helicoptere", "0x43AAF17438E2447F"},
            {"F", "Patrouille", "0x51E85DCDE2E476A1"}, {"F", "Proximite", "0xC3710A826B814AD4"},
            {"F", "Nautique", "0xC98208540E810ABA"}}},
        {"mc", "Comte de Mariana", {
            {"H", "Patrouille", "0x16073856C0BAC7F1"}, {"H", "Proximite", "0xFCD7E3A6DE7A1CA3"},
            {"H", "Nautique", "0x40B1153DD19CB3BD"}, {"H", "Helicoptere", "0xF77B9AF8AFF2D484"},
            {"F", "Patrouille", "0x027E03FE868F7130"}, {"F", "Proximite", "0xD76B8C486AFE330F"},
            {"F", "Nautique", "0x2B5D69DD7DEC6241"}}},
        {"kc", "Comte de Kelly", {
            {"H", "Patrouille", "0x291D791AC94A7815"}, {"H", "Proximite", "0x5F3CE8B799B5FDBD"},
            {"H", "Nautique", "0x4F0306372E5CB13C"}, {"H", "Helicoptere", "0xE101F0C412D99452"},
            {"F", "Patrouille", "0xCD43F95909C75EBE"}, {"F", "Proximite", "0x3B070EE77EACCE7E"},
            {"F", "Nautique", "0x94D07EF2A436A0D3"}}},
        {"lx", "Unite LX", {
            {"H", "Patrouille", "0x19BB042A267E2A4F"}, {"H", "Proximite", "0x59D92C7037B22B6B"},
            {"H", "Nautique", "0x02DB487381E8C063"}, {"H", "Tactique", "0xC92A7B24E3281567"},
            {"H", "Helicoptere", "0x887D7A6490884A6D"}, {"F", "Patrouille", "0x8B7C3775D51AD4D4"},
            {"F", "Proximite", "0x04A809E3AC04CBC5"}, {"F", "Nautique", "0x40F1169CCD744A82"}}},
        {"bv", "Unite BV", {
            {"H", "Patrouille", "0xD958FF6A147A4DFC"}, {"H", "Proximite", "0x98DE1B2A94C0E721"},
            {"F", "Patrouille", "0x6B3726AE056E0A24"}, {"F", "Proximite", "0x3FE601453841B7C1"}}},
        {"ws", "Unite WS", {
            {"H", "Patrouille", "0xBC5F27FD146C4DC7"}, {"F", "Patrouille", "0x1D37423FBF83F041"}}},
        {"aa", "Unites speciales", {
            {"H", "Garde de parc", "0xA5624D7F943BF2D0"}, {"H", "Garde nature", "0x4CF70D905763200F"},
            {"H", "SWAT leger", "0xF3DE794C9BFD8990"}, {"H", "SWAT lourd", "0xE30935864A8FDB5A"},
            {"F", "Garde de parc", "0x9B6F23983ACBEF8A"}}}
    }
    -- Commissariat -> tenues proposees en premier.
    local STATION_UNIT = {"kl", "vc", "wb", "mc", "ha", "vc", "vb", "vd", "ca", "pg", "ab", "lc", "vc"}
    -- Dotation : cle, nom, munitions.
    local GEAR = {
        {0x5875B5DC, "pistolet", 90},
        {0xF591E1D5, "taser", 12},
        {0x304358ED, "matraque", 0},
        {0xEBA4BBDE, "lampe", 0}
    }
    local errors = {}
    local function native(name, sig, ...)
        if errors[name] then return false, nil end
        local ok, result = pcall(vise.native.call, name, sig, ...)
        if not ok then
            errors[name] = true
            vise.log("[LPD 0270] " .. name .. " : " .. tostring(result))
        end
        return ok, result
    end
    local function exists(ped)
        if not ped or not vise.native.handle_valid(ped) then return false end
        local ok, result = native("ENTITY::DOES_ENTITY_EXIST", "h->b", ped)
        return ok and result == true
    end
    local function say(message)
        status = message
        vise.log("[LPD 0270] " .. message)
        pcall(vise.subtitle.show, message, 5000)
    end

    -- CHOIX DU PERSONNAGE 0280 : liste complete, construite seulement a l'ouverture.
    local PEDS = {
        ["1"] = "cs_abe_gonzales cs_abel cs_alex cs_ali cs_alicia cs_alvan_west cs_amb_race_organizer cs_anchor_bartender cs_andrea cs_andres_deleon cs_andrew_node cs_andy cs_annabelle cs_arlo_williams cs_arnica cs_arnold_rubio cs_artim cs_aussie cs_bailey cs_bailey_moore cs_bar_aviator1 cs_bar_aviator2 cs_bar_aviator4 cs_bar_dancer cs_beau_carson cs_beefslap cs_beelzebub cs_belinda_harrington cs_benedict_halifax cs_benicio_banda cs_bert cs_bianca_celestino cs_big_mike cs_billy cs_bj cs_bjj_douchebag cs_bledar cs_bones cs_boobie_driver cs_boobie_ike cs_bradley_watt cs_brian_bradley cs_brian_heder cs_briana cs_brinley cs_brittney_billysgang cs_buck_wilder cs_bud cs_buddy_krever cs_burim cs_bush cs_cal cs_cal_brother_in_law cs_cal_sister cs_cameron cs_camila_fuentes cs_carter_abbott cs_cass cs_castro cs_catfish cs_cecilia_richardson cs_cellerica_cassie cs_cellerica_jenna cs_cellerica_lauren cs_cellerica_megan cs_cellerica_natalie cs_cellerica_tourguard cs_cerise cs_cesar_navarro cs_charles_ferbrache cs_chart_bachelor cs_chart_bestman cs_chart_friend cs_chester cs_chester_fuller cs_chris_cranford cs_chuck cs_cisco_billysgang cs_club_vip_guest cs_connie_gardner cs_construction_boss cs_cordite_brown cs_courtney cs_courtney_maypole cs_cryptonut cs_cuban_shopkeeper cs_cullen cs_danny cs_dante_fresh cs_dardan cs_darianna cs_dave cs_dave_ling cs_dealergoon_joe cs_dealergoon_milton cs_debora cs_delights_bartender cs_delights_bouncer cs_delights_dj cs_dick_pic cs_diego_lamora cs_dimensional_jumper cs_dj_pretzel cs_dj_sj_manager cs_dj_tipdollaz cs_dodo_steve cs_donatello_assistant cs_donatello_lambrini cs_donnie cs_dook cs_dorean cs_douche cs_doug cs_dr_bill cs_dr_merle cs_dr_ray_dangelo cs_drequan cs_dumpster cs_dunk cs_dwnply cs_dylan_mac cs_ej_billysgang cs_elonzo cs_emelda cs_emilio_rayos cs_enrique_romero cs_erin_henshaw cs_erjon cs_ernesto cs_evelyn_andrews cs_fabi cs_fabien_larouche cs_facetat cs_farmer_ronny cs_farmer_wendy cs_felipe cs_felixtheten cs_firewitch cs_florencio cs_floyd_martin cs_francisco_delgado cs_frank cs_frankie_delight cs_freddie cs_gabriel cs_geraldo_garcia cs_gil_reynolds cs_giorgio_gallo cs_guillerma cs_gustavo_herrera cs_hammerlady cs_hank cs_hannah_garcia cs_harvey_adams cs_heather_crowe cs_hector_bookie cs_herbert_watson cs_hitman cs_hollow_earther cs_homeowner cs_hotel_bartender cs_hotel_playboy cs_hotel_squatter cs_hotel_widow cs_hotelwoman cs_ian_billysgang cs_ines_denis cs_influencer_python cs_iris cs_jacki cs_jackson_strap cs_jada_watts cs_jalen_wang cs_janet cs_janice cs_jasir cs_jaylah cs_jeff cs_jeremy cs_jermaine_dukes cs_jerry_turner cs_jess cs_jimmy_de_santa cs_jimmy_speargunguy cs_joe_lannuzzi cs_joey cs_joey_rackett cs_jordan cs_judd_beavan cs_julia_pena cs_justin_tipman cs_kai cs_kamal cs_karim cs_kat cs_kat_baby cs_kd cs_kenny_brewster cs_kent_andrews cs_kent_paul cs_kenton_rees cs_kevin_kueh cs_keys_barber cs_keys_lady cs_kiki_turner cs_kordell_grant cs_kyle cs_kyle_monster cs_lance_the_dancer cs_lavaughn cs_lc_racer_01 cs_lc_racer_02 cs_lc_racer_03 cs_lc_racer_04 cs_lc_racer_05 cs_lc_racer_06 cs_lc_racer_contact cs_leif_aland cs_levi cs_lexy_campbell cs_li_chong cs_liliana_saavedra cs_linda cs_liquid_wilson cs_little_sal cs_liz_jackson cs_lorena_caminos cs_lori_heder cs_lucia_dad cs_lucias_uncle cs_lucky_the_dancer cs_luis cs_maleek_rivers cs_mam_matthews cs_mandy cs_mangrove_hunter cs_manny_muscles cs_manuel cs_manuels_passenger cs_marcel cs_marco cs_mario_the_dancer cs_marissa_tercio cs_marlon_clay cs_marta_ruiz cs_marv_carpenter cs_maryam_ansari cs_mason_hughes cs_mattia cs_mendez cs_merman cs_mia_caminos cs_mike_jimenez cs_missy cs_mo_f_organizer cs_mo_organizer cs_mommy cs_monalisa cs_moses_watkins cs_mx_organizer cs_naked_john cs_nancy_buchanan cs_nastydimez_baelux cs_nastydimez_roxyrashad cs_nate_bozer cs_nicole cs_nicole_kidnap1 cs_nicole_kidnap2 cs_nicole_kidnap3 cs_noah cs_nolan_crockett cs_null cs_omar_dawoud cs_out_of_towner cs_papa_assistant_00 cs_papa_assistant_01 cs_papa_audacity cs_parole_officer cs_percy cs_pete_galecki cs_petra_navarro cs_phil_cassidy cs_phil_jr cs_pianist cs_pilot_pete cs_pilot_smuggler cs_pisswasser_nein cs_pooch cs_pool_shark cs_porn_actor cs_president_russo cs_pricilla_pace cs_puzzbw_m_00 cs_rafanavarro cs_raina_koleva cs_randy_kozlov cs_raul cs_raymond cs_rhonda cs_ricardo_diaz cs_ricky_billysgang cs_ricky_miller cs_rita cs_rob_car_salesman cs_rocky_chavez cs_rolo_cristobal cs_roman_olson cs_roscoe cs_rosebud cs_rosella_gallo cs_royce cs_runthagauntlet cs_s4s_artist_01 cs_s4s_artist_02 cs_s4s_artist_03 cs_s4s_artist_04 cs_sam_billysgang cs_sam_the_bookie cs_sandy cs_santiago_lamora cs_santino cs_savon cs_scarlet_sun cs_sebastian_nunez cs_selina cs_senators_assistant cs_shane cs_shanese cs_shanika_chong cs_shannon_long cs_shirley_baker cs_skinny cs_sparky cs_sprunk_worker cs_statewide_attorney cs_stefanie cs_swamp_witch cs_sweat_juicy cs_tal_bu cs_tal_dj_bd cs_tal_dj_sj cs_tal_kb cs_tal_sk cs_tal_sr cs_terro cs_the_destroyer cs_the_hitman cs_the_president cs_theimmigrator cs_theo cs_thiago cs_todd_bancroft cs_tomas_baby cs_tomas_cousin_00 cs_tomas_cousin_01 cs_tomas_cousin_02 cs_tomas_kid cs_tomas_toddler cs_tr1_influencer cs_trailer_flipper cs_tub_drummer cs_tyler cs_tyrone_havenall cs_tyrone_russo cs_valentina cs_valentinabodyguard cs_vanessa cs_vicki cs_vinny_capsik cs_viper cs_vypertec cs_wade_howard cs_watchdealer cs_wax cs_wesley_simmons cs_wyman cs_y_valet_svr cs_yago_jimenez cs_yolanda cs_yvonne cs_zach cs_zaria_luckett cs_zeek",
        ["2M"] = "ci_up_mmcops_m_00 cs_deputy_giordano cs_deputy_preci cs_dirtycop_01 cs_dirtycop_02 cs_fire_marshal ex_discopa_m_00 ie_copsc_m_00 ie_copsc_m_01 ie_copsc_m_02 m_air_scope_m_00 s_m_m_dirtycops_00 s_m_m_dirtycops_01 s_m_x_aa_armoredswat_00 s_m_x_aa_lightarmoredswat_00 s_m_x_aa_mutandis_agents_00 s_m_x_aa_parkranger_00 s_m_x_aa_securityguardgolfmarshal_00 s_m_x_aa_wildernessranger_00 s_m_x_ab_policeboat_00 s_m_x_ab_policedispatch_00 s_m_x_bv_policeambient_00 s_m_x_bv_policedispatch_00 s_m_x_ca_policeambient_00 s_m_x_ca_policeboat_00 s_m_x_ca_policedispatch_00 s_m_x_ha_policeambient_00 s_m_x_ha_policedispatch_00 s_m_x_kc_policeambient_00 s_m_x_kc_policeboat_00 s_m_x_kc_policedispatch_00 s_m_x_kc_policehelicopter_00 s_m_x_kl_policeboat_00 s_m_x_kl_policedispatch_00 s_m_x_lc_policeambient_00 s_m_x_lc_policeboat_00 s_m_x_lc_policedispatch_00 s_m_x_lc_policehelicopter_00 s_m_x_lx_policeambient_00 s_m_x_lx_policeboat_00 s_m_x_lx_policedispatch_00 s_m_x_lx_policehelicopter_00 s_m_x_lx_policelighttactical_00 s_m_x_mc_policeambient_00 s_m_x_mc_policeboat_00 s_m_x_mc_policedispatch_00 s_m_x_mc_policehelicopter_00 s_m_x_pg_policeambient_00 s_m_x_pg_policeboat_00 s_m_x_pg_policedispatch_00 s_m_x_vb_policeambient_00 s_m_x_vb_policebeach_00 s_m_x_vb_policebike_00 s_m_x_vb_policedispatch_00 s_m_x_vc_policebike_00 s_m_x_vc_policedispatch_00 s_m_x_vc_policehelicopter_00 s_m_x_vd_policeairport_00 s_m_x_vd_policeairporttacticallight_00 s_m_x_vd_policebike_00 s_m_x_vd_policeboat_00 s_m_x_vd_policedispatch_00 s_m_x_vd_policehelicopter_00 s_m_x_wb_policeambient_00 s_m_x_wb_policedispatch_00 s_m_x_ws_policedispatch_00",
        ["2F"] = "ci_up_mmcops_f_00 ie_copsc_f_00 ie_copsc_f_01 ie_copsc_f_02 s_f_m_dirtycops_00 s_f_x_aa_parkranger_00 s_f_x_ab_policeboat_00 s_f_x_ab_policedispatch_00 s_f_x_bv_policeambient_00 s_f_x_bv_policedispatch_00 s_f_x_ca_policeambient_00 s_f_x_ca_policeboat_00 s_f_x_ca_policedispatch_00 s_f_x_ha_policeambient_00 s_f_x_ha_policedispatch_00 s_f_x_kc_policeambient_00 s_f_x_kc_policeboat_00 s_f_x_kc_policedispatch_00 s_f_x_kl_policeboat_00 s_f_x_kl_policedispatch_00 s_f_x_lc_policeambient_00 s_f_x_lc_policeboat_00 s_f_x_lc_policedispatch_00 s_f_x_lx_policeambient_00 s_f_x_lx_policeboat_00 s_f_x_lx_policedispatch_00 s_f_x_mc_policeambient_00 s_f_x_mc_policeboat_00 s_f_x_mc_policedispatch_00 s_f_x_pg_policeambient_00 s_f_x_pg_policeboat_00 s_f_x_pg_policedispatch_00 s_f_x_vb_policeambient_00 s_f_x_vb_policebeach_00 s_f_x_vb_policebike_00 s_f_x_vb_policedispatch_00 s_f_x_vc_policebike_00 s_f_x_vc_policedispatch_00 s_f_x_vd_policeairport_00 s_f_x_vd_policebike_00 s_f_x_vd_policeboat_00 s_f_x_vd_policedispatch_00 s_f_x_wb_policeambient_00 s_f_x_wb_policedispatch_00 s_f_x_ws_policedispatch_00",
        ["3M"] = "g_m_m_cashcity_00 g_m_m_cmp_ccart_00 g_m_m_cmp_ccart_grd_00 g_m_m_cmp_chop_00 g_m_m_cmp_chop_grd_00 g_m_m_cmp_cmush_00 g_m_m_cmp_cmush_grd_00 g_m_m_cmp_drgkp_grd_00 g_m_m_cmp_ectsy_00 g_m_m_cmp_grlab_00 g_m_m_cmp_indwg_00 g_m_m_cmp_indwg_grd_00 g_m_m_cmp_narbr_00 g_m_m_cmp_wpnex_00 g_m_m_cmp_wpnex_grd_00 g_m_m_coa_cartel_00 g_m_m_fap_00 g_m_m_fap_01 g_m_m_fap_02 g_m_m_finalchapter_00 g_m_m_finalchapter_grd_00 g_m_m_finalchapter_ldr_00 g_m_m_fro_barbw_00 g_m_m_fro_cigar_00 g_m_m_fro_exotc_00 g_m_m_fro_gasme_00 g_m_m_guardia_00 g_m_m_guardia_grd_00 g_m_m_guardia_ldr_00 g_m_m_italian_mafia_00 g_m_m_italian_mafia_01 g_m_m_italian_mafia_02 g_m_m_kingfishers_00 g_m_m_kingfishers_grd_00 g_m_m_kingfishers_ldr_00 g_m_m_koltandassoc_00 g_m_m_koltandassoc_grd_00 g_m_m_koltandassoc_ldr_00 g_m_m_m7mara_00 g_m_m_m7mara_01 g_m_m_m7mara_grd_00 g_m_m_m7mara_ldr_00 g_m_m_penthouse_security_00 g_m_m_penthouse_security_01 g_m_m_polillanegra_00 g_m_m_polillanegra_01 g_m_m_polillanegra_02 g_m_m_polillanegra_grd_00 g_m_m_polillanegra_ldr_00 g_m_m_san4san_00 g_m_m_san4san_cooks_00 g_m_m_san4san_grd_00 g_m_m_san4san_ldr_00",
        ["3F"] = "g_f_m_cashcity_00 g_f_m_fap_02 g_f_m_finalchapter_00 g_f_m_guardia_00 g_f_m_kingfishers_00 g_f_m_koltandassoc_00 g_f_m_m7mara_00 g_f_m_polillanegra_00 g_f_m_san4san_00",
        ["5M"] = "a_m_m_aa_bigshot_beachpop_mixed_high_00 a_m_m_aa_bigshot_nightlife_mixed_high_00 a_m_m_aa_bigshot_swim_mixed_high_00 a_m_m_aa_corporate_formal_mixed_high_00 a_m_m_aa_sugardaddy_swim_mixed_high_00 a_m_m_aa_sugardaddy_swim_mixed_high_01 a_m_m_aa_touristhigh_mixed_mixed_high_00 a_m_m_aa_touristhigh_mixed_mixed_high_01 a_m_m_myways_00 a_m_m_no_flushers_00 a_m_o_aa_activewear_casual_mixed_mid_00 a_m_o_aa_cyclist_sports_mixed_mid_00 a_m_o_aa_genpopcuban_mixed_mixed_mid_00 a_m_o_aa_genpopretireecasual_mixed_mixed_mid_00 a_m_o_aa_genpopruralretiree_mixed_mixed_mid_00 a_m_o_aa_golfer_sport_mixed_mid_00 a_m_o_aa_local_swim_mixed_high_00 a_m_o_aa_retiree_swim_mixed_mid_00 a_m_o_aa_retireebeachlocal_casual_mixed_mid_00 a_m_o_aa_retireebeachwearparty_mixed_mixed_mid_00 a_m_o_aa_retireeparty_mixed_mixed_mid_00 a_m_o_aa_retireeparty_swim_mixed_mid_00 a_m_o_aa_sugardaddy_beachpop_mixed_high_00 a_m_o_aa_sugardaddy_beachpop_mixed_high_01 a_m_o_aa_sugardaddy_mixed_mixed_high_00 a_m_o_aa_sugardaddy_mixed_mixed_high_01 a_m_o_aa_tourist_mixed_mixed_high_00 a_m_o_aa_tourist_swim_mixed_high_00 a_m_o_aa_tourist_swim_mixed_mid_00 a_m_o_aa_touristinternational_swim_mixed_mid_00 a_m_o_ca_activewear_casual_mixed_mid_00 a_m_o_ca_touristsnowbird_mixed_mixed_mid_00 a_m_o_kl_genpop_casual_mixed_mid_00 a_m_x_aa_activewear_casual_mixed_low_00 a_m_x_aa_activewear_casual_mixed_mid_00 a_m_x_aa_activewear_sport_mixed_mid_00 a_m_x_aa_activewearmature_sexy_mixed_high_00 a_m_x_aa_activeweartennis_sport_mixed_mid_00 a_m_x_aa_altfashion_nightlife_mixed_high_00 a_m_x_aa_artbuyer_mixed_mixed_high_00 a_m_x_aa_beachpop_swim_mixed_low_00 a_m_x_aa_beachpop_swim_mixed_mid_00 a_m_x_aa_camperrvpark_casual_mixed_mid_00 a_m_x_aa_criminalcity_casual_mixed_mid_00 a_m_x_aa_criminalcitycrime_casual_mixed_mid_00 a_m_x_aa_criminalrural_casual_mixed_mid_00 a_m_x_aa_daywear_casual_mixed_mid_00 a_m_x_aa_daywearcountryclubcasual_mixed_mixed_high_00 a_m_x_aa_daywearcountryclubelegant_mixed_mixed_high_00 a_m_x_aa_daywearelegant_mixed_mixed_high_00 a_m_x_aa_entrepreneurbohemian_casual_mixed_mid_00 a_m_x_aa_entrepreneurbohemianrefined_mixed_mixed_mid_00 a_m_x_aa_environmentalprotestors_casual_mixed_mid_00 a_m_x_aa_fitness_sport_xxl_mid_00 a_m_x_aa_gay_swim_mixed_mid_00 a_m_x_aa_gaydaywear_casual_mixed_mid_00 a_m_x_aa_genpop_casual_mixed_low_00 a_m_x_aa_genpop_casual_mixed_mid_00 a_m_x_aa_genpop_mixed_mixed_mid_02 a_m_x_aa_genpopbasic_mixed_mixed_low_00 a_m_x_aa_genpopbeachwearweird_mixed_mixed_mid_00 a_m_x_aa_genpopcountryrural_casual_mixed_mid_00 a_m_x_aa_genpopcuban_casual_mixed_mid_00 a_m_x_aa_genpopfishing_casual_mixed_high_00 a_m_x_aa_genpopfishing_casual_mixed_mid_00 a_m_x_aa_genpopfishingrural_casual_mixed_mid_00 a_m_x_aa_genpopfitness_sport_mixed_mid_00 a_m_x_aa_genpoppatriots_casual_mixed_mid_00 a_m_x_aa_genpopredneckrural_00 a_m_x_aa_genpoprural_casual_xxl_low_00 a_m_x_aa_genpoprural_casual_xxl_mid_00 a_m_x_aa_genpoprural_mixed_mixed_low_00 a_m_x_aa_genpoprural_mixed_mixed_mid_00 a_m_x_aa_genpopshabby_casual_mixed_low_00 a_m_x_aa_genpoptowners_casual_mixed_low_00 a_m_x_aa_genpopweird_mixed_mixed_mid_00 a_m_x_aa_gladesmen_casual_mixed_low_00 a_m_x_aa_golfer_sport_mixed_mid_00 a_m_x_aa_griffithranch_mixed_mixed_mid_00 a_m_x_aa_hiker_casual_mixed_mid_00 a_m_x_aa_hiphop_casual_mixed_mid_00 a_m_x_aa_hiphop_nightlife_mixed_mid_00 a_m_x_aa_homelessbeachbum_mixed_mixed_low_00 a_m_x_aa_homelesseccentric_mixed_mixed_low_00 a_m_x_aa_hospitalpatients_mixed_mixed_mid_00 a_m_x_aa_househusbands_casual_mixed_high_00 a_m_x_aa_internationalbros_nightlife_mixed_mid_00 a_m_x_aa_junkie_mixed_mixed_low_00 a_m_x_aa_local_swim_mixed_high_00 a_m_x_aa_local_swim_mixed_mid_00 a_m_x_aa_localbeachpop_mixed_mixed_high_00 a_m_x_aa_localbeachpop_mixed_mixed_mid_00 a_m_x_aa_localbeachpop_mixed_mixed_mid_01 a_m_x_aa_localdaywear_casual_mixed_mid_00 a_m_x_aa_localgeneral_swim_mixed_mid_00 a_m_x_aa_localrevealing_mixed_mixed_mid_00 a_m_x_aa_motocrossrace_sport_mixed_mid_00 a_m_x_aa_motorcycleclassic_casual_mixed_mid_00 a_m_x_aa_motorcyclesport_casual_mixed_mid_00 a_m_x_aa_mountainbiker_sport_mixed_mid_00 a_m_x_aa_mudpark_casual_heavy_mid_00 a_m_x_aa_mudpark_mixed_mixed_mid_00 a_m_x_aa_mudparkparty_mixed_mixed_mid_00 a_m_x_aa_newager_mixed_mixed_mid_00 a_m_x_aa_partyredneck_mixed_mixed_mid_00 a_m_x_aa_pilothobby_casual_mixed_mid_00 a_m_x_aa_plasticsurgery_beachpop_mixed_high_00 a_m_x_aa_plasticsurgery_swim_mixed_high_00 a_m_x_aa_racewayambrosia_sport_mixed_mid_00 a_m_x_aa_recreationalhunters_casual_mixed_mid_00 a_m_x_aa_ruralhippie_casual_mixed_low_00 a_m_x_aa_ruralsundrenched_swim_mixed_mid_00 a_m_x_aa_rydemedriver_mixed_mixed_mid_00 a_m_x_aa_rydemepremiumdriver_mixed_mixed_mid_00 a_m_x_aa_scubaboat_mixed_mixed_mid_00 a_m_x_aa_scubadiving_mixed_mixed_mid_00 a_m_x_aa_shopping_mixed_mixed_high_00 a_m_x_aa_speedwaycrowd_casual_mixed_mid_00 a_m_x_aa_sportsfan_casual_mixed_mid_00 a_m_x_aa_streetartist_casual_mixed_mid_00 a_m_x_aa_swampfolk_casual_mixed_low_00 a_m_x_aa_tourist_casual_mixed_low_00 a_m_x_aa_tourist_casual_xxl_low_00 a_m_x_aa_tourist_mixed_mixed_mid_00 a_m_x_aa_tourist_nightlife_mixed_mid_00 a_m_x_aa_tourist_swim_mixed_high_00 a_m_x_aa_tourist_swim_mixed_high_01 a_m_x_aa_tourist_swim_xxl_low_00 a_m_x_aa_tourist_swim_xxl_mid_00 a_m_x_aa_touristbeachpop_mixed_mixed_high_00 a_m_x_aa_touristbeachpop_mixed_mixed_low_00 a_m_x_aa_touristbeachpop_mixed_mixed_mid_00 a_m_x_aa_touristbeachpop_sexy_mixed_high_00 a_m_x_aa_touristbeachrefined_mixed_mixed_high_00 a_m_x_aa_touristbeachrefined_mixed_mixed_high_01 a_m_x_aa_touristbeachwear_casual_xxl_low_00 a_m_x_aa_touristdaywear_casual_mixed_mid_00 a_m_x_aa_touristdaywear_mixed_mixed_mid_00 a_m_x_aa_touristinternational_beach_mixed_mid_00 a_m_x_aa_touristinternational_swim_mixed_mid_00 a_m_x_aa_touristrevealing_mixed_mixed_mid_00 a_m_x_aa_touristrevealingdaywear_mixed_mixed_mid_00 a_m_x_aa_touristrevealingdayweargay_mixed_mixed_mid_00 a_m_x_aa_touristshootinglodge_casual_mixed_mid_00 a_m_x_aa_touristvacationshopping_mixed_mixed_mid_00 a_m_x_aa_townersstreet_casual_mixed_low_00 a_m_x_aa_trailerpark_casual_xxl_low_00 a_m_x_aa_trailerpark_mixed_mixed_low_00 a_m_x_aa_trailerparkcity_mixed_mixed_low_00 a_m_x_aa_trucksurf_mixed_mixed_mid_00 a_m_x_aa_tweaker_mixed_mixed_low_00 a_m_x_aa_unstablecity_casual_mixed_mid_00 a_m_x_aa_unstablerural_mixed_mixed_mid_00 a_m_x_aa_urbanredneck_mixed_mixed_mid_00 a_m_x_aa_vagrant_mixed_mixed_low_00 a_m_x_aa_vagrantshirtless_mixed_mixed_low_00 a_m_x_aa_vicecityphony_beachpop_mixed_high_00 a_m_x_aa_vicecityphony_mixed_mixed_mid_00 a_m_x_aa_vicecityphony_sports_mixed_mid_00 a_m_x_aa_vicecityphony_swim_mixed_high_00 a_m_x_aa_watersportslocals_swim_mixed_mid_00 a_m_x_aa_watersportstourist_swim_mixed_mid_00 a_m_x_aa_watersportstouristglam_swim_mixed_mid_00 a_m_x_aa_wealthymansion_casual_mixed_mid_00 a_m_x_aa_wealthyoldmoney_mixed_mixed_high_00 a_m_x_aa_yachtwear_mixed_mixed_mid_00 a_m_x_aa_yoga_sport_mixed_mid_00 a_m_x_ca_boatowner_casual_mixed_mid_00 a_m_x_ca_genpopsnowbird_mixed_mixed_mid_00 a_m_x_ca_touristsnowbird_nightlife_mixed_mid_00 a_m_x_dodos_rising_00 a_m_x_kl_boatpop_mixed_mixed_mid_00 a_m_x_kl_fishing_casual_mixed_mid_00 a_m_x_kl_genshopkeeper_00 a_m_x_kl_leisure_mixed_mixed_mid_00 a_m_x_kl_unstablepop_mixed_mixed_mid_00 a_m_y_aa_basketball_casual_mixed_mid_00 a_m_y_aa_basketball_sport_mixed_mid_00 a_m_y_aa_clubgay_nightlife_mixed_mid_00 a_m_y_aa_clubgaycasual_nightlife_mixed_mid_00 a_m_y_aa_criminalinnercity_casual_mixed_low_00 a_m_y_aa_criminalscammer_casual_mixed_low_00 a_m_y_aa_cyclist_sport_mixed_mid_00 a_m_y_aa_eccentricraver_nightlife_mixed_mid_00 a_m_y_aa_genpop_casual_mixed_mid_00 a_m_y_aa_genpopcuban_casual_mixed_mid_00 a_m_y_aa_hiphop_casual_mixed_mid_00 a_m_y_aa_hiphopbeachparty_mixed_mixed_mid_00 a_m_y_aa_hipsterarty_casual_mixed_mid_00 a_m_y_aa_hypebeast_casual_mixed_high_00 a_m_y_aa_localbeachpop_sexy_mixed_mid_00 a_m_y_aa_localnightlife_casual_mixed_mid_00 a_m_y_aa_localnightlife_sexy_mixed_mid_00 a_m_y_aa_localsexy_swim_athletic_mid_00 a_m_y_aa_motocross_mixed_mixed_low_00 a_m_y_aa_motocrosscity_casual_mixed_mid_00 a_m_y_aa_nightclubpromoter_mixed_mixed_mid_00 a_m_y_aa_nightlife_casual_mixed_mid_00 a_m_y_aa_nightlife_sexy_mixed_mid_00 a_m_y_aa_raver_nightlife_mixed_mid_00 a_m_y_aa_skatewear_casual_mixed_mid_00 a_m_y_aa_streetwear_casual_mixed_mid_00 a_m_y_aa_tourist_casual_mixed_mid_00 a_m_y_aa_tourist_sexy_mixed_mid_00 a_m_y_aa_touristbeachpop_sexy_mixed_mid_00 a_m_y_aa_touristeuro_nightlife_mixed_mid_00 a_m_y_aa_touristgeneral_mixed_mixed_mid_00 a_m_y_aa_touristglam_casual_heavy_mid_00 a_m_y_aa_touristglam_casual_mixed_mid_00 a_m_y_aa_touristglamrefined_mixed_mixed_mid_00 a_m_y_aa_touristhipster_swim_mixed_mid_00 a_m_y_aa_touristsexy_swim_athletic_mid_00 a_m_y_kl_genpop_casual_mixed_mid_00",
        ["6F"] = "a_f_m_aa_corporate_formal_mixed_high_00 a_f_m_aa_touristhigh_mixed_mixed_high_00 a_f_o_aa_activewear_casual_mixed_mid_00 a_f_o_aa_cyclist_sports_mixed_mid_00 a_f_o_aa_genpopcuban_mixed_mixed_mid_00 a_f_o_aa_genpopretireecasual_mixed_mixed_mid_00 a_f_o_aa_genpopruralretiree_mixed_mixed_mid_00 a_f_o_aa_golfer_sport_mixed_mid_00 a_f_o_aa_local_swim_mixed_high_00 a_f_o_aa_plasticsurgery_beachpop_mixed_high_00 a_f_o_aa_plasticsurgery_mixed_mixed_high_00 a_f_o_aa_plasticsurgery_swim_mixed_high_00 a_f_o_aa_retiree_swim_mixed_mid_00 a_f_o_aa_retireebeachlocal_casual_mixed_mid_00 a_f_o_aa_retireebeachwearparty_mixed_mixed_mid_00 a_f_o_aa_retireeparty_mixed_mixed_mid_00 a_f_o_aa_retireeparty_swim_mixed_mid_00 a_f_o_aa_tourist_mixed_mixed_high_00 a_f_o_aa_tourist_swim_mixed_high_00 a_f_o_aa_tourist_swim_mixed_mid_00 a_f_o_aa_touristinternational_swim_mixed_mid_00 a_f_o_beach_00 a_f_o_ca_activewear_casual_mixed_mid_00 a_f_o_ca_touristsnowbird_mixed_mixed_mid_00 a_f_o_ca_touristsnowbird_nightlife_mixed_mid_00 a_f_o_kl_genpop_casual_mixed_mid_00 a_f_x_aa_activewear_casual_mixed_low_00 a_f_x_aa_activewear_casual_mixed_mid_00 a_f_x_aa_activewear_sport_mixed_mid_00 a_f_x_aa_activewearmature_sexy_mixed_high_00 a_f_x_aa_activeweartennis_sport_mixed_mid_00 a_f_x_aa_artbuyer_mixed_mixed_high_00 a_f_x_aa_beachpop_swim_mixed_low_00 a_f_x_aa_beachpop_swim_mixed_mid_00 a_f_x_aa_camperrvpark_casual_mixed_mid_00 a_f_x_aa_cellericaaddict_mixed_mixed_mid_00 a_f_x_aa_cellericaexecutive_mixed_mixed_mid_00 a_f_x_aa_cellericamansion_casual_mixed_mid_00 a_f_x_aa_cellericarecruit_mixed_mixed_mid_00 a_f_x_aa_criminalcity_mixed_mixed_mid_00 a_f_x_aa_criminalcitycrime_mixed_mixed_mid_00 a_f_x_aa_criminalrural_mixed_mixed_mid_00 a_f_x_aa_daywear_casual_mixed_mid_00 a_f_x_aa_daywearcountryclubcasual_mixed_mixed_high_00 a_f_x_aa_daywearcountryclubelegant_mixed_mixed_high_00 a_f_x_aa_daywearelegant_mixed_mixed_high_00 a_f_x_aa_entrepreneurbohemian_casual_mixed_mid_00 a_f_x_aa_entrepreneurbohemianrefined_mixed_mixed_mid_00 a_f_x_aa_environmentalprotestors_casual_mixed_mid_00 a_f_x_aa_fitness_sport_xxl_mid_00 a_f_x_aa_genpop_casual_mixed_low_00 a_f_x_aa_genpop_casual_mixed_mid_00 a_f_x_aa_genpop_mixed_mixed_mid_02 a_f_x_aa_genpopbasic_mixed_mixed_low_00 a_f_x_aa_genpopcountryrural_casual_mixed_mid_00 a_f_x_aa_genpopcuban_casual_mixed_mid_00 a_f_x_aa_genpopfishing_casual_mixed_high_00 a_f_x_aa_genpopfishing_casual_mixed_mid_00 a_f_x_aa_genpopfishingrural_casual_mixed_mid_00 a_f_x_aa_genpopfitness_sport_mixed_mid_00 a_f_x_aa_genpoppatriots_casual_mixed_mid_00 a_f_x_aa_genpoppoorrural_mixed_mixed_low_00 a_f_x_aa_genpoppoorrural_mixed_mixed_low_01 a_f_x_aa_genpoppoorrural_mixed_mixed_low_02 a_f_x_aa_genpoprural_casual_xxl_low_00 a_f_x_aa_genpoprural_casual_xxl_mid_00 a_f_x_aa_genpoprural_mixed_mixed_mid_00 a_f_x_aa_genpopshabby_casual_mixed_low_00 a_f_x_aa_genpoptowners_casual_mixed_low_00 a_f_x_aa_golfer_sport_mixed_mid_00 a_f_x_aa_hiker_casual_mixed_mid_00 a_f_x_aa_hiphop_casual_mixed_mid_00 a_f_x_aa_hiphop_nightlife_mixed_mid_00 a_f_x_aa_hospitalpatients_mixed_mixed_mid_00 a_f_x_aa_junkie_mixed_mixed_low_00 a_f_x_aa_local_swim_mixed_high_00 a_f_x_aa_local_swim_mixed_mid_00 a_f_x_aa_localbeachpop_mixed_mixed_high_00 a_f_x_aa_localbeachpop_mixed_mixed_mid_00 a_f_x_aa_localbeachpop_mixed_mixed_mid_01 a_f_x_aa_localdaywear_casual_mixed_mid_00 a_f_x_aa_localgeneral_swim_mixed_mid_00 a_f_x_aa_localrefined_nightlife_mixed_high_00 a_f_x_aa_motocrossrace_sport_mixed_mid_00 a_f_x_aa_motorcycleclassic_casual_mixed_mid_00 a_f_x_aa_motorcyclesport_casual_mixed_mid_00 a_f_x_aa_mountainbiker_sport_mixed_mid_00 a_f_x_aa_mudpark_casual_heavy_mid_00 a_f_x_aa_mudpark_mixed_mixed_mid_00 a_f_x_aa_mudparkparty_mixed_mixed_mid_00 a_f_x_aa_newager_mixed_mixed_mid_00 a_f_x_aa_partyredneck_mixed_mixed_mid_00 a_f_x_aa_pilothobby_casual_mixed_mid_00 a_f_x_aa_promotergirl_nightlife_mixed_mid_00 a_f_x_aa_promotergirl_swim_athletic_mid_00 a_f_x_aa_recreationalhunters_casual_mixed_mid_00 a_f_x_aa_ruralhippie_casual_mixed_low_00 a_f_x_aa_ruralsundrenched_swim_mixed_mid_00 a_f_x_aa_rydemedriver_mixed_mixed_mid_00 a_f_x_aa_rydemepremiumdriver_mixed_mixed_mid_00 a_f_x_aa_scubaboat_mixed_mixed_mid_00 a_f_x_aa_scubadiving_mixed_mixed_mid_00 a_f_x_aa_shopping_mixed_mixed_high_00 a_f_x_aa_speedwaycrowd_casual_mixed_mid_00 a_f_x_aa_sportsfan_casual_mixed_mid_00 a_f_x_aa_swampfolk_casual_mixed_low_00 a_f_x_aa_tourist_casual_mixed_low_00 a_f_x_aa_tourist_casual_xxl_low_00 a_f_x_aa_tourist_mixed_mixed_mid_00 a_f_x_aa_tourist_nightlife_mixed_mid_00 a_f_x_aa_tourist_swim_mixed_high_00 a_f_x_aa_tourist_swim_xxl_low_00 a_f_x_aa_tourist_swim_xxl_mid_00 a_f_x_aa_touristbeachpop_mixed_mixed_high_00 a_f_x_aa_touristbeachpop_mixed_mixed_low_00 a_f_x_aa_touristbeachpop_mixed_mixed_mid_00 a_f_x_aa_touristbeachpop_sexy_mixed_high_00 a_f_x_aa_touristbeachrefined_mixed_mixed_high_00 a_f_x_aa_touristbeachwear_casual_xxl_low_00 a_f_x_aa_touristdaywear_casual_mixed_mid_00 a_f_x_aa_touristdaywear_mixed_mixed_mid_00 a_f_x_aa_touristgeneral_mixed_mixed_high_00 a_f_x_aa_touristinternational_beach_mixed_mid_00 a_f_x_aa_touristrevealingdaywear_mixed_mixed_mid_00 a_f_x_aa_touristshootinglodge_casual_mixed_mid_00 a_f_x_aa_touristvacationshopping_mixed_mixed_mid_00 a_f_x_aa_townersstreet_casual_mixed_low_00 a_f_x_aa_trailerpark_casual_xxl_low_00 a_f_x_aa_trailerpark_mixed_mixed_low_00 a_f_x_aa_trailerparkcity_mixed_mixed_low_00 a_f_x_aa_tweaker_mixed_mixed_low_00 a_f_x_aa_unstablecity_mixed_mixed_mid_00 a_f_x_aa_unstablerural_mixed_mixed_mid_00 a_f_x_aa_urbanredneck_mixed_mixed_mid_00 a_f_x_aa_vagrant_mixed_mixed_low_00 a_f_x_aa_vagrantshirtless_mixed_mixed_low_00 a_f_x_aa_watersportslocals_swim_mixed_mid_00 a_f_x_aa_watersportstourist_swim_mixed_mid_00 a_f_x_aa_watersportstouristglam_swim_mixed_mid_00 a_f_x_aa_wealthymansion_casual_mixed_mid_00 a_f_x_aa_wealthyoldmoney_mixed_mixed_high_00 a_f_x_aa_yachtwear_mixed_mixed_mid_00 a_f_x_aa_yoga_sport_mixed_mid_00 a_f_x_ca_boatowner_casual_mixed_mid_00 a_f_x_ca_genpopsnowbird_mixed_mixed_mid_00 a_f_x_ca_tourist_mixed_mixed_mid_00 a_f_x_dodos_rising_00 a_f_x_kl_fishing_casual_mixed_mid_00 a_f_x_kl_genshopkeeper_00 a_f_x_kl_leisure_mixed_mixed_mid_00 a_f_x_kl_unstablepop_mixed_mixed_mid_00 a_f_y_aa_basketball_casual_mixed_mid_00 a_f_y_aa_basketball_sport_mixed_mid_00 a_f_y_aa_cyclist_sport_mixed_mid_00 a_f_y_aa_eccentricraver_nightlife_mixed_mid_00 a_f_y_aa_genpop_casual_mixed_mid_00 a_f_y_aa_hiphop_casual_mixed_mid_00 a_f_y_aa_hiphopbeachparty_mixed_mixed_mid_00 a_f_y_aa_hipsterarty_casual_mixed_mid_00 a_f_y_aa_hypebeast_casual_mixed_high_00 a_f_y_aa_localbeachpop_sexy_mixed_mid_00 a_f_y_aa_localnightlife_casual_mixed_mid_00 a_f_y_aa_localnightlife_sexy_mixed_mid_00 a_f_y_aa_localsexy_swim_athletic_mid_00 a_f_y_aa_motocrosscity_casual_mixed_mid_00 a_f_y_aa_nightlife_casual_mixed_mid_00 a_f_y_aa_nightlife_sexy_mixed_mid_00 a_f_y_aa_raver_nightlife_mixed_mid_00 a_f_y_aa_skatewear_casual_mixed_mid_00 a_f_y_aa_streetartist_casual_mixed_mid_00 a_f_y_aa_streetwear_casual_mixed_mid_00 a_f_y_aa_sugarbaby_beachpop_mixed_high_00 a_f_y_aa_sugarbaby_casual_mixed_mid_00 a_f_y_aa_sugarbaby_nightlife_mixed_mid_00 a_f_y_aa_sugarbaby_sports_mixed_mid_00 a_f_y_aa_sugarbaby_swim_mixed_high_00 a_f_y_aa_tourist_sexy_mixed_mid_00 a_f_y_aa_touristbeachpop_sexy_mixed_mid_00 a_f_y_aa_touristgeneral_mixed_mixed_mid_00 a_f_y_aa_touristglam_sexy_heavy_mid_00 a_f_y_aa_touristglam_sexy_mixed_mid_00 a_f_y_aa_touristglamtwerk_sexy_mixed_mid_00 a_f_y_aa_touristhipster_swim_mixed_mid_00 a_f_y_aa_touristsexy_swim_mixed_mid_00 a_f_y_aa_touriststreetglamrefined_mixed_mixed_mid_00 a_f_y_kl_genpop_casual_mixed_mid_00",
        ["7M"] = "s_m_m_aa_bouncerhigh_00 s_m_m_barstaff_low_00 s_m_m_driver_truck_00 s_m_m_guard_prison_00 s_m_m_yacht_staff_00 s_m_x_aa_airboatdriver_00 s_m_x_aa_airfieldoperator_00 s_m_x_aa_airlineattendant_00 s_m_x_aa_airplanepilot_00 s_m_x_aa_alderneyjoes_00 s_m_x_aa_ammunationcity_00 s_m_x_aa_ammunationrural_00 s_m_x_aa_armoredtruckdriver_00 s_m_x_aa_artmuseumstaff_00 s_m_x_aa_attractionstaffmaintenance_00 s_m_x_aa_attractionstaffzookeeper_00 s_m_x_aa_banktellerhigh_00 s_m_x_aa_banktellerlow_00 s_m_x_aa_banktellermid_00 s_m_x_aa_barhipsterstaff_00 s_m_x_aa_baristafranchise_00 s_m_x_aa_baristahipstaff_00 s_m_x_aa_barstaff_00 s_m_x_aa_barstaffcasual_00 s_m_x_aa_barstaffevents_00 s_m_x_aa_barstaffformal_00 s_m_x_aa_barstaffmid_00 s_m_x_aa_bartenderdive_00 s_m_x_aa_bouncerlow_00 s_m_x_aa_bridgeoperator_00 s_m_x_aa_burgershotstaff_00 s_m_x_aa_carrentalstaff_00 s_m_x_aa_carwashstaff_00 s_m_x_aa_cattlerancher_00 s_m_x_aa_cellericatenders_00 s_m_x_aa_cemeterycaretaker_00 s_m_x_aa_chaceysstaff_00 s_m_x_aa_clothingshoplow_00 s_m_x_aa_clubdj_00 s_m_x_aa_coastguard_00 s_m_x_aa_coastguardboat_00 s_m_x_aa_coastguardtacticalheavy_00 s_m_x_aa_coastguardtacticallight_00 s_m_x_aa_concessionstaff_00 s_m_x_aa_construction_uniform_mixed_mid_00 s_m_x_aa_constructionsupervisor_00 s_m_x_aa_constructionworker_00 s_m_x_aa_contractor_00 s_m_x_aa_countryclubstaff_00 s_m_x_aa_countryclubstaffbar_00 s_m_x_aa_countryclubstaffmaintenance_00 s_m_x_aa_countryclubstaffrestaurant_00 s_m_x_aa_delicafe_00 s_m_x_aa_delistaffethnic_00 s_m_x_aa_delistaffhealthy_00 s_m_x_aa_deliverydrivercorporate_00 s_m_x_aa_deliverydriverfood_00 s_m_x_aa_deliverydriverindependent_00 s_m_x_aa_djbeach_mixed_mixed_mid_00 s_m_x_aa_djhiphop_mixed_mixed_mid_00 s_m_x_aa_djtechno_nightlife_mixed_mid_00 s_m_x_aa_dockworker_00 s_m_x_aa_driverbus_00 s_m_x_aa_drivercoachbus_00 s_m_x_aa_driverferry_00 s_m_x_aa_driverprivate_00 s_m_x_aa_drivertrain_00 s_m_x_aa_elitecoastguard_00 s_m_x_aa_elitecoastguardheavy_00 s_m_x_aa_elitecoastguardlight_00 s_m_x_aa_emt_00 s_m_x_aa_equestrianstaff_00 s_m_x_aa_factoryworker_00 s_m_x_aa_factoryworkerskilled_00 s_m_x_aa_farmworkerdairy_00 s_m_x_aa_farmworkermigrant_00 s_m_x_aa_farmworkerrural_00 s_m_x_aa_fastfoodmarbles_00 s_m_x_aa_fleecabankteller_00 s_m_x_aa_foodtruckstaff_00 s_m_x_aa_frankswaffles_00 s_m_x_aa_funeralhomestaff_00 s_m_x_aa_gasstation_00 s_m_x_aa_gasstation_uniform_mixed_mid_00 s_m_x_aa_genmech_00 s_m_x_aa_genmechanic_00 s_m_x_aa_golfercaddy_00 s_m_x_aa_gymstaffcasual_00 s_m_x_aa_gymstaffhigh_00 s_m_x_aa_hankswafflesstaff_00 s_m_x_aa_helipadoperator_00 s_m_x_aa_homeslice_00 s_m_x_aa_hotelstaffbellhigh_00 s_m_x_aa_hotelstaffbellhip_00 s_m_x_aa_hotelstaffbelllow_00 s_m_x_aa_hotelstaffcasual_00 s_m_x_aa_hotelstafffrontdeskhigh_00 s_m_x_aa_hotelstafffrontdeskhip_00 s_m_x_aa_hotelstafffrontdesklow_00 s_m_x_aa_hotelstafffrontdeskmid_00 s_m_x_aa_hotelstaffmid_00 s_m_x_aa_hotelstaffvalet_00 s_m_x_aa_industrialcleaner_00 s_m_x_aa_jewelrystorelow_00 s_m_x_aa_junkyardstaffrural_00 s_m_x_aa_kitchenstaffcasual_00 s_m_x_aa_kitchenstaffformal_00 s_m_x_aa_labresearcher_00 s_m_x_aa_landscaper_00 s_m_x_aa_landscaperlow_00 s_m_x_aa_loggingworker_00 s_m_x_aa_lplsecurity_00 s_m_x_aa_ltf_00 s_m_x_aa_marinaattendantformal_00 s_m_x_aa_marinastaff_00 s_m_x_aa_medicalstaff_00 s_m_x_aa_migrantworker_casual_mixed_low_00 s_m_x_aa_municipalworker_00 s_m_x_aa_municipalworkerservice_00 s_m_x_aa_navycasual_00 s_m_x_aa_navycombat_00 s_m_x_aa_navypilot_00 s_m_x_aa_oceanariumstaffgeneral_00 s_m_x_aa_oceanariumstaffwetsuit_00 s_m_x_aa_officeworkercasual_00 s_m_x_aa_officeworkermid_00 s_m_x_aa_officeworkersecurityreception_00 s_m_x_aa_operatorferry_00 s_m_x_aa_parkingattendant_00 s_m_x_aa_pawnshopstafflow_00 s_m_x_aa_pawnshopstaffmid_00 s_m_x_aa_peeweesstaff_00 s_m_x_aa_photographer_00 s_m_x_aa_pollodiablostaff_00 s_m_x_aa_postalworker_00 s_m_x_aa_prisoner_00 s_m_x_aa_privatesecurityhigh_00 s_m_x_aa_privatesecurityhighend_00 s_m_x_aa_restaurantstaffbeachclub_00 s_m_x_aa_restaurantstaffcasual_00 s_m_x_aa_restaurantstafffancymid_00 s_m_x_aa_restaurantstaffhostcasual_00 s_m_x_aa_sanitationworker_00 s_m_x_aa_scooterbros_00 s_m_x_aa_scrapyardstaff_00 s_m_x_aa_securityguard_00 s_m_x_aa_securityguardbank_00 s_m_x_aa_securityguardprison_00 s_m_x_aa_securityguardwarehouse_00 s_m_x_aa_securityguardzoo_00 s_m_x_aa_shootinglodgestaff_00 s_m_x_aa_shootingrangeworker_00 s_m_x_aa_shopelectronicshigh_00 s_m_x_aa_shopelectronicslow_00 s_m_x_aa_shopkeeperartisanal_00 s_m_x_aa_shopkeeperbodega_00 s_m_x_aa_shopkeepercarsales_00 s_m_x_aa_shopkeepercarsaleshigh_00 s_m_x_aa_shopkeepercarsaleslow_00 s_m_x_aa_shopkeeperclothinghigh_00 s_m_x_aa_shopkeeperclothingmid_00 s_m_x_aa_shopkeeperclothingstorefashion_00 s_m_x_aa_shopkeeperconveniencestorefranchise_00 s_m_x_aa_shopkeeperconveniencestoremarket_00 s_m_x_aa_shopkeepereris_00 s_m_x_aa_shopkeeperfleamarket_00 s_m_x_aa_shopkeeperjewelryhigh_00 s_m_x_aa_shopkeeperseafoodvendor_00 s_m_x_aa_shopkeepershoestafflow_00 s_m_x_aa_shopkeepershoestaffmall_00 s_m_x_aa_shopkeeperthrifthip_00 s_m_x_aa_shopliquor_00 s_m_x_aa_shopliquorlow_00 s_m_x_aa_speedwaystaff_00 s_m_x_aa_speedwaystaffhighvis_00 s_m_x_aa_sprunksecurity_00 s_m_x_aa_tacobomb_00 s_m_x_aa_taxidriver_00 s_m_x_aa_towtruckdriver_00 s_m_x_aa_utilitiesworker_00 s_m_x_aa_valet_00 s_m_x_aa_waitingstaffformal_00 s_m_x_aa_warehouseworker_00 s_m_x_aa_yachtcaptainmid_00 s_m_x_aa_yachtcrewmid_00 s_m_x_ab_tattooparlour_casual_mixed_low_00 s_m_x_ab_tattoopatron_00 s_m_x_bv_tacticallight_00 s_m_x_ca_tacticalheavy_00 s_m_x_ca_tacticallight_00 s_m_x_cellerica_security s_m_x_cellerica_security_01 s_m_x_ct_crosstowncutz_00 s_m_x_ct_tattooparlour_casual_mixed_low_00 s_m_x_ct_tattoopatron_00 s_m_x_di_privatesecurity_00 s_m_x_di_waitingstaffformal_00 s_m_x_dt_tattooparlour_casual_mixed_low_00 s_m_x_dt_tattoopatron_00 s_m_x_ha_kurtsbarber_00 s_m_x_ha_sarasunisexsalon_00 s_m_x_ha_tattooparlour_casual_mixed_low_00 s_m_x_ha_tattoopatron_00 s_m_x_kc_firefighteruniform_00 s_m_x_kc_tacticalheavy_00 s_m_x_kc_tacticallight_00 s_m_x_kl_barnaclebeauties_00 s_m_x_kl_bartenderdive_00 s_m_x_kl_musicianrock_00 s_m_x_kl_navydressuniform_00 s_m_x_kl_tattooparlour_casual_mixed_low_00 s_m_x_kl_tattoopatron_00 s_m_x_lc_firefighteruniform_00 s_m_x_lc_salonparez_00 s_m_x_lc_salonperez_00 s_m_x_lc_tacticalheavy_00 s_m_x_lc_tacticallight_00 s_m_x_lc_tattoopatron_00 s_m_x_li_tattooparlour_casual_mixed_low_00 s_m_x_lp_tattooparlour_casual_mixed_low_00 s_m_x_lx_firefighteruniform_00 s_m_x_lx_tacticalheavy_00 s_m_x_mc_firefighteruniform_00 s_m_x_mc_tacticalheavy_00 s_m_x_mc_tacticallight_00 s_m_x_ob_gabrielwexler_00 s_m_x_ob_tattooparlour_casual_mixed_low_00 s_m_x_ob_tattoopatron_00 s_m_x_pg_firefighterstation_00 s_m_x_pg_stripclubdelights_00 s_m_x_pg_tacticallight_00 s_m_x_pg_tattooparlour_casual_mixed_low_00 s_m_x_pg_tattoopatron_00 s_m_x_privatesecuritybodyguard_00 s_m_x_rr_salonbelle_00 s_m_x_rr_tattooparlour_casual_mixed_low_00 s_m_x_rr_tattoopatron_00 s_m_x_sy_clipfade_00 s_m_x_sy_tattooparlour_casual_mixed_low_00 s_m_x_vb_tacticallight_00 s_m_x_vc_tacticallight_00 s_m_x_vd_firefighteruniform_00 s_m_x_vd_tacticalheavy_00 s_m_x_vd_tacticallight_00 s_m_x_wb_oomph_00 s_m_x_yh_gymstaffhigh_00 s_m_x_yh_yhotelstaffbell_00 s_m_x_yh_yhotelstaffconcierge_00 s_m_x_yh_yhotelstafffrontdesk_00 s_m_x_yh_yhotelstaffhousekeeper_00 s_m_x_yh_yhotelstaffrestauranthost_00 s_m_x_yh_yhotelstaffsecurityexterior_00 s_m_x_yh_yhotelstaffsecurityinterior_00 s_m_x_yh_yhotelstaffvalet_00 s_m_x_yh_yhotelstaffvaletsupervisor_00 s_m_y_aa_attractionsstaff_00 s_m_y_ap_flightschool_00",
        ["7F"] = "s_f_m_prison_guard_00 s_f_x_aa_airlineattendant_00 s_f_x_aa_alderneyjoes_00 s_f_x_aa_ammunationcity_00 s_f_x_aa_ammunationphils_00 s_f_x_aa_ammunationrural_00 s_f_x_aa_artmuseumstaff_00 s_f_x_aa_attractionstaffzookeeper_00 s_f_x_aa_banktellerhigh_00 s_f_x_aa_banktellerlow_00 s_f_x_aa_banktellermid_00 s_f_x_aa_barhipsterstaff_00 s_f_x_aa_baristacuban_00 s_f_x_aa_baristafranchise_00 s_f_x_aa_baristahipstaff_00 s_f_x_aa_barstaffcasual_00 s_f_x_aa_barstaffevents_00 s_f_x_aa_barstaffformal_00 s_f_x_aa_barstaffmid_00 s_f_x_aa_barstaffthevault_00 s_f_x_aa_bartenderdive_00 s_f_x_aa_bartendergeneralsexy_00 s_f_x_aa_burgershotstaff_00 s_f_x_aa_carrentalstaff_00 s_f_x_aa_chaceysstaff_00 s_f_x_aa_cleaner_00 s_f_x_aa_clothingshoplow_00 s_f_x_aa_clubdj_00 s_f_x_aa_coastguard_00 s_f_x_aa_concessionstaff_00 s_f_x_aa_countryclubstaff_00 s_f_x_aa_countryclubstaffbar_00 s_f_x_aa_countryclubstaffrestaurant_00 s_f_x_aa_delicafe_00 s_f_x_aa_delistaffethnic_00 s_f_x_aa_delistaffhealthy_00 s_f_x_aa_djbeach_mixed_mixed_mid_00 s_f_x_aa_djhiphop_mixed_mixed_mid_00 s_f_x_aa_djtechno_nightlife_mixed_mid_00 s_f_x_aa_dockworker_00 s_f_x_aa_driverbus_00 s_f_x_aa_emt_00 s_f_x_aa_equestrianstaff_00 s_f_x_aa_factoryworker_00 s_f_x_aa_farmworkermigrant_00 s_f_x_aa_fastfoodmarbles_00 s_f_x_aa_fleecabankteller_00 s_f_x_aa_foodtruckstaff_00 s_f_x_aa_frankswaffles_00 s_f_x_aa_funeralhomestaff_00 s_f_x_aa_gasstation_uniform_mixed_mid_00 s_f_x_aa_genmech_00 s_f_x_aa_gymstaffcasual_00 s_f_x_aa_gymstaffhigh_00 s_f_x_aa_hankswafflesstaff_00 s_f_x_aa_homeslice_00 s_f_x_aa_hotelstaffcasual_00 s_f_x_aa_hotelstafffrontdeskhigh_00 s_f_x_aa_hotelstafffrontdeskhip_00 s_f_x_aa_hotelstafffrontdesklow_00 s_f_x_aa_hotelstafffrontdeskmid_00 s_f_x_aa_hotelstaffmid_00 s_f_x_aa_industrialcleaner_00 s_f_x_aa_jewelrystorelow_00 s_f_x_aa_kitchenstaffcasual_00 s_f_x_aa_kitchenstaffformal_00 s_f_x_aa_mansionstaffhousekeeper_00 s_f_x_aa_marinaattendantformal_00 s_f_x_aa_marinastaff_00 s_f_x_aa_medicalstaff_00 s_f_x_aa_migrantworker_casual_mixed_low_00 s_f_x_aa_milkking_00 s_f_x_aa_oceanariumstaffgeneral_00 s_f_x_aa_oceanariumstaffwetsuit_00 s_f_x_aa_officeworkercasual_00 s_f_x_aa_officeworkermid_00 s_f_x_aa_officeworkersecurityreception_00 s_f_x_aa_parkingattendant_00 s_f_x_aa_pawnshopstafflow_00 s_f_x_aa_pawnshopstaffmid_00 s_f_x_aa_peeweesstaff_00 s_f_x_aa_pollodiablostaff_00 s_f_x_aa_postalworker_00 s_f_x_aa_prisoner_00 s_f_x_aa_privatesecurityhighend_00 s_f_x_aa_restaurantstaffbeachclub_00 s_f_x_aa_restaurantstaffcasual_00 s_f_x_aa_restaurantstafffancymid_00 s_f_x_aa_restaurantstaffhostcasual_00 s_f_x_aa_restaurantstaffhostformal_00 s_f_x_aa_restaurantstafficecream_00 s_f_x_aa_restaurantstaffruraldinner_00 s_f_x_aa_sanitationworker_00 s_f_x_aa_scooterbros_00 s_f_x_aa_securityguard_00 s_f_x_aa_securityguardbank_00 s_f_x_aa_securityguardprison_00 s_f_x_aa_securityguardwarehouse_00 s_f_x_aa_shopelectronicshigh_00 s_f_x_aa_shopkeeperartisanal_00 s_f_x_aa_shopkeeperbodega_00 s_f_x_aa_shopkeepercarsales_00 s_f_x_aa_shopkeepercarsales_high_00 s_f_x_aa_shopkeeperclothinghigh_00 s_f_x_aa_shopkeeperclothingmid_00 s_f_x_aa_shopkeeperclothingstorefashion_00 s_f_x_aa_shopkeeperconveniencestorefranchise_00 s_f_x_aa_shopkeeperconveniencestoremarket_00 s_f_x_aa_shopkeepereris_00 s_f_x_aa_shopkeeperfleamarket_00 s_f_x_aa_shopkeeperjewelryhigh_00 s_f_x_aa_shopkeeperjewelrymid_00 s_f_x_aa_shopkeepershoestafflow_00 s_f_x_aa_shopkeepershoestaffmall_00 s_f_x_aa_shopkeeperthrifthip_00 s_f_x_aa_shopliquor_00 s_f_x_aa_shopliquorlow_00 s_f_x_aa_spastaff_00 s_f_x_aa_speedwaystaff_00 s_f_x_aa_tacobomb_00 s_f_x_aa_tollboothattendant_00 s_f_x_aa_warehouseworker_00 s_f_x_aa_winerystaff_00 s_f_x_aa_winerystaffcasual_00 s_f_x_aa_yachtcaptainmid_00 s_f_x_aa_yachtcrewmid_00 s_f_x_ab_tattooparlour_casual_mixed_low_00 s_f_x_ab_tattoopatron_00 s_f_x_ct_crosstowncutz_00 s_f_x_ct_tattooparlour_casual_mixed_low_00 s_f_x_ct_tattoopatron_00 s_f_x_di_daltonislandhousekeeper_00 s_f_x_di_privatesecurity_00 s_f_x_dl_restaurantstaffbeachclub_00 s_f_x_dt_tattooparlour_casual_mixed_low_00 s_f_x_dt_tattoopatron_00 s_f_x_ha_kurtsbarber_00 s_f_x_ha_sarasunisexsalon_00 s_f_x_ha_tattooparlour_casual_mixed_low_00 s_f_x_ha_tattoopatron_00 s_f_x_kc_firefighteruniform_00 s_f_x_kl_barnaclebeauties_00 s_f_x_kl_bartenderdive_00 s_f_x_kl_psychic_00 s_f_x_kl_tattooparlour_casual_mixed_low_00 s_f_x_kl_tattoopatron_00 s_f_x_kl_waitstaff_00 s_f_x_lc_firefighteruniform_00 s_f_x_lc_tattoopatron_00 s_f_x_lx_firefighteruniform_00 s_f_x_mc_firefighteruniform_00 s_f_x_ob_gabrielwexler_00 s_f_x_ob_tattooparlour_casual_mixed_low_00 s_f_x_ob_tattoopatron_00 s_f_x_pg_firefighterstation_00 s_f_x_pg_pearlhousesalon_00 s_f_x_pg_stripclubbarstaff_00 s_f_x_pg_stripclubdancers_00 s_f_x_pg_tattooparlour_casual_mixed_low_00 s_f_x_pg_tattoopatron_00 s_f_x_rr_salonbelle_00 s_f_x_rr_tattoopatron_00 s_f_x_sy_clipfade_00 s_f_x_sy_tattooparlour_casual_mixed_low_00 s_f_x_vd_firefighteruniform_00 s_f_x_wb_oomph_00 s_f_x_yh_gymstaffhigh_00 s_f_x_yh_yhotelstaffconcierge_00 s_f_x_yh_yhotelstafffrontdesk_00 s_f_x_yh_yhotelstaffhousekeeper_00 s_f_x_yh_yhotelstaffrestauranthost_00 s_f_y_aa_attractionsstaff_00 s_f_y_aa_bartendernine1nine_00 s_f_y_aa_bikinicarwash_00 s_f_y_aa_dancernine1nine_00 s_f_y_aa_dancernine1ninecuban_00 s_f_y_aa_waitingstaffformal_00 s_f_y_ap_flightschool_00 s_f_y_di_waitingstaffformal_00 s_f_y_ff_starlet_00",
        ["8M"] = "aft_keysstash_m_00 ag_beu_bosses_m_00 ag_beu_m_00 ag_beuz_m_01 ag_pag_m_00 ag_tss_m_00 ci_up_blfgdpr_m_00 ci_up_cldand_m_00 ci_up_gholcof_m_00 ci_up_gholrec_m_00 ci_up_gholrnt_m_00 ci_up_hcguest_m_00 ci_up_hotwigy_m_00 cmp_abcc_m_00 cmp_boaty_m_00 cmp_bowl_m_00 cmp_breed_m_00 cmp_ccart_m_00 cmp_ccart_m_01 cmp_ccart_m_02 cmp_chop_m_00 cmp_chop_m_01 cmp_clubh_m_00 cmp_cmush_m_00 cmp_cpris_m_00 cmp_drghs_m_00 cmp_drghs_m_01 cmp_drgkp_m_00 cmp_dstrc_m_00 cmp_dstrc_m_01 cmp_dstrc_m_02 cmp_ectsy_m_00 cmp_fshsk_m_00 cmp_fshwh_m_00 cmp_fshwh_m_01 cmp_fshwh_m_02 cmp_gboat_m_00 cmp_goods_m_00 cmp_grlab_m_00 cmp_hotel_m_00 cmp_hotel_m_01 cmp_imprt_m_00 cmp_indwg_m_00 cmp_junky_m_00 cmp_junky_m_01 cmp_kdock_m_00 cmp_kstsh_m_00 cmp_kstsh_m_01 cmp_recrd_m_00 cmp_recrd_m_01 cmp_safeh_m_00 cmp_seed_m_00 cmp_stpnt_m_00 cmp_tower_m_00 cmp_weedg_m_00 cmp_weedg_m_01 cmp_wpnex_m_00 cmp_wpnex_m_01 cmp_wpnex_m_02 cmp_wrkvn_m_00 com_cbo_cbint_m_00 com_cbo_cbint_m_01 com_deal_cook_m_00 com_deal_cook_m_01 com_deal_intr_m_00 com_dlr_miss_dealer_m_00 com_dlr_miss_m_00 com_kbos_colat_m_00 com_kbos_plndate_m_00 com_kbos_radr_m_00 com_mech_stfc_m_00 com_oldf_clot_m_00 com_rob_kill_m_00 com_show_links_m_00 com_show_trailer_m_00 com_smglr_rp_m_00 con_cbn_dop_m_00 con_show_dshp_m_00 csc_drt_cnvy_m_00 csc_drt_final_m_00 csc_drt_final_m_01 csc_drt_final_m_02 csc_drt_final_m_03 csc_drt_mall_m_00 csc_drt_prep_m_00 csc_eco_finale_m_00 csc_eco_frack_m_00 csc_eco_frack_m_01 csc_eco_moint_m_00 csc_eco_monk_m_00 csc_eco_whale_m_00 csc_eco_whale_m_01 csc_eco_whale_m_02 csc_eco_whint_m_00 csc_mlm_dlvr3_m_00 csc_mlm_initi_m_00 csc_mlm_ledr2_m_00 csc_mlm_ledr2_m_01 csc_mlm_wrhs_m_00 csc_mom_flip_m_00 csc_mom_msevn_m_00 csc_mom_msevn_m_01 csc_srs_bybst_m_00 csc_srs_bybst_m_01 csc_srs_meet_m_00 csc_srs_meet_m_01 csc_srs_ropes_m_00 csc_stu_intro_m_00 csc_stu_party_m_00 csc_stu_party_m_01 csc_stu_party_m_02 csc_stu_plane_m_00 csc_stu_stadm_m_00 csc_stu_stadm_m_01 csc_stu_stn06_m_00 csc_trh_plane_m_00 csc_trh_plane_m_01 css_farmcw_m_00 css_farmtr_m_00 css_farmtr_m_01 css_mmghh_m_00 css_rmdppk_m_00 css_skyml_m_00 css_skymr_m_00 css_surcrd_m_00 css_ufoara_m_00 css_ufoara_m_01 css_ufoara_m_02 cti_deal_blst_m_00 cti_deal_cctl_m_00 cti_deal_crrl_m_00 cti_deal_crsc_m_00 cti_deal_dcrl_m_00 cti_deal_elpt_m_00 cti_deal_errc_m_00 cti_deal_ltcc_m_00 cti_deal_nbll_m_00 cti_deal_nctc_m_00 cti_deal_nctl_m_00 cti_deal_rckc_m_00 cti_deal_sbll_m_00 cti_deal_sltc_m_00 cti_deal_sltl_m_00 cti_deal_vcdt_m_00 cti_deal_vctl_m_00 cti_deal_wlpt_m_00 cti_mech_good_m_00 cti_mech_hoga_m_00 cti_mech_mudr_m_00 cti_mech_stol_m_00 cti_pil_rd_bc_m_00 cti_pil_rd_bug_m_00 cti_pil_rd_bug_m_01 cti_pil_rd_sh_m_00 cti_pil_rd_sh_m_01 cti_show_airg_m_00 cti_show_esta_m_00 cti_show_wans_m_00 ex_discoasp_bmx_rider_m_00 ex_discoasp_m_00 ex_discoba_m_00 ex_discobc_m_00 ex_discobds_m_00 ex_discobws_m_00 ex_discocce_m_00 ex_discochh_m_00 ex_discodbj_m_00 ex_discodjs_m_00 ex_discoemrsh_m_00 ex_discofph_m_00 ex_discohec_m_00 ex_discohs_m_00 ex_discomdd_m_00 ex_discosc_m_00 ex_discoscdh_m_00 ex_discoscmg_m_00 ex_discoscpsg_m_00 ex_discowc_m_00 ex_discowdc_m_00 ex_discowmls_m_00 ex_dtchdt_m_00 ex_dtchdt_m_02 ex_dtchdt_m_03 ex_puzzbp6_m_00 ex_puzzbwhsp_m_00 ex_puzzepc_m_00 ex_puzzkkp_m_00 ex_puzzmba1_m_00 ex_puzzmba2_m_00 ex_puzzsubstn_m_00 ex_puzzump4_m_00 ex_puzzys_m_00 ex_secredim_m_00 ex_secreiic_m_00 ex_secrelm_m_00 ex_secreprt_m_00 ex_secresdr_m_00 ex_secrevbcs_chainsawman_m_00 ex_secrevbcs_m_00 fro_barbw_m_00 fro_bikbr_m_00 fro_bikbr_m_01 fro_cigar_m_00 fro_exotc_m_00 fro_gasme_m_00 fro_gasme_m_01 fro_golfc_m_00 fro_rshoes_m_00 fro_rshoes_m_01 ft_pgift_m_00 ho_par_cfrwk_m_00 ho_par_dtowk_m_00 ho_par_holpo_m_00 ho_par_holpo_m_01 ho_par_keco_m_00 ie_allam_m_00 ie_armcr_m_00 ie_armcr_m_01 ie_atmcr_m_00 ie_atmff_m_00 ie_atmfn_m_00 ie_atmrb_m_00 ie_atss_m_00 ie_bchar_m_00 ie_bdcr_m_00 ie_bdcw_m_00 ie_bdcw_m_01 ie_beinf_m_00 ie_bkglf_m_00 ie_bnkrg_m_00 ie_bnkrg_m_01 ie_bodis_m_00 ie_bprfd_m_00 ie_brjmp_m_00 ie_bshu_m_00 ie_bvgng_m_00 ie_bvgng_m_01 ie_cacoo_m_00 ie_cahld_m_00 ie_capan_m_00 ie_card_m_00 ie_ccrash_m_00 ie_cflee_m_00 ie_cjbit_m_00 ie_cnvst_m_00 ie_cpdwn_m_00 ie_cpdwn_m_01 ie_cpdwn_m_02 ie_crsea_m_00 ie_crsea_m_01 ie_csban_m_00 ie_csout_m_00 ie_cstun_m_00 ie_ctpvr_m_00 ie_ctpvt_m_00 ie_dcsha_m_00 ie_dgthf_m_00 ie_dlsup_m_00 ie_dlsup_m_01 ie_driby_m_00 ie_driby_m_01 ie_drvai_m_00 ie_drvai_m_01 ie_drvai_m_02 ie_drvai_m_03 ie_dtft_m_00 ie_dtmel_m_00 ie_duist_m_00 ie_duit_m_00 ie_eland_m_00 ie_elklt_m_00 ie_elklt_m_01 ie_emvdl_m_00 ie_emvdl_m_01 ie_esctm_m_00 ie_fhtc_m_00 ie_flrob_m_00 ie_flrob_m_01 ie_fmhe_m_00 ie_frwyc_m_00 ie_fwypr_m_00 ie_gange_m_00 ie_gange_m_01 ie_gange_m_02 ie_gange_m_03 ie_gangi_m_00 ie_gangi_m_01 ie_gasfu_m_00 ie_geoca_m_00 ie_gloce_m_00 ie_gscon_m_00 ie_gsshp_m_00 ie_gunnt_m_00 ie_ha_m_00 ie_hhac_m_00 ie_highc_m_00 ie_hitka_m_00 ie_hopam_m_00 ie_hopam_m_01 ie_hopam_m_02 ie_hopoa_m_00 ie_hopoa_m_01 ie_hopoa_m_02 ie_htfsh_m_00 ie_lgtow_m_00 ie_mstvl_m_00 ie_mugms_m_00 ie_murder_m_00 ie_ndp_m_00 ie_nervc_m_00 ie_nttul_m_00 ie_nttul_m_01 ie_overp_m_00 ie_panch_m_00 ie_polcc_m_00 ie_pracq_m_00 ie_psmug_m_00 ie_psmug_m_01 ie_psmug_m_02 ie_psmug_m_03 ie_pvcji_m_00 ie_pvcjt_m_00 ie_qqclb_m_00 ie_qqint_m_00 ie_rager_m_00 ie_rncow_m_00 ie_sdliv_m_00 ie_sdliv_m_01 ie_secdd_m_00 ie_secdd_m_01 ie_senvg_m_00 ie_senvg_m_01 ie_sepco_m_00 ie_sexrb_m_00 ie_smgrb_m_00 ie_smgrb_robbers_m_00 ie_snach_m_00 ie_sraid_m_00 ie_sraig_m_00 ie_stahk_m_00 ie_stawc_m_00 ie_stick_m_00 ie_stinf_m_00 ie_stlth_m_00 ie_stveh_m_00 ie_targf_m_00 ie_targp_m_00 ie_tortr_m_00 ie_tortr_m_01 ie_tourp_m_00 ie_trapf_m_00 ie_tubed_m_00 ie_vnldr_m_00 ie_vnldr_m_01 ie_vnldr_m_02 ie_vrbow_m_00 ie_vrge_m_00 ie_vrpo_m_00 ie_windw_m_00 ie_windw_m_01 m_air_beach_m_00 m_air_beach_m_01 m_air_bus_m_00 m_air_drone_m_00 m_air_final_m_00 m_air_final_m_01 m_air_final_m_02 m_air_final_m_03 m_air_hack_m_00 m_air_hack_m_01 m_air_hack_m_02 m_air_recru_m_00 m_air_tail_m_00 m_air_train_m_00 m_air_truck_m_00 m_air_truck_m_01 m_air_truck_m_02 m_air_truck_m_03 m_ant_chase_m_00 m_ant_search_m_00 m_ban_carte_m_00 m_ban_carte_m_01 m_ban_final_m_00 m_ban_final_m_01 m_ban_final_m_02 m_ban_final_m_03 m_ban_rescu_m_00 m_ban_safe_m_00 m_ban_safe_m_01 m_ban_setup_m_00 m_ban_setup_m_01 m_bil_confr_m_00 m_bil_final_m_00 m_bil_fun_m_00 m_bil_house_m_00 m_bil_house_m_01 m_bil_house_m_02 m_bil_motel_m_00 m_bil_motel_m_01 m_bil_pent_b_m_00 m_bil_pent_m_00 m_bil_pent_m_01 m_bil_pent_m_02 m_bil_pent_m_03 m_bil_pent_m_04 m_bil_pent_outro_m_00 m_bil_pick_m_00 m_bil_pick_m_01 m_bil_pick_m_02 m_bil_pick_m_03 m_bil_preci_m_00 m_bil_preci_m_01 m_bil_preci_m_02 m_bil_preci_m_03 m_bil_preci_m_04 m_bil_preci_m_05 m_bil_preci_m_06 m_bil_preg_m_00 m_bil_red_m_00 m_bil_wheel_m_00 m_bil_wheel_m_01 m_bil_wheel_m_02 m_bill_fun_hotel_m_00 m_clb_deal_m_00 m_clb_deal_m_01 m_clb_deal_m_02 m_clb_evi_m_00 m_clb_heli_m_00 m_clb_heli_m_01 m_clb_meet_m_00 m_clb_meet_m_01 m_clb_party_m_00 m_clb_party_m_01 m_clb_party_m_02 m_clb_promo_m_00 m_clb_promo_m_01 m_clb_scuff_m_00 m_clb_steal_m_00 m_clb_steal_m_01 m_clb_steal_m_02 m_clb_tower_m_00 m_clb_tower_m_02 m_clb_tower_m_03 m_clb_video_m_00 m_coa_dog_m_00 m_coa_helis_m_00 m_coa_helis_m_01 m_coa_raid_m_00 m_coa_raid_m_01 m_coa_raid_m_02 m_coa_ship_m_00 m_coa_ship_m_01 m_int_air_m_00 m_int_air_m_01 m_int_bank_m_00 m_int_chase_m_00 m_int_chase_m_01 m_int_plnsh_m_00 m_int_plnsh_m_01 m_int_plnsh_m_02 m_int_priso_drivers_m_00 m_int_priso_m_00 m_int_priso_m_01 m_int_prolo_intro_m_00 m_int_prolo_m_00 m_int_prolo_m_01 m_mny_car_m_00 m_mny_escrt_m_00 m_mny_escrt_m_01 m_mny_hotel_m_00 m_mny_kidnp_m_00 m_mny_kidnp_m_01 m_mny_kidnp_m_02 m_mny_party_m_00 m_mny_party_m_01 m_mny_party_m_02 m_mny_party_m_03 m_mny_party_m_04 m_mtl_ambul_m_00 m_mtl_cont_m_00 m_mtl_cont_m_01 m_mtl_drive_m_00 m_mtl_drive_m_01 m_mtl_mont_m_00 m_mtl_mud_m_00 m_mtl_pain_m_00 m_mtl_wake_m_00 m_rob_bank_m_00 m_rob_boat_m_00 m_rob_boat_m_01 m_rob_boat_m_02 m_rob_death_m_00 m_rob_drive_m_00 m_rob_veh_m_00 m_rob_veh_m_01 m_rob_veh_m_02 m_rob_veh_m_03 sfh_taxi_m_00 sws_aptbagh_m_00 sws_assdog_m_00 sws_bansco_m_00 sws_brenew_m_00 sws_gunrng_m_00 sws_gunthr_m_00 sws_gymarg_m_00 sws_jywalk_m_00 sws_milpa_m_00 sws_misdr_m_00 sws_mombus_m_00 sws_pulpho_m_00 sws_sqtchg_m_00 sws_sunins_m_00 sws_swevo_m_00 sws_tecbro_m_00 sws_vagtsg_m_00",
        ["8F"] = "aft_keysstash_f_00 ag_beu_bosses_f_00 ag_beu_f_00 ci_up_blfgdpr_f_00 ci_up_gholrnt_f_00 ci_up_hcguest_f_00 ci_up_hotpbph_f_00 ci_up_hotpbsl_f_00 ci_up_hotwdpl_f_00 cmp_abcc_f_00 cmp_boaty_f_00 cmp_bowl_f_00 cmp_clubh_f_00 cmp_cmush_f_00 cmp_dstrc_f_00 cmp_dstrc_f_01 cmp_fshsk_f_00 cmp_gboat_f_00 cmp_goods_f_00 cmp_indwg_f_00 cmp_junky_f_00 cmp_junky_f_01 cmp_kstsh_f_00 cmp_kstsh_f_01 cmp_recrd_f_00 cmp_recrd_f_01 cmp_seed_f_00 cmp_stpnt_f_00 cmp_tower_f_00 cmp_weedg_f_00 cmp_weedg_f_01 cmp_wrkvn_f_00 com_cbo_cbint_f_00 com_deal_cook_f_00 com_deal_intr_f_00 com_dlr_miss_f_00 com_kbos_colat_f_00 com_mech_stfc_f_00 com_show_links_f_00 con_deal_aprt_f_00 con_show_deal_f_00 csc_dig_data_f_00 csc_drt_final_f_00 csc_drt_final_f_01 csc_drt_final_f_02 csc_drt_mall_f_00 csc_eco_finale_f_00 csc_eco_frack_f_00 csc_eco_moint_f_00 csc_eco_monk_f_00 csc_eco_whale_f_00 csc_eco_whale_f_01 csc_mlm_dlvr1_f_00 csc_mlm_dlvr2_f_00 csc_mlm_dlvr3_f_00 csc_mlm_initi_f_00 csc_mlm_ledr2_f_00 csc_mlm_wrhs_f_00 csc_mom_flip_f_00 csc_mom_msevn_f_00 csc_srs_bybst_f_00 csc_srs_meet_f_00 csc_stu_intro_f_00 csc_stu_party_f_00 csc_stu_plane_f_00 csc_stu_stadm_f_00 csc_stu_stadm_f_01 csc_stu_stn06_f_00 css_farmcw_f_00 css_miscv_f_00 css_misjv_f_00 css_rmdppk_f_00 css_surcrd_f_00 cti_deal_dcrl_f_00 cti_deal_nctl_f_00 cti_deal_rckc_f_00 cti_deal_rckl_f_00 cti_deal_sltc_f_00 cti_deal_tqsc_f_00 cti_deal_vctl_f_00 cti_mech_bdog_f_00 cti_mech_stol_f_00 ex_discobc_f_00 ex_discodap_f_00 ex_discofph_f_00 ex_discoti_f_00 ex_discoti_tower_influencer_f_00 ex_discowc_f_00 ex_discowdc_f_00 ex_discowmls_f_00 ex_puzzbwprb_f_00 ex_puzzkkp_f_00 ex_puzzsdp_f_00 ex_puzzsubstn_f_00 ex_secrearo_f_00 ex_secreofh1_f_00 ex_secrevbcs_f_00 fro_barbw_f_00 fro_bikbr_f_00 fro_bikbr_f_01 fro_cigar_f_00 fro_gasme_f_00 fro_gasme_f_01 ft_pgift_f_00 ft_pjewel_f_00 ho_par_cfrwk_f_00 ho_par_dtowk_f_00 ho_par_holpo_f_00 ho_par_tattoo_f_00 ie_abufo_f_00 ie_allam_f_00 ie_atmcr_f_00 ie_atmfb_f_00 ie_atmfc_f_00 ie_atss_f_00 ie_bchar_f_00 ie_bdcr_f_00 ie_bdcs_f_00 ie_beinf_f_00 ie_bkglf_f_00 ie_bprfd_f_00 ie_brjmp_f_00 ie_calss_f_00 ie_card_f_00 ie_cflee_f_00 ie_cnvst_f_00 ie_couch_f_00 ie_cpdwn_f_00 ie_cpdwn_f_01 ie_crmfl_f_00 ie_csagg_f_00 ie_csout_f_00 ie_cstun_f_00 ie_ctfal_f_00 ie_ctpvt_f_00 ie_dcsha_f_00 ie_drvai_f_00 ie_dtft_f_00 ie_dtmel_f_00 ie_duist_f_00 ie_duit_f_00 ie_emmob_f_00 ie_emvdl_f_00 ie_esctm_f_00 ie_flrob_f_00 ie_frwyc_f_00 ie_fwypr_f_00 ie_gangi_f_00 ie_gasfu_f_00 ie_gloce_f_00 ie_gsshp_f_00 ie_haufw_f_00 ie_hhac_f_00 ie_hopam_f_00 ie_lgtow_f_00 ie_mugms_f_00 ie_nervc_f_00 ie_nkdjn_f_00 ie_overp_f_00 ie_pracq_f_00 ie_psmug_f_00 ie_psmug_f_01 ie_pvcji_f_00 ie_pvcjt_f_00 ie_qqclb_f_00 ie_qqgym_f_00 ie_rager_f_00 ie_sdliv_f_00 ie_sepco_f_00 ie_sexrb_f_00 ie_smgrb_f_00 ie_snach_f_00 ie_sraid_f_00 ie_sraig_f_00 ie_sraig_f_01 ie_stawc_f_00 ie_stick_f_00 ie_vinfl_f_00 ie_vnldr_f_00 ie_vrbow_f_00 ie_vrge_f_00 ie_yards_f_00 m_air_beach_f_00 m_air_date_f_00 m_air_drone_f_00 m_air_final_f_00 m_air_final_f_01 m_air_gang_f_00 m_air_hack_f_00 m_air_hack_f_01 m_air_tail_f_00 m_air_train_f_00 m_air_truck_f_00 m_air_truck_f_01 m_air_truck_f_03 m_ant_chase_f_00 m_ant_search_f_00 m_ban_carte_f_00 m_ban_final_f_00 m_ban_safe_f_00 m_ban_setup_f_00 m_ban_setup_f_01 m_bil_confr_f_00 m_bil_final_f_00 m_bil_fun_f_00 m_bil_fun_f_01 m_bil_house_f_00 m_bil_house_f_01 m_bil_pent_f_00 m_bil_pent_outro_f_00 m_bil_pick_f_00 m_bil_pick_f_01 m_bil_pick_f_02 m_bil_preci_f_00 m_bil_preci_f_01 m_bil_preg_f_00 m_bil_red_f_00 m_bil_wheel_f_00 m_clb_deal_f_00 m_clb_heli_f_00 m_clb_meet_f_00 m_clb_party_f_00 m_clb_promo_f_00 m_clb_promo_f_01 m_clb_scuff_f_00 m_clb_steal_f_00 m_clb_steal_f_01 m_clb_steal_f_02 m_clb_tower_f_00 m_clb_tower_f_01 m_clb_tower_f_02 m_clb_video_f_00 m_coa_dog_f_00 m_coa_raid_f_00 m_int_bank_f_00 m_int_chase_f_00 m_int_chase_f_02 m_int_plnsh_f_00 m_int_priso_f_00 m_int_prolo_f_00 m_int_prolo_f_01 m_int_prolo_f_02 m_int_prolo_intro_f_00 m_mny_car_f_00 m_mny_escrt_f_00 m_mny_escrt_f_01 m_mny_hotel_f_00 m_mny_hotel_f_01 m_mny_kidnp_f_00 m_mny_kidnp_f_01 m_mny_party_f_00 m_mny_party_f_01 m_mtl_ambul_f_00 m_mtl_cont_f_00 m_mtl_drive_f_00 m_mtl_drive_f_01 m_mtl_mont_f_00 m_mtl_mud_f_00 m_mtl_pain_f_00 m_mtl_pain_f_01 m_mtl_wake_f_00 m_rob_bank_f_00 m_rob_boat_f_00 m_rob_veh_f_00 sfh_taxi_f_00 sws_annped_1_f_00 sws_assdog_f_00 sws_bansco_f_00 sws_brenew_f_00 sws_gunthr_f_00 sws_jwstsc_f_00 sws_jywalk_f_00 sws_miswrk_f_00 sws_mombus_f_00 sws_racec_f_00 sws_rudsal_f_00 sws_shexit_f_00 sws_strtip_f_00 sws_sunins_f_00",
    }
    local CATS, LIST, UNIT = PAGE .. "c", PAGE .. "l", PAGE .. "u"
    local GROUPS = {{"2", "Police"}, {"7", "Metiers"}, {"5", "Civils"}, {"3", "Gangs"}, {"8", "Missions et divers"}}
    LPD_pad.parent = LPD_pad.parent or {}
    LPD_pad.parent[CATS], LPD_pad.parent[UNIT] = PAGE, PAGE
    local unit, gender, shown, places, cache = 1, "M", nil, {}, {}

    local function words(key)
        return if PEDS[key] and PEDS[key] ~= "" then string.split(PEDS[key], " ") else {}
    end
    local function label(name)
        local text = string.gsub(name, "^cs_", "")
        text = string.gsub(text, "^[asg]_[mf]_[a-z]_", "")
        text = string.gsub(text, "^aa_", "")
        text = string.gsub(string.gsub(text, "_00$", ""), "_", " ")
        return string.sub(string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2), 1, 44)
    end
    -- Une liste est preparee une fois, puis reutilisee telle quelle.
    local function buildList(key)
        if cache[key] then return cache[key] end
        local list, seen = {}, {}
        if string.sub(key, 1, 1) == "2" then
            for _, entry in ipairs(UNITS) do
                for _, look in ipairs(entry[3]) do
                    if (look[1] == "H") == (key == "2M") then
                        table.insert(list, {entry[2] .. " - " .. look[2], true, look[3]})
                        seen[string.upper(look[3])] = true
                    end
                end
            end
        end
        for _, name in ipairs(words(key)) do
            local ok, hash = pcall(vise.mm3_64, name)
            if not ok or not seen[string.upper(tostring(hash))] then table.insert(list, {label(name), true, name}) end
        end
        cache[key] = list
        return list
    end
    local function size(key)
        return #buildList(key)
    end
    local function openList(key)
        shown = key
        LPD_pad.parent[LIST] = if key == "1" then PAGE else CATS
        changePage(LIST)
        selected = math.min(places[key] or 1, math.max(1, size(key)))
    end
    local function openChooser()
        local code = if nearest then STATION_UNIT[nearest.id] else nil
        for i, entry in ipairs(UNITS) do
            if entry[1] == code then unit = i end
        end
        if originalPed and shown then openList(shown) else changePage(PAGE) end
        opened = true
        LPD_pad.refresh = true
    end

    local oldRows = rows
    rows = function()
        if page == LIST then return buildList(shown) end
        if page == PAGE then
            return {
                {"Hommes", true, "M"}, {"Femmes", true, "F"},
                {"Personnages de l'histoire", PEDS["1"] ~= "", "1"},
                {"Tenues de ce commissariat", true, "u"},
                {if originalPed then "Reprendre mon personnage d'origine"
                    else "Garder mon personnage (sans armes de service)", true, "k"}
            }
        end
        if page == CATS then
            local list = {}
            for _, group in ipairs(GROUPS) do
                local key = group[1] .. gender
                if key == "5F" then key = "6F" end
                table.insert(list, {group[2] .. " (" .. size(key) .. ")", size(key) > 0, key})
            end
            table.insert(list, {"Retour", true})
            return list
        end
        if page ~= UNIT then return oldRows() end
        local entry = UNITS[unit]
        local list = {{"Service : " .. entry[2] .. "  (changer)", true}}
        for _, look in ipairs(entry[3]) do
            table.insert(list, {(if look[1] == "H" then "Homme - " else "Femme - ") .. look[2], true, look[3]})
        end
        return list
    end

    -- APERCU 0290 : le personnage choisi apparait en vrai, a droite du joueur.
    -- Un seul a la fois, charge seulement quand le curseur s'arrete.
    local library, NPC = pcall(require, "npc_director")
    local caster = if library then NPC.Director.new({auto_cleanup_on_unload = false}) else nil
    local ghost, ghostModel, busy, settle, wanted, note = nil, nil, false, 0, nil, ""
    local dressTimer = nil
    local function clearGhost()
        if ghost then pcall(function() caster:delete(ghost) end) end
        ghost, ghostModel, LPD_frame.preview = nil, nil, nil
    end
    local function modelUnderCursor()
        if not opened or not duty or (page ~= LIST and page ~= UNIT) then return nil end
        if page == LIST and not shown then return nil end
        local row = rows()[selected]
        return if row and row[2] then row[3] else nil
    end
    local function summon(model)
        local me, p = currentPed(), position()
        if not me or not p then return end
        local ok, _, _, turn = pcall(vise.native.call, "CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
        if not ok or type(turn) ~= "number" then
            local headOk, heading = native("ENTITY::GET_ENTITY_HEADING", "h->f32", me)
            turn = if headOk and type(heading) == "number" then heading else 0
        end
        -- Radians. A droite de l'image, tourne vers la camera.
        local x = p.x + math.cos(turn) * 1.6 - math.sin(turn) * 0.3
        local y = p.y + math.sin(turn) * 1.6 + math.cos(turn) * 0.3
        busy, note = true, "chargement..."
        local request = caster:spawn_async({
            model = model, x = x, y = y, z = p.z, heading = (turn + math.pi) % (2 * math.pi),
            snap_ground = true, visible = true, mission_entity = true,
            block_non_temp_events = true, invincible = true, behavior = "none",
            search_radius = 2.5, timeout_ms = 6000, tag = "lpd_apercu"
        }, function(ped, reason)
            busy = false
            vise.log("[LPD 0270] Apercu " .. model .. " : " .. (if ped then "cree" else tostring(reason)))
            if not ped or not exists(ped) or ped == currentPed() or ped == originalPed then
                ghostModel, note = model, "apercu indisponible"
                return
            end
            ghost = ped
            if wanted ~= model then
                clearGhost()
                return
            end
            ghostModel, LPD_frame.preview = model, ped
            native("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
            native("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ped, false, false, false)
            note = if pedMale(ped) then "Homme" else "Femme"
        end)
        if request == 0 then busy, ghostModel, note = false, model, "apercu indisponible" end
    end
    local function updatePreview(dt)
        if dressTimer then
            dressTimer -= dt
            if dressTimer <= 0 then
                dressTimer = nil
                equipOfficer()
            end
        end
        if not caster then return end
        if busy then caster:tick(dt) end
        local model = modelUnderCursor()
        if model ~= wanted then
            wanted, settle, note = model, 0, ""
            clearGhost()
        end
        if not model or busy or ghostModel == model then return end
        settle += dt
        if settle >= 0.35 then summon(model) end
    end

    local function wear(model)
        changePage("main")
        opened = false
        LPD_frame.outfit = model
        wanted = nil
        clearGhost()
        -- Laisse disparaitre l'apercu avant de creer l'officier.
        dressTimer = 0.35
    end
    local oldActivate = activate
    activate = function()
        local row = rows()[selected]
        if not row or not row[2] then return end
        if page == "main" and row[1] == "Vestiaire" then
            openChooser()
            return
        end
        LPD_pad.refresh = true
        if page == LIST then
            places[shown] = selected
            wear(row[3])
        elseif page == UNIT then
            if selected == 1 then unit = unit % #UNITS + 1 else wear(row[3]) end
        elseif page == CATS then
            if row[3] then openList(row[3]) else changePage(PAGE) end
        elseif page == PAGE then
            if row[3] == "1" then openList("1")
            elseif row[3] == "u" then
                changePage(UNIT)
                selected = 2
            elseif row[3] ~= "k" then
                gender = row[3]
                changePage(CATS)
            else
                changePage("main")
                opened = false
                if originalPed then restoreOfficer() else say("Personnage conserve. Vestiaire : menu police") end
            end
        else
            oldActivate()
        end
    end

    -- Defilement rapide : fleche maintenue, gauche/droite ou LB/RB par dix.
    local holdTime, lastSpot, lastNote = 0, 0, ""
    local function scroll(dt)
        if opened and page == UNIT and note ~= lastNote then
            lastNote = note
            status = "Apercu : " .. note
        end
        if not opened or page ~= LIST or not shown then
            holdTime, lastSpot = 0, 0
            return
        end
        local total = size(shown)
        local jump = 0
        if vise.input.just_pressed("RIGHT") or (LPD_pad.present and LPD_pad.tap("RB", dt, true)) then jump = 10 end
        if vise.input.just_pressed("LEFT") or (LPD_pad.present and LPD_pad.tap("LB", dt, true)) then jump = -10 end
        if jump ~= 0 then selected = math.clamp(selected + jump, 1, total) end
        local way = if vise.input.is_down("DOWN") then 1 elseif vise.input.is_down("UP") then -1 else 0
        holdTime = if way == 0 then 0 else holdTime + dt
        if holdTime > 0.45 then
            holdTime -= 0.07
            LPD_pad.move(way)
        end
        if selected ~= lastSpot or note ~= lastNote then
            lastSpot, lastNote = selected, note
            places[shown] = selected
            status = selected .. " / " .. total .. (if note ~= "" then "  " .. note else "") .. (if LPD_pad.kind == "manette" then "  (LB/RB : 10 par 10)" else "  (gauche/droite : 10 par 10)")
        end
    end

    -- ARMES : une par seconde au plus, jamais donnees a Jason ou Lucia.
    local armed, wait, index, tries, given = nil, 0, 0, 0, {}
    local function has(ped, key)
        local ok, result = native("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", ped, key, 0, false)
        return ok and result == true
    end
    local function load(ped, key, amount)
        if amount <= 0 then return end
        local ok, kind = native("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", ped, key)
        if not ok or type(kind) ~= "number" or kind == 0 then
            ok, kind = native("WEAPON::_GET_DEFAULT_AMMO_TYPE_FOR_WEAPON", "u32->u32", key)
        end
        if not ok or type(kind) ~= "number" or kind == 0 then return end
        kind = kind % 4294967296
        local limit = buffer.create(16)
        local maxOk, known = native("WEAPON::GET_MAX_AMMO", "h,buf,u32->b", ped, limit, key)
        if maxOk and known == true and buffer.readi32(limit, 0) > 0 then
            amount = math.min(amount, buffer.readi32(limit, 0))
        end
        local haveOk, have = native("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", ped, kind)
        if haveOk and type(have) == "number" and have < amount then
            native("WEAPON::SET_PED_AMMO_BY_TYPE", "h,u32,i32,u32->", ped, kind, amount, 0xE5191663)
        end
    end
    local function equipStep(me)
        local item = GEAR[index]
        if not item then
            index = 0
            say(if #given > 0 then "Equipement recu : " .. table.concat(given, ", ") else "Equipement indisponible")
            return
        end
        if has(me, item[1]) then
            load(me, item[1], item[3])
            table.insert(given, item[2])
            index, tries, wait = index + 1, 0, 0.3
            return
        end
        if tries == 0 then
            native("VISE::_GIVE_ITEM_TO_PED", "h,u32,i32->i32", me, item[1], 1)
        end
        tries += 1
        wait = 0.5
        if tries > 6 then
            vise.log("[LPD 0270] Arme non recue : " .. item[2])
            index, tries = index + 1, 0
        end
    end

    -- MENU OUVERT : ni saut ni accroupissement, puis 0,3 s apres la fermeture.
    local locked, lockTime = nil, 0
    local function setLock(ped, on)
        native("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, 519, on)
        native("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, 527, on)
    end
    local function updateLock(dt)
        lockTime = if duty and opened then 0.3 else lockTime - dt
        local target = if lockTime > 0 then currentPed() else nil
        if target == locked then return end
        if locked and exists(locked) then setLock(locked, false) end
        locked = target
        if locked then setLock(locked, true) end
    end

    LPD_register_tick(function(dt)
        if not vise.native.available() then return end
        if lockTime > 0 or opened or locked then
            updateLock(dt)
            scroll(dt)
        end
        if opened or busy or ghost or dressTimer or wanted then updatePreview(dt) end
        if not duty then
            armed, index = nil, 0
            LPD_frame.choose = nil
            return
        end
        if LPD_frame.choose then
            LPD_frame.choose = nil
            if not originalPed then
                openChooser()
                say("Choisissez votre personnage de service")
            end
        end
        if not originalPed or returnTicks > 0 then
            armed, index = nil, 0
            return
        end
        wait -= dt
        if armed and (index == 0 or wait > 0) then return end
        local me = currentPed()
        if not me or me == originalPed then return end
        if armed ~= me then
            armed, index, tries, wait, given = me, 1, 0, 3, {}
            return
        end
        equipStep(me)
    end)

    LPD_register_unload(function(reason)
        if reason ~= "shutdown" and locked and exists(locked) then setLock(locked, false) end
        if reason ~= "shutdown" then clearGhost() end
    end)
end

vise.log("[LPD] Alpha 0.27.0 Choix du personnage et equipement")

-- LPD PUBLIC 0400 : reglages, appels, renfort, carriere et menu principal.
do
    local api, set = LPD_frame.api, LPD_frame.set
    local road = api.road
    local native, yes, exists, coords = api.native, api.yes, api.exists, api.coords
    local HOME = {equipe = "equipe0400", carriere = "carriere0400", reglages = "reglages0400",
        appels = "appels0400", aide = "aide0400", journal = "journal0400",
        pvs = "pvs130", shift = "shift130"}
    local function pick(list) return list[math.random(1, #list)] end
    local function key() return LPD_pad.actionName() end

    -- REGLAGES : gardes d'une session a l'autre.
    local OPTIONS = {
        {"place", "Lieu d'arret", {{1, "je choisis"}, {2, "automatique"}}},
        {"refuse", "Refus d'obtemperer", {{0, "jamais"}, {0.5, "rares"}, {1, "normaux"}, {2, "frequents"}}},
        {"crime", "Infractions", {{0.5, "rares"}, {1, "normales"}, {2, "frequentes"}}},
        {"voice", "Voix du central", {{1, "normale"}, {2, "forte"}, {0.5, "basse"}, {0, "coupee"}}},
        {"calls", "Appels du central", {{0, "coupes"}, {1, "calmes"}, {2, "normaux"}, {3, "soutenus"}}},
        {"mute", "Sirene une fois arrete", {{true, "coupee"}, {false, "active"}}},
        {"bind", "Menottage anime", {{true, "oui"}, {false, "non"}}},
        {"hands", "Geste de menottage", {{1, "1"}, {2, "2"}, {3, "3"}, {4, "4"}}},
        {"lapi", "Lecteur de plaques", {{true, "oui"}, {false, "non"}}},
        {"truck", "Depanneuse", {{"choix", "je choisis"}, {"conseil", "conseillee"}, {"crochet", "a crochet"}, {"plateau", "a plateau"}}},
        {"hints", "Aide a l'ecran", {{true, "oui"}, {false, "non"}}},
        {"mph", "Vitesse", {{false, "km/h"}, {true, "mph"}}}
    }
    local PRESETS = {
        {"immersion", {place = 1, refuse = 1, crime = 1, calls = 2, mute = true}},
        {"tranquille", {place = 1, refuse = 0.5, crime = 0.5, calls = 1, mute = true}},
        {"intense", {place = 1, refuse = 2, crime = 2, calls = 3, mute = true}}
    }
    local career = {points = 0, calls = 0}
    local journal = {}
    local pvs, lastShift, shift = {}, nil, nil
    do
        local ok, saved = pcall(vise.storage.get, "pvs_130")
        if ok and type(saved)=="table" then
            for i=1,math.min(#saved,12) do
                if type(saved[i])=="table" and type(saved[i].name)=="string" then table.insert(pvs,saved[i]) end
            end
        end
        local got, report=pcall(vise.storage.get, "service_report_130")
        if got and type(report)=="table" then lastShift=report end
    end
    LPD_frame.ticket = function(name, plate, total, reason)
        table.insert(pvs,1,{name=name,plate=plate,total=total,reason=reason})
        while #pvs>12 do table.remove(pvs) end
        pcall(vise.storage.set,"pvs_130",pvs)
    end
    local function startShift()
        if shift or not duty then return end
        shift={seconds=seconds,points=career.points,calls=career.calls,
            stats=LPD_frame.statsSnapshot()}
    end
    local function shiftReport()
        if not shift then return lastShift end
        local now=LPD_frame.statsSnapshot()
        local out={duration=math.max(0,math.floor(seconds-shift.seconds)),
            points=career.points-shift.points,calls=career.calls-shift.calls}
        for name,value in pairs(now) do out[name]=math.max(0,value-(shift.stats[name] or 0)) end
        return out
    end
    local function finishShift()
        if not shift then return end
        lastShift=shiftReport()
        shift=nil
        pcall(vise.storage.set,"service_report_130",lastShift)
    end
    local function restore()
        local ok, saved = pcall(vise.storage.get, "public_0400")
        if not ok or type(saved) ~= "table" then return end
        for _, option in ipairs(OPTIONS) do
            for _, choice in ipairs(option[3]) do
                if saved[option[1]] == choice[1] then set[option[1]] = choice[1] end
            end
        end
        career.points = math.max(0, tonumber(saved.points) or 0)
        career.calls = tonumber(saved.calledDone) or 0
        if type(saved.journal) == "string" then
            for line in string.gmatch(saved.journal, "[^\n]+") do table.insert(journal, line) end
        end
    end
    local function save()
        local data = {points = career.points, calledDone = career.calls, journal = table.concat(journal, "\n")}
        for _, option in ipairs(OPTIONS) do data[option[1]] = set[option[1]] end
        pcall(vise.storage.set, "public_0400", data)
    end
    local function presetName()
        for _, preset in ipairs(PRESETS) do
            local same = true
            for name, value in pairs(preset[2]) do
                if set[name] ~= value then same = false end
            end
            if same then return preset[1] end
        end
        return "personnel"
    end

    -- CARRIERE
    local GRADES = {{0, "OFFICIER I"}, {100, "OFFICIER II"}, {300, "CAPORAL"}, {600, "SERGENT"},
        {1000, "LIEUTENANT"}, {1600, "CAPITAINE"}, {2500, "COMMANDANT"}}
    local function rank()
        local now, after = GRADES[1], nil
        for _, grade in ipairs(GRADES) do
            if career.points >= grade[1] then now = grade elseif not after then after = grade end
        end
        return now[2], after
    end
    local function reward(points, line)
        local before = rank()
        career.points = math.max(0, career.points + points)
        table.insert(journal, 1, (if points >= 0 then "+" else "") .. points .. "  " .. line)
        while #journal > 12 do table.remove(journal) end
        LPD_frame.grade = rank()
        save()
        vise.log("[LPD 0400] " .. journal[1] .. " | total " .. career.points)
        if LPD_frame.grade ~= before and points > 0 then
            notify("Promotion : vous etes maintenant " .. string.lower(LPD_frame.grade))
        end
    end

    LPD_frame.reward = reward

    -- APPELS DU CENTRAL : utilisent les habitants deja presents, rien n'est cree.
    local KINDS = {
        {"Individu recherche apercu", "wanted"}, {"Vente suspecte", "deal"},
        {"Trouble sur la voie publique", "trouble"}, {"Personne suspecte", "doubt"},
        {"Vehicule vole signale", "stolen", true}, {"Conduite dangereuse", "drunk", true},
        {"Stationnement genant", "parking", false, true}, {"Vehicule abandonne", "ditched", false, true},
        {"Permis suspendu signale", "permit", true}, {"Defaut d'assurance signale", "insurance", true},
        {"Conduite sous stupefiants", "drugged", true}, {"Temoin a entendre", "witness"},
        {"Bagarre sur la voie publique", "fight"}, {"Agression signalee", "assault"},
        {"Vol a l'etalage", "shoplift"}, {"Vol a la tire", "pickpocket"},
        {"Cambriolage signale", "burglary"}, {"Personne armee signalee", "weapon"},
        {"Degradations en cours", "vandal"}, {"Ivresse sur la voie publique", "publicdrunk"},
        {"Tapage", "noise"}, {"Escroquerie de rue", "scam"}, {"Personne disparue", "missing"},
        {"Delit de fuite", "hitrun", true}, {"Course de rue", "race", true},
        {"Fausses plaques", "plates", true}, {"Vehicule suspect", "cargo", true}
    }
    local call, quiet = nil, 0
    -- RADIO SOUS-TITREE : nature, details, lieu et consigne de chaque appel. Accents en echappement pour garder un fichier ASCII.
    local radio = {queue = {}, wait = 0, recent = {}}
    radio.brief = {
        wanted = {2, "Individu recherch\u{E9} aper\u{E7}u", {"Un habitant a reconnu une personne vis\u{E9}e par un mandat. Elle marche seule et semble sur ses gardes.",
            "Une personne recherch\u{E9}e pour violences vient d'\u{EA}tre vue \u{E0} pied dans la rue."},
            "V\u{E9}rifiez son identit\u{E9} aupr\u{E8}s du central avant toute arrestation."},
        deal = {2, "Vente de stup\u{E9}fiants suspect\u{E9}e", {"Un riverain signale des \u{E9}changes rapides de petits sachets contre de l'argent.",
            "Une personne aborde les passants et cache quelque chose dans ses poches."},
            "Fouillez la personne : il faut une preuve pour l'arr\u{EA}ter."},
        trouble = {3, "Trouble sur la voie publique", {"Une personne crie et g\u{EA}ne les passants. Aucune arme signal\u{E9}e.",
            "Un commer\u{E7}ant se plaint d'une personne agit\u{E9}e devant sa vitrine."},
            "Calmez la situation, un avertissement peut suffire."},
        doubt = {3, "Personne suspecte", {"Une personne regarde \u{E0} l'int\u{E9}rieur des voitures stationn\u{E9}es.",
            "Un voisin signale quelqu'un qui tourne dans la rue depuis une heure."},
            "Contr\u{F4}lez son identit\u{E9} et posez-lui des questions."},
        stolen = {1, "V\u{E9}hicule vol\u{E9} signal\u{E9}", {"Le propri\u{E9}taire vient de voir passer sa voiture. Le conducteur ne sait pas qu'il est rep\u{E9}r\u{E9}.",
            "Un v\u{E9}hicule d\u{E9}clar\u{E9} vol\u{E9} ce matin circule dans le secteur."},
            "V\u{E9}rifiez la plaque. Le conducteur peut prendre la fuite."},
        drunk = {1, "Conduite dangereuse", {"Une voiture zigzague entre les voies et a failli percuter un pi\u{E9}ton.",
            "Un automobiliste signale un conducteur qui freine sans raison et mord sur le trottoir."},
            "Faites arr\u{EA}ter le v\u{E9}hicule et passez le test d'alcool\u{E9}mie."},
        parking = {3, "Stationnement g\u{EA}nant", {"Une voiture vide bloque une voie de circulation.",
            "Les bus ne passent plus \u{E0} cause d'un v\u{E9}hicule mal gar\u{E9}."},
            "Verbalisez ou faites venir la d\u{E9}panneuse."},
        ditched = {3, "V\u{E9}hicule abandonn\u{E9}", {"Une voiture n'a pas boug\u{E9} depuis plusieurs jours, un habitant pense qu'elle est vol\u{E9}e.",
            "Un v\u{E9}hicule laiss\u{E9} ouvert, sans personne autour."},
            "Contr\u{F4}lez la plaque et le num\u{E9}ro de s\u{E9}rie."},
        permit = {2, "Permis suspendu signal\u{E9}", {"Un conducteur dont le permis est suspendu vient de prendre le volant.",
            "Le lecteur de plaques d'une autre unit\u{E9} a rep\u{E9}r\u{E9} un conducteur interdit de conduite."},
            "Contr\u{F4}lez le permis du conducteur."},
        insurance = {3, "D\u{E9}faut d'assurance signal\u{E9}", {"Le fichier indique un v\u{E9}hicule qui roule sans assurance valide.",
            "Apr\u{E8}s un accrochage, un conducteur est reparti sans pouvoir montrer son assurance."},
            "Demandez le permis et l'assurance."},
        drugged = {1, "Conduite sous stup\u{E9}fiants", {"Un conducteur a \u{E9}t\u{E9} vu en train de consommer avant de d\u{E9}marrer.",
            "Une voiture reste arr\u{EA}t\u{E9}e au feu vert, le conducteur semble absent."},
            "Faites passer le d\u{E9}pistage de stup\u{E9}fiants."},
        witness = {3, "T\u{E9}moin \u{E0} entendre", {"Un t\u{E9}moin attend sur place pour raconter ce qu'il a vu.",
            "Une personne a assist\u{E9} \u{E0} des faits et accepte de parler \u{E0} un officier."},
            "Approchez calmement et choisissez Questionner."},
        fight = {1, "Bagarre sur la voie publique", {"Deux personnes se sont battues. L'une d'elles est encore sur place, tr\u{E8}s \u{E9}nerv\u{E9}e.",
            "Des coups ont \u{E9}t\u{E9} \u{E9}chang\u{E9}s devant un commerce. Un bless\u{E9} l\u{E9}ger, l'auteur est rest\u{E9} dans la rue."},
            "Gardez vos distances et demandez un renfort si besoin."},
        assault = {1, "Agression signal\u{E9}e", {"Une victime dit avoir \u{E9}t\u{E9} frapp\u{E9}e. L'auteur s'\u{E9}loigne \u{E0} pied.",
            "Un passant a \u{E9}t\u{E9} menac\u{E9} puis bouscul\u{E9}. Il donne la description de l'auteur."},
            "Interpellez l'auteur, il peut s'enfuir."},
        shoplift = {2, "Vol \u{E0} l'\u{E9}talage", {"Un vendeur a vu une personne sortir sans payer. Elle est encore dans la rue.",
            "L'alarme d'un magasin a sonn\u{E9}, le client est parti \u{E0} pied avec la marchandise."},
            "Fouillez la personne pour retrouver la marchandise."},
        pickpocket = {2, "Vol \u{E0} la tire", {"Un touriste s'est fait prendre son portefeuille. Il d\u{E9}signe une personne \u{E0} pied.",
            "Plusieurs passants signalent un pickpocket au milieu de la foule."},
            "Fouillez la personne pour retrouver le portefeuille."},
        burglary = {1, "Cambriolage signal\u{E9}", {"Un voisin a entendu une vitre se briser, puis vu quelqu'un sortir par l'arri\u{E8}re.",
            "L'alarme d'un logement s'est d\u{E9}clench\u{E9}e. Une personne quitte les lieux \u{E0} pied."},
            "Le suspect peut porter des outils et prendre la fuite."},
        weapon = {1, "Personne arm\u{E9}e signal\u{E9}e", {"Un passant a aper\u{E7}u une arme sous la veste d'une personne. Aucun coup de feu.",
            "Une personne aurait montr\u{E9} une arme lors d'une dispute."},
            "Soyez prudent, menottez avant de fouiller."},
        vandal = {3, "D\u{E9}gradations en cours", {"Une personne tague la fa\u{E7}ade d'un commerce.",
            "Des r\u{E9}troviseurs ont \u{E9}t\u{E9} cass\u{E9}s dans la rue, l'auteur est encore dans le secteur."},
            "Fouillez la personne et verbalisez si les faits sont confirm\u{E9}s."},
        publicdrunk = {3, "Ivresse sur la voie publique", {"Une personne titube au bord de la chauss\u{E9}e et risque de se faire renverser.",
            "Un bar signale un client ivre qui refuse de rentrer chez lui."},
            "Mettez la personne en s\u{E9}curit\u{E9} : amende ou cellule."},
        noise = {3, "Tapage", {"Plusieurs riverains se plaignent de cris et de musique tr\u{E8}s forte.",
            "Une personne r\u{E9}veille tout le quartier et insulte les voisins."},
            "Un avertissement ou une amende suffit."},
        scam = {2, "Escroquerie de rue", {"Une personne paie avec de faux billets. Deux commer\u{E7}ants l'ont reconnue.",
            "Un faux collecteur demande de l'argent aux touristes."},
            "Fouillez la personne \u{E0} la recherche de faux billets."},
        missing = {2, "Personne disparue", {"Une famille est sans nouvelles d'un proche depuis hier. Il aurait \u{E9}t\u{E9} vu ici.",
            "Une personne signal\u{E9}e disparue a \u{E9}t\u{E9} reconnue par un passant."},
            "Approchez calmement et choisissez Questionner."},
        hitrun = {1, "D\u{E9}lit de fuite", {"Une voiture a percut\u{E9} un scooter et n'a pas attendu les secours.",
            "Un conducteur a embouti un v\u{E9}hicule gar\u{E9}, puis a repris la route."},
            "Interceptez le v\u{E9}hicule. Le conducteur peut refuser de s'arr\u{EA}ter."},
        race = {1, "Course de rue", {"Deux voitures font la course entre les feux. L'une d'elles est encore dans le secteur.",
            "Des riverains signalent des acc\u{E9}l\u{E9}rations et un v\u{E9}hicule tr\u{E8}s rapide."},
            "Interceptez le v\u{E9}hicule sans mettre les passants en danger."},
        plates = {2, "Fausses plaques", {"Une plaque a \u{E9}t\u{E9} vue sur deux v\u{E9}hicules diff\u{E9}rents.",
            "Un parking a relev\u{E9} une plaque qui ne correspond pas au mod\u{E8}le de la voiture."},
            "Contr\u{F4}lez la plaque, puis le num\u{E9}ro de s\u{E9}rie."},
        cargo = {2, "V\u{E9}hicule suspect", {"Des t\u{E9}moins ont vu charger des objets suspects dans un coffre.",
            "Une voiture passe et repasse lentement devant une bijouterie."},
            "Contr\u{F4}lez le conducteur et fouillez le v\u{E9}hicule."},
    }
    radio.level = {"Urgence 1, intervention imm\u{E9}diate", "Urgence 2, intervention rapide", "Urgence 3, sans danger imm\u{E9}diat"}
    radio.plain = {["\u{E0}"] = "a", ["\u{E2}"] = "a", ["\u{E7}"] = "c", ["\u{E8}"] = "e", ["\u{E9}"] = "e", ["\u{EA}"] = "e",
        ["\u{EE}"] = "i", ["\u{EF}"] = "i", ["\u{F4}"] = "o", ["\u{F9}"] = "u", ["\u{FB}"] = "u", ["\u{C9}"] = "E"}
    -- Lignes courtes et sans accents pour le menu.
    function radio.lines(value)
        local flat, out, line = string.gsub(value, "[\xC3][\x80-\xBF]", radio.plain), {}, ""
        for word in string.gmatch(flat, "%S+") do
            if #line + #word > 43 then
                table.insert(out, line)
                line = word
            else
                line = if line == "" then word else line .. " " .. word
            end
        end
        if line ~= "" then table.insert(out, line) end
        return out
    end
    -- VOIX DU CENTRAL : fichiers du dossier lpd_voix, crees a l'installation. Sans eux, les sous-titres suffisent.
    function radio.busy() return radio.sound ~= nil and vise.audio.playing(radio.sound) == true end
    function radio.voice(name)
        radio.sound = nil
        if not name or set.voice == 0 or type(vise.audio) ~= "table" or type(vise.audio.play_at) ~= "function" then return end
        local ok, id = pcall(vise.audio.play_at, "lpd_voix/" .. name .. ".wav", 0, 0, 0, {volume = set.voice, near = 100, far = 1000})
        if ok and type(id) == "number" then
            radio.sound = id
        elseif not radio.mute then
            radio.mute = true
            vise.log("[LPD 145] Voix absente : " .. name)
        end
    end
    function radio.say(list, wait)
        if radio.busy() then pcall(vise.audio.stop, radio.sound) end
        radio.sound = nil
        radio.queue, radio.wait = list, wait or 0
    end
    -- Longueur sans compter deux fois les accents (VISE n'a pas la bibliotheque utf8).
    function radio.size(value) return #(string.gsub(value, "[\x80-\xBF]", "")) end
    -- Lignes de la notification, avec les accents.
    function radio.wrap(value, size)
        local out, line = {}, ""
        for word in string.gmatch(value, "%S+") do
            if radio.size(line) + radio.size(word) >= size then
                table.insert(out, line)
                line = word
            else
                line = if line == "" then word else line .. " " .. word
            end
        end
        table.insert(out, line)
        return out
    end
    -- Une phrase a la fois ; verifie quatre fois par seconde, sans recherche.
    function radio.step(step)
        radio.wait -= step
        if radio.wait > 0 or radio.busy() then return end
        if not radio.queue[1] then
            if radio.shown and radio.shown == subtitle0173 then
                pcall(vise.subtitle.clear, radio.shown)
                subtitle0173 = nil
            end
            radio.shown = nil
            return
        end
        local item = table.remove(radio.queue, 1)
        local value = item[1]
        radio.wait = math.clamp(#value * 0.062, 4, 8)
        vise.log("[LPD 144 RADIO] " .. value)
        if not radioEnabled then return end
        radio.voice(item[2])
        local spoken = radio.sound ~= nil
        if subtitle0173 then pcall(vise.subtitle.clear, subtitle0173) end
        local ok, id = pcall(vise.subtitle.show, "CENTRAL : " .. value, if spoken then 16000 else math.floor(radio.wait * 1000))
        subtitle0173 = if ok and type(id) == "number" and id ~= 0 then id else nil
        radio.shown = subtitle0173
        -- Avec la voix, la phrase suivante attend la fin du son.
        if spoken then radio.wait = 1 end
    end
    function radio.place(p, q)
        local names = {"nord", "nord-est", "est", "sud-est", "sud", "sud-ouest", "ouest", "nord-ouest"}
        local index = math.floor(math.atan2(q.x - p.x, q.y - p.y) / (math.pi / 4) + 0.5) % 8 + 1
        local side = names[index]
        local link = if side == "est" or side == "ouest" then "\u{E0} l'" else "au "
        return string.format("Lieu : \u{E0} %d m\u{E8}tres environ, %s%s de votre position.", math.max(10, math.floor(dist(p, q) / 10 + 0.5) * 10), link, side), "lieu_" .. index
    end
    -- Ce qui attend l'officier sur place pour les nouveaux appels.
    radio.scene = {
        fight = function(person) person.offence, person.mood, person.statement = "violences volontaires", pick({"nerveux", "fuyard"}), "C'est lui qui a commence !" end,
        assault = function(person) person.offence, person.mood, person.statement = "agression", pick({"nerveux", "fuyard", "menteur"}), "Je n'ai touche personne." end,
        shoplift = function(person) person.illegal, person.mood, person.statement = "marchandise volee avec son antivol", pick({"nerveux", "menteur"}), "J'ai paye, j'ai perdu le ticket." end,
        pickpocket = function(person) person.illegal, person.mood, person.statement = "portefeuille au nom d'un tiers", pick({"nerveux", "menteur", "fuyard"}), "Je l'ai trouve par terre." end,
        burglary = function(person) person.illegal, person.mood, person.statement = "outils de cambriolage", pick({"menteur", "fuyard"}), "Je rentre du travail." end,
        weapon = function(person) person.illegal, person.mood, person.statement = "arme de poing non declaree", pick({"nerveux", "fuyard"}), "Je n'ai rien sur moi." end,
        vandal = function(person) person.illegal, person.offence, person.mood = "bombes de peinture", "degradations", pick({"nerveux", "menteur"}) end,
        publicdrunk = function(person) person.offence, person.mood, person.statement = "ivresse publique", pick({"calme", "nerveux"}), "Je vais tres bien, laissez-moi." end,
        noise = function(person) person.offence, person.mood, person.statement = "tapage", pick({"calme", "nerveux"}), "On ne peut plus s'amuser ici ?" end,
        scam = function(person) person.illegal, person.mood, person.statement = "liasse de faux billets", pick({"menteur", "nerveux"}), "Ces billets viennent de la banque." end,
        missing = function(person)
            person.mood, person.wanted, person.illegal = "calme", nil, nil
            person.witness = pick({"Je vais bien, j'avais besoin de m'isoler.", "Mon telephone est casse, prevenez ma famille.", "Je me suis perdu, merci d'etre venu."})
        end,
        hitrun = function(person) person.offence, person.mood = "delit de fuite", pick({"nerveux", "fuyard", "fuyard"}) end,
        race = function(person) person.offence, person.mood = "course de rue", pick({"nerveux", "fuyard"}) end,
        plates = function(person, info)
            info.stolen, info.hidden, info.fake, info.lent = true, false, true, false
            info.owner, person.mood = road.name(person.name), pick({"nerveux", "menteur"})
        end,
        cargo = function(person, info) info.illegal, person.mood = pick({"montres sous blister sans facture", "arme non declaree", "outils de cambriolage"}), pick({"nerveux", "menteur"}) end
    }
    local function talk() return call ~= nil and (call.kind == "witness" or call.kind == "missing") end
    local function delay()
        local range = ({{420, 660}, {240, 420}, {100, 200}})[set.calls]
        quiet = if range then math.random(range[1], range[2]) else 300
    end
    local function dropBlip()
        if call and call.blip then pcall(GameUI.remove_blip, call.blip) end
        if call then call.blip = nil end
    end
    -- 147: une intervention acceptee reste reservee jusqu'au compte rendu manuel.
    local function busyForCall()
        return road.stop ~= nil or api.current() ~= nil
            or (LPD_frame.custody and next(LPD_frame.custody) ~= nil)
            or LPD_frame.towActive == true
    end
    local function closeCall(message, points, force)
        if not call then return end
        if call.state ~= "appel" and not force then
            if call.state == "bilan" then return end
            dropBlip()
            if call.gps then pcall(GameUI.map.destination.clear) end
            call.gps, call.accepted = false, 0
            call.state, call.outcome, call.points = "bilan", message or "Intervention terminee", points
            if talk() and call.person then call.person.witness = nil end
            status = "Intervention terminee : confirmer le compte rendu"
            notify(status)
            pcall(vise.subtitle.show, status, 5000)
            vise.log("[LPD 147 DISPATCH] Bilan en attente : "..call.title)
            return
        end
        dropBlip()
        if call.gps then pcall(GameUI.map.destination.clear) end
        local title, nature, spent = call.title, call.nature, call.total or 0
        if talk() and call.person then call.person.witness=nil end
        radio.say({})
        call = nil
        delay()
        if message then notify(message) end
        if points then
            career.calls += 1
            completed += 1
            saveStats()
            reward(points, "Appel : " .. title)
            if nature then
                radio.say({{string.format("Compte rendu. %s : appel trait\u{E9} en %s. %d points.", nature,
                    if spent < 90 then "moins de deux minutes" else math.floor(spent / 60 + 0.5) .. " minutes", points), "fin"}}, 5)
            end
        end
    end
    local function confirmCall()
        if not call or call.state ~= "bilan" then return end
        if busyForCall() then
            notify("Terminez le controle, la garde ou le depannage avant le compte rendu")
            return
        end
        closeCall(call.outcome, call.points, true)
        vise.log("[LPD 147 DISPATCH] Compte rendu confirme")
    end
    -- Un point au bord d'une route, entre 150 et 450 m.
    local function stationClear(q)
        for _, station in ipairs(builtinStations) do
            local dx, dy = q.x-station.coords.x, q.y-station.coords.y
            if dx*dx+dy*dy <= 100*100 then return false end
        end
        return true
    end
    local streetOut, crossingOut, sideOut = buffer.create(4), buffer.create(4), buffer.create(16)
    local function namedStreet(q)
        buffer.fill(streetOut,0,0)
        buffer.fill(crossingOut,0,0)
        local ok = native("PATH::GET_STREET_NAME_AT_COORD", "v3,buf,buf->", q.x,q.y,q.z,streetOut,crossingOut)
        return ok and buffer.readu32(streetOut,0) ~= 0
    end
    local function blocksTraffic(q, target)
        if not q or not stationClear(q) or dist(q,target)>35 then return false end
        -- Fail closed: actual road surface, named street, nearby road edge,
        -- and enough distance from the edge to plausibly occupy a lane.
        if not yes("PATH::IS_POINT_ON_ROAD","v3->b",q.x,q.y,q.z) then return false end
        if not namedStreet(q) then return false end
        buffer.fill(sideOut,0,0)
        if not yes("PATH::GET_POSITION_BY_SIDE_OF_ROAD","v3,i32,buf->b",q.x,q.y,q.z,0,sideOut) then return false end
        local side={x=buffer.readf32(sideOut,0),y=buffer.readf32(sideOut,4),z=buffer.readf32(sideOut,8)}
        local d=dist(q,side)
        return math.abs(q.z-side.z)<1.5 and d>=2 and d<=10
    end
    local function findSpot(kind)
        local p = position()
        if not p then return nil end
        for _ = 1, 8 do
            local angle, far = math.random() * 2 * math.pi, math.random(170, 380)
            local out = buffer.create(16)
            if yes("PATH::GET_POSITION_BY_SIDE_OF_ROAD", "v3,i32,buf->b",
                p.x + math.cos(angle) * far, p.y + math.sin(angle) * far, p.z, 0, out) then
                local spot = {x = buffer.readf32(out, 0), y = buffer.readf32(out, 4), z = buffer.readf32(out, 8)}
                local d = dist(p, spot)
                if d >= 120 and d <= 480 then
                    if kind ~= "parking" then return spot end
                    if stationClear(spot) and namedStreet(spot) then
                        for _,delta in ipairs({{0,0},{3,0},{-3,0},{0,3},{0,-3}}) do
                            local q={x=spot.x+delta[1],y=spot.y+delta[2],z=spot.z}
                            if stationClear(q) and yes("PATH::IS_POINT_ON_ROAD","v3->b",q.x,q.y,q.z) then
                                return q
                            end
                        end
                    end
                end
            end
        end
        return nil
    end
    local function ring()
        if not duty or call or busyForCall() then return false end
        -- Les six derniers types d'appels ne reviennent pas tout de suite.
        local kind = pick(KINDS)
        for _ = 1, 12 do
            if not table.find(radio.recent, kind[2]) then break end
            kind = pick(KINDS)
        end
        local spot = findSpot(kind[2])
        if not spot then
            quiet = 60
            return false
        end
        call = {title = kind[1], kind = kind[2], vehicle = kind[3] == true, parked = kind[4] == true, x = spot.x, y = spot.y, z = spot.z,
            state = "appel", time = 0}
        table.insert(radio.recent, kind[2])
        if #radio.recent > 6 then table.remove(radio.recent, 1) end
        local brief, p = radio.brief[kind[2]], position()
        local version = math.random(1, #brief[3])
        call.nature, call.details, call.advice, call.urgent = brief[2], brief[3][version], brief[4], brief[1]
        call.level, call.place = radio.level[brief[1]], ""
        if p then call.place, call.placeFile = radio.place(p, spot) end
        -- Chaque phrase va avec son fichier de voix.
        call.say = {
            {"\u{C0} toutes les unit\u{E9}s. " .. call.nature .. ". " .. call.level .. ".", call.kind .. "_n"},
            {call.details, call.kind .. "_" .. version}, {call.place, call.placeFile}, {call.advice, call.kind .. "_c"}
        }
        call.card = radio.wrap(call.details, 50)
        call.rows = radio.lines(brief[2] .. ". " .. call.level .. ". " .. call.details)
        for _, line in ipairs(radio.lines("Consigne : " .. call.advice)) do table.insert(call.rows, line) end
        if not opened and page == "main" then selected = 1 end
        status = "Appel : " .. call.title .. ". Ouvrez le menu."
        radio.say({call.say[1], call.say[2], call.say[3]})
        return true
    end
    local function accept()
        if not duty or not call or call.state ~= "appel" or busyForCall() then return false end
        local heard = #radio.queue
        call.state, call.time = "route", 0
        local ok, set0400 = pcall(GameUI.map.destination.set_coords, {x = call.x, y = call.y, z = call.z})
        call.gps = ok and set0400 == true
        status = "Bien recu, en route : " .. call.title
        vise.log("[LPD] " .. status)
        -- Les phrases pas encore entendues suivent la confirmation.
        local got, list = {"Bien re\u{E7}u, vous prenez l'appel.", "recu"}, nil
        if heard >= 3 then
            list = {call.say[1], call.say[2], call.say[3], got, call.say[4]}
        else
            list = {got}
            for i = math.max(2, 4 - heard), 4 do table.insert(list, call.say[i]) end
        end
        call.accepted = 5
        radio.say(list)
        return true
    end
    local function markSuspect(entity)
        local q = coords(entity)
        if not q then return end
        local ok, id = pcall(GameUI.blip, {coords = q, style = 0x85C4987B, color = 0x41DD2EAF})
        if ok and type(id) == "number" then call.blip = id end
    end
    local function people(me, p)
        local out, list = buffer.create(16), {}
        if not native("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", me, out, -1) then return list end
        local address = buffer.readu32(out, 0) + buffer.readu32(out, 4) * 4294967296
        local ok, data = pcall(vise.memory.read, address, 0x28 + 32 * 16)
        if not ok or typeof(data) ~= "buffer" then return list end
        for i = 0, math.min(buffer.readu32(data, 8), 32) - 1 do
            local ped = buffer.readstring(data, 0x28 + i * 16, 16)
            if #list < 5 and ped ~= me and ped ~= partner and ped ~= originalPed and ped ~= LPD_frame.backup
                and vise.native.handle_valid(ped) and exists(ped) then
                local q = coords(ped)
                local d = if q then dist(p, q) else math.huge
                if d >= 6 and d <= 50 and math.abs(q.z - p.z) < 6
                    and yes("PED::IS_PED_HUMAN", "h->b", ped)
                    and not yes("PED::_IS_PED_A_COP", "h->b", ped)
                    and not yes("PED::IS_PED_DEAD_OR_DYING", "h,b->b", ped, true)
                    and not yes("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false)
                    and not yes("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", ped) then
                    table.insert(list, ped)
                end
            end
        end
        return list
    end
    LPD_frame.caseDone = function(info)
        if call and call.state == "suspect" and call.person == info then
            closeCall("Central : appel traite, bon travail", 20)
        end
    end
    LPD_frame.witnessDone = function(person)
        if talk() and call.state == "suspect" and call.person == person then
            closeCall("Central : temoignage recueilli", 15)
        end
    end
    local function findSuspect(me, p)
        if call.parked then
            local filter = nil
            if call.kind == "parking" then
                filter = function(q) return blocksTraffic(q, call) end
            end
            local car = LPD_frame.parkedNear(me, p, 55, nil, filter)
            if not car then return false end
            local info = road.info(car, nil)
            if call.kind == "ditched" then
                info.stolen, info.hidden, info.fake = true, false, false
            else
                info.fault = "gene la circulation"
            end
            call.entity, call.person = car, info
            call.text = "Vehicule vide, plaque " .. info.plate
        elseif call.vehicle then
            local car, driver = road.cars(me, p, 60, -1)
            if not car then return false end
            local person = api.profile(driver)
            local info = road.info(car, person)
            if radio.scene[call.kind] then
                radio.scene[call.kind](person, info)
            elseif call.kind == "stolen" then
                info.stolen, info.owner = true, road.name(person.name)
                info.hidden, info.fake, info.lent = false, false, false
                person.mood = pick({"nerveux", "fuyard", "menteur"})
            elseif call.kind == "permit" then
                person.permit = "suspendu"
            elseif call.kind == "insurance" then
                info.insurance = "absente"
            elseif call.kind == "drugged" then
                person.drugged = true
            else
                person.alcohol, person.mood = math.random(10, 21), pick({"nerveux", "calme"})
            end
            call.entity, call.person = car, person
            call.text = "Vehicule signale, plaque " .. info.plate
        else
            local list = people(me, p)
            if #list == 0 then return false end
            local ped = pick(list)
            local person = api.profile(ped)
            if radio.scene[call.kind] then
                radio.scene[call.kind](person)
            elseif call.kind == "wanted" then
                person.wanted, person.mood = person.wanted or "violences", pick({"nerveux", "fuyard"})
            elseif call.kind == "deal" then
                person.illegal, person.mood = "sachet de stupefiants", pick({"nerveux", "menteur"})
            elseif call.kind == "trouble" then
                person.mood = "nerveux"
            elseif call.kind == "witness" then
                person.mood, person.wanted, person.illegal = "calme", nil, nil
                person.witness = pick({"Un vehicule est parti a vive allure.", "J'ai entendu une dispute dans la rue.", "J'ai vu quelqu'un courir vers le carrefour."})
            else
                person.mood, person.wanted, person.illegal = "calme", nil, nil
            end
            call.entity, call.person = ped, person
            call.text = (if yes("PED::IS_PED_MALE", "h->b", ped) then "Un homme" else "Une femme") .. " a pied"
        end
        call.state, call.time = "suspect", 0
        if call.gps then
            pcall(GameUI.map.destination.clear)
            call.gps = false
        end
        markSuspect(call.entity)
        notify(call.text .. ", position sur la carte.")
        radio.say({call.say[4]}, 5)
        return true
    end
    local function trackCall(step, me, p)
        radio.step(step)
        if not call then
            if set.calls == 0 or busyForCall() then return end
            quiet -= step
            if quiet <= 0 then ring() end
            return
        end
        if call.state == "bilan" then return end
        call.time += step
        call.total = (call.total or 0) + step
        if call.state == "appel" then
            if call.time >= 60 then closeCall("Appel repris par une autre unite") end
        elseif call.state == "route" then
            call.d = dist(p, call)
            if call.d <= 45 then
                call.look = (call.look or 0) - step
                call.scene = (call.scene or 0) + step
                if call.look <= 0 then
                    call.look = 2
                    if not findSuspect(me, p) and call.scene >= 30 then
                        if call.kind == "parking" then
                            closeCall("Aucune gene confirmee, appel classe sans suite")
                        else
                            closeCall("Rien a signaler sur place, fin d'intervention", 5)
                        end
                    end
                end
            elseif call.time >= 900 then
                closeCall("Appel repris par une autre unite")
            end
        else
            local q = if exists(call.entity) then coords(call.entity) else nil
            call.d = if q then dist(p, q) else math.huge
            if call.d > 260 then
                closeCall("Suspect perdu de vue, appel classe")
            elseif q and call.blip then
                native("MAP::SET_BLIP_COORDS", "i32,v3->b", call.blip, q.x, q.y, q.z)
            end
        end
    end

    -- Resultat d'un controle : points, journal et fin de l'appel.
    LPD_frame.event = function(name, c)
        local person = c.person
        local reason = if person.wanted and c.verified then "recherche"
            elseif person.illegal and c.searched then "possession"
            elseif person.offence then person.offence
            elseif c.ran then "refus d'obtemperer" else nil
        if name == "arrest" then
            reward(if reason then 30 else -15, "Arrestation " .. person.name .. (if reason then " : " .. reason else " sans motif"))
        elseif name == "fine" then
            reward(10, "Amende " .. person.name)
        elseif name == "warn" then
            reward(if reason then -10 else 5, (if reason then "Suspect relache " else "Avertissement ") .. person.name)
        elseif name == "impound" then
            reward(10, "Vehicule immobilise")
        elseif name == "cell" then
            reward(25, "Mis en cellule : " .. person.name)
        elseif name == "station" then
            reward(15, "Remis au commissariat : " .. person.name)
        else
            reward(5, "Confie a une unite : " .. person.name)
        end
        if call and not talk() and call.state == "suspect" and call.person == person
            and name ~= "arrest" then
            closeCall("Central : appel traite, bon travail", 20)
        end
    end

    -- RENFORT : un seul policier, quelques minutes, puis il est rendu au jeu.
    local COPS = {"0x201899B2A249F0FC", "0x1DBEF8DDE258D670"}
    local library, NPC = pcall(require, "npc_director")
    local caster = if library then NPC.Director.new({auto_cleanup_on_unload = false}) else nil
    local help = {state = "libre", wait = 0}
    local function dismissHelp(now)
        local ped = LPD_frame.backup
        LPD_frame.backup = nil
        if ped and exists(ped) then
            if now then
                pcall(function() caster:delete(ped) end)
            else
                native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, false)
                native("TASK::TASK_WANDER_STANDARD", "h,f32,i32->", ped, 10, 10)
                api.free(ped)
            end
        end
        help.state, help.wait, help.goal = "libre", 60, nil
    end
    local function callHelp()
        local me, p = currentPed(), position()
        if not caster or not me or not p or help.state ~= "libre" or help.wait > 0 then return end
        local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3",
            me, math.random(-4, 4), -16, 0)
        if not ok or type(x) ~= "number" then return end
        help.state, help.time = "arrive", 0
        notify("Renfort demande, un collegue arrive a pied")
        local request = caster:spawn_async({
            model = pick(COPS), x = x, y = y, z = z, heading = 0, snap_ground = true, visible = true,
            mission_entity = true, block_non_temp_events = true, invincible = false, behavior = "none",
            search_radius = 2.5, timeout_ms = 6000, tag = "lpd_renfort"
        }, function(ped, reason)
            vise.log("[LPD 0400] Renfort : " .. (if ped then "arrive" else tostring(reason)))
            if not ped or not exists(ped) or ped == currentPed() or ped == originalPed then
                help.state, help.wait = "libre", 10
                notify("Aucun renfort disponible ici")
                return
            end
            LPD_frame.backup, help.time, help.order, help.goal = ped, 0, 99, nil
            if not duty then
                dismissHelp(true)
                return
            end
            help.state = "present"
            notify("Votre renfort est sur place")
        end)
        if request == 0 then
            help.state, help.wait = "libre", 10
            notify("Aucun renfort disponible ici")
        end
    end
    local function trackHelp(step, me, p)
        help.wait = math.max(0, help.wait - step)
        if help.state ~= "present" then return end
        help.time += step
        local ped = LPD_frame.backup
        local q = if ped and exists(ped) then coords(ped) else nil
        if not q or yes("PED::IS_PED_DEAD_OR_DYING", "h,b->b", ped, true) then
            dismissHelp(false)
            notify("Renfort indisponible")
            return
        end
        local c = api.current()
        local hunted = if c and c.phase == "fuite" and not c.stun then c else nil
        if dist(p, q) > 150 or (help.time >= 240 and not hunted) then
            dismissHelp(false)
            notify("Votre renfort reprend sa patrouille")
            return
        end
        help.order += step
        local goal = if hunted then hunted.ped else me
        if hunted then
            local h = coords(hunted.ped)
            if h and dist(q, h) <= 2.5 then
                api.catch()
                help.order = 99
                notify("Votre collegue a intercepte l'individu")
                return
            end
        end
        if goal ~= help.goal or (help.order >= 4 and (hunted or dist(p, q) > 5)) then
            help.goal, help.order = goal, 0
            native("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", ped, goal, -1, if hunted then 1 else 3, if hunted then 3 else 2)
        end
    end

    -- MENU PRINCIPAL : les anciennes pages restent utilisees telles quelles.
    local oldRows, oldActivate, raw = rows, activate, false
    local PARENTS = {partner0123 = HOME.equipe, patrol0125 = HOME.equipe, [HOME.journal] = HOME.carriere,
        reports = HOME.carriere, [api.keys] = HOME.reglages,
        [HOME.pvs] = HOME.carriere, [HOME.shift] = HOME.carriere}
    for name, parent in pairs(PARENTS) do LPD_pad.parent[name] = parent end
    local function legacy(label)
        raw = true
        local ok, err = pcall(function()
            changePage("main")
            for i, row in ipairs(oldRows()) do
                if row[1] == label then
                    -- Un ancien module decale le curseur d'une ligne : toute position donne la bonne ligne.
                    raw = setmetatable({}, {__index = function() return row end})
                    selected = i
                    oldActivate()
                    return
                end
            end
        end)
        raw = false
        if not ok then vise.log("[LPD 0400] Menu : " .. tostring(err)) end
    end
    local function go(name)
        return function()
            changePage(name)
            if not rows()[1][2] then LPD_pad.move(1) end
        end
    end
    local function old(label) return function() legacy(label) end end
    local function mainPage()
        local list = {}
        if call and call.state == "bilan" then
            table.insert(list, {"Confirmer la fin d'intervention", true, confirmCall})
        elseif call and call.state == "appel" then
            table.insert(list, {"REPONDRE : " .. call.title, true, function() if accept() then opened = false end end})
            table.insert(list, {"Refuser l'appel", true, function() closeCall("Appel transmis a une autre unite") end})
        end
        local s = road.stop
        table.insert(list, {if s then "Controle en cours : " .. s.info.plate else "Controler un vehicule", true,
            if s then function() road.menu() end else old("Controle routier")})
        table.insert(list, {"Controler une personne", true, old("Controles d'identite")})
        table.insert(list, {"Personnes menottees", true, old("Personnes menottees")})
        table.insert(list, {"Appels du central", true, go(HOME.appels)})
        table.insert(list, {if help.state == "present" then "Renvoyer le renfort"
            elseif help.state == "arrive" then "Renfort en route"
            elseif help.wait > 0 then "Demander un renfort (" .. math.ceil(help.wait) .. " s)"
            else "Demander un renfort a pied", help.state == "present" or (help.state == "libre" and help.wait <= 0),
            function()
                if help.state == "present" then dismissHelp(false) else callHelp() end
            end})
        table.insert(list, {"Unites, cellules et barrages", true, go("unites0500")})
        table.insert(list, {"Equipe, vehicule et tenue", true, go(HOME.equipe)})
        table.insert(list, {"Commissariats et GPS", true, old("Commissariats et GPS")})
        table.insert(list, {"Carriere et rapports", true, go(HOME.carriere)})
        table.insert(list, {"Reglages", true, go(HOME.reglages)})
        table.insert(list, {"Aide", true, go(HOME.aide)})
        table.insert(list, {"Fin de service", true, old("Fin de service")})
        return list
    end
    local BACK = {"Retour", true, function() changePage("main") end}
    local PAGES = {
        main = mainPage,
        [HOME.equipe] = function()
            return {
                {"Coequipier de patrouille", true, old("Coequipier de patrouille")},
                {"Options de patrouille", true, old("Options de patrouille")},
                {"Attribuer le vehicule de service", true, old("Attribution vehicule de service")},
                {"Vestiaire", true, old("Vestiaire")}, BACK
            }
        end,
        [HOME.appels] = function()
            local list = {}
            if call then
                table.insert(list, {call.title .. (if call.d and call.d < 9999 then " : " .. math.floor(call.d) .. " m" else ""), false})
                if call.text then table.insert(list, {call.text, false}) end
                for _, line in ipairs(call.rows or {}) do table.insert(list, {line, false}) end
                if call.state == "bilan" then
                    table.insert(list, {call.outcome or "Compte rendu en attente", false})
                    table.insert(list, {"Confirmer la fin d'intervention", true, confirmCall})
                else
                    if call.state == "appel" then
                        table.insert(list, {"Accepter", true, function() if accept() then opened = false end end})
                    end
                    table.insert(list, {"Repeter les details", true, function()
                        if call then
                            radio.say({call.say[1], call.say[2], call.say[4]})
                            opened = false
                        end
                    end})
                    table.insert(list, {if call.state == "appel" then "Refuser l'appel" else "Abandonner l'appel (bilan requis)", true,
                        function() closeCall("Appel transmis a une autre unite") end})
                end
            else
                table.insert(list, {if set.calls == 0 then "Central : appels automatiques coupes" else "Central : en attente d'un appel automatique", false})
                table.insert(list, {"Demander un appel maintenant", true, function()
                    if busyForCall() then notify("Intervention ou controle en cours")
                    elseif ring() then if accept() then opened = false end
                    else notify("Aucun appel dans ce secteur, deplacez-vous") end
                end})
            end
            table.insert(list, {"Appels traites : " .. career.calls, false})
            table.insert(list, BACK)
            return list
        end,
        [HOME.carriere] = function()
            local name, after = rank()
            return {
                {"Grade : " .. string.lower(name), false},
                {"Points : " .. career.points .. (if after then " / " .. after[1] .. " (" .. string.lower(after[2]) .. ")" else ""), false},
                {"Derniers rapports", true, go(HOME.journal)},
                {"Proces-verbaux recents", true, go(HOME.pvs)},
                {"Rapport du service", true, go(HOME.shift)},
                {"Statistiques de service", true, old("Rapports de service")}, BACK
            }
        end,
        [HOME.pvs] = function()
            local list={}
            for _,pv in ipairs(pvs) do
                table.insert(list,{string.sub(pv.name.." | "..tostring(pv.plate or "-"),1,48),false})
                table.insert(list,{tostring(pv.total or 0).." $ : "..string.sub(tostring(pv.reason or ""),1,40),false})
            end
            if #list==0 then list[1]={"Aucun proces-verbal",false} end
            table.insert(list,{"Retour",true,go(HOME.carriere)})
            return list
        end,
        [HOME.shift] = function()
            local r=shiftReport()
            if not r then return {{"Aucun service enregistre",false},{"Retour",true,go(HOME.carriere)}} end
            return {
                {if shift then "Service en cours" else "Dernier service",false},
                {"Duree : "..math.floor((r.duration or 0)/60).." min",false},
                {"Appels : "..(r.calls or 0).." | Points : "..(r.points or 0),false},
                {"Controles : "..(r.stops or 0).." | Routiers : "..(r.road or 0),false},
                {"Fouilles : "..(r.searches or 0).." | Amendes : "..(r.fines or 0),false},
                {"Arrestations : "..(r.arrests or 0).." | Fourriere : "..(r.impounds or 0),false},
                {"Retour",true,go(HOME.carriere)}
            }
        end,
        [HOME.journal] = function()
            local list = {}
            for _, line in ipairs(journal) do table.insert(list, {string.sub(line, 1, 48), false}) end
            if #list == 0 then list[1] = {"Aucun rapport pour le moment", false} end
            table.insert(list, {"Retour", true, go(HOME.carriere)})
            return list
        end,
        [HOME.reglages] = function()
            local list = {{"Ambiance : " .. presetName(), true, function()
                local now, index = presetName(), 0
                for i, preset in ipairs(PRESETS) do if preset[1] == now then index = i end end
                for name, value in pairs(PRESETS[index % #PRESETS + 1][2]) do set[name] = value end
                delay()
                save()
            end}}
            for _, option in ipairs(OPTIONS) do
                local index = 1
                for i, choice in ipairs(option[3]) do if choice[1] == set[option[1]] then index = i end end
                table.insert(list, {option[2] .. " : " .. option[3][index][2], true, function()
                    set[option[1]] = option[3][index % #option[3] + 1][1]
                    if option[1] == "calls" then delay() end
                    save()
                end})
            end
            table.insert(list, {"Messages radio : " .. (if radioEnabled then "oui" else "non"), true, function()
                radioEnabled = not radioEnabled
            end})
            table.insert(list, {"Touches clavier et manette", true, old("Commandes clavier et manette")})
            table.insert(list, BACK)
            return list
        end,
        [HOME.aide] = function()
            local k = key()
            return {
                {"Maintenir " .. k .. " derriere une voiture : controle", false},
                {"Maintenir " .. k .. " a nouveau : arret ici", false},
                {"A pied, une voiture s'arrete a ta hauteur", false},
                {k .. " pres du vehicule arrete : menu", false},
                {"Maintenir " .. k .. " face a quelqu'un : controle", false},
                {"Taser en main, " .. k .. " : tir sur un fuyard", false},
                {"Face a une voiture vide, " .. k .. " : verifier", false},
                {"Fourriere : la depanneuse vient la chercher", false},
                {"Plaque et identites sont fictives", false},
                {"Le personnage revient a la fin du service", false}, BACK
            }
        end
    }
    LPD_frame.pages = PAGES
    rows = function()
        if type(raw) == "table" and page == "main" then return raw end
        local build = if raw then nil else PAGES[page]
        if build then return build() end
        return oldRows()
    end
    activate = function()
        if raw or not PAGES[page] then
            oldActivate()
            return
        end
        local row = rows()[selected]
        if not row or not row[2] or not row[3] then return end
        row[3]()
        LPD_pad.refresh = true
        local list = rows()
        if selected > #list then selected = #list end
        if opened and list[selected] and not list[selected][2] then LPD_pad.move(1) end
    end

    -- AIDE A L'ECRAN : une ligne, seulement quand quelque chose se passe.
    local function hint(p)
        if not set.hints then return nil end
        local s, c = road.stop, api.current()
        if LPD_frame.alert and not s and not c then return LPD_frame.alert end
        if c and c.phase == "fuite" then
            local q = coords(c.ped)
            return "FUYARD a " .. (if q then math.floor(dist(p, q)) else 0) .. " m - rattrapez-le ou utilisez le taser"
        elseif s and s.phase == "attente" then
            return s.info.plate .. " vous precede - maintenez " .. key() .. " : arret ici"
        elseif s and s.phase == "fuite" then
            return "REFUS D'OBTEMPERER - " .. math.floor(s.d) .. " m"
        elseif s and s.phase == "arret" and not s.out and s.d > 5 then
            return "Vehicule arrete a " .. math.floor(s.d) .. " m - approchez a pied puis " .. key()
        elseif call and call.state == "bilan" then
            return "COMPTE RENDU - F5, Appels : confirmer la fin"
        elseif call and call.state == "appel" then
            return nil
        elseif call and call.d and call.d < 9999 then
            return call.title .. " - " .. math.floor(call.d) .. " m"
        end
        return if LPD_frame.unitHint then LPD_frame.unitHint(p) else nil
    end

    local oldStart130 = startDuty
    startDuty = function()
        local before = duty
        oldStart130()
        startShift()
        if duty and not before then
            radio.say({{"Prise de service enregistr\u{E9}e. Bonne patrouille, officier.", "service"}}, 6)
        end
    end
    -- NOTIFICATION D'APPEL : au-dessus de la mini-carte, seulement quand un appel sonne.
    ui.on_hud(function()
        if not duty or opened or not call or not call.card then return end
        local ringing = call.state == "appel"
        if not ringing and (call.accepted or 0) <= 0 then return end
        local width, height = 1920, 1080
        if type(ui.viewport_size) == "function" then
            local a, b = ui.viewport_size()
            if a > 0 and b > 0 then width, height = a, b end
        end
        local k = height / 1080
        local function write(x, y, value, size, r, g, b, weight)
            if type(ui.draw_text_px) ~= "function" or not ui.draw_text_px(x, y, value, size * k, r, g, b, 1, weight or 0) then
                ui.draw_text(x, y, value, r, g, b, 1)
            end
        end
        local tall = (124 + #call.card * 22) * k
        local x, y, w = 25 * k, 868 * k - tall, 440 * k
        local color = ({{0.93, 0.22, 0.27}, {1, 0.62, 0.22}, {0.30, 0.62, 1}})[call.urgent]
        ui.draw_rect(x, y, w, tall, 0.03, 0.04, 0.08, 0.88, 6 * k)
        ui.draw_rect(x, y, 5 * k, tall, color[1], color[2], color[3], 1)
        ui.draw_rect(x + 16 * k, y + 12 * k, 44 * k, 44 * k, 0.10, 0.20, 0.42, 1, 6 * k)
        write(x + 22 * k, y + 23 * k, "LPD", 17, 1, 0.87, 0.57, 2)
        write(x + 72 * k, y + 10 * k, call.nature, 20, 1, 1, 1, 2)
        write(x + 72 * k, y + 36 * k, "CENTRAL - " .. call.level, 14, color[1], color[2], color[3], 1)
        for i, line in ipairs(call.card) do write(x + 16 * k, y + (44 + i * 22) * k, line, 16, 0.92, 0.93, 0.96) end
        local at = y + (68 + #call.card * 22) * k
        write(x + 16 * k, at, call.place, 14, 0.70, 0.76, 0.88)
        if ringing then
            write(x + 16 * k, at + 25 * k, if LPD_pad.kind == "manette" then "Maintenir " .. LPD_pad.actionName() .. " : accepter"
                else "Y : accepter     N : refuser", 16, 0.47, 0.90, 0.77, 1)
            ui.draw_rect(x, y + tall - 3 * k, w * math.clamp(1 - call.time / 60, 0, 1), 3 * k, color[1], color[2], color[3], 1)
        else
            write(x + 16 * k, at + 25 * k, "Appel accept\u{E9}, itin\u{E9}raire sur la carte", 16, 0.47, 0.90, 0.77, 1)
        end
    end)
    -- Reponse directe : Y ou N au clavier, bouton d'action maintenu a la manette.
    LPD_frame.answer = function()
        if not call or call.state ~= "appel" or opened or LPD_pad.kind ~= "manette" or road.stop or api.current() then return false end
        return accept() == true
    end
    local oldEnd = endDuty
    endDuty = function()
        closeCall(nil, nil, true)
        radio.say({})
        if LPD_frame.backup then dismissHelp(false) end
        LPD_frame.hint = nil
        oldEnd()
        if not duty then finishShift() end
    end

    restore()
    delay()
    LPD_frame.grade = rank()
    local elapsed = 0
    LPD_register_tick(function(dt)
        if help.state == "arrive" and caster then caster:tick(dt) end
        if not duty then
            finishShift()
            LPD_frame.towActive = false
            LPD_frame.hint = nil
            return
        end
        startShift()
        if call and not opened and call.state == "appel" and not LPD_frame.bind then
            if vise.input.just_pressed("Y") then accept()
            elseif vise.input.just_pressed("N") then closeCall("Appel transmis a une autre unite") end
        end
        if call and call.accepted then call.accepted -= dt end
        elapsed += dt
        if elapsed < 0.25 then return end
        local step = elapsed
        elapsed = 0
        if not vise.native.available() then return end
        local me, p = currentPed(), position()
        if not me or not p then return end
        trackCall(step, me, p)
        trackHelp(step, me, p)
        LPD_frame.hint = hint(p)
    end)
    LPD_register_unload(function(reason)
        if reason ~= "shutdown" then
            dropBlip()
            if LPD_frame.backup then dismissHelp(true) end
        end
    end)
end
vise.log("[LPD 0400] Beta publique 1.0.0 prete")

-- LPD UNITES 0500 : renfort en voiture, transport, cellules et barrages.
-- Une seule unite motorisee a la fois ; rien ne tourne quand rien n'est demande.
do
    local api, set, PAGES = LPD_frame.api, LPD_frame.set, LPD_frame.pages
    local road = api.road
    local native, yes, exists, coords = api.native, api.yes, api.exists, api.coords
    local PAGE, CELL, BLOCK = "unites0500", "cellules0500", "barrage0500"
    local ZERO = string.rep("\0", 16)
    local function pick(list) return list[math.random(1, #list)] end
    local function valid(entity) return entity ~= nil and vise.native.handle_valid(entity) and exists(entity) end
    local function erase(name, entity)
        if not valid(entity) then return end
        native("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", entity, true, true)
        local handle = buffer.create(16)
        buffer.writestring(handle, 0, entity)
        native(name, "buf->", handle)
    end
    local function speedOf(car)
        local ok, value = native("ENTITY::GET_ENTITY_SPEED", "h->f32", car)
        return if ok and type(value) == "number" then value else 0
    end
    local function seated(ped) return yes("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false) end

    -- UNITE MOTORISEE
    local CARS = {{"0xBF0A70C52349C98F", 0x8BDE041C}, {"0xAB8A9425D879B1C4", 0x38332F67}, {"0x006FB8715D528CAE", 0x845C4327}}
    local COPS = {"0x201899B2A249F0FC", "0x1DBEF8DDE258D670"}
    local library, NPC = pcall(require, "npc_director")
    local caster = if library then NPC.Director.new({auto_cleanup_on_unload = false}) else nil
    local unit, pause = nil, 0
    local LABEL = {renfort = "Renfort", transport = "Transport"}
    local function dropModel(u)
        if u.asked then
            native("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", u.model)
            u.asked = false
        end
    end
    -- hard : suppression immediate ; sinon l'equipage est rendu au jeu.
    local function dropUnit(message, hard)
        local u = unit
        if not u then return end
        unit, pause, LPD_frame.unitNear, LPD_frame.crew = nil, 30, false, nil
        dropModel(u)
        for _, ped in ipairs(u.crew) do
            if valid(ped) then
                if hard then
                    pcall(function() caster:delete(ped) end)
                else
                    native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, false)
                    if not seated(ped) then native("TASK::TASK_WANDER_STANDARD", "h,f32,i32->", ped, 10, 10) end
                    api.free(ped)
                end
            end
        end
        for _, c in ipairs(u.guests) do
            if valid(c.ped) then
                if hard then pcall(function() caster:delete(c.ped) end) else api.free(c.ped) end
            end
        end
        if valid(u.car) then
            if hard then
                erase("VEHICLE::DELETE_VEHICLE", u.car)
            else
                native("VEHICLE::SET_VEHICLE_SIREN", "h,b->", u.car, false)
                if #u.crew > 0 and valid(u.crew[1]) and seated(u.crew[1]) then
                    native("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", u.crew[1], u.car, 14, 0x104083, false)
                end
                api.free(u.car)
            end
        end
        if message then notify(message) end
    end
    local function free(spot, radius)
        local ok, car = native("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u32,i32->h", spot.x, spot.y, spot.z, radius, 0, 70)
        return ok and not (car and vise.native.handle_valid(car))
    end
    -- Un noeud de route hors de vue, derriere le joueur en priorite.
    local function startSpot(me, p)
        local ok, bx, by = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", me, 0, -1, 0)
        if not ok or type(bx) ~= "number" then return nil end
        local back = math.atan2(by - p.y, bx - p.x)
        for try = 1, 10 do
            local angle, far = back + (math.random() - 0.5) * math.min(2 * math.pi, try * 0.7), math.random(70, 110)
            local out, turn = buffer.create(16), buffer.create(16)
            if yes("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING", "v3,buf,buf,i32->b",
                p.x + math.cos(angle) * far, p.y + math.sin(angle) * far, p.z, out, turn, 0) then
                local spot = {x = buffer.readf32(out, 0), y = buffer.readf32(out, 4), z = buffer.readf32(out, 8)}
                local d = dist(p, spot)
                if d >= 50 and d <= 170 and free(spot, 6) then return spot, buffer.readf32(turn, 0) end
            end
        end
        return nil
    end
    LPD_frame.startSpot = startSpot
    local function callUnit(kind)
        local me, p = currentPed(), position()
        if unit or pause > 0 or not caster or not me or not p then return end
        local spot, heading = startSpot(me, p)
        if not spot then
            notify("Aucune unite ne peut venir ici, rapprochez-vous d'une route")
            return
        end
        local offer = pick(CARS)
        unit = {kind = kind, model = offer[1], preset = offer[2], spot = spot, heading = heading, phase = "charge",
            time = 0, crew = {}, guests = {}, want = if kind == "renfort" then 2 else 1, order = 99, slow = 0}
        unit.asked = native("STREAMING::REQUEST_MODEL", "u64->", offer[1])
        notify(if kind == "renfort" then "Renfort demande, une voiture arrive" else "Transport demande, une voiture arrive")
    end
    local function to(u, name)
        vise.log("[LPD 0500] " .. LABEL[u.kind] .. " : " .. name)
        u.phase, u.time, u.order, u.slow, u.goal, u.note = name, 0, 99, 0, nil, nil
    end
    local function drive(u, goal, speed)
        native("TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,i32,i32,f32,f32->",
            u.crew[1], u.car, goal.x, goal.y, goal.z, speed, 0, 0, if u.kind == "renfort" or u.slow >= 3 then 0x100303 else 0x100103, 8, 15)
    end
    local function recruit(u)
        u.busy = true
        local request = caster:spawn_async({
            model = pick(COPS), x = u.spot.x + 3, y = u.spot.y + 3 * #u.crew, z = u.spot.z, heading = 0,
            snap_ground = true, visible = true, mission_entity = true, block_non_temp_events = true,
            invincible = false, behavior = "none", search_radius = 2.5, timeout_ms = 6000, tag = "lpd_unite"
        }, function(ped, reason)
            u.busy = false
            if not ped or not exists(ped) or ped == currentPed() or ped == originalPed then
                u.failed = tostring(reason)
                return
            end
            if unit ~= u then
                pcall(function() caster:delete(ped) end)
                return
            end
            table.insert(u.crew, ped)
            LPD_frame.crew = LPD_frame.crew or {}
            LPD_frame.crew[ped] = true
            native("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, u.car, #u.crew - 2)
        end)
        if request == 0 then u.busy, u.failed = false, "refuse" end
    end
    local function leave(u)
        for _, ped in ipairs(u.crew) do
            native("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", ped, u.car, 0, ZERO, "0x0000000000000000", 0)
        end
    end
    local function depart(u, message)
        to(u, "depart")
        for i, ped in ipairs(u.crew) do
            if valid(ped) and not seated(ped) then
                native("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", ped, u.car, 12000, i - 2, 1, 0)
            end
        end
        if message then notify(message) end
    end
    -- Personnes arretees, a pied et proches de la voiture de transport.
    local function board(u)
        for _, c in ipairs(api.everyone()) do
            if #u.guests < 3 and c.arrested and c.cuffed and not c.seated and not c.binding and not c.boarding then
                local q, car = coords(c.ped), coords(u.car)
                if q and car and dist(q, car) <= 30 then
                    api.give(c)
                    c.seat = ({1, 2, 0})[#u.guests + 1]
                    table.insert(u.guests, c)
                    LPD_frame.crew[c.ped] = true
                    native("TASK::CLEAR_PED_TASKS", "h,b,b->", c.ped, false, false)
                    native("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", c.ped, u.car, 12000, c.seat, 1, 0)
                end
            end
        end
        if #u.guests > 0 then to(u, "embarquement") end
    end
    local function trackUnit(step, me, p)
        pause = math.max(0, pause - step)
        local u = unit
        LPD_frame.unitNear = false
        if not u then return end
        u.time += step
        if u.failed then
            dropUnit("Aucune unite disponible pour le moment", true)
            return
        end
        if u.phase == "charge" then
            if yes("STREAMING::HAS_MODEL_LOADED", "u64->b", u.model) then
                local ok, result = native("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", u.model, u.spot.x, u.spot.y, u.spot.z + 0.4, u.heading)
                if ok and result == 1 then to(u, "creation") elseif not ok or result ~= 0 then u.failed = "creation" end
            elseif u.time > 12 then
                u.failed = "modele"
            end
            return
        elseif u.phase == "creation" then
            local ok, car = native("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u32,i32->h", u.spot.x, u.spot.y, u.spot.z, 4, 0, 70)
            if ok and valid(car) then
                local modelOk, model = native("ENTITY::GET_ENTITY_MODEL", "h->u64", car)
                if modelOk and type(model) == "string" and string.lower(model) == string.lower(u.model) then
                    u.car = car
                    native("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", car, true, true)
                    to(u, "livree")
                    return
                end
            end
            if u.time > 8 then u.failed = "voiture" end
            return
        end
        if not valid(u.car) then
            dropUnit("Unite perdue")
            return
        end
        if u.phase == "livree" then
            if u.time >= 0.5 and not u.dressed then
                u.dressed = true
                native("VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", u.car, u.preset)
                native("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", u.car, false, 0, false)
                native("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", u.car, 1)
                dropModel(u)
            elseif u.time >= 1.2 then
                to(u, "equipage")
            end
            return
        elseif u.phase == "equipage" then
            if u.busy then return end
            if #u.crew < u.want then
                recruit(u)
            elseif u.time >= 1 then
                native("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", u.car, true, true, false)
                if u.kind == "renfort" then native("VEHICLE::SET_VEHICLE_SIREN", "h,b->", u.car, true) end
                to(u, "route")
            end
            return
        end
        local driver = u.crew[1]
        if not valid(driver) or yes("PED::IS_PED_DEAD_OR_DYING", "h,b->b", driver, true) then
            dropUnit(LABEL[u.kind] .. " indisponible")
            return
        end
        local at = coords(u.car)
        if not at then return end
        u.d, u.order = dist(p, at), u.order + step
        local s, c = road.stop, api.current()
        local chased = if s and s.phase == "fuite" then coords(s.car) else nil
        if u.phase == "route" then
            local goal = chased or p
            if chased and dist(at, chased) <= 30 then LPD_frame.unitNear = true end
            -- Nouvel itineraire seulement si l'arrivee a bouge ou si la voiture est coincee.
            local v = speedOf(u.car)
            u.slow = if v < (if u.d > 40 then 3 else 0.8) then u.slow + step else 0
            if u.order >= (if chased then 2 else 25) or not u.goal or (u.order >= 3 and dist(u.goal, goal) > 20)
                or (u.order >= 6 and u.slow >= 3) then
                u.order, u.goal = 0, goal
                drive(u, goal, if u.kind == "renfort" then 24 else 20)
            end
            if u.time >= (u.note or 10) then
                u.note = u.time + 10
                vise.log(string.format("[LPD 0500] %s en route : %.0f m, %.0f km/h", LABEL[u.kind], u.d, v * 3.6))
            end
            if not chased and (u.d <= 16 or (u.d <= 35 and u.slow >= 4)) then
                native("TASK::TASK_VEHICLE_TEMP_ACTION", "h,h,i32,i32->", driver, u.car, 27, 4000)
                native("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", u.car, true)
                if u.kind == "renfort" then
                    to(u, "descente")
                    notify("Votre renfort est arrive")
                else
                    to(u, "attente")
                    notify("Transport arrive. Amenez les personnes arretees pres de la voiture.")
                end
            elseif u.time >= 120 and not chased then
                dropUnit("Unite bloquee dans la circulation, elle fait demi-tour")
            end
        elseif u.phase == "descente" then
            if u.time >= 1.5 then
                leave(u)
                to(u, "present")
            end
        elseif u.phase == "present" then
            if chased then
                depart(u)
                u.back = true
                return
            end
            local hunted = if c and c.phase == "fuite" and not c.stun then c else nil
            if u.d > 160 or (u.time >= 240 and not hunted) then
                depart(u, "Votre renfort reprend sa patrouille")
                return
            end
            for i, ped in ipairs(u.crew) do
                local q = if valid(ped) then coords(ped) else nil
                if q and hunted then
                    local h = coords(hunted.ped)
                    if h and dist(q, h) <= 2.5 then
                        api.catch()
                        notify("Votre renfort a intercepte l'individu")
                        return
                    end
                end
                if q and u.order >= 4 then
                    if hunted then
                        native("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", ped, hunted.ped, -1, 1, 3)
                    elseif dist(q, p) > 6 + i then
                        native("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", ped, me, -1, 3 + i, 2)
                    end
                end
            end
            if hunted and not u.hunting then u.order = 99 elseif u.order >= 4 then u.order = 0 end
            u.hunting = hunted ~= nil
        elseif u.phase == "attente" then
            if u.order >= 2 then
                u.order = 0
                board(u)
            end
            if u.phase == "attente" and (u.time >= 180 or u.d > 160) then depart(u, "Le transport repart a vide") end
        elseif u.phase == "embarquement" then
            local all = true
            for _, guest in ipairs(u.guests) do
                if valid(guest.ped) and not seated(guest.ped) then
                    all = false
                    if u.time >= 11 and not guest.forced then
                        guest.forced = true
                        native("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", guest.ped, u.car, guest.seat)
                    end
                end
            end
            if all or u.time >= 14 then
                for _, guest in ipairs(u.guests) do
                    if LPD_frame.event then LPD_frame.event("station", guest) end
                end
                depart(u, #u.guests .. " personne(s) en route vers le commissariat")
            end
        elseif u.phase == "depart" then
            local ready = true
            for i, ped in ipairs(u.crew) do
                if valid(ped) and not seated(ped) then
                    ready = false
                    if u.time >= 12 then native("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, u.car, i - 2) end
                end
            end
            if ready or u.time >= 14 then
                if u.back and chased then
                    u.back = false
                    native("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", u.car, false)
                    to(u, "route")
                    return
                end
                if not u.gone then
                    u.gone, u.away = true, 0
                    native("VEHICLE::SET_VEHICLE_SIREN", "h,b->", u.car, false)
                    native("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", driver, u.car, 14, 0x104083, false)
                end
                u.away += step
                if u.d > 140 then dropUnit(nil, true) elseif u.away >= 60 then dropUnit(nil) end
            end
        end
    end

    -- 147: Hamlet = cellules confirmees; autres postes = remise exterieure.
    -- Les XY des fourrieres documentees sont des reperes, jamais des points de depot valides.
    local cells, jail, inmate = {}, {}, nil
    local dropMarks = {}
    local parkingXY = {
        ["1"] = {x=-2770.1,y=-6213.5}, ["6"] = {x=-1249.5,y=-1373.5},
        ["8"] = {x=-757.1,y=715.3}, ["10"] = {x=-6250.9,y=3177.0},
        ["12"] = {x=151.6,y=4079.3}, ["13"] = {x=-2551.5,y=7935.1}
    }
    local function mode(station) return if station and station.id == 5 then "cellule" else "parking" end
    do
        local ok, saved = pcall(vise.storage.get, "handoff_147")
        if ok and type(saved) == "table" then
            for id, spot in pairs(saved) do
                if type(spot) == "table" and type(spot.x) == "number" and type(spot.y) == "number" and type(spot.z) == "number"
                    and (spot.mode == "parking" or spot.mode == "cellule") then cells[tostring(id)] = spot end
            end
        end
        -- Ancien stockage laisse intact. Hamlet seul peut recuperer sa cellule existante.
        local oldOk, old = pcall(vise.storage.get, "cellules_0500")
        local legacy = if oldOk and type(old) == "table" then old["5"] else nil
        if not cells["5"] and type(legacy) == "table" and type(legacy.x) == "number"
            and type(legacy.y) == "number" and type(legacy.z) == "number" then
            cells["5"] = {x=legacy.x,y=legacy.y,z=legacy.z,mode="cellule"}
        end
    end
    local function cell()
        if not nearest or nearestDistance > 150 then return nil end
        local spot = cells[tostring(nearest.id)]
        return if spot and spot.mode == mode(nearest) then spot else nil
    end
    local function clearDropMarks()
        for id, blip in pairs(dropMarks) do
            pcall(GameUI.remove_blip, blip)
            dropMarks[id] = nil
        end
    end
    local function showDrop(station)
        if not duty or not station then return end
        local id = tostring(station.id)
        if dropMarks[id] then pcall(GameUI.remove_blip, dropMarks[id]); dropMarks[id] = nil end
        local spot = cells[id]
        local confirmed = spot ~= nil and spot.mode == mode(station)
        if not confirmed then
            local xy = parkingXY[id]
            spot = if xy then {x=xy.x,y=xy.y,z=station.coords.z} else station.coords
        end
        local ok, blip = pcall(GameUI.blip, {coords={x=spot.x,y=spot.y,z=spot.z},style=0x85C4987B,
            color=if confirmed then 0x41DD2EAF else 0x96085F9C,scale=if confirmed then 0.8 else 0.6})
        if ok and type(blip) == "number" and blip ~= 0 then dropMarks[id] = blip end
    end
    local function putCell()
        local p = position()
        if not duty or not p or not nearest or nearestDistance > 150 then return end
        if yes("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", currentPed(), false, false, false) then
            notify("Descendez du vehicule pour placer le point")
            return
        end
        cells[tostring(nearest.id)] = {x=p.x,y=p.y,z=p.z,mode=mode(nearest)}
        local ok, saved = pcall(vise.storage.set, "handoff_147", cells)
        showDrop(nearest)
        notify((if mode(nearest) == "cellule" then "Cellule" else "Point de remise parking").." : "..nearest.name..
            (if ok and saved ~= false then "" else " (session seulement)"))
        vise.log("[LPD 147 STATION] Point "..mode(nearest).." : "..nearest.name)
    end
    local function routeDrop()
        if not duty or not nearest then return end
        local spot = cell()
        if not spot then
            local xy = parkingXY[tostring(nearest.id)]
            spot = if xy then {x=xy.x,y=xy.y,z=nearest.coords.z} else nearest.coords
            notify("Repere approximatif : placez le point exact sur place")
        end
        pcall(GameUI.map.destination.set_coords, {x=spot.x,y=spot.y,z=spot.z})
    end
    local function eligible(c)
        if not c or not duty or not valid(c.ped) or not c.arrested or not c.cuffed or c.seated or c.binding or c.boarding then return false end
        local spot, p, q = cell(), position(), coords(c.ped)
        return spot ~= nil and p ~= nil and q ~= nil and dist(p,spot) <= 6 and dist(q,spot) <= 4
    end
    local function prisoner()
        if not cell() then return nil end
        for _, c in ipairs(api.everyone()) do
            if eligible(c) then return c end
        end
        return nil
    end
    local function freeDetainee(c)
        if valid(c.ped) then
            native("TASK::UNCUFF_PED", "h->", c.ped)
            native("PED::SET_ENABLE_HANDCUFFS", "h,b,b->", c.ped, false, false)
            native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", c.ped, false)
            native("TASK::CLEAR_PED_TASKS", "h,b,b->", c.ped, false, false)
            api.free(c.ped)
        end
    end
    local function lock(c)
        c = c or prisoner()
        if not eligible(c) or not table.find(api.everyone(), c) then
            notify("Amenez le suspect menotte a pied au point de remise confirme")
            return false
        end
        local inside = mode(nearest) == "cellule"
        api.stand(c)
        api.give(c)
        native("TASK::UNCUFF_PED", "h->", c.ped)
        native("PED::SET_ENABLE_HANDCUFFS", "h,b,b->", c.ped, false, false)
        native("TASK::TASK_STAND_STILL", "h,i32->", c.ped, -1)
        table.insert(jail, c)
        if #jail > 3 then freeDetainee(table.remove(jail, 1)) end
        inmate, LPD_frame.handoffReady = nil, nil
        notify(c.person.name .. (if inside then " est en cellule" else " : remise a la garde sur le parking (simulee)"))
        if LPD_frame.event then LPD_frame.event(if inside then "cell" else "station", c) end
        return true
    end
    LPD_frame.handoff = lock
    local function emptyJail()
        for _, c in ipairs(jail) do freeDetainee(c) end
        jail = {}
    end

    -- BARRAGES
    local BARRIER, CONE = "0xA5D1099A028D7F95", "0x6F3F4E2D25651FF1"
    -- Chaque creation d'objet coute un a-coup avec VISE 0.9.0 : peu d'objets, caches puis reutilises.
    local block, stock = nil, {[BARRIER] = {}, [CONE] = {}}
    local function showProp(prop, on)
        native("ENTITY::SET_ENTITY_VISIBLE", "h,b->", prop, on)
        native("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", prop, on, on, false)
    end
    local function emptyStock()
        for _, list in pairs(stock) do
            for _, prop in ipairs(list) do erase("OBJECT::DELETE_OBJECT", prop) end
            table.clear(list)
        end
    end
    local function clearBlock(message)
        if not block then return end
        for _, item in ipairs(block.props) do
            if valid(item.prop) then
                showProp(item.prop, false)
                table.insert(stock[item.model], item.prop)
            end
        end
        block = nil
        if message then notify(message) end
    end
    local function placeBlock(filter)
        local me, p = currentPed(), position()
        if block or not me or not p then return end
        local ok, x, y = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", me, 0, 8, 0)
        if not ok or type(x) ~= "number" then return end
        local fx, fy = (x - p.x) / 8, (y - p.y) / 8
        -- Largeur de la chaussee, de part et d'autre du point vise.
        local function edge(side)
            local last = nil
            for k = 0, 14 do
                if not road.on(x + fy * k * side, y - fx * k * side, p.z) then break end
                last = k
            end
            return last
        end
        local right, left = edge(1), edge(-1)
        if not right or not left then
            notify("Placez-vous sur la route, face au trafic a arreter")
            return
        end
        local list = {}
        if filter then
            for _, k in ipairs({-left, right}) do
                table.insert(list, {k = k, ahead = 0, model = CONE})
            end
        else
            local count = math.clamp(math.ceil((left + right) / 4), 2, 3)
            for i = 0, count - 1 do
                table.insert(list, {k = -left + (left + right) * i / (count - 1), ahead = 0, model = BARRIER})
            end
        end
        block = {x = x, y = y, z = p.z, fx = fx, fy = fy, filter = filter, plan = list, props = {}, wait = 0, scan = 0,
            seen = {}, heading = math.atan2(-fx, fy) % (2 * math.pi)}
        notify(if filter then "Point de controle en place : les voitures s'arretent une par une" else "Barrage en place : la route est fermee")
    end
    local function trackBlock(step, me, p)
        local b = block
        if not b then return end
        b.d = dist(p, b)
        if b.d > 220 then
            clearBlock("Barrage retire, vous etes trop loin")
            return
        end
        -- Un objet a la fois, pour ne pas creer d'a-coup.
        local item = b.plan[1]
        if item then
            local x, y = b.x + b.fy * item.k + b.fx * item.ahead, b.y - b.fx * item.k + b.fy * item.ahead
            local old = table.remove(stock[item.model])
            local prop = nil
            if old and valid(old) then
                native("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", old, false)
                native("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", old, x, y, b.z, false, false, false, 0)
                showProp(old, true)
                prop = old
            else
                if not item.asked then
                    item.asked, item.time = true, 0
                    local start = vise.time.clock()
                    local ok, result = native("VISE::_CREATE_OBJECT", "u64,v3,b->i32", item.model, x, y, b.z, false)
                    b.cost = math.max(b.cost or 0, (vise.time.clock() - start) * 1000)
                    if not ok or result ~= 1 then item.time = 9 end
                end
                item.time += step
                local ok, made = native("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b->h", x, y, b.z, 1.5, item.model, false, false)
                if ok and valid(made) then prop = made end
            end
            if prop then
                native("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", prop, true, true)
                native("ENTITY::SET_ENTITY_HEADING", "h,f32->", prop, b.heading)
                native("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", prop, true, false)
                native("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", prop, true)
                table.insert(b.props, {prop = prop, model = item.model})
                table.remove(b.plan, 1)
            elseif item.time >= 4 then
                table.remove(b.plan, 1)
            end
            if #b.plan == 0 then vise.log("[LPD 0500] Barrage : " .. #b.props .. " objets poses, creation la plus longue " .. math.floor(b.cost or 0) .. " ms") end
        end
        local s = road.stop
        if s and s.phase == "fuite" then
            local q = coords(s.car)
            if q and dist(q, b) <= 22 then
                notify("Le barrage a stoppe le vehicule")
                road.halt(s)
            end
        end
        b.scan += step
        if b.scan < 0.5 or b.d > 90 then return end
        b.scan = 0
        for _, car in ipairs(api.cars(me)) do
            local q = coords(car)
            local d = if q then dist(q, b) else math.huge
            if d <= 24 and car ~= (s and s.car) and car ~= (unit and unit.car)
                and not yes("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", car) then
                local ahead = (q.x - b.x) * b.fx + (q.y - b.y) * b.fy
                local known = b.seen[car]
                if (not b.filter or not known) and ahead > 2
                    and not yes("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE", "h->b", car) then
                    local ok, driver = native("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", car, -1)
                    if ok and valid(driver) and driver ~= me then
                        b.seen[car] = true
                        native("TASK::TASK_VEHICLE_TEMP_ACTION", "h,h,i32,i32->", driver, car, 27, if b.filter then 9000 else 2500)
                    end
                end
            end
        end
    end

    -- MENU
    LPD_pad.parent[PAGE] = "main"
    LPD_pad.parent[CELL], LPD_pad.parent[BLOCK] = PAGE, PAGE
    local function go(name)
        return function()
            changePage(name)
            if not rows()[1][2] then LPD_pad.move(1) end
        end
    end
    PAGES[PAGE] = function()
        local list = {}
        if unit then
            table.insert(list, {LABEL[unit.kind] .. " : " .. unit.phase .. (if unit.d then ", " .. math.floor(unit.d) .. " m" else ""), false})
            table.insert(list, {"Renvoyer cette unite", unit.phase ~= "embarquement", function()
                if unit and (unit.phase == "present" or unit.phase == "attente") then
                    depart(unit, "L'unite repart")
                else
                    dropUnit("Demande annulee", unit ~= nil and (unit.d or 0) > 60)
                end
            end})
        else
            local ready = pause <= 0
            local late = if ready then "" else " (" .. math.ceil(pause) .. " s)"
            table.insert(list, {"Renfort en voiture" .. late, ready, function() callUnit("renfort") end})
            table.insert(list, {"Transport de detenus" .. late, ready, function() callUnit("transport") end})
        end
        table.insert(list, {"Cellules du commissariat", true, go(CELL)})
        table.insert(list, {"Barrages et points de controle", true, go(BLOCK)})
        table.insert(list, {"Retour", true, function() changePage("main") end})
        return list
    end
    PAGES[CELL] = function()
        local close = nearest ~= nil and nearestDistance <= 150
        local spot, c = cell(), inmate
        local inside = mode(nearest) == "cellule"
        return {
            {if close then nearest.name else "Rejoignez un commissariat", false},
            {if inside then "Mode : cellule interieure" else "Mode : remise parking", false},
            {if c then (if inside then "Mettre en cellule : " else "Remettre au parking : ") .. c.person.name
                elseif spot then "Amenez le detenu au point" else "Point exact a calibrer", c ~= nil, function() lock() end},
            {if inside then "Placer la cellule ici" else "Placer le point parking ici", close, putCell},
            {"GPS vers le point / repere", close, routeDrop},
            {"Detenus remis (session) : " .. #jail, false},
            {"Retour", true, go(PAGE)}
        }
    end
    PAGES[BLOCK] = function()
        return {
            {"Fermer la route devant moi", block == nil, function() placeBlock(false) opened = false end},
            {"Point de controle (filtrage)", block == nil, function() placeBlock(true) opened = false end},
            {"Retirer le barrage", block ~= nil, function() clearBlock("Route rouverte") end},
            {"Retour", true, go(PAGE)}
        }
    end
    LPD_frame.unitHint = function(p)
        if inmate and duty then return "REMISE - menu, Unites, Cellules : confirmer le depot" end
        if unit and unit.d and unit.phase == "route" then return LABEL[unit.kind] .. " en route - " .. math.floor(unit.d) .. " m" end
        return nil
    end

    local beforeStart147 = startDuty
    startDuty = function()
        local was = duty
        beforeStart147()
        if duty and not was then
            for _, station in ipairs(builtinStations) do showDrop(station) end
        end
    end
    local oldEnd = endDuty
    endDuty = function()
        clearDropMarks()
        inmate, LPD_frame.handoffReady = nil, nil
        dropUnit(nil, unit ~= nil and (unit.d or 999) > 60)
        clearBlock(nil)
        emptyStock()
        emptyJail()
        oldEnd()
    end
    local elapsed = 0
    LPD_register_tick(function(dt)
        if unit and unit.busy and caster then caster:tick(dt) end
        local kept = LPD_frame.contact or next(LPD_frame.custody)
        if not kept then inmate, LPD_frame.handoffReady = nil, nil end
        if not duty or (not kept and not unit and not block and pause <= 0 and #jail == 0) then return end
        elapsed += dt
        if elapsed < 0.25 then return end
        local step = elapsed
        elapsed = 0
        if not vise.native.available() then return end
        local me, p = currentPed(), position()
        if not me or not p then return end
        inmate = if kept and cell() then prisoner() else nil
        LPD_frame.handoffReady = inmate
        trackUnit(step, me, p)
        trackBlock(step, me, p)
        if #jail > 0 and (not nearest or nearestDistance > 150) then emptyJail() end
    end)
    LPD_register_unload(function(reason)
        if reason ~= "shutdown" then
            clearDropMarks()
            dropUnit(nil, true)
            clearBlock(nil)
            emptyStock()
            emptyJail()
        end
    end)
end
vise.log("[LPD 0500] Unites, cellules, barrages et menottage prets")

-- LPD VOIRIE 0600 : fichier des vehicules, lecteur de plaques, stationnement, depanneuse, entrainement.
-- Rien n'est cree avant une demande ; le lecteur lit deux voitures par image au plus.
do
    local api, set, PAGES = LPD_frame.api, LPD_frame.set, LPD_frame.pages
    local road = api.road
    local native, yes, exists, coords = api.native, api.yes, api.exists, api.coords
    local PAGE, DRILL = "vehicule0600", "entrainement0600"
    local ZERO = string.rep("\0", 16)
    local function pick(list) return list[math.random(1, #list)] end
    local function valid(entity) return entity ~= nil and vise.native.handle_valid(entity) and exists(entity) end
    local function offset(entity, x, y, z)
        local ok, a, b, c = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", entity, x, y, z)
        return if ok and type(a) == "number" then {x = a, y = b, z = c} else nil
    end
    local function speedOf(car)
        local ok, value = native("ENTITY::GET_ENTITY_SPEED", "h->f32", car)
        return if ok and type(value) == "number" then value else 0
    end
    local function empty(car) return yes("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", car, -1) end
    local function mission(car) native("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", car, true, true) end

    -- FICHIER DES VEHICULES
    local KIND = {[0] = "compacte", [1] = "berline", [2] = "SUV", [3] = "coupe", [4] = "grosse cylindree", [5] = "classique",
        [6] = "sportive", [7] = "supersportive", [8] = "moto", [9] = "tout-terrain", [11] = "utilitaire", [12] = "fourgon",
        [17] = "vehicule de service", [20] = "poids lourd", [22] = "buggy", [29] = "pick-up"}
    local NOTOW = {[10] = true, [13] = true, [14] = true, [15] = true, [16] = true, [18] = true, [19] = true, [21] = true, [28] = true}
    local function classOf(car)
        local ok, class = native("VEHICLE::GET_VEHICLE_CLASS", "h->i32", car)
        return if ok and type(class) == "number" then class else -1
    end
    LPD_frame.scanned = {}
    -- Complete la fiche d'un vehicule, une seule fois.
    function road.file(car, info)
        info.kind = KIND[classOf(car)] or "vehicule"
        info.hidden = info.stolen and (LPD_frame.scanned[car] == true or math.random(1, 100) <= 30)
        info.fake = info.stolen and math.random(1, 100) <= 30
        info.lent = not info.stolen and info.person ~= nil and math.random(1, 100) <= 10
        if info.lent then info.owner = road.name(info.person.name) end
        info.vin = string.format("1VL%06d", math.random(0, 999999))
        local other = info.kind
        while other == info.kind do other = pick({"berline", "SUV", "pick-up", "coupe", "fourgon"}) end
        info.other = other
    end
    local function theft(d, text)
        d.info.found = true
        if d.person then d.person.offence = "vol de vehicule" end
        notify("Central : " .. text)
        local s = road.stop
        if d == s and s.phase == "arret" and not s.out and not s.person.caught
            and math.random(1, 100) <= 20 * set.refuse then
            road.bolt(s)
        end
    end
    -- Reponses du central, appelees 4 fois par seconde pendant un controle.
    function LPD_frame.check(d, step)
        local info = d.info
        if d.timer and d.timer > 0 then
            d.timer -= step
            if d.timer <= 0 then
                d.checked = true
                LPD_pad.refresh = true
                if info.fake then
                    d.lines.plate = "Plaque " .. info.plate .. " : " .. info.other .. ", " .. info.owner
                    d.lines.file = "Vu sur place : " .. info.kind .. ", PLAQUE FAUSSE"
                    if d.person then d.person.offence = d.person.offence or "fausses plaques" end
                    info.wrong = true
                    notify("Central : cette plaque appartient a un autre vehicule (" .. info.other .. ")")
                elseif info.stolen and not info.hidden then
                    d.lines.plate = "Plaque " .. info.plate .. " : VEHICULE VOLE"
                    theft(d, d.lines.plate)
                else
                    d.lines.plate = "Plaque " .. info.plate .. " : en regle, " .. info.owner
                    notify("Central : " .. d.lines.plate)
                end
            end
        end
        if d.ask then
            d.ask -= step
            if d.ask <= 0 then
                d.ask, d.asked = nil, true
                LPD_pad.refresh = true
                if info.stolen then
                    d.lines.owner = "Proprietaire : VOL CONFIRME"
                    theft(d, info.owner .. " confirme le vol de son vehicule")
                else
                    d.lines.owner = if info.lent then "Proprietaire : vehicule prete" else "Proprietaire : rien a signaler"
                    notify("Central : " .. d.lines.owner)
                end
            end
        end
    end
    local function close(d)
        local p, q = position(), coords(d.car)
        if p and q and dist(p, q) <= 5.5 and not yes("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", currentPed(), false, false, false) then
            return true
        end
        notify("Approchez a pied, pres du vehicule")
        return false
    end
    local acts = road.actions
    function acts.plate(d)
        d.timer = 2.5
        d.lines.plate = "Central : plaque " .. d.info.plate .. " en cours..."
        notify("Central, verification de la plaque " .. d.info.plate)
    end
    function acts.vin(d)
        if not close(d) then return end
        d.vin = true
        local info = d.info
        if info.stolen then
            d.lines.vin = "No de serie " .. info.vin .. " : VOLE"
            theft(d, "numero de serie signale vole, proprietaire " .. info.owner)
        else
            d.lines.vin = "No de serie " .. info.vin .. " : conforme"
            notify("Le numero de serie correspond a la carte grise")
        end
    end
    function acts.owner(d)
        d.ask = 4
        d.lines.owner = "Central : appel au proprietaire..."
        notify("Central, joignez " .. d.info.owner)
    end
    function acts.whose(s)
        s.whose = true
        notify("Conducteur : " .. (if s.info.lent then "C'est la voiture d'un ami, il me la prete."
            elseif s.info.stolen then pick({"C'est... celle de mon cousin.", "Je viens de l'acheter, sans les papiers.", "Elle etait ouverte, je la deplacais."})
            else "Elle est a moi."))
    end
    -- Lignes communes aux controles routiers et aux vehicules stationnes.
    function road.fileRows(d, list)
        table.insert(list, {"Verifier la plaque au central", not d.checked and (d.timer or 0) <= 0, "plate"})
        table.insert(list, {"Controler le numero de serie", not d.vin, "vin"})
        if d.checked and not d.info.found and (not d.person or d.info.owner ~= d.person.name) then
            if d.person and not d.out then table.insert(list, {"Demander a qui est le vehicule", not d.whose, "whose"}) end
            table.insert(list, {"Faire joindre le proprietaire", not d.asked and not d.ask, "owner"})
        end
    end

    -- DEPANNEUSE
    -- LPD 132 RANDOM TOW
    -- LPD 133 VRAIE DEPANNEUSE
    local MODELS = {"0x3F0D910B190DB6FC", "0xB1AABBE379E6C06B"}
    local TOW_SLOTS = {0x1C9DD6FE,0x428C78D4,0xE8EA14FC,0xFDB508CB,0x96853611,0x5A3D8325,0x32A87BF6}
    local TOW_ITEMS = {
        [MODELS[1]] = {0x1F527E9A,0,0,0x07446F7B,0x5EFDCEED,0x0DC0FDD6,0x0D8A2752},
        [MODELS[2]] = {0xE5AD64B7,0,0,0x07446F7B,0x5EFDCEED,0xF124D5AA,0xB72C8297}
    }
    -- Versions d'usine du jeu, essayees si la pose des pieces ne suffit pas.
    local TOW_VERSIONS = {
        [MODELS[1]] = {0xC9BD063C, 0x7CA87402, 0x689467FE, 0xA2B88B4D, 0x0BC580F5, 0x61F6022A, 0xACB622E5, 0x938581E5, 0x13391A09, 0x41E1775D, 0xA2D2ECC9, 0xFFBA5E01, 0x471963A4},
        [MODELS[2]] = {0x89B53CDE, 0x83776359, 0xC1608ABE, 0x09A8F6D6, 0x10BDD035, 0x04433740, 0xC89EB5B3, 0x1A54F656, 0x7DC8CD98, 0x7BF30308, 0xA4ED7851, 0xB6911B94, 0xB527B889, 0xDA123D40}
    }
    local function towPart(car, slot)
        local ok, item = pcall(vise.native.call, "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "h,u32->u32", car, slot)
        return if ok and type(item) == "number" and item ~= 0xFFFFFFFF then item else 0
    end
    -- Pose les pieces relevees dans le jeu. Seul l'equipement de remorquage (premiere piece) est obligatoire.
    local function towEquipment(car, model, apply)
        local items = TOW_ITEMS[model]
        if not items then return false end
        local exact = towPart(car, TOW_SLOTS[1]) == items[1]
        for i, slot in ipairs(TOW_SLOTS) do
            local item = towPart(car, slot)
            if apply and item ~= items[i] then
                if items[i] ~= 0 then
                    native("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE", "h,u32,b->", car, items[i], false)
                else
                    native("VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", car, item)
                end
            end
        end
        return exact
    end
    local MECHANIC = "0x4A2710A23AF0756A" -- towtruckdriver
    local library, NPC = pcall(require, "npc_director")
    local caster = if library then NPC.Director.new({auto_cleanup_on_unload = false}) else nil
    local tow, later, used, usedCount = nil, {}, {}, 0
    local function erase(entity)
        if not valid(entity) then return end
        mission(entity)
        local handle = buffer.create(16)
        buffer.writestring(handle, 0, entity)
        native("VEHICLE::DELETE_VEHICLE", "buf->", handle)
    end
    local function seated(ped) return yes("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false) end
    local function phase(name)
        vise.log(string.format("[LPD 0600] Depanneuse : %s, %.0f m", name, tow.d or 0))
        tow.phase, tow.time, tow.order, tow.slow = name, 0, 99, 0
    end
    local function dropTow(hard)
        local t = tow
        if not t then return end
        tow = nil
        if t.asked then native("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", t.model) end
        if t.sliding and valid(t.car) then
            native("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", t.car, false)
            native("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", t.car, true, true, false)
        end
        if hard then
            if t.hooked then erase(t.car) elseif valid(t.car) then api.free(t.car) end
            if valid(t.ped) then pcall(function() caster:delete(t.ped) end) end
            erase(t.truck)
            return
        end
        if valid(t.car) then api.free(t.car) end
        if valid(t.ped) then
            native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", t.ped, false)
            if valid(t.truck) and seated(t.ped) then
                native("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", t.ped, t.truck, 12, 0x104083, false)
            else
                native("TASK::TASK_WANDER_STANDARD", "h,f32,i32->", t.ped, 10, 10)
            end
            api.free(t.ped)
        end
        if valid(t.truck) then api.free(t.truck) end
    end
    local function settleCase(t)
        if t.paid then return end
        t.paid = true
        local info = t.info
        if info.found then
            LPD_frame.reward(15, "Vehicule vole retrouve " .. info.plate)
        elseif t.parked then
            local reason = info.wrong or info.fault
            LPD_frame.reward(if reason then 10 else -10, "Fourriere " .. info.plate .. (if reason then "" else " sans motif"))
        end
        if t.parked then LPD_frame.caseDone(info) end
    end
    -- Pas de depanneuse possible : le vehicule disparait quand tu es loin.
    local function postpone(reason)
        local t = tow
        if not t then return end
        vise.log("[LPD 0600] Depannage differe : " .. reason)
        settleCase(t)
        local car = t.car
        t.car = nil
        dropTow((t.d or 999) > 60)
        if valid(car) then
            if t.sliding then
                native("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", car, false)
                native("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", car, true, true, false)
            end
            table.insert(later, car)
        end
        notify("Vehicule immobilise, la fourriere passera plus tard")
    end
    local function ask()
        local t = tow
        while t.models[t.try] do
            t.model = t.models[t.try]
            vise.log("[LPD 132 TOW] Choix="..t.model.." tentative="..tostring(t.try))
            if yes("STREAMING::IS_MODEL_IN_CDIMAGE", "u64->b", t.model) then
                t.asked = native("STREAMING::REQUEST_MODEL", "u64->", t.model)
                if t.asked then
                    if t.try > 1 then notify("Central : modele indisponible, une autre depanneuse arrive") end
                    phase("charge")
                    return
                end
            end
            vise.log("[LPD 132 TOW] Modele indisponible : "..t.model)
            t.try += 1
        end
        postpone("aucun modele de depanneuse compatible")
    end
    local function retryTow(reason)
        local t = tow
        if not t then return end
        vise.log("[LPD 132 TOW] Repli : "..reason)
        if t.asked then native("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", t.model) end
        t.asked = false
        t.try += 1
        ask()
    end
    -- CHOIX DE LA DEPANNEUSE
    -- Renvoie true si la page de choix s'ouvre, false si l'appel peut partir tout de suite.
    function road.choose(car, info, run)
        if tow or set.truck ~= "choix" or not valid(car) or used[car] or NOTOW[classOf(car)] then return false end
        local kind, why = road.advise(car, info)
        road.pick = {kind = kind, why = why, run = run, back = page}
        LPD_pad.parent["camion142"] = page
        changePage("camion142")
        opened = true
        LPD_pad.move(1)
        return true
    end
    PAGES["camion142"] = function()
        local c = road.pick
        if not c then return {{"Aucun vehicule a enlever", false}, {"Retour", true, function() changePage("main") end}} end
        local function back()
            road.pick = nil
            changePage(c.back)
            if not rows()[1][2] then LPD_pad.move(1) end
        end
        local list = {{"Conseil : a " .. c.kind .. ", " .. c.why, false}}
        for _, item in ipairs({{"crochet", "Depanneuse a crochet"}, {"plateau", "Depanneuse a plateau"}}) do
            table.insert(list, {item[2] .. (if item[1] == c.kind then " (conseillee)" else ""), true, function()
                back()
                c.run(item[1])
            end})
        end
        table.insert(list, {"Revenir au vehicule", true, back})
        return list
    end
    local function callTow(car, info, parked, kind)
        if tow then
            notify("Une depanneuse est deja demandee")
            return false
        end
        local me, p = currentPed(), position()
        if not me or not p or not valid(car) then return false end
        if used[car] or NOTOW[classOf(car)] then
            notify("Ce vehicule ne peut pas etre remorque")
            return false
        end
        mission(car)
        native("VEHICLE::SET_VEHICLE_UNDRIVEABLE", "h,b->", car, true)
        if not kind then kind = if set.truck == "crochet" or set.truck == "plateau" then set.truck else (road.advise(car, info)) end
        local order = if kind == "plateau" then {MODELS[2], MODELS[1]} else {MODELS[1], MODELS[2]}
        vise.log("[LPD 142] Depanneuse demandee : a " .. kind)
        tow = {car = car, info = info, parked = parked, models = order, ux = 0, uy = 1, try = 1, phase = "demande", time = 0, order = 99, slow = 0, keep = 0, turns = 0}
        local spot, heading = nil, nil
        -- Depart sur une route qui mene vers la voiture, pour eviter un tour du quartier.
        local target = coords(car)
        for _ = 1, 4 do
            if not caster or not target then break end
            local s, h = LPD_frame.startSpot(me, p)
            if s then
                spot, heading = s, h
                if -math.sin(h) * (target.x - s.x) + math.cos(h) * (target.y - s.y) > 0.4 * dist(s, target) then break end
            end
        end
        if not spot then
            postpone("aucune route")
            return true
        end
        tow.spot, tow.heading = spot, heading
        notify("Central : une depanneuse a " .. kind .. " est en route")
        ask()
        return true
    end
    road.tow = callTow
    local function drive()
        local t = tow
        local q = coords(t.car)
        if not q then return end
        t.goal = {x = q.x + t.ux * 13 + t.uy * -3.4, y = q.y + t.uy * 13 + t.ux * 3.4, z = q.z}
        native("TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,i32,i32,f32,f32->", t.ped, t.truck, t.goal.x, t.goal.y, t.goal.z,
            if (t.gap or 99) < 60 then 9 else 20, 0, 0, if t.slow >= 3 then 0x100303 else 0x100103, 3, 15)
    end
    local function brake() native("TASK::TASK_VEHICLE_TEMP_ACTION", "h,h,i32,i32->", tow.ped, tow.truck, 27, 600000) end
    -- Sens du remorquage : la depanneuse garde son sens de marche et presente son arriere a la voiture.
    local function pickSide()
        local t = tow
        local q, f, r, g = coords(t.car), offset(t.car, 0, 1, 0), coords(t.truck), offset(t.truck, 0, 1, 0)
        if not q or not f or not r or not g then return end
        local fx, fy = f.x - q.x, f.y - q.y
        local size = math.max(0.1, math.sqrt(fx * fx + fy * fy))
        local way = if fx * (g.x - r.x) + fy * (g.y - r.y) >= 0 then 1 else -1
        t.ux, t.uy = fx / size * way, fy / size * way
    end
    local function sizeOf(entity)
        local ok, model = native("ENTITY::GET_ENTITY_MODEL", "h->u64", entity)
        local low, high = buffer.create(16), buffer.create(16)
        if ok and native("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, low, high) then
            local a, b = buffer.readf32(low, 4), buffer.readf32(high, 4)
            if a < -0.5 and a > -9 and b > 0.5 and b < 9 then return -a, b, math.clamp(buffer.readf32(low, 8), -1.5, 0) end
        end
        return 2.4, 2.4, -0.6
    end
    -- Conseil selon la situation, calcule une seule fois a la demande.
    function road.advise(car, info)
        local tail, nose = sizeOf(car)
        if tail + nose > 5.9 then return "crochet", "vehicule trop long" end
        for _, name in ipairs({"VEHICLE::GET_VEHICLE_ENGINE_HEALTH", "VEHICLE::GET_VEHICLE_BODY_HEALTH"}) do
            local ok, value = native(name, "h->f32", car)
            if ok and type(value) == "number" and (if value > 1.5 then value / 1000 else value) < 0.6 then
                return "plateau", "vehicule accidente"
            end
        end
        if info and info.found then return "plateau", "vehicule vole a preserver" end
        local q, me, near = coords(car), currentPed(), 0
        if q and me then
            for _, other in ipairs(api.cars(me)) do
                local c = if other ~= car then coords(other) else nil
                if c and dist(c, q) < 9 and speedOf(other) < 1 then near += 1 end
            end
        end
        if near >= 3 then return "crochet", "peu de place autour" end
        return "crochet", "enlevement simple et rapide"
    end
    -- ENCOMBREMENT : vraie longueur, largeur et orientation des vehicules autour de la voiture.
    local room = {}
    function room.box(entity, long, wide)
        local c = coords(entity)
        local f = if c then offset(entity, 0, 1, 0) else nil
        if not f then return nil end
        local fx, fy = f.x - c.x, f.y - c.y
        local size = math.max(0.1, math.sqrt(fx * fx + fy * fy))
        fx, fy = fx / size, fy / size
        local back, front, half = long, long, wide
        local ok, model = native("ENTITY::GET_ENTITY_MODEL", "h->u64", entity)
        local low, high = buffer.create(16), buffer.create(16)
        if ok and native("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, low, high) then
            local a, b = buffer.readf32(low, 4), buffer.readf32(high, 4)
            local w = math.max(-buffer.readf32(low, 0), buffer.readf32(high, 0))
            if a < -0.5 and a > -12 and b > 0.5 and b < 12 and w > 0.3 and w < 2.5 then back, front, half = -a, b, w end
        end
        local mid = (front - back) / 2
        return {x = c.x + fx * mid, y = c.y + fy * mid, z = c.z, fx = fx, fy = fy, long = (front + back) / 2, wide = half,
            back = back, front = front}
    end
    -- Deux rectangles orientes se touchent-ils, a la marge pres ?
    function room.hit(a, b, margin)
        local dx, dy = b.x - a.x, b.y - a.y
        local c, s = math.abs(a.fx * b.fx + a.fy * b.fy), math.abs(a.fx * b.fy - a.fy * b.fx)
        return math.abs(dx * a.fx + dy * a.fy) < a.long + b.long * c + b.wide * s + margin
            and math.abs(dx * a.fy - dy * a.fx) < a.wide + b.long * s + b.wide * c + margin
            and math.abs(dx * b.fx + dy * b.fy) < b.long + a.long * c + a.wide * s + margin
            and math.abs(dx * b.fy - dy * b.fx) < b.wide + a.long * s + a.wide * c + margin
    end
    function room.scan(q)
        local t = tow
        local me, list = currentPed(), {}
        if not me then return list end
        for _, car in ipairs(api.cars(me)) do
            if car ~= t.car and car ~= t.truck then
                local c = coords(car)
                if c and dist(c, q) <= 32 and math.abs(c.z - q.z) < 4 and speedOf(car) < 1 then
                    local box = room.box(car, 2.4, 1)
                    if box then table.insert(list, box) end
                end
            end
        end
        return list
    end
    -- Nombre de vehicules dans un couloir : de a0 a a1 le long de la rue, entre s0 et s1 sur le cote.
    function room.count(q, a0, a1, s0, s1)
        local t = tow
        local a, s = (a0 + a1) / 2, (s0 + s1) / 2
        local zone = {x = q.x + t.ux * a + t.uy * s, y = q.y + t.uy * a - t.ux * s, fx = t.ux, fy = t.uy,
            long = (a1 - a0) / 2, wide = math.abs(s1 - s0) / 2 + t.body.wide}
        local total = 0
        for _, box in ipairs(t.boxes) do
            if room.hit(zone, box, 0.25) then total += 1 end
        end
        return total
    end
    -- Place de la depanneuse : devant la voiture si toute la manoeuvre est libre, sinon dans la voie, a cote.
    -- Renvoie false si aucun passage n'est libre.
    local function dock()
        local t = tow
        local q, r = coords(t.car), coords(t.truck)
        local g = offset(t.car, 0, 1, 0)
        t.body = room.box(t.truck, 3.6, 1.25)
        if not q or not r or not g or not t.body then return false end
        local rear = sizeOf(t.truck)
        local tail, nose = sizeOf(t.car)
        t.back = (g.x - q.x) * t.ux + (g.y - q.y) * t.uy < 0
        t.space = rear + (if t.back then tail else nose) + (if t.bed then 1.8 else 0.15)
        local side = (r.x - q.x) * t.uy - (r.y - q.y) * t.ux
        t.side = if side > 1 then 1 else -1
        t.boxes = room.scan(q)
        local now, first = (r.x - q.x) * t.ux + (r.y - q.y) * t.uy, math.abs(side)
        local from, to = math.max(now + 2, -12) - t.body.back, t.space + 11 + t.body.front
        local tries = {3.3, 3.8, 4.4, 5.2, 6}
        if first >= 2.8 and first <= 6.5 then table.insert(tries, 1, first) end
        local best, least = nil, math.huge
        for _, pass in ipairs(tries) do
            local n = room.count(q, from, to, t.side * pass, t.side * pass)
            if n < least then best, least = pass, n end
            if n == 0 then break end
        end
        t.pass = t.side * best
        local front = room.count(q, t.space - rear + 0.3, t.space + 15 + t.body.front, 0, t.pass)
        t.shift = if front == 0 then 0 else t.pass
        t.dx, t.dy = q.x + t.ux * t.space + t.uy * t.shift, q.y + t.uy * t.space - t.ux * t.shift
        t.face = math.atan2(-t.ux, t.uy) % (2 * math.pi)
        vise.log(string.format("[LPD 138] Passage a %.1f m, %d vehicules autour, %d genants, place %s", t.pass, #t.boxes, least,
            if t.shift == 0 then "devant" else "dans la voie"))
        return least == 0
    end
    -- La depanneuse toucherait-elle un vehicule a l'arret a cette position ?
    function room.touch(x, y, fx, fy)
        local t = tow
        if not t.boxes or not t.body then return false end
        local mid = (t.body.front - t.body.back) / 2
        local me = {x = x + fx * mid, y = y + fy * mid, fx = fx, fy = fy, long = t.body.long, wide = t.body.wide}
        for _, box in ipairs(t.boxes) do
            if room.hit(me, box, 0.05) then return true end
        end
        return false
    end
    local function parkTruck()
        local t = tow
        local r = coords(t.truck)
        if not r then return end
        vise.log("[LPD 0600] Depanneuse replacee devant la voiture")
        native("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", t.truck, t.dx, t.dy, r.z + 0.2, false, false, false, 0)
        native("ENTITY::SET_ENTITY_HEADING", "h,f32->", t.truck, t.face)
        native("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", t.truck, false, 0, false)
    end
    -- Marche arriere guidee, a chaque image pendant quelques secondes seulement.
    local function reverse(dt)
        local t = tow
        if not valid(t.truck) then return end
        local r = coords(t.truck)
        local ok, h = native("ENTITY::GET_ENTITY_HEADING", "h->f32", t.truck)
        if not r or not ok then return end
        t.time += dt
        local left = (r.x - t.dx) * t.ux + (r.y - t.dy) * t.uy
        local fx, fy = -math.sin(h), math.cos(h)
        local stop = left > 0.2 and room.touch(r.x - fx * 0.5, r.y - fy * 0.5, fx, fy) and not room.touch(r.x + fx, r.y + fy, fx, fy)
        if stop then vise.log("[LPD 138] Recul arrete avant un vehicule") end
        if left <= 0.2 or t.time >= 14 or stop then
            native("VEHICLE::SET_VEHICLE_FORWARD_SPEED", "h,f32,b->", t.truck, 0, false)
            vise.log(string.format("[LPD 0600] Recul termine : reste %.1f m, decalage %.1f m, %.0f s", left,
                (r.x - t.dx) * t.uy - (r.y - t.dy) * t.ux, t.time))
            if left > 2.5 and not stop then parkTruck() end
            brake()
            phase("arrivee")
            notify("La depanneuse est en place")
            return
        end
        local want = t.face
        if left > 1.2 then
            local ahead = math.max(0, left - 4)
            local x, y = r.x - (t.dx + t.ux * ahead), r.y - (t.dy + t.uy * ahead)
            want = math.atan2(-x, y)
        end
        local turn = math.clamp((want - h + math.pi) % (2 * math.pi) - math.pi, -0.55 * dt, 0.55 * dt)
        if math.abs(turn) > 0.0005 then
            native("ENTITY::SET_ENTITY_HEADING", "h,f32->", t.truck, (h + turn) % (2 * math.pi))
        end
        native("VEHICLE::SET_VEHICLE_FORWARD_SPEED", "h,f32,b->", t.truck, -math.clamp(left * 0.7, 0.5, 2.2), false)
    end
    -- Vrai crochet du camion : l'objet du jeu et sa place, vue du camion.
    local rig = {}
    -- Le crochet est seulement observe : l'attacher a la voiture cree une boucle qui fait s'envoler les deux vehicules.
    function rig.read()
        local t = tow
        if not t.arm then return end
        local ok, hook = native("VEHICLE::_GET_PHYSICAL_HOOK_OF_TOW_TRUCK", "h,i32->h", t.truck, -1)
        local c = if ok and valid(hook) then coords(hook) else nil
        if not c then
            vise.log("[LPD 137] Crochet introuvable")
            return
        end
        local got, x, y, z = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", t.truck, c.x, c.y, c.z)
        if not got or type(z) ~= "number" then return end
        vise.log(string.format("[LPD 137] Crochet du camion : cote %.2f, arriere %.2f, hauteur %.2f", x, -y, z))
        if math.abs(x) <= 1.5 and y <= -0.5 and y >= -9 and z >= -2.5 and z <= 4 then t.hook, t.hy, t.hz = hook, -y, z end
    end
    -- Place le pare-chocs juste au-dessus du crochet, la ou il se trouve maintenant.
    function rig.follow()
        local t = tow
        local c = if t.hook and valid(t.hook) then coords(t.hook) else nil
        if not c then return end
        local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", t.truck, c.x, c.y, c.z)
        if not ok or type(z) ~= "number" or math.abs(x) > 1.5 or y > -0.5 or y < -9 or math.abs(z) > 4 then return end
        t.raw = (z + 0.1 - t.high - t.low - 0.35) / (t.far + t.axle)
        t.tilt = math.clamp(t.raw, 0.05, 0.16)
        t.tight = math.clamp(-y + t.far - 0.15, t.base, t.base + 0.6)
    end
    -- La voiture remorquee ne se cogne plus a rien : les conducteurs qui arrivent derriere sont retenus.
    function rig.traffic(step, me)
        local t = tow
        t.scan = (t.scan or 1) + step
        if t.scan < 0.5 or not me then return end
        t.scan = 0
        local q, r, f = coords(t.car), coords(t.truck), offset(t.truck, 0, 1, 0)
        if not q or not r or not f then return end
        local fx, fy = f.x - r.x, f.y - r.y
        local reach = if t.phase == "depart" then 9 else 14
        for _, car in ipairs(api.cars(me)) do
            local c = if car ~= t.car and car ~= t.truck then coords(car) else nil
            if c and math.abs(c.z - q.z) < 3 then
                local x, y = c.x - q.x, c.y - q.y
                local behind = -(x * fx + y * fy)
                if behind > 0 and behind < reach and math.abs(x * fy - y * fx) < 2.2
                    and not yes("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", car) then
                    local ok, driver = native("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", car, -1)
                    local g = if ok and valid(driver) and driver ~= me then offset(car, 0, 1, 0) else nil
                    if g and (g.x - c.x) * fx + (g.y - c.y) * fy > 0.3 then
                        native("TASK::TASK_VEHICLE_TEMP_ACTION", "h,h,i32,i32->", driver, car, 27, 1500)
                        if not t.told2 then
                            t.told2 = true
                            vise.log(string.format("[LPD 140] Circulation retenue derriere, a %.1f m", behind))
                        end
                    end
                end
            end
        end
    end
    -- PLATEAU : quelques sondes verticales mesurent sa hauteur, son bord arriere et sa longueur.
    function rig.measure()
        local t = tow
        local m = t.scanner
        if not m then
            m = {next = 1, wait = {}, hits = {}}
            t.scanner = m
        end
        if m.done or not valid(t.truck) or not valid(t.car) then return end
        for i, id in pairs(m.wait) do
            local hit, at = buffer.create(16), buffer.create(32)
            local ok, state = native("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32",
                id, hit, at, buffer.create(32), buffer.create(16), false)
            if not ok or state ~= 1 then
                m.wait[i] = nil
                if ok and state == 2 and buffer.readu8(hit, 0) ~= 0 then
                    local x, y, z = buffer.readf32(at, 0), buffer.readf32(at, 4), buffer.readf32(at, 8)
                    if i == 0 then
                        m.ground = z
                    else
                        local got, _, _, up = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", t.truck, x, y, z)
                        if got and type(up) == "number" then m.hits[i] = up end
                    end
                end
            end
        end
        local function cast(i, a, b, skip)
            if not a or not b then return end
            local ok, id = native("SHAPETEST::START_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", a.x, a.y, a.z, b.x, b.y, b.z, -1, skip, 7)
            if ok and type(id) == "number" and id ~= 0 then m.wait[i] = id end
        end
        if m.next == 1 then
            local q = coords(t.car)
            if q then cast(0, {x = q.x, y = q.y, z = q.z + 0.3}, {x = q.x, y = q.y, z = q.z - 3}, t.car) end
        end
        -- Trois sondes par image, de l'avant (3 m) vers l'arriere (-8 m) du camion.
        for _ = 1, 3 do
            if m.next > 45 then break end
            local y = 3 - (m.next - 1) * 0.25
            cast(m.next, offset(t.truck, 0.7, y, 3), offset(t.truck, 0.7, y, -2.5), t.ped)
            m.next += 1
        end
        if m.next > 45 and next(m.wait) == nil then m.done = true end
    end
    function rig.plan(q, rear)
        local t = tow
        local m = t.scanner or {hits = {}}
        local _, _, low = sizeOf(t.truck)
        -- La plus longue surface plate, entre 0,6 et 1,7 m au-dessus du sol.
        local best, first, last = 0, nil, nil
        local from, size = nil, 0
        for i = 1, 46 do
            local z = m.hits[i]
            local good = z ~= nil and z > low + 0.6 and z < low + 1.7
            if good and from and math.abs(z - m.hits[i - 1]) < 0.12 then
                size += 1
            else
                if size > best then best, first, last = size, from, i - 1 end
                from, size = if good then i else nil, if good then 1 else 0
            end
        end
        if best >= 12 then
            t.deck = m.hits[(first + last) // 2]
            t.head, t.edge = 3 - (first - 1) * 0.25, (last - 1) * 0.25 - 3
        else
            t.deck, t.head, t.edge = low + 1.08, math.min(1.2, 6 - (rear + 0.5)), rear + 0.5
        end
        local clear = if m.ground then q.z - m.ground else -1
        if clear < 0.2 or clear > 1.3 then clear = math.clamp(-t.low, 0.3, 1.2) end
        t.clear = clear
        vise.log(string.format("[LPD 141] Plateau %s : hauteur %.2f, avant %.2f, arriere %.2f, garde %.2f",
            if best >= 12 then "mesure" else "estime", t.deck, t.head, -t.edge, clear))
    end
    -- Treuillage : la voiture glisse jusqu'a l'arriere de la depanneuse.
    local function startWinch()
        local t = tow
        local q, r = coords(t.car), coords(t.truck)
        local okA, a = native("ENTITY::GET_ENTITY_HEADING", "h->f32", t.car)
        local okB, b = native("ENTITY::GET_ENTITY_HEADING", "h->f32", t.truck)
        if not q or not r or not okA or not okB then
            postpone("position")
            return
        end
        local turn = (b - a + math.pi) % (2 * math.pi) - math.pi
        t.back = math.abs(turn) > math.pi / 2
        if t.arm then native("VEHICLE::SET_VEHICLE_TOW_TRUCK_ARM_POSITION", "h,f32->", t.truck, 0) end
        if t.back then turn = (turn + 2 * math.pi) % (2 * math.pi) - math.pi end
        local rear = sizeOf(t.truck)
        local tail, nose, low = sizeOf(t.car)
        t.high, t.low = q.z - r.z, low
        t.far, t.axle = if t.back then tail else nose, (if t.back then nose else tail) * 0.6
        t.space, t.tilt = rear + t.far + 0.1, 0.1
        if t.bed then
            rig.plan(q, rear)
            t.space = t.edge + t.far + 1.2
        end
        rig.read()
        if t.hook then
            t.base = t.space
            rig.follow()
            t.space = t.tight or t.space
        end
        t.floor = r.z
        local goal = offset(t.truck, 0, -t.space, 0)
        if not goal then
            postpone("position")
            return
        end
        t.from, t.to, t.angle, t.turn = q, goal, a, turn
        t.long = math.clamp(dist(q, goal) / 0.8, 2, 7)
        t.sliding = true
        phase("treuil")
        vise.log(string.format("[LPD 0600] Treuil sur %.1f m, %s", dist(q, goal), if t.back then "par l'arriere" else "par l'avant"))
        native("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", t.car, false, false, false)
        native("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", t.car, true)
        if valid(t.ped) and road.HANDS then
            native("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", t.ped, road.HANDS[3], 9000, false, 0, b, false)
        end
    end
    -- Accrochage : le pare-chocs suit le crochet, les autres roues restent au sol.
    local function pin(height)
        local t = tow
        native("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", t.car, t.truck, -1,
            0, -t.space, height or t.high + math.sin(t.part) * t.axle,
            if t.back then -t.part else t.part, 0, if t.back then math.pi else 0, false, false, false, false, 2)
    end
    -- La voiture monte sur le plateau, tiree par le treuil : chaque essieu suit la montee, puis elle roule a plat.
    function rig.load(dt)
        local t = tow
        if t.loaded then return end
        if not t.run then
            t.run, t.begin = 0, t.space
            t.crest = t.edge + 0.4
            t.stop = math.min(t.begin - 1, t.far + 0.6 - t.head, math.max(t.crest - t.axle - 0.05, t.far + 0.2 - t.head))
            t.lead = t.far * 0.6
            t.rise = t.deck + t.clear - t.high
        end
        local total = t.begin - t.stop
        local speed = 0.9 * math.clamp(math.min(t.run + 0.1, total - t.run + 0.1) / 0.6, 0.15, 1)
        t.run = math.min(total, t.run + speed * dt)
        t.space = t.begin - t.run
        local foot = t.begin - t.lead
        local function up(at)
            local k = math.clamp((foot - at) / math.max(0.5, foot - t.crest), 0, 1)
            return t.rise * k * k * (3 - 2 * k)
        end
        local a, b = up(t.space - t.lead), up(t.space + t.axle)
        t.part = math.atan2(a - b, t.lead + t.axle)
        pin(t.high + b + (a - b) * t.axle / (t.lead + t.axle))
        if t.run >= total then
            t.loaded, t.time = true, 3
            vise.log(string.format("[LPD 141] Vehicule charge sur le plateau, a %.2f m, monte de %.2f m", t.space, t.rise))
            native("TASK::CLEAR_PED_TASKS", "h,b,b->", t.ped, false, false)
            native("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", t.ped, t.truck, 12000, -1, 1, 0)
        end
    end
    local function lift(dt)
        local t = tow
        if not valid(t.car) or not valid(t.truck) then return end
        if t.bed then
            rig.load(dt)
            return
        end
        local up = math.clamp(t.tilt - t.part, -0.08 * dt, 0.08 * dt)
        local along = math.clamp((t.tight or t.space) - t.space, -0.4 * dt, 0.4 * dt)
        if math.abs(up) < 0.00005 and math.abs(along) < 0.0005 then return end
        t.part += up
        t.space += along
        pin()
    end
    -- Securite : si les vehicules s'envolent, ils sont retires tout de suite.
    function rig.flying(at)
        local t = tow
        if not t.floor or at.z - t.floor < 2.5 and speedOf(t.truck) < 30 then return false end
        vise.log(string.format("[LPD 139] Depannage arrete : camion a %.1f m du sol", at.z - t.floor))
        notify("Depannage interrompu, vehicule retire")
        settleCase(t)
        t.hooked = true
        dropTow(true)
        return true
    end
    local function slide(dt)
        local t = tow
        if not valid(t.car) or not valid(t.truck) then return end
        t.time += dt
        local part = math.min(1, t.time / t.long)
        part = part * part * (3 - 2 * part)
        native("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", t.car, t.from.x + (t.to.x - t.from.x) * part,
            t.from.y + (t.to.y - t.from.y) * part, t.from.z + (t.to.z + t.high - t.from.z) * part, false, false, false, 0)
        native("ENTITY::SET_ENTITY_HEADING", "h,f32->", t.car, (t.angle + t.turn * part) % (2 * math.pi))
        if t.time >= t.long then
            native("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", t.car, false)
            t.part = 0
            pin()
            phase("accroche")
        end
    end
    local function recruit()
        local t = tow
        t.busy = true
        local request = caster:spawn_async({
            model = MECHANIC, x = t.spot.x + 3, y = t.spot.y, z = t.spot.z, heading = 0, snap_ground = true, visible = true,
            mission_entity = true, block_non_temp_events = true, invincible = false, behavior = "none",
            search_radius = 2.5, timeout_ms = 6000, tag = "lpd_depanneur"
        }, function(ped, reason)
            t.busy = false
            if not ped or not exists(ped) or ped == currentPed() or ped == originalPed then
                t.failed = "chauffeur " .. tostring(reason)
                return
            end
            if tow ~= t then
                pcall(function() caster:delete(ped) end)
                return
            end
            t.ped = ped
            LPD_frame.crew = LPD_frame.crew or {}
            LPD_frame.crew[ped] = true
            native("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, t.truck, -1)
        end)
        if request == 0 then t.busy, t.failed = false, "chauffeur refuse" end
    end
    local function trackTow(step, p)
        local t = tow
        if not t then return end
        if t.phase ~= "treuil" and t.phase ~= "recul" then t.time += step end
        if t.failed then
            postpone(t.failed)
            return
        end
        if not valid(t.car) then
            dropTow((t.d or 999) > 60)
            notify("Le vehicule a remorquer n'est plus la")
            return
        end
        t.keep += step
        if t.keep >= 2 and not t.hooked then
            t.keep = 0
            mission(t.car)
        end
        if t.phase == "charge" then
            if yes("STREAMING::HAS_MODEL_LOADED", "u64->b", t.model) then
                local ok, result = native("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", t.model, t.spot.x, t.spot.y, t.spot.z + 0.5, t.heading)
                if ok and result == 1 then
                    phase("creation")
                elseif ok and result ~= 0 then
                    retryTow("creation refusee")
                elseif not ok then
                    t.failed = "creation incertaine"
                elseif t.time > 20 then
                    t.failed = "creation en attente trop longtemps"
                end
            elseif t.time > 10 then
                retryTow("chargement expire")
            end
            return
        elseif t.phase == "creation" then
            local ok, car = native("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u32,i32->h", t.spot.x, t.spot.y, t.spot.z, 5, 0, 70)
            if ok and valid(car) and car ~= t.car then
                local modelOk, model = native("ENTITY::GET_ENTITY_MODEL", "h->u64", car)
                if modelOk and type(model) == "string" and string.lower(model) == string.lower(t.model) then
                    t.truck = car
                    vise.log("[LPD 132 TOW] Modele cree : "..tostring(model))
                    mission(car)
                    towEquipment(car, t.model, true)
                    phase("chauffeur")
                end
            end
            if t.phase == "creation" and t.time > 8 then t.failed = "camion introuvable" end
            return
        end
        if not valid(t.truck) then
            postpone("camion perdu")
            return
        end
        if t.phase == "chauffeur" then
            if t.time >= 0.8 and not t.busy and not t.ped then
                if not t.equipmentChecked then
                    -- Quatre essais par seconde : 3 s pour les pieces, puis les versions d'usine une a une.
                    t.equip = (t.equip or 0) + 1
                    local ready = towEquipment(t.truck, t.model, t.equip == 5 or t.equip == 9)
                    local versions = TOW_VERSIONS[t.model]
                    if not ready and t.equip < 13 + #versions * 3 then
                        local turn = t.equip - 13
                        if turn >= 0 and turn % 3 == 0 then
                            native("VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", t.truck, versions[turn // 3 + 1])
                        end
                        return
                    end
                    vise.log("[LPD 133 TOW] Equipement=" .. tostring(ready) .. " apres " .. t.equip .. " essais, piece lue="
                        .. string.format("0x%08X", towPart(t.truck, TOW_SLOTS[1])))
                    t.equip = nil
                    if not ready then
                        local failedTruck = t.truck
                        erase(failedTruck)
                        if valid(failedTruck) then
                            t.failed = "suppression du camion non confirmee"
                            return
                        end
                        t.truck = nil
                        retryTow("equipements non conformes")
                        return
                    end
                    t.equipmentChecked = true
                    t.bed = t.model == MODELS[2]
                    t.arm = not t.bed and yes("VEHICLE::_VEHICLE_IS_TOW_TRUCK", "h->b", t.truck)
                    vise.log("[LPD 133 TOW] Depanneuse complete : "..t.model..", bras="..tostring(t.arm)..", plateau="..tostring(t.bed))
                end
                native("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", t.truck, false, 0, false)
                native("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", t.truck, 1)
                recruit()
            elseif t.ped and t.time >= 1.5 then
                native("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", t.model)
                t.asked = false
                native("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", t.truck, true, true, false)
                pickSide()
                phase("route")
            end
            return
        end
        if not valid(t.ped) or yes("PED::IS_PED_DEAD_OR_DYING", "h,b->b", t.ped, true) then
            postpone("chauffeur indisponible")
            return
        end
        local at, q = coords(t.truck), coords(t.car)
        if not at or not q then return end
        t.d, t.gap = dist(p, at), dist(at, q)
        -- Tu es reparti : la depanneuse termine seule, hors de ta vue.
        if not t.hooked and t.d > 100 and dist(p, q) > 160 and empty(t.car) then
            vise.log(string.format("[LPD 0600] Depannage termine sans toi, a %.0f m", dist(p, q)))
            notify("Central : vehicule " .. t.info.plate .. " emmene en fourriere")
            settleCase(t)
            t.hooked = true
            dropTow(true)
            return
        end
        t.order += step
        if t.phase == "treuil" or t.phase == "accroche" or (t.phase == "depart" and t.d < 60 and not t.bed) then rig.traffic(step, currentPed()) end
        if t.phase == "route" then
            if t.d > 260 then
                postpone("trop loin")
                return
            end
            local v = speedOf(t.truck)
            t.slow = if v < (if t.gap > 40 then 3 else 0.8) then t.slow + step else 0
            local near = t.gap < 60
            if not t.wait and (t.order >= 25 or near ~= t.near or (t.order >= 6 and t.slow >= 3)) then
                if near then pickSide() end
                t.order, t.near = 0, near
                drive()
            end
            if t.time >= (t.note or 10) then
                t.note = t.time + 10
                vise.log(string.format("[LPD 0600] Depanneuse en route : %.0f m, %.0f km/h", t.gap, v * 3.6))
            end
            if t.wait or t.gap <= 26 or (t.gap <= 45 and (t.slow >= 5 or t.time >= 90)) then
                -- Passage bouche : le chauffeur attend jusqu'a 20 s qu'il se libere.
                if t.wait and t.time < t.wait then return end
                pickSide()
                if not dock() and t.time < (t.limit or math.huge) then
                    t.limit = t.limit or t.time + 20
                    if not t.wait then
                        brake()
                        notify("Depanneur : je ne passe pas, degagez la voie")
                    end
                    t.wait = t.time + 2
                    return
                end
                if not t.dx then return end
                native("VEHICLE::SET_VEHICLE_INDICATOR_LIGHTS", "h,b,b->", t.truck, true, true)
                phase("approche")
            elseif t.time >= 120 then
                postpone("bloquee dans la circulation")
            end
        elseif t.phase == "approche" then
            -- Le chauffeur double la voiture, puis se place devant elle.
            local along = (at.x - t.dx) * t.ux + (at.y - t.dy) * t.uy
            local side = (at.x - t.dx) * t.uy - (at.y - t.dy) * t.ux
            t.slow = if speedOf(t.truck) < 0.5 then t.slow + step else 0
            local nose = offset(t.truck, 0, 1, 0)
            local aligned = nose ~= nil and (nose.x - at.x) * t.ux + (nose.y - at.y) * t.uy > 0.93
            -- Des que le camion est devant, ou arrete devant, il recule : la marche arriere corrige le decalage.
            if (along >= 6 and math.abs(side) <= 1.2 and aligned) or along >= 10.5 or (along >= 1 and t.slow >= 1.5) then
                vise.log(string.format("[LPD 0600] Debut du recul : %.1f m, decalage %.1f m", along, side))
                brake()
                phase("recul")
            elseif t.time >= 22 or (t.slow >= 6 and t.time >= 10) then
                vise.log(string.format("[LPD 0600] Manoeuvre bloquee : %.1f m, %.1f m", along, side))
                parkTruck()
                brake()
                phase("arrivee")
            else
                local ahead, shift = 15, 0
                if along < 0 then ahead, shift = along + 9, t.pass - t.shift end
                native("TASK::TASK_VEHICLE_DRIVE_STRAIGHT_TO_POINT", "h,h,v3,f32,f32,u32,b->", t.ped, t.truck,
                    t.dx + t.ux * ahead + t.uy * shift, t.dy + t.uy * ahead - t.ux * shift, at.z,
                    if along < -t.space then 6 else 3.5, 1, 0, false)
            end
        elseif t.phase == "arrivee" then
            if t.time >= 1.5 and not t.down then
                t.down = true
                if t.arm then native("VEHICLE::SET_VEHICLE_TOW_TRUCK_ARM_POSITION", "h,f32->", t.truck, 0) end
                native("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", t.ped, t.truck, 0, ZERO, "0x0000000000000000", 0)
            elseif t.down and t.order >= 3 and t.time >= 3.5 and not seated(t.ped) then
                t.order = 0
                native("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", t.ped, t.car, 8000, 2.6, 1)
            end
            local r = coords(t.ped)
            if t.down and t.time >= 4 and ((r and dist(r, q) <= 3.6) or t.time >= 11) then
                if empty(t.car) then
                    startWinch()
                elseif t.time >= 40 then
                    postpone("vehicule occupe")
                elseif not t.told then
                    t.told = true
                    notify("Depanneur : faites descendre tout le monde du vehicule")
                end
            end
        elseif t.phase == "accroche" then
            if rig.flying(at) then return end
            if t.time >= 0.5 and not t.hooked then
                t.hooked = yes("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", t.car, t.truck)
                vise.log("[LPD 0600] Vehicule accroche=" .. tostring(t.hooked))
                if not t.hooked then
                    postpone("accrochage refuse")
                    return
                end
                t.sliding = false
                if t.bed then return end
                native("TASK::CLEAR_PED_TASKS", "h,b,b->", t.ped, false, false)
                native("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", t.ped, t.truck, 12000, -1, 1, 0)
            elseif t.hooked and t.arm and t.time <= 4.4 then
                -- Le bras s'arrete des que le crochet est a la hauteur du pare-chocs leve.
                if (t.raw or 0) < 0.16 then t.lever = math.clamp((t.time - 0.5) / 4, 0, 1) end
                native("VEHICLE::SET_VEHICLE_TOW_TRUCK_ARM_POSITION", "h,f32->", t.truck, t.lever or 0)
                rig.follow()
            elseif t.hooked and (t.loaded or not t.bed) and t.time >= 4.5 and (seated(t.ped) or t.time >= 13) then
                native("VEHICLE::SET_VEHICLE_INDICATOR_LIGHTS", "h,b,b->", t.truck, false, false)
                if not seated(t.ped) then native("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", t.ped, t.truck, -1) end
                native("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", t.truck, true, true, false)
                native("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", t.ped, t.truck, 11, 0x104083, false)
                vise.log(string.format("[LPD 140] Depart : voiture a %.2f m, levee de %.0f degres, bras %.2f", t.space, math.deg(t.part), t.lever or 0))
                phase("depart")
                notify("Vehicule " .. t.info.plate .. " emmene en fourriere")
                settleCase(t)
            end
        elseif t.phase == "depart" then
            if t.time <= 4 and rig.flying(at) then return end
            if t.d > 140 then dropTow(true) elseif t.time >= 180 then dropTow(t.d > 60) end
        end
    end

    -- VEHICULE STATIONNE
    local seen = nil
    local FAULTS = {"duree depassee", "place reservee", "devant une borne d'incendie", "gene la circulation"}
    local function usable(car)
        return not used[car] and car ~= (road.stop and road.stop.car) and car ~= (tow and tow.car)
            and not yes("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE", "h->b", car)
            and not yes("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", car)
            and not NOTOW[classOf(car)] and speedOf(car) < 0.5 and empty(car)
    end
    function LPD_frame.parkedNear(me, p, range, front, filter)
        local list = {}
        local f = if front then offset(me, 0, 1, 0) else nil
        for _, car in ipairs(api.cars(me)) do
            local q = coords(car)
            local d = if q then dist(p, q) else math.huge
            if d <= range and math.abs(q.z - p.z) < 3 and (not f or
                ((q.x - p.x) * (f.x - p.x) + (q.y - p.y) * (f.y - p.y)) / math.max(d, 0.1) >= front) then
                table.insert(list, {car = car, d = d, q = q})
            end
        end
        table.sort(list, function(a, b) return a.d < b.d end)
        local tested = 0
        for _, item in ipairs(list) do
            if usable(item.car) then
                if not filter then return item.car end
                tested += 1
                if filter(item.q) then return item.car end
                if tested >= 4 then break end
            end
        end
        return nil
    end
    local function openPage(name)
        changePage(name)
        opened = true
        if not rows()[1][2] then LPD_pad.move(1) end
    end
    function road.parked(me, p, range, front)
        local car = LPD_frame.parkedNear(me, p, range or 4.5, front or 0.6)
        if not car then return false end
        if not seen or seen.car ~= car then
            local info = road.info(car, nil)
            seen = {car = car, info = info, lines = {}, timer = 0}
            vise.log("[LPD 0600] Vehicule stationne : " .. info.plate .. ", " .. info.kind)
        end
        openPage(PAGE)
        return true
    end
    function acts.look(d)
        if not close(d) then return end
        d.looked = true
        d.lines.look = "Interieur : " .. (if d.info.stolen then pick({"contacteur arrache", "vitre brisee, fils apparents"})
            else pick({"rien d'anormal", "ticket de caisse, gobelet vide", "siege enfant, couverture"}))
        notify(d.lines.look)
    end
    function acts.ticket(d)
        if not close(d) then return end
        d.ticket = true
        notify("Avis de contravention pose sur le pare-brise")
        LPD_frame.reward(if d.info.fault then 5 else -5, "Stationnement " .. d.info.plate .. (if d.info.fault then "" else " sans motif"))
        if d.info.fault then LPD_frame.caseDone(d.info) end
    end
    function acts.remove(d, kind)
        if not kind and road.choose(d.car, d.info, function(name) acts.remove(d, name) end) then return end
        if callTow(d.car, d.info, true, kind) then
            seen = nil
            changePage("main")
            opened = false
        end
    end
    LPD_pad.parent[PAGE], LPD_pad.parent[DRILL] = "main", "reglages0400"
    local BACK = {"Retour", true, function() changePage("main") end}
    PAGES[PAGE] = function()
        local d = seen
        if not d then return {{"Aucun vehicule stationne pres de vous", false}, BACK} end
        local info = d.info
        local list = {{info.kind .. ", plaque " .. info.plate, false}}
        if info.fault then table.insert(list, {"Stationnement : " .. info.fault, false}) end
        for _, name in ipairs({"plate", "file", "vin", "owner", "look"}) do
            if d.lines[name] then table.insert(list, {d.lines[name], false}) end
        end
        local items = {}
        road.fileRows(d, items)
        table.insert(items, {"Regarder a l'interieur", not d.looked, "look"})
        table.insert(items, {if info.fault then "Verbaliser le stationnement" else "Verbaliser (aucune infraction visible)", not d.ticket, "ticket"})
        table.insert(items, {if tow then "Depanneuse deja demandee" elseif info.found or info.wrong or info.fault
            then "Appeler une depanneuse (motif etabli)" else "Appeler une depanneuse (aucun motif)", tow == nil, "remove"})
        for _, item in ipairs(items) do
            table.insert(list, {item[1], item[2], function() acts[item[3]](d) end})
        end
        table.insert(list, BACK)
        return list
    end

    -- ENTRAINEMENT : force la prochaine situation, pour s'exercer.
    local DRILLS = {{"auto", "Prochaine voiture : prend la fuite"}, {"vol", "Prochaine voiture : volee"},
        {"plaque", "Prochaine voiture : fausses plaques"}, {"pied", "Prochaine personne : s'enfuit a pied"}}
    function road.drill(person, info)
        local name = LPD_frame.drill
        if not name or (info == nil) ~= (name == "pied") then return end
        LPD_frame.drill = nil
        vise.log("[LPD 0600] Entrainement : " .. name)
        if name == "auto" or name == "pied" then
            person.mood, person.caught = "fuyard", nil
        else
            info.stolen, info.hidden, info.fake, info.lent = true, false, name == "plaque", false
            info.owner = road.name(person.name)
            if person.mood == "fuyard" then person.mood = "nerveux" end
        end
    end
    PAGES[DRILL] = function()
        local list = {}
        for _, item in ipairs(DRILLS) do
            table.insert(list, {(if LPD_frame.drill == item[1] then "[X] " else "[ ] ") .. item[2], true, function()
                LPD_frame.drill = if LPD_frame.drill == item[1] then nil else item[1]
            end})
        end
        table.insert(list, {"Retour", true, function() changePage("reglages0400") end})
        return list
    end
    local function wrap(name, change)
        local before = PAGES[name]
        PAGES[name] = function()
            local list = before()
            change(list)
            return list
        end
    end
    wrap("main", function(list)
        for i, row in ipairs(list) do
            if row[1] == "Controler une personne" then
                table.insert(list, i + 1, {"Vehicule stationne pres de moi", true, function()
                    local me, p = currentPed(), position()
                    if not me or not p or not road.parked(me, p, 7, -1) then notify("Aucun vehicule vide pres de vous") end
                end})
                break
            end
        end
    end)
    wrap("unites0500", function(list)
        if tow then
            table.insert(list, #list, {"Depanneuse : " .. tow.phase .. (if tow.d then ", " .. math.floor(tow.d) .. " m" else ""), false})
            table.insert(list, #list, {"Annuler la depanneuse", not tow.sliding and not tow.hooked, function()
                if tow and not tow.sliding and not tow.hooked then
                    dropTow((tow.d or 999) > 60)
                    notify("Depanneuse annulee")
                end
            end})
        end
    end)
    wrap("reglages0400", function(list)
        table.insert(list, #list, {"Entrainement" .. (if LPD_frame.drill then " : actif" else ""), true, function() changePage(DRILL) end})
    end)
    -- ICONE DES COMMISSARIATS : apercu sur la mini-carte, une seule icone a la fois.
    local look143 = {at = 1, list = {{style = 0x3928EDAA}, {style = 0xA0ED772A}, {style = 0xE793A75A}, {style = 0x16C6A167}}}
    for _, hash in ipairs({
        0x018AF01D, 0x05EAE21E, 0x0605EE31, 0x0688B84F, 0x06A194F4, 0x0985827F, 0x0F7779E7, 0x155BA330, 0x1BB6695D, 0x202EDEDF,
        0x2466D4D8, 0x2ACF9578, 0x2DB1856D, 0x306259FB, 0x31E11456, 0x338A29B8, 0x33B7C540, 0x35255298, 0x35FE788A, 0x379DFD80,
        0x3B82B0C7, 0x3D347D00, 0x3F11EF08, 0x40523E2E, 0x40694D7F, 0x46D5D7EC, 0x483BBFAB, 0x48B01986, 0x490F931E, 0x4FDC4A20,
        0x51B0943E, 0x541FD688, 0x56798970, 0x59DE5C6C, 0x5AFD2337, 0x5EB74940, 0x61506975, 0x647E18D2, 0x65AC0C8E, 0x65FAEDAD,
        0x66DB6F9D, 0x682549AA, 0x6A1DF6AB, 0x6A226E4E, 0x6A64CEC8, 0x6CC96B2B, 0x7602FCD1, 0x79B23F08, 0x7FEC961B, 0x81D65F88,
        0x849B1D6F, 0x84BA40CC, 0x881D1193, 0x8BFD1C07, 0x9386A142, 0x93B89D7C, 0x944E8C34, 0x944EC65D, 0x97BD3C29, 0x99514BBE,
        0x9AF6BE37, 0x9BC02FAA, 0x9E25E68D, 0x9F8843E2, 0x9FB3E473, 0xA0363997, 0xA298613F, 0xAC87DCA2, 0xAE979184, 0xB1974EAE,
        0xB33783B6, 0xB3A91E6D, 0xB634C66C, 0xB6F0D362, 0xB70DBA22, 0xB7F3ECA1, 0xBF79702E, 0xC55BD936, 0xD244B25D, 0xD2A0A319,
        0xD313BF42, 0xD64E1F39, 0xD78F60F5, 0xE0269791, 0xE0A3A8AA, 0xE103B763, 0xE23EAEDC, 0xE6AEA634, 0xE6BBF69D, 0xEA1316FD,
        0xEAF3DB8E, 0xF0FEEE5C, 0xF33EC03A, 0xF375E1F2, 0xFBE40359
    }) do table.insert(look143.list, {sprite = hash}) end
    function look143.hide()
        if look143.blip then pcall(GameUI.remove_blip, look143.blip) end
        look143.blip = nil
    end
    function look143.show()
        look143.hide()
        local p, item = position(), look143.list[look143.at]
        if not p then return end
        local ok, id = pcall(GameUI.blip, {coords = {x = p.x, y = p.y + 25, z = p.z}, style = item.style or 0x85C4987B,
            sprite = item.sprite, color = if item.style then nil else 0x41DD2EAF})
        look143.blip = if ok and type(id) == "number" and id ~= 0 then id else nil
        look143.missing = look143.blip == nil
    end
    function look143.go(step)
        look143.at = (look143.at - 1 + step) % #look143.list + 1
        look143.show()
    end
    function look143.keep(item)
        pcall(vise.storage.set, "icone_143", item or {})
        stationLooks.own = item or false
        for id, blip in pairs(stationBlips) do
            pcall(GameUI.remove_blip, blip)
            stationBlips[id] = nil
        end
        if not duty then mapReady, stationRetry = false, 10 end
        vise.log(string.format("[LPD 143] Icone des commissariats : %s", if item then
            string.format("numero %d, %s 0x%08X", look143.at, if item.style then "style" else "symbole", item.style or item.sprite) else "origine"))
        notify("Icone des commissariats enregistree")
        look143.hide()
        changePage("reglages0400")
    end
    LPD_pad.parent["icone143"] = "reglages0400"
    PAGES["icone143"] = function()
        return {
            {"Icone " .. look143.at .. " sur " .. #look143.list .. (if look143.missing then " : refusee par le jeu" else " : juste au nord de vous"), false},
            {"Icone suivante", true, function() look143.go(1) end},
            {"Icone precedente", true, function() look143.go(-1) end},
            {"Avancer de 10", true, function() look143.go(10) end},
            {"Garder cette icone", not look143.missing, function() look143.keep(look143.list[look143.at]) end},
            {"Remettre l'icone d'origine", true, function() look143.keep(nil) end},
            {"Retour aux reglages", true, function() changePage("reglages0400") end}
        }
    end
    wrap("reglages0400", function(list)
        table.insert(list, #list, {"Icone des commissariats", true, function()
            changePage("icone143")
            look143.show()
            LPD_pad.move(1)
        end})
    end)
    LPD_register_tick(function()
        if look143.blip and (not opened or page ~= "icone143") then look143.hide() end
    end)
    LPD_register_unload(function(reason)
        if reason ~= "shutdown" then look143.hide() end
    end)
    local oldHint = LPD_frame.unitHint
    LPD_frame.unitHint = function(p)
        if tow and tow.d and tow.phase == "route" then return "DEPANNEUSE en route - " .. math.floor(tow.d) .. " m" end
        return oldHint(p)
    end

    -- LECTEUR DE PLAQUES : dans ta voiture de police, deux voitures par image au plus.
    local queue, scanCount, rest, hit = {}, 0, 0, nil
    local function readPlate(car, p)
        if LPD_frame.scanned[car] ~= nil or not exists(car) then return end
        local q = coords(car)
        if not q or dist(p, q) > 32 or math.abs(q.z - p.z) > 5 then return end
        scanCount += 1
        if scanCount > 200 then
            table.clear(LPD_frame.scanned)
            scanCount = 1
        end
        LPD_frame.scanned[car] = true
        if hit or rest > 0 or math.random(1, 1000) > 25 * set.crime then return end
        local ok, driver = native("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", car, -1)
        if not ok or not valid(driver) or not yes("PED::IS_PED_HUMAN", "h->b", driver)
            or yes("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE", "h->b", car)
            or yes("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", car) then return end
        LPD_frame.scanned[car] = false
        local info = road.info(car, api.profile(driver))
        info.stolen, info.hidden, info.fake, info.lent = true, false, false, false
        if info.owner == info.person.name then info.owner = road.name(info.person.name) end
        hit = {car = car, info = info, time = 0}
        notify("LECTEUR DE PLAQUES : " .. info.plate .. ", " .. info.kind .. ", signale vole")
    end
    local function trackHit(step, p)
        rest = math.max(0, rest - step)
        if not hit then return end
        hit.time += step
        local q = if exists(hit.car) then coords(hit.car) else nil
        if not q or hit.time >= 90 or dist(p, q) > 200 or (road.stop and road.stop.car == hit.car) then
            hit, rest, LPD_frame.alert = nil, 120, nil
            return
        end
        LPD_frame.alert = "PLAQUE VOLEE " .. hit.info.plate .. " (" .. hit.info.kind .. ") - " .. math.floor(dist(p, q)) .. " m"
    end

    local function clearAll()
        dropTow((tow and tow.d or 999) > 60)
        for _, car in ipairs(later) do
            if valid(car) then api.free(car) end
        end
        table.clear(later)
        table.clear(queue)
        table.clear(LPD_frame.scanned)
        table.clear(used)
        usedCount, scanCount, rest, hit, seen, LPD_frame.alert, LPD_frame.drill = 0, 0, 0, nil, nil, nil, nil
    end
    local oldEnd = endDuty
    endDuty = function()
        clearAll()
        oldEnd()
    end
    local elapsed, look = 0, 0
    LPD_register_tick(function(dt)
        if not duty then return end
        if tow then
            if tow.busy and caster then caster:tick(dt) end
            if vise.native.available() then
                if tow.phase == "treuil" then slide(dt)
                elseif tow.phase == "recul" then reverse(dt)
                elseif tow.phase == "arrivee" and tow.bed and tow.down then rig.measure()
                elseif tow.phase == "accroche" and tow.hooked then lift(dt) end
            end
        end
        if queue[1] and vise.native.available() then
            local p = position()
            for _ = 1, 2 do
                local car = table.remove(queue)
                if car and p then readPlate(car, p) end
            end
        end
        elapsed += dt
        if elapsed < 0.25 then return end
        local step = elapsed
        elapsed = 0
        if not vise.native.available() then return end
        local p = position()
        if not p then return end
        LPD_frame.towActive = tow ~= nil
        if tow then trackTow(step, p) end
        LPD_frame.towActive = tow ~= nil
        trackHit(step, p)
        if seen then
            LPD_frame.check(seen, step)
            local q = coords(seen.car)
            if not q or dist(p, q) > 25 then
                seen = nil
                if page == PAGE then
                    changePage("main")
                    opened = false
                end
            elseif opened and page == PAGE then
                local row = rows()[selected]
                if not row or not row[2] then LPD_pad.move(1) end
            end
        end
        look += step
        if look < 2.5 then return end
        look = 0
        for i = #later, 1, -1 do
            local car = later[i]
            local q = if valid(car) then coords(car) else nil
            if not q then
                table.remove(later, i)
            elseif dist(p, q) > 90 then
                if empty(car) then erase(car) else api.free(car) end
                table.remove(later, i)
            end
        end
        local me = currentPed()
        if not me or not yes("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", me, false, false, false) then return end
        local ok, mine = native("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", me, false)
        if not ok or not mine or not vise.native.handle_valid(mine) then return end
        if not used[mine] then
            if usedCount >= 60 then
                table.clear(used)
                usedCount = 0
            end
            used[mine] = true
            usedCount += 1
        end
        if set.lapi and not road.stop and yes("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE", "h->b", mine) then
            queue = api.cars(me)
        end
    end)
    LPD_register_unload(function(reason)
        if reason ~= "shutdown" then clearAll() end
    end)
end
vise.log("[LPD 0600] Fichier des vehicules, depanneuse et lecteur de plaques prets")

-- LPD SINGLE VISE TICK

-- LPD PERFORMANCE GUARD 121 : mesure globale et echantillon 1/4.
-- Aucun saut automatique des gestionnaires : certains exigent chaque image.
local LPD_perf = {frames = 0, time = 0, total = 0, sampled = 0, phase = 0}

vise.on_tick(function(dt)
    local clock = vise.time.clock
    local first = clock()
    LPD_perf.phase = (LPD_perf.phase + 1) % 16
    local sample = LPD_perf.phase % 4 == math.floor(LPD_perf.phase / 4)
    LPD_frame.ped, LPD_frame.x = nil, nil

    for i, callback in ipairs(LPD_handlers) do
        if not LPD_tickErrors[i] and not (LPD_frame.pause and i ~= 13 and i ~= LPD_frame.diag) then
            local start = if sample then clock() else 0
            local ok, err = pcall(callback, dt)
            if sample then
                local spent = (clock() - start) * 1000
                local perf = LPD_perf[i]
                if not perf then
                    perf = {ms = 0, max = 0, calls = 0}
                    LPD_perf[i] = perf
                end
                perf.ms += spent
                perf.max = math.max(perf.max, spent)
                perf.calls += 1
            end
            if not ok then
                LPD_tickErrors[i] = true
                vise.log("[LPD TICK ERROR " .. tostring(i) .. "] " .. tostring(err))
            end
        end
    end

    LPD_perf.frames += 1
    LPD_perf.time += dt
    LPD_perf.total += (clock() - first) * 1000
    if sample then LPD_perf.sampled += 1 end
    if LPD_perf.time < 10 then return end

    local order = {}
    local sampled = math.max(1, LPD_perf.sampled)
    for i = 1, #LPD_handlers do
        local perf = LPD_perf[i]
        if perf and perf.calls > 0 then
            table.insert(order, {i = i, load = perf.ms / sampled, max = perf.max})
            perf.ms, perf.max, perf.calls = 0, 0, 0
        end
    end
    table.sort(order, function(a, b) return a.load > b.load end)
    local summary = {}
    for k = 1, math.min(4, #order) do
        table.insert(summary, string.format("#%d %.2f (max %.1f)", order[k].i, order[k].load, order[k].max))
    end
    vise.log(string.format("[LPD PERF] service=%s | %.0f images/s | mod %.3f ms par image | portes %.3f ms | %s",
        (if duty then "oui" else "non"), LPD_perf.frames / LPD_perf.time,
        LPD_perf.total / LPD_perf.frames, LPD_frame.learn / LPD_perf.frames, table.concat(summary, ", ")))
    vise.log(string.format("[LPD 121 PERF] %d/%d images echantillonnees; aucun saut automatique",
        LPD_perf.sampled, LPD_perf.frames))
    LPD_perf.frames, LPD_perf.time, LPD_perf.total, LPD_perf.sampled, LPD_frame.learn = 0, 0, 0, 0, 0
end)

vise.log("[LPD] Beta 1.4.7 Dispatch et remise des suspects")
vise.log("[LPD] Gestionnaires internes : " ..
    tostring(#LPD_handlers))
vise.log("[LPD] Gestionnaire VISE unique actif")

vise.log("[LPD 1411] Version active : 1.4.11")
