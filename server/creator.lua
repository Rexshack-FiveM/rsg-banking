-- Bank and ATM locations: the config ones plus those admins make in game with /bankcreator.
local core = exports['rsg-core']
local fail, C = Bank.fail, Config.Creator

local function fromConfig()
    for i, b in ipairs(Config.Banks) do
        local key = b.id or ('cfg' .. i)
        Bank.locations[key] = { key = key, type = 'bank', label = b.name, coords = b.coords, blip = b.blip == true, ownable = b.ownable == true, price = 0, fixed = true }
    end
end

local function fromRow(r)
    local key = 'db' .. r.id
    Bank.locations[key] = { key = key, id = r.id, type = r.type, label = r.label, coords = vector3(r.x + 0.0, r.y + 0.0, r.z + 0.0), heading = r.heading,
        blip = r.blip == 1 or r.blip == true, prop = r.prop ~= '' and r.prop or nil, ownable = r.type == 'bank' and (r.ownable == 1 or r.ownable == true), price = r.price }
end

function Bank.loadLocations()
    Bank.locations = {}
    fromConfig()
    for _, r in ipairs(MySQL.query.await('SELECT * FROM rsg_banking_locations') or {}) do fromRow(r) end
    Bank.loadOwned()
end

local function list()
    local out = {}
    for _, l in pairs(Bank.locations) do
        out[#out + 1] = { key = l.key, type = l.type, label = l.label, x = l.coords.x, y = l.coords.y, z = l.coords.z, heading = l.heading, blip = l.blip, prop = l.prop,
            ownable = l.ownable, price = l.price, fixed = l.fixed }
    end
    table.sort(out, function(a, b) return a.label < b.label end)
    return out
end

local function publish() TriggerClientEvent('rsg-banking:client:locations', -1, list()) end

Callback.register('locations', function()
    for _ = 1, 100 do
        if Bank.ready then break end
        Wait(100)
    end
    return list()
end)

local function staff(src) return IsPlayerAceAllowed(src, C.Ace) end

Callback.register('creatorOpen', function(src)
    if not staff(src) then return fail('err_access') end
    return { ok = true, list = list(), props = C.Props, price = Config.Owned.Price }
end)

local last = {}
AddEventHandler('playerDropped', function() last[source] = nil end)
AddEventHandler('rsg-core:server:playerUnloaded', function(src) last[src] = nil end)
local function ready(src)
    local now = GetGameTimer()
    if last[src] and now - last[src] < 800 then return false end
    last[src] = now
    return true
end

-- The position is always the admin's own, read on the server.
Callback.register('creatorAdd', function(src, data)
    if not staff(src) then
        Bank.flag(src, 'bank creator without permission')
        return fail('err_access')
    end
    if type(data) ~= 'table' or (data.type ~= 'bank' and data.type ~= 'atm') then return fail('err_invalid') end
    if not ready(src) then return fail('err_wait') end
    local label = Bank.text(data.label, 40)
    if not label then return fail('err_label') end
    local count = tonumber(MySQL.scalar.await('SELECT COUNT(*) FROM rsg_banking_locations')) or 0
    if count >= C.MaxLocations then return fail('err_too_many') end
    local prop = ''
    if data.type == 'atm' and type(data.prop) == 'string' then
        for _, p in ipairs(C.Props) do if p == data.prop then prop = p end end
    end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return fail('err_generic') end
    local c, h = GetEntityCoords(ped), GetEntityHeading(ped)
    local ownable = data.type == 'bank' and data.ownable == true
    local price = ownable and Bank.int(data.price, 0, 100000000) or 0
    local row = { type = data.type, label = label, x = c.x, y = c.y, z = c.z, heading = h, blip = data.blip == true and 1 or 0, prop = prop, ownable = ownable and 1 or 0, price = price }
    row.id = MySQL.insert.await('INSERT INTO rsg_banking_locations (type, label, x, y, z, heading, blip, prop, ownable, price) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        { row.type, row.label, row.x, row.y, row.z, row.heading, row.blip, row.prop, row.ownable, row.price })
    if not row.id then return fail('err_generic') end
    fromRow(row)
    publish()
    Bank.log(Config.LogCreator, 'creator', src, 'Bank location created', 'admin', { { name = 'Type', value = data.type }, { name = 'Label', value = label } })
    return { ok = true, list = list() }
end)

Callback.register('creatorDelete', function(src, data)
    if not staff(src) then return fail('err_access') end
    local loc = type(data) == 'table' and type(data.key) == 'string' and Bank.locations[data.key]
    if not loc or loc.fixed then return fail('err_fixed') end
    if Bank.isOwned(loc.key) then return fail('err_owned') end
    MySQL.update.await('DELETE FROM rsg_banking_locations WHERE id = ?', { loc.id })
    Bank.locations[loc.key] = nil
    publish()
    Bank.log(Config.LogCreator, 'creator', src, 'Bank location deleted', 'admin', { { name = 'Label', value = loc.label } })
    return { ok = true, list = list() }
end)
