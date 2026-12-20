local core = exports['rsg-core']
local stamps = {} -- src -> last transaction time (cleared on drop: Enhanced reuses server IDs)

local function fail(err) return { ok = false, err = err } end

-- Returns the player data, or nil and an error key.
local function ctx(src)
    local d = core:GetPlayerData(src)
    if not d then return nil, 'err_invalid' end
    if d.metadata and d.metadata.dead then return nil, 'err_dead' end
    return d
end

-- The player must really be standing at a bank (checked from the server-side position).
local function atBank(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    local c = GetEntityCoords(ped)
    local reach = Config.InteractDistance + 2.0
    for _, bank in ipairs(Config.Banks) do
        if #(c - bank.coords) <= reach then return true end
    end
    return false
end

local function ready(src)
    local now = GetGameTimer()
    if stamps[src] and now - stamps[src] < Config.Cooldown then return false end
    stamps[src] = now
    return true
end

local function history(cid)
    return MySQL.query.await('SELECT kind, amount, bank_after AS balance, created FROM rsg_banking_transactions WHERE citizenid = ? ORDER BY id DESC LIMIT ?',
        { cid, Config.HistoryRows }) or {}
end

local function balances(d) return d.money.cash or 0, d.money.bank or 0 end

---------------------------------------------------------------- callbacks
Callback.register('open', function(src)
    local d, err = ctx(src)
    if not d then return fail(err) end
    if not atBank(src) then return fail('err_far') end
    local cash, bank = balances(d)
    return { ok = true, cash = cash, bank = bank, history = history(d.citizenid), min = Config.MinAmount, max = Config.MaxAmount }
end)

-- kind is 'deposit' (cash -> bank) or 'withdraw' (bank -> cash).
local function move(src, kind, amount)
    local d, err = ctx(src)
    if not d then return fail(err) end
    if not atBank(src) then return fail('err_far') end
    amount = type(amount) == 'number' and math.tointeger(amount) or nil
    if not amount or amount < 1 then return fail('err_amount') end
    if amount < Config.MinAmount then return fail('err_min') end
    if amount > Config.MaxAmount then return fail('err_max') end
    if not ready(src) then return fail('err_wait') end

    local from, to = 'cash', 'bank'
    if kind == 'withdraw' then from, to = 'bank', 'cash' end
    -- Withdrawals may carry a fee (Economy fee 'withdraw', free by default). It is taken from the bank on top of the amount.
    local fee = kind == 'withdraw' and Economy.Fee('withdraw', amount) or 0
    if (d.money[from] or 0) < amount + fee then return fail(from == 'cash' and 'err_cash' or 'err_bank') end
    if not core:RemoveMoney(src, from, amount, 'transfer:bank_' .. kind) then return fail('err_generic') end
    if not core:AddMoney(src, to, amount, 'transfer:bank_' .. kind) then
        core:AddMoney(src, from, amount, 'refund:bank') -- put it back: nothing may be lost
        return fail('err_generic')
    end
    if fee > 0 and core:RemoveMoney(src, 'bank', fee, 'fee:withdraw') then Economy.Deposit(fee, 'withdraw fee') else fee = 0 end

    -- GetPlayerData returns a copy across resources, so read the balances again after the move.
    local fresh = core:GetPlayerData(src) or d
    local cash, bank = balances(fresh)
    MySQL.insert('INSERT INTO rsg_banking_transactions (citizenid, kind, amount, cash_after, bank_after, created) VALUES (?, ?, ?, ?, ?, ?)',
        { d.citizenid, kind, amount, cash, bank, os.time() })
    if amount >= Config.LogMin then
        core:Log('banking', kind, { src = src, title = kind == 'deposit' and 'Bank deposit' or 'Bank withdrawal', level = amount >= Config.LogAlert and 'alert' or 'success', fields = {
            { name = 'Amount', value = '$' .. amount }, { name = 'Fee', value = '$' .. fee }, { name = 'Cash after', value = '$' .. cash }, { name = 'Bank after', value = '$' .. bank } } })
    end
    return { ok = true, cash = cash, bank = bank, history = history(d.citizenid) }
end

Callback.register('deposit', function(src, amount) return move(src, 'deposit', amount) end)
Callback.register('withdraw', function(src, amount) return move(src, 'withdraw', amount) end)

AddEventHandler('playerDropped', function() stamps[source] = nil end)
AddEventHandler('rsg-core:server:playerUnloaded', function(src) stamps[src] = nil end)
AddEventHandler('rsg-core:server:characterDeleted', function(cid)
    MySQL.update('DELETE FROM rsg_banking_transactions WHERE citizenid = ?', { cid })
end)

---------------------------------------------------------------- database
CreateThread(function()
    local raw = LoadResourceFile(GetCurrentResourceName(), 'sql/rsg-banking.sql')
    for statement in (raw or ''):gmatch('[^;]+') do
        if statement:find('%S') then MySQL.query.await(statement) end
    end
    MySQL.update('DELETE FROM rsg_banking_transactions WHERE created < ?', { os.time() - Config.HistoryKeepDays * 86400 })
end)
