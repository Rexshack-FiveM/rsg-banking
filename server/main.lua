-- Core of the bank: accounts, sessions, history, deposit, withdraw, transfers and savings.
-- The other server files add to the Bank table and register their actions through Bank.action.
local core = exports['rsg-core']
Bank = { sessions = {}, providers = {}, locations = {}, ready = false }
local sessions, busy, stamps, lookups = Bank.sessions, {}, {}, {}
local RES = GetCurrentResourceName()

local function fail(err) return { ok = false, err = err } end
Bank.fail = fail

function Bank.int(v, min, max)
    if type(v) == 'string' and v:match('^%d+$') then v = tonumber(v) end
    if type(v) ~= 'number' then return nil end
    local n = math.tointeger(v)
    if n and n >= min and n <= max then return n end
end

function Bank.text(v, max)
    if type(v) ~= 'string' then return nil end
    v = (v:gsub('%c', ' ')):match('^%s*(.-)%s*$')
    if v == '' or (utf8.len(v) or max + 1) > max then return nil end
    return v
end

function Bank.name(d)
    local ci = d.charinfo or {}
    return ((ci.firstname or '') .. ' ' .. (ci.lastname or '')):sub(1, 60)
end

function Bank.srcOf(cid)
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        if core:GetCitizenId(src) == cid then return src end
    end
end

function Bank.notify(src, key, kind, ...)
    core:Notify(src, { description = L(key, ...), type = kind or 'info', icon = 'money' })
end

function Bank.log(switch, event, src, title, level, fields)
    if switch == false then return end
    core:Log('banking', event, { src = src, title = title, level = level or 'info', fields = fields })
end

function Bank.flag(src, what)
    if GetResourceState('rsg-anticheat') == 'started' then exports['rsg-anticheat']:Flag(src, 'banking', what, 1) end
end

---------------------------------------------------------------- history
-- Every row is a movement on the character's account. kind 'deposit' and 'in' add, 'withdraw' and 'out' take.
function Bank.record(cid, kind, amount, label, detail, cash, bank)
    MySQL.insert('INSERT INTO rsg_banking_transactions (citizenid, kind, amount, cash_after, bank_after, created, label, detail) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        { cid, kind, amount, cash or 0, bank or 0, os.time(), (label or ''):sub(1, 40), (detail or ''):sub(1, 80) })
end

function Bank.recordFor(src, kind, amount, label, detail)
    local d = core:GetPlayerData(src)
    if d then Bank.record(d.citizenid, kind, amount, label, detail, d.money.cash, d.money.bank) end
end

-- Bank money moved by anything else (wages, shops, fines, the phone) shows in the history too.
AddEventHandler('rsg-core:server:moneyChanged', function(_, account, balance, change, reason, by, citizenid)
    if account ~= 'bank' or by == RES or not citizenid or change == 0 then return end
    local label = tostring(reason or 'other'):match('^(%a+)') or 'other'
    Bank.record(citizenid, change > 0 and 'in' or 'out', math.abs(change), label, by or '', 0, balance)
end)

---------------------------------------------------------------- accounts
local function newNumber()
    for _ = 1, 20 do
        local n = tostring(math.random(1, 9))
        for _ = 1, 7 do n = n .. math.random(0, 9) end
        if not MySQL.scalar.await('SELECT 1 FROM rsg_banking_accounts WHERE number = ?', { n }) then return n end
    end
end

-- The account row, made on first use.
function Bank.account(cid, name)
    local row = MySQL.single.await('SELECT * FROM rsg_banking_accounts WHERE citizenid = ?', { cid })
    if not row then
        local number = newNumber()
        if not number then return nil end
        MySQL.insert.await('INSERT IGNORE INTO rsg_banking_accounts (citizenid, number, name, score, created) VALUES (?, ?, ?, ?, ?)', { cid, number, name or '', Config.Credit.Start, os.time() })
        row = MySQL.single.await('SELECT * FROM rsg_banking_accounts WHERE citizenid = ?', { cid })
    elseif name and name ~= '' and row.name ~= name then
        MySQL.update('UPDATE rsg_banking_accounts SET name = ? WHERE citizenid = ?', { name, cid })
        row.name = name
    end
    return row
end

function Bank.score(cid, delta)
    MySQL.update.await('UPDATE rsg_banking_accounts SET score = LEAST(1000, GREATEST(0, score + ?)) WHERE citizenid = ?', { delta, cid })
end

-- Money that appears or disappears outside the cash and bank of a player (interest, a full vault), for the ledger of rsg-economy.
-- amount: negative when it is gone.
function Bank.ledger(cid, amount, reason)
    TriggerEvent('rsg-core:server:offlineMoneyChanged', cid or '', 'bank', amount, reason, RES)
end

---------------------------------------------------------------- money for someone who may be offline
local function queue(cid, amount, label, detail)
    return MySQL.insert.await('INSERT INTO rsg_banking_pending (citizenid, amount, label, detail, created) VALUES (?, ?, ?, ?, ?)',
        { cid, amount, label, (detail or ''):sub(1, 80), os.time() }) ~= nil
end

-- Returns true when the money is on its way (paid now, or waiting for their next login).
function Bank.send(cid, amount, label, detail)
    local src = Bank.srcOf(cid)
    if src and core:AddMoney(src, 'bank', amount, 'transfer:bank_' .. label) then
        Bank.recordFor(src, 'in', amount, label, detail)
        Bank.notify(src, 'received', 'success', amount)
        return true
    end
    return queue(cid, amount, label, detail)
end

local delivering = {}
function Bank.deliver(src, cid)
    if delivering[cid] then return end
    delivering[cid] = true
    local ok, err = pcall(function()
        for _, row in ipairs(MySQL.query.await('SELECT id, amount, label, detail FROM rsg_banking_pending WHERE citizenid = ?', { cid }) or {}) do
            if core:GetCitizenId(src) ~= cid then break end
            -- delete first: a row can only ever be paid once
            if MySQL.update.await('DELETE FROM rsg_banking_pending WHERE id = ?', { row.id }) == 1 then
                if core:GetCitizenId(src) == cid and core:AddMoney(src, 'bank', row.amount, 'transfer:bank_' .. row.label) then
                    Bank.recordFor(src, 'in', row.amount, row.label, row.detail)
                    Bank.notify(src, 'received', 'success', row.amount)
                else
                    queue(cid, row.amount, row.label, row.detail)
                end
            end
        end
    end)
    delivering[cid] = nil
    if not ok then print(('^1[rsg-banking] delivering money failed: %s^0'):format(tostring(err))) end
end

---------------------------------------------------------------- sessions
-- A session starts at a bank or an ATM. Every action checks the player is still there.
function Bank.near(src, coords, extra)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    return #(GetEntityCoords(ped) - coords) <= Config.InteractDistance + (extra or 2.0)
end

---------------------------------------------------------------- actions
-- Registers a callback that needs a session. opts: bankOnly, noAuth (works before the PIN), read (no cooldown).
function Bank.action(name, opts, fn)
    Callback.register(name, function(src, data)
        local s = sessions[src]
        local d = s and core:GetPlayerData(src)
        if not d or d.citizenid ~= s.cid then return fail('err_invalid') end
        if d.metadata.dead then return fail('err_dead') end
        if not Bank.near(src, s.coords, 2.5) then return fail('err_far') end
        if not opts.noAuth and not s.authed then return fail('err_locked') end
        if opts.bankOnly and s.mode ~= 'bank' then return fail('err_atm') end
        if busy[src] then return fail('err_wait') end
        if not opts.read then
            local now = GetGameTimer()
            if stamps[src] and now - stamps[src] < Config.Cooldown then return fail('err_wait') end
            stamps[src] = now
        end
        busy[src] = true
        local ok, res = pcall(fn, src, type(data) == 'table' and data or {}, s, d)
        busy[src] = nil
        if not ok then
            print(('^1[rsg-banking] %s failed: %s^0'):format(name, tostring(res)))
            return fail('err_generic')
        end
        return res
    end)
end

-- Other server code that moves a player's money (loan collection) takes the same lock.
function Bank.lock(src) if busy[src] then return false end busy[src] = true return true end
function Bank.unlock(src) busy[src] = nil end

-- Everything the screen shows. msg is a short confirmation.
function Bank.state(src, msg)
    local s = sessions[src]
    local d = s and core:GetPlayerData(src)
    if not d then return fail('err_invalid') end
    local out = { ok = true, mode = s.mode, label = s.label, msg = msg, locked = not s.authed, pinReset = Config.Pin.ResetFee }
    if not s.authed then return out end
    local acc = Bank.account(d.citizenid, Bank.name(d))
    if not acc then return fail('err_generic') end
    out.name, out.number = acc.name, acc.number
    out.cash, out.bank = d.money.cash or 0, d.money.bank or 0
    out.score, out.hasPin = acc.score, acc.pin ~= ''
    out.min, out.max = Config.MinAmount, Config.MaxAmount
    out.history = MySQL.query.await('SELECT kind, amount, label, detail, created FROM rsg_banking_transactions WHERE citizenid = ? ORDER BY id DESC LIMIT ?',
        { d.citizenid, s.mode == 'atm' and 8 or Config.HistoryRows }) or {}
    for _, provide in ipairs(Bank.providers) do provide(out, src, s, d, acc) end
    return out
end

---------------------------------------------------------------- chart
Bank.providers[#Bank.providers + 1] = function(out, _, s, d, acc)
    out.features = { transfers = Config.Transfers.Enabled, savings = Config.Savings.Enabled, noteLength = Config.Transfers.NoteLength }
    if s.mode ~= 'bank' then return end
    out.savings = tonumber(acc.savings) or 0
    out.interest = Config.Savings.InterestPercent
    local now, days = os.time(), Config.ChartDays
    local rows = MySQL.query.await('SELECT FLOOR((? - created) / 86400) AS ago, kind, SUM(amount) AS total FROM rsg_banking_transactions WHERE citizenid = ? AND created > ? GROUP BY ago, kind',
        { now, d.citizenid, now - days * 86400 }) or {}
    local chart = {}
    for i = 1, days do chart[i] = { inn = 0, out = 0 } end
    for _, r in ipairs(rows) do
        local i = days - (math.tointeger(tonumber(r.ago)) or 0)
        if chart[i] then
            local side = (r.kind == 'deposit' or r.kind == 'in') and 'inn' or 'out'
            chart[i][side] = chart[i][side] + (tonumber(r.total) or 0)
        end
    end
    out.chart = chart
end

---------------------------------------------------------------- deposit and withdraw
function Bank.amount(data)
    local amount = Bank.int(data.amount, 1, 2000000000)
    if not amount then return nil, 'err_amount' end
    if amount < Config.MinAmount then return nil, 'err_min' end
    if amount > Config.MaxAmount then return nil, 'err_max' end
    return amount
end

local function cashLog(src, event, title, amount, extra)
    if amount < Config.LogMin then return end
    local fields = { { name = 'Amount', value = '$' .. amount } }
    for _, f in ipairs(extra or {}) do fields[#fields + 1] = f end
    Bank.log(true, event, src, title, amount >= Config.LogAlert and 'alert' or 'success', fields)
end

-- Takes a fee from the bank account. It goes to the branch vault when the branch has an owner, else to the treasury.
function Bank.takeFee(src, fee, kind, owned)
    if not core:RemoveMoney(src, 'bank', fee, (owned and 'transfer:fee_' or 'fee:') .. kind) then return 0 end
    Bank.recordFor(src, 'out', fee, 'fee')
    if owned then Bank.toVault(owned.bank, fee) else Economy.Deposit(fee, kind .. ' fee') end
    return fee
end

Bank.action('deposit', {}, function(src, data, s, d)
    local amount, err = Bank.amount(data)
    if not amount then return fail(err) end
    if (d.money.cash or 0) < amount then return fail('err_cash') end
    if not core:RemoveMoney(src, 'cash', amount, 'transfer:bank_deposit') then return fail('err_generic') end
    if not core:AddMoney(src, 'bank', amount, 'transfer:bank_deposit') then
        core:AddMoney(src, 'cash', amount, 'transfer:bank_back')
        return fail('err_generic')
    end
    Bank.recordFor(src, 'deposit', amount, s.mode == 'atm' and 'atm' or 'counter')
    cashLog(src, 'deposit', 'Bank deposit', amount, { { name = 'At', value = s.label } })
    return Bank.state(src, L('deposited', amount))
end)

Bank.action('withdraw', {}, function(src, data, s, d)
    local amount, err = Bank.amount(data)
    if not amount then return fail(err) end
    if s.mode == 'atm' then
        local limit, daily = Bank.atmLimits(d.citizenid)
        if amount > limit then return fail('err_limit') end
        local used = MySQL.scalar.await("SELECT COALESCE(SUM(amount), 0) FROM rsg_banking_transactions WHERE citizenid = ? AND kind = 'withdraw' AND label = 'atm' AND created > ?",
            { d.citizenid, os.time() - 86400 })
        if (tonumber(used) or 0) + amount > daily then return fail('err_daily') end
    end
    -- A branch with an owner charges the owner's fee; otherwise the economy's withdrawal fee applies.
    local owned = s.mode == 'bank' and Bank.ownedBank(s.key) or nil
    local fee
    if owned then fee = owned.owner == d.citizenid and 0 or math.floor(amount * owned.withdraw_fee / 100)
    else fee = Economy.Fee('withdraw', amount) end
    local fresh = core:GetPlayerData(src)
    if not fresh or (fresh.money.bank or 0) < amount + fee then return fail('err_bank') end
    if not core:RemoveMoney(src, 'bank', amount, 'transfer:bank_withdraw') then return fail('err_generic') end
    if not core:AddMoney(src, 'cash', amount, 'transfer:bank_withdraw') then
        core:AddMoney(src, 'bank', amount, 'transfer:bank_back')
        return fail('err_generic')
    end
    Bank.recordFor(src, 'withdraw', amount, s.mode == 'atm' and 'atm' or 'counter')
    if fee > 0 then fee = Bank.takeFee(src, fee, 'withdraw', owned) end
    cashLog(src, 'withdraw', 'Bank withdrawal', amount, { { name = 'At', value = s.label }, { name = 'Fee', value = '$' .. fee } })
    return Bank.state(src, L('withdrawn', amount))
end)

---------------------------------------------------------------- transfers
local function digits(v) return type(v) == 'string' and (v:gsub('%D', '')) or '' end

Bank.action('transfer', { bankOnly = true }, function(src, data, _, d)
    if not Config.Transfers.Enabled then return fail('err_invalid') end
    local amount, err = Bank.amount(data)
    if not amount then return fail(err) end
    local number = digits(data.number)
    local note = Bank.text(data.note, Config.Transfers.NoteLength) or ''
    local target = #number == 8 and MySQL.single.await('SELECT citizenid, name FROM rsg_banking_accounts WHERE number = ?', { number })
    if not target then return fail('err_account') end
    if target.citizenid == d.citizenid then return fail('err_self') end
    local fee = Economy.Fee('transfer', amount)
    local fresh = core:GetPlayerData(src)
    if not fresh or (fresh.money.bank or 0) < amount + fee then return fail('err_bank') end
    if not core:RemoveMoney(src, 'bank', amount, 'transfer:bank_send') then return fail('err_bank') end
    local suffix = note ~= '' and (': ' .. note) or ''
    if not Bank.send(target.citizenid, amount, 'transfer', Bank.name(d) .. suffix) then
        core:PayCharacter(d.citizenid, 'bank', amount, 'transfer:bank_back')
        return fail('err_generic')
    end
    Bank.recordFor(src, 'out', amount, 'transfer', target.name .. suffix)
    if fee > 0 then fee = Bank.takeFee(src, fee, 'transfer') end
    cashLog(src, 'transfer', 'Bank transfer', amount, { { name = 'To', value = ('%s (%s)'):format(target.name, number) }, { name = 'Fee', value = '$' .. fee }, { name = 'Note', value = note ~= '' and note or '-' } })
    return Bank.state(src, L('sent', amount, target.name))
end)

-- Shows whose account a number is before money is sent.
Bank.action('lookup', { bankOnly = true, read = true }, function(src, data)
    local t = lookups[src] or { n = 0, at = os.time() }
    if os.time() - t.at >= 60 then t.n, t.at = 0, os.time() end
    t.n = t.n + 1
    lookups[src] = t
    if t.n > 20 then return fail('err_wait') end -- stops walking through account numbers
    local number = digits(data.number)
    local row = #number == 8 and MySQL.single.await('SELECT name FROM rsg_banking_accounts WHERE number = ?', { number })
    return { ok = true, holder = row and row.name or false }
end)

---------------------------------------------------------------- savings
Bank.action('savingsIn', { bankOnly = true }, function(src, data, _, d)
    if not Config.Savings.Enabled then return fail('err_invalid') end
    local amount, err = Bank.amount(data)
    if not amount then return fail(err) end
    if (d.money.bank or 0) < amount then return fail('err_bank') end
    Bank.account(d.citizenid, Bank.name(d))
    if not core:RemoveMoney(src, 'bank', amount, 'transfer:bank_savings') then return fail('err_bank') end
    if MySQL.update.await('UPDATE rsg_banking_accounts SET savings = savings + ? WHERE citizenid = ?', { amount, d.citizenid }) ~= 1 then
        core:PayCharacter(d.citizenid, 'bank', amount, 'transfer:bank_back')
        return fail('err_generic')
    end
    Bank.recordFor(src, 'out', amount, 'savings')
    cashLog(src, 'savings', 'Moved to savings', amount)
    return Bank.state(src, L('saved_in', amount))
end)

Bank.action('savingsOut', { bankOnly = true }, function(src, data, _, d)
    local amount, err = Bank.amount(data)
    if not amount then return fail(err) end
    if MySQL.update.await('UPDATE rsg_banking_accounts SET savings = savings - ? WHERE citizenid = ? AND savings >= ?', { amount, d.citizenid, amount }) ~= 1 then
        return fail('err_savings')
    end
    if not core:PayCharacter(d.citizenid, 'bank', amount, 'transfer:bank_savings') then
        MySQL.update.await('UPDATE rsg_banking_accounts SET savings = savings + ? WHERE citizenid = ?', { amount, d.citizenid })
        return fail('err_generic')
    end
    Bank.recordFor(src, 'in', amount, 'savings')
    cashLog(src, 'savings', 'Taken from savings', amount)
    return Bank.state(src, L('saved_out', amount))
end)

CreateThread(function()
    local cfg = Config.Savings
    if not cfg.Enabled or cfg.InterestPercent <= 0 then return end
    while true do
        Wait(math.max(5, cfg.IntervalMinutes) * 60000)
        for _, id in ipairs(GetPlayers()) do
            local src = tonumber(id)
            local cid = core:GetCitizenId(src)
            local savings = cid and tonumber(MySQL.scalar.await('SELECT savings FROM rsg_banking_accounts WHERE citizenid = ?', { cid }))
            local pay = savings and math.min(cfg.MaxInterest, math.floor(savings * cfg.InterestPercent / 100)) or 0
            if pay > 0 then
                MySQL.update.await('UPDATE rsg_banking_accounts SET savings = savings + ? WHERE citizenid = ?', { pay, cid })
                Bank.ledger(cid, pay, 'bank:interest')
                Bank.record(cid, 'in', pay, 'interest')
                Bank.notify(src, 'interest_paid', 'success', pay)
            end
        end
    end
end)

---------------------------------------------------------------- open and close
-- kind 'bank': key is a location. kind 'atm': key is a creator ATM, or the client reports the prop's position.
Callback.register('open', function(src, data)
    if not Bank.ready or type(data) ~= 'table' then return fail('err_generic') end
    local d = core:GetPlayerData(src)
    if not d then return fail('err_invalid') end
    if d.metadata.dead then return fail('err_dead') end
    local loc = type(data.key) == 'string' and Bank.locations[data.key] or nil
    local s
    if data.kind == 'atm' then
        if not Config.Atm.Enabled then return fail('err_invalid') end
        local c = loc and loc.type == 'atm' and loc.coords or nil
        if not c then
            local x, y, z = tonumber(data.x), tonumber(data.y), tonumber(data.z)
            if not (x and y and z) then return fail('err_invalid') end
            c = vector3(x, y, z)
        end
        if not Bank.near(src, c) then return fail('err_far') end
        local ok, err = Bank.atmAccess(src, d)
        if not ok then return fail(err) end
        s = { mode = 'atm', coords = c, label = L('atm') }
    else
        if not loc or loc.type ~= 'bank' then return fail('err_invalid') end
        if not Bank.near(src, loc.coords) then return fail('err_far') end
        s = { mode = 'bank', key = loc.key, coords = loc.coords, label = loc.label }
    end
    local acc = Bank.account(d.citizenid, Bank.name(d))
    if not acc then return fail('err_generic') end
    s.cid, s.authed = d.citizenid, acc.pin == ''
    sessions[src] = s
    Bank.deliver(src, d.citizenid)
    return Bank.state(src)
end)

Callback.register('close', function(src) sessions[src] = nil return { ok = true } end)

---------------------------------------------------------------- cleanup
local function forget(src) sessions[src], busy[src], stamps[src], lookups[src] = nil, nil, nil, nil end
AddEventHandler('playerDropped', function() forget(source) end)
AddEventHandler('rsg-core:server:playerUnloaded', forget)

AddEventHandler('rsg-core:server:playerLoaded', function(src, d)
    if not Bank.ready or not d then return end
    Bank.account(d.citizenid, Bank.name(d))
    Bank.deliver(src, d.citizenid)
end)

AddEventHandler('rsg-core:server:characterDeleted', function(cid)
    -- savings and money on its way go with the character
    local gone = tonumber(MySQL.scalar.await('SELECT COALESCE(SUM(savings), 0) FROM rsg_banking_accounts WHERE citizenid = ?', { cid })) or 0
    gone = gone + (tonumber(MySQL.scalar.await('SELECT COALESCE(SUM(amount), 0) FROM rsg_banking_pending WHERE citizenid = ?', { cid })) or 0)
    if gone > 0 then Bank.ledger(cid, -math.floor(gone), 'character:deleted') end
    local owed = tonumber(MySQL.scalar.await("SELECT COALESCE(SUM(total - paid), 0) FROM rsg_banking_loans WHERE citizenid = ? AND status IN ('active', 'defaulted')", { cid })) or 0
    if owed > 0 then
        Bank.log(Config.LogLoans, 'deleted_debt', nil, 'Character deleted with an unpaid loan', 'alert', { { name = 'Citizen ID', value = tostring(cid):sub(1, 12) }, { name = 'Owed', value = '$' .. owed } })
    end
    for _, t in ipairs({ 'transactions', 'accounts', 'pending', 'staff', 'loans' }) do
        MySQL.update('DELETE FROM rsg_banking_' .. t .. ' WHERE citizenid = ?', { cid })
    end
    Bank.releaseOwner(cid)
end)

---------------------------------------------------------------- database
CreateThread(function()
    local raw = LoadResourceFile(RES, 'sql/rsg-banking.sql')
    for statement in (raw or ''):gmatch('[^;]+') do
        if statement:find('%S') then MySQL.query.await(statement) end
    end
    -- columns added in 2.0.0 for servers that already have the table
    for _, c in ipairs({ { 'label', "VARCHAR(40) NOT NULL DEFAULT ''" }, { 'detail', "VARCHAR(80) NOT NULL DEFAULT ''" } }) do
        local has = MySQL.scalar.await('SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?', { 'rsg_banking_transactions', c[1] })
        if (tonumber(has) or 0) == 0 then MySQL.query.await('ALTER TABLE rsg_banking_transactions ADD COLUMN ' .. c[1] .. ' ' .. c[2]) end
    end
    MySQL.update('DELETE FROM rsg_banking_transactions WHERE created < ?', { os.time() - Config.HistoryKeepDays * 86400 })
    Bank.loadLocations()
    Bank.ready = true
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        local d = core:GetPlayerData(src)
        if d then Bank.account(d.citizenid, Bank.name(d)) Bank.deliver(src, d.citizenid) end
    end
end)
