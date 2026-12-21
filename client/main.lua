local labels = LocaleTable()
local isOpen = false
local blips = {}

local function notify(msg, kind, icon) exports['rsg-core']:Notify({ description = msg, type = kind, icon = icon }) end

---------------------------------------------------------------- blips
local function addBlips()
    for _, bank in ipairs(Config.Banks) do
        if bank.blip then
            local b = AddBlipForCoord(bank.coords.x, bank.coords.y, bank.coords.z)
            SetBlipSprite(b, Config.Blip.sprite)
            SetBlipColour(b, Config.Blip.colour)
            SetBlipScale(b, Config.Blip.scale)
            SetBlipAsShortRange(b, true)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentSubstringPlayerName(L('blip_bank'))
            EndTextCommandSetBlipName(b)
            blips[#blips + 1] = b
        end
    end
end

---------------------------------------------------------------- screen
-- Keeps push-to-talk working while the screen has the mouse: the game ignores every other control meanwhile.
local function holdControls()
    CreateThread(function()
        while isOpen do
            DisableAllControlActions(0)
            EnableControlAction(0, 249, true) -- push to talk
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
end

local function open()
    if isOpen then return end
    local res = Callback.await('open')
    if not res or not res.ok then
        notify(L(res and res.err or 'err_generic'), 'error')
        return
    end
    isOpen = true
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(true)
    holdControls()
    SendNUIMessage({ action = 'show', labels = labels, cash = res.cash, bank = res.bank, history = res.history, min = res.min, max = res.max })
end

RegisterNUICallback('close', function(_, cb) close() cb({}) end)

local function transact(name, data, cb)
    if not isOpen then return cb({ ok = false, err = 'err_generic' }) end
    local res = Callback.await(name, tonumber(data and data.amount))
    cb(res or { ok = false, err = 'err_generic' })
end
RegisterNUICallback('deposit', function(data, cb) transact('deposit', data, cb) end)
RegisterNUICallback('withdraw', function(data, cb) transact('withdraw', data, cb) end)

---------------------------------------------------------------- teller spots
local zones = {}
local function useTarget() return Config.UseTarget and GetResourceState('rsg-target') == 'started' end

local function registerTargets()
    if not useTarget() then return end
    for _, id in ipairs(zones) do exports['rsg-target']:removeZone(id) end
    zones = {}
    for i, bank in ipairs(Config.Banks) do
        zones[#zones + 1] = exports['rsg-target']:addSphereZone({
            coords = bank.coords, radius = Config.TargetRadius, name = 'rsg-banking:' .. i,
            options = { { name = 'bank_open', label = L('target_open'), icon = 'fa-solid fa-dollar-sign', distance = Config.InteractDistance + 1.0, onSelect = function() open() end } },
        })
    end
end

AddEventHandler('onClientResourceStart', function(res) if res == 'rsg-target' then registerTargets() end end)
CreateThread(function()
    local t = 0
    while GetResourceState('rsg-target') ~= 'started' and t < 100 do Wait(100) t = t + 1 end
    registerTargets()
end)

CreateThread(function()
    addBlips()
    local marker = Config.Marker
    while true do
        local wait = 1000
        if not isOpen and not useTarget() then
            local ped = PlayerPedId()
            if not IsEntityDead(ped) and not IsPedInAnyVehicle(ped, false) then
                local pos = GetEntityCoords(ped)
                for _, bank in ipairs(Config.Banks) do
                    local dist = #(pos - bank.coords)
                    if dist <= Config.MarkerDistance then
                        wait = 0
                        DrawMarker(marker.type, bank.coords.x, bank.coords.y, bank.coords.z + 0.3, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
                            marker.size, marker.size, marker.size, marker.r, marker.g, marker.b, marker.a, true, false, 2, false, nil, nil, false)
                        if dist <= Config.InteractDistance then
                            BeginTextCommandDisplayHelp('STRING')
                            AddTextComponentSubstringPlayerName(L('prompt'))
                            EndTextCommandDisplayHelp(0, false, true, -1)
                            if IsControlJustPressed(0, Config.OpenKey) then open() end
                        end
                    end
                end
            end
        else
            wait = 250
            -- The screen closes if the player dies.
            if IsEntityDead(PlayerPedId()) then close() end
        end
        Wait(wait)
    end
end)

if Config.Command then
    RegisterCommand(Config.Command, function() open() end, false)
end

AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    if isOpen then SetNuiFocusKeepInput(false) SetNuiFocus(false, false) end
    for _, b in ipairs(blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
end)
