-- Banks, ATMs, targets and the bridge to the screen. The server decides everything; this only asks.
local labels = LocaleTable()
local isOpen, mode, atmScenario = false, nil, false
local locations, blips, zones, props = {}, {}, {}, {}
local atmModels = {}
for _, m in ipairs(Config.Atm.Models) do atmModels[#atmModels + 1] = joaat(m) end

local function notify(msg, kind) exports['rsg-core']:Notify({ description = msg, type = kind, icon = 'money' }) end

---------------------------------------------------------------- screen
-- Keeps push-to-talk working while the screen has the mouse: the game ignores every other control meanwhile.
local function holdControls()
    CreateThread(function()
        while isOpen do
            DisableAllControlActions(0)
            EnableControlAction(0, 249, true) -- push to talk
            if IsEntityDead(PlayerPedId()) then TriggerEvent('rsg-banking:client:close') end
            Wait(0)
        end
    end)
end

local function close()
    if not isOpen then return end
    isOpen = false
    SetNuiFocusKeepInput(false)
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'hide' })
    if atmScenario then ClearPedTasks(PlayerPedId()) atmScenario = false end
    if mode ~= 'creator' then CreateThread(function() Callback.await('close') end) end
    mode = nil
end
AddEventHandler('rsg-banking:client:close', close)

local function show(newMode, message)
    mode, isOpen = newMode, true
    message.action, message.labels = 'show', labels
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(true)
    holdControls()
    SendNUIMessage(message)
end

local function ready()
    local ped = PlayerPedId()
    return not isOpen and not IsEntityDead(ped) and not IsPedInAnyVehicle(ped, false) and not IsPauseMenuActive()
end

local opening = false
local function open(kind, key, coords)
    if opening or not ready() then return end
    opening = true
    local res = Callback.await('open', { kind = kind, key = key, x = coords and coords.x, y = coords and coords.y, z = coords and coords.z })
    opening = false
    if not res or not res.ok then return notify(L(res and res.err or 'err_generic'), 'error') end
    if kind == 'atm' and Config.Atm.Scenario then
        atmScenario = true
        TaskStartScenarioInPlace(PlayerPedId(), Config.Atm.Scenario, 0, true)
    end
    show(kind, { data = res })
end

-- Only these callbacks can be reached from the page. 'open' and 'close' are not among them.
local allowed = {
    deposit = true, withdraw = true, transfer = true, lookup = true, savingsIn = true, savingsOut = true, unlock = true, pinReset = true, pinSet = true,
    cardOrder = true, loanApply = true, loanPay = true, loanCancel = true, companyIn = true, companyOut = true, companyPay = true, bankBuy = true, bankSell = true,
    vaultIn = true, vaultOut = true, bankSettings = true, bankUpgrade = true, staffHire = true, staffFire = true, loanDecide = true, creatorAdd = true, creatorDelete = true,
}
RegisterNUICallback('rpc', function(data, cb)
    if not isOpen or type(data) ~= 'table' or not allowed[data.name] then return cb({ ok = false, err = 'err_generic' }) end
    cb(Callback.await(data.name, data.data) or { ok = false, err = 'err_generic' })
end)
RegisterNUICallback('close', function(_, cb) close() cb({}) end)
-- While a text box has the cursor the game gets no keys, so typing digits cannot use the hotbar.
RegisterNUICallback('typing', function(data, cb)
    cb({})
    if isOpen then SetNuiFocusKeepInput(not (data and data.on == true)) end
end)

---------------------------------------------------------------- in game creator
if Config.Creator.Command then
    RegisterCommand(Config.Creator.Command, function()
        if isOpen then return end
        local res = Callback.await('creatorOpen')
        if not res or not res.ok then return notify(L(res and res.err or 'err_generic'), 'error') end
        show('creator', { creator = res })
    end, false)
end

---------------------------------------------------------------- blips, props and targets
local function useTarget() return Config.UseTarget and GetResourceState('rsg-target') == 'started' end

local function removeBlips()
    for _, b in ipairs(blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    blips = {}
end
local function removeAll()
    removeBlips()
    if GetResourceState('rsg-target') == 'started' then
        for _, id in ipairs(zones) do exports['rsg-target']:removeZone(id) end
    end
    zones = {}
    for _, obj in pairs(props) do if DoesEntityExist(obj) then DeleteEntity(obj) end end
    props = {}
end

-- The name on the map of a branch with an owner.
local function named(label, owner)
    return Config.BlipOwner and owner and Config.BlipOwner:format(label, (owner:gsub('~', ''))) or label
end
local function addBlips()
    for _, l in ipairs(locations) do
        if l.blip then
            local b = AddBlipForCoord(l.x, l.y, l.z)
            SetBlipSprite(b, Config.Blip.sprite)
            SetBlipColour(b, Config.Blip.colour)
            SetBlipScale(b, l.type == 'atm' and Config.Blip.scale * 0.7 or Config.Blip.scale)
            SetBlipAsShortRange(b, true)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentSubstringPlayerName(l.type == 'atm' and L('atm') or named(L('blip_bank'), l.owner))
            EndTextCommandSetBlipName(b)
            blips[#blips + 1] = b
        end
    end
end

-- A cash machine that rsg-atmrobbery pulled out: it lies on the road and has no collision.
local function loose(ent) return GetEntityCollisionDisabled(ent) end

local function addZones()
    if not useTarget() then return end
    for _, l in ipairs(locations) do
        local atm = l.type == 'atm'
        if not atm or Config.Atm.Enabled then
            zones[#zones + 1] = exports['rsg-target']:addSphereZone({
                coords = vector3(l.x, l.y, l.z), radius = atm and 1.0 or Config.TargetRadius, name = 'rsg-banking:' .. l.key,
                options = { { name = 'bank_' .. l.key, label = L(atm and 'target_atm' or 'target_open'), icon = 'fa-solid fa-dollar-sign', distance = Config.InteractDistance + 1.0,
                    onSelect = function() CreateThread(function() open(atm and 'atm' or 'bank', l.key, vector3(l.x, l.y, l.z)) end) end } },
            })
        end
    end
    if Config.Atm.Enabled then
        exports['rsg-target']:addModel(Config.Atm.Models, { { name = 'bank_atm', label = L('target_atm'), icon = 'fa-solid fa-credit-card', distance = Config.InteractDistance,
            canInteract = function(ent) return not ent or not loose(ent) end,
            onSelect = function(d)
                if d.entity and DoesEntityExist(d.entity) then CreateThread(function() open('atm', nil, GetEntityCoords(d.entity)) end) end
            end } })
    end
end

local function rebuild()
    removeAll()
    addBlips()
    addZones()
end

RegisterNetEvent('rsg-banking:client:locations', function(list)
    locations = type(list) == 'table' and list or {}
    rebuild()
end)
RegisterNetEvent('rsg-banking:client:owner', function(key, owner)
    for _, l in ipairs(locations) do if l.key == key then l.owner = owner end end
    removeBlips()
    addBlips()
end)
AddEventHandler('onClientResourceStart', function(res) if res == 'rsg-target' then rebuild() end end)

CreateThread(function()
    Wait(500)
    local list = Callback.await('locations')
    if list then
        locations = list
        local t = 0
        while GetResourceState('rsg-target') ~= 'started' and t < 50 do Wait(100) t = t + 1 end
        rebuild()
    end
end)

-- ATM props placed with the creator are local objects, made while the player is near.
CreateThread(function()
    while true do
        Wait(2000)
        local pos = GetEntityCoords(PlayerPedId())
        for _, l in ipairs(locations) do
            if l.prop then
                local near = #(pos - vector3(l.x, l.y, l.z)) < 60.0
                if near and not props[l.key] then
                    local model = joaat(l.prop)
                    if IsModelInCdimage(model) then
                        RequestModel(model)
                        local n = 0
                        while not HasModelLoaded(model) and n < 50 do Wait(20) n = n + 1 end
                        if HasModelLoaded(model) then
                            local obj = CreateObjectNoOffset(model, l.x, l.y, l.z - 1.0, false, false, false)
                            SetEntityHeading(obj, ((l.heading or 0.0) + 180.0) % 360.0)
                            FreezeEntityPosition(obj, true)
                            SetModelAsNoLongerNeeded(model)
                            props[l.key] = obj
                        end
                    end
                elseif not near and props[l.key] then
                    if DoesEntityExist(props[l.key]) then DeleteEntity(props[l.key]) end
                    props[l.key] = nil
                end
            end
        end
    end
end)

-- Marker and E prompt, used when rsg-target is off.
local function prompt(text)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayHelp(0, false, true, -1)
end

CreateThread(function()
    local marker = Config.Marker
    local atmPos, nextScan = nil, 0
    while true do
        local wait = 1000
        if not isOpen and not useTarget() then
            local ped = PlayerPedId()
            if not IsEntityDead(ped) and not IsPedInAnyVehicle(ped, false) then
                local pos = GetEntityCoords(ped)
                local handled = false
                for _, l in ipairs(locations) do
                    local c = vector3(l.x, l.y, l.z)
                    local dist = #(pos - c)
                    if dist <= Config.MarkerDistance then
                        wait = 0
                        DrawMarker(marker.type, c.x, c.y, c.z + 0.3, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, marker.size, marker.size, marker.size,
                            marker.r, marker.g, marker.b, marker.a, true, false, 2, false, nil, nil, false)
                        if dist <= Config.InteractDistance and not handled then
                            handled = true
                            prompt(L(l.type == 'atm' and 'prompt_atm' or 'prompt'))
                            if IsControlJustPressed(0, Config.OpenKey) then open(l.type == 'atm' and 'atm' or 'bank', l.key, c) end
                        end
                    end
                end
                if Config.Atm.Enabled and not handled then
                    if GetGameTimer() > nextScan then
                        nextScan, atmPos = GetGameTimer() + 700, nil
                        for _, model in ipairs(atmModels) do
                            local obj = GetClosestObjectOfType(pos.x, pos.y, pos.z, Config.InteractDistance, model, false, false, false)
                            if obj ~= 0 and not loose(obj) then atmPos = GetEntityCoords(obj) break end
                        end
                    end
                    if atmPos then
                        wait = 0
                        prompt(L('prompt_atm'))
                        if IsControlJustPressed(0, Config.OpenKey) then open('atm', nil, atmPos) end
                    end
                end
            end
        end
        Wait(wait)
    end
end)

if Config.Command then
    RegisterCommand(Config.Command, function()
        local pos = GetEntityCoords(PlayerPedId())
        for _, l in ipairs(locations) do
            if l.type == 'bank' and #(pos - vector3(l.x, l.y, l.z)) <= Config.InteractDistance then return open('bank', l.key) end
        end
        notify(L('err_far'), 'error')
    end, false)
end

AddEventHandler('rsg-core:client:dataChanged', function(data) if not data then close() end end)
AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    if isOpen then SetNuiFocusKeepInput(false) SetNuiFocus(false, false) end
    if atmScenario then ClearPedTasks(PlayerPedId()) end
    removeAll()
end)
