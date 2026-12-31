-- Player owned banks: buying, the vault, fees and rates, upgrades, staff and loan requests.
local core = exports['rsg-core']
local fail, O = Bank.fail, Config.Owned
local owned = {} -- bank key -> row (kept in step with rsg_banking_banks; the vault is always read from the database)

function Bank.loadOwned()
    owned = {}
    for _, r in ipairs(MySQL.query.await('SELECT * FROM rsg_banking_banks') or {}) do owned[r.bank] = r end
end

function Bank.isOwned(key) return owned[key] ~= nil end
function Bank.ownerName(key) return O.Enabled and owned[key] and owned[key].owner_name or nil end
-- Everybody's map shows who owns the branch.
local function showOwner(key) TriggerClientEvent('rsg-banking:client:owner', -1, key, Bank.ownerName(key)) end

-- The owner record of a branch with a fresh vault figure, or nil.
function Bank.ownedBank(key)
    local r = O.Enabled and key and owned[key]
    if not r then return nil end
    r.vault = tonumber(MySQL.scalar.await('SELECT vault FROM rsg_banking_banks WHERE bank = ?', { key })) or 0
    return r
end

local function capacity(r) return O.Vault + r.up_vault * O.Upgrades.vault.add end
local function places(r) return O.MaxStaff + r.up_staff * O.Upgrades.staff.add end

-- Money earned by a branch. What the vault cannot hold goes to the treasury.
function Bank.toVault(key, amount)
    local r = Bank.ownedBank(key)
    -- the player paid with a 'transfer' reason: only what does not reach a vault leaves the players' money
    if not r then Bank.ledger('', -amount, 'fee:bank') Economy.Deposit(amount, 'bank earnings') return end
    local fits = math.max(0, math.min(amount, capacity(r) - r.vault))
    if fits > 0 and MySQL.update.await('UPDATE rsg_banking_banks SET vault = vault + ? WHERE bank = ?', { fits, key }) ~= 1 then fits = 0 end
    if amount > fits then Bank.ledger('', fits - amount, 'fee:bank') Economy.Deposit(amount - fits, 'bank vault full') end
end

local function roleOf(key, cid)
    local r = owned[key]
    if not r then return nil end
    if r.owner == cid then return 'owner' end
    return MySQL.scalar.await('SELECT role FROM rsg_banking_staff WHERE bank = ? AND citizenid = ?', { key, cid })
end

function Bank.tellStaff(key, msg, ...)
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        local cid = core:GetCitizenId(src)
        if cid and roleOf(key, cid) then Bank.notify(src, msg, 'info', ...) end
    end
end

local function release(key, deleted)
    owned[key] = nil
    showOwner(key)
    if not deleted then MySQL.update.await('DELETE FROM rsg_banking_banks WHERE bank = ?', { key }) end
    MySQL.update.await('DELETE FROM rsg_banking_staff WHERE bank = ?', { key })
    MySQL.update.await("UPDATE rsg_banking_loans SET status = 'rejected' WHERE bank = ? AND status = 'pending'", { key })
    MySQL.update.await("UPDATE rsg_banking_loans SET bank = '' WHERE bank = ?", { key }) -- running loans are repaid to nobody
end

function Bank.releaseOwner(cid)
    local keys = {}
    for key, r in pairs(owned) do if r.owner == cid then keys[#keys + 1] = key end end
    for _, key in ipairs(keys) do
        local r = Bank.ownedBank(key)
        if r and r.vault > 0 then Bank.ledger(cid, -math.floor(r.vault), 'character:deleted') end
        release(key)
    end
end

local function priceOf(loc) return loc.price and loc.price > 0 and loc.price or O.Price end

Bank.providers[#Bank.providers + 1] = function(out, _, s, d)
    if not O.Enabled or s.mode ~= 'bank' then return end
    local loc = Bank.locations[s.key]
    if not loc or not loc.ownable then return end
    local r = Bank.ownedBank(s.key)
    if not r then
        out.business = { forSale = true, price = priceOf(loc), sellBack = math.floor(priceOf(loc) * O.SellBack) }
        return
    end
    local role = roleOf(s.key, d.citizenid)
    local b = { owner = r.owner_name, fee = r.withdraw_fee }
    if role then
        b.role, b.vault, b.capacity, b.rate, b.auto = role, r.vault, capacity(r), r.rate_extra, r.auto_approve == 1
        b.maxFee, b.maxRate = O.MaxWithdrawFee, O.MaxRateExtra
        b.requests = MySQL.query.await("SELECT l.id, l.name, l.principal, l.total, l.terms, a.score FROM rsg_banking_loans l LEFT JOIN rsg_banking_accounts a ON a.citizenid = l.citizenid WHERE l.bank = ? AND l.status = 'pending' ORDER BY l.id", { s.key }) or {}
        b.lent = tonumber(MySQL.scalar.await("SELECT COALESCE(SUM(total - paid), 0) FROM rsg_banking_loans WHERE bank = ? AND status IN ('active', 'defaulted')", { s.key })) or 0
    end
    if role == 'owner' then
        b.staff = MySQL.query.await('SELECT citizenid, name, role FROM rsg_banking_staff WHERE bank = ? ORDER BY name', { s.key }) or {}
        b.places = places(r)
        b.sell = math.floor(r.price * O.SellBack)
        b.upgrades = {}
        for _, kind in ipairs({ 'vault', 'lending', 'staff' }) do
            local level = r['up_' .. kind]
            b.upgrades[#b.upgrades + 1] = { id = kind, level = level, max = #O.Upgrades[kind].prices, price = O.Upgrades[kind].prices[level + 1] }
        end
    end
    out.business = b
end

local function log(src, title, level, fields)
    Bank.log(Config.LogOwned, 'owned', src, title, level, fields)
end

local buying = {} -- citizenid -> true while a purchase is running
Bank.action('bankBuy', { bankOnly = true }, function(src, _, s, d)
    local loc = Bank.locations[s.key]
    if not O.Enabled or not loc or not loc.ownable or owned[s.key] then return fail('err_invalid') end
    if buying[d.citizenid] then return fail('err_wait') end
    local count = 0
    for _, r in pairs(owned) do if r.owner == d.citizenid then count = count + 1 end end
    if count >= O.MaxPerPlayer then return fail('err_owns') end
    local price = priceOf(loc)
    if (d.money.bank or 0) < price or not core:RemoveMoney(src, 'bank', price, 'shop:bank_purchase') then return fail('err_bank') end
    buying[d.citizenid] = true
    -- the primary key lets only one buyer win
    local ok, n = pcall(MySQL.update.await, 'INSERT IGNORE INTO rsg_banking_banks (bank, owner, owner_name, price) VALUES (?, ?, ?, ?)', { s.key, d.citizenid, Bank.name(d), price })
    buying[d.citizenid] = nil
    if not ok or n ~= 1 then
        if not core:PayCharacter(d.citizenid, 'bank', price, 'refund:bank_purchase') then Bank.send(d.citizenid, price, 'business', loc.label) end
        return fail('err_sold')
    end
    owned[s.key] = MySQL.single.await('SELECT * FROM rsg_banking_banks WHERE bank = ?', { s.key })
    showOwner(s.key)
    Bank.recordFor(src, 'out', price, 'business', loc.label)
    Economy.Collect(price, 'sales tax: bank purchase')
    log(src, 'Bank bought', 'alert', { { name = 'Bank', value = loc.label }, { name = 'Price', value = '$' .. price } })
    return Bank.state(src, L('bank_bought'))
end)

-- Actions for people who work at this branch.
local function action(name, roles, fn)
    Bank.action(name, { bankOnly = true }, function(src, data, s, d)
        local r = Bank.ownedBank(s.key)
        local role = r and roleOf(s.key, d.citizenid)
        if not role or not roles[role] then
            Bank.flag(src, 'bank management without the role')
            return fail('err_access')
        end
        return fn(src, data, s, d, r)
    end)
end
local OWNER, MANAGERS, STAFF = { owner = true }, { owner = true, manager = true }, { owner = true, manager = true, teller = true }

action('vaultIn', MANAGERS, function(src, data, s, d, r)
    local amount, err = Bank.amount(data)
    if not amount then return fail(err) end
    if r.vault + amount > capacity(r) then return fail('err_vault_full') end
    if (d.money.bank or 0) < amount or not core:RemoveMoney(src, 'bank', amount, 'transfer:vault_in') then return fail('err_bank') end
    if MySQL.update.await('UPDATE rsg_banking_banks SET vault = vault + ? WHERE bank = ?', { amount, s.key }) ~= 1 then
        core:PayCharacter(d.citizenid, 'bank', amount, 'transfer:vault_back') -- sold while this was running
        return fail('err_generic')
    end
    Bank.recordFor(src, 'out', amount, 'vault', s.label)
    log(src, 'Vault deposit', 'info', { { name = 'Bank', value = s.label }, { name = 'Amount', value = '$' .. amount } })
    return Bank.state(src, L('vault_in', amount))
end)

action('vaultOut', OWNER, function(src, data, s, d)
    local amount, err = Bank.amount(data)
    if not amount then return fail(err) end
    if MySQL.update.await('UPDATE rsg_banking_banks SET vault = vault - ? WHERE bank = ? AND vault >= ?', { amount, s.key, amount }) ~= 1 then return fail('err_vault') end
    if not core:PayCharacter(d.citizenid, 'bank', amount, 'transfer:vault_out') then
        MySQL.update.await('UPDATE rsg_banking_banks SET vault = vault + ? WHERE bank = ?', { amount, s.key })
        return fail('err_generic')
    end
    Bank.recordFor(src, 'in', amount, 'vault', s.label)
    log(src, 'Vault withdrawal', amount >= Config.LogAlert and 'alert' or 'info', { { name = 'Bank', value = s.label }, { name = 'Amount', value = '$' .. amount } })
    return Bank.state(src, L('vault_out', amount))
end)

action('bankSettings', MANAGERS, function(src, data, s, _, r)
    local fee, rate = tonumber(data.fee), Bank.int(data.rate, 0, O.MaxRateExtra)
    if not fee or fee ~= fee or fee < 0 or fee > O.MaxWithdrawFee or not rate then return fail('err_amount') end
    fee = math.floor(fee * 10 + 0.5) / 10
    local auto = data.auto == true and 1 or 0
    MySQL.update.await('UPDATE rsg_banking_banks SET withdraw_fee = ?, rate_extra = ?, auto_approve = ? WHERE bank = ?', { fee, rate, auto, s.key })
    r.withdraw_fee, r.rate_extra, r.auto_approve = fee, rate, auto
    log(src, 'Bank settings changed', 'info', { { name = 'Bank', value = s.label }, { name = 'Withdraw fee', value = fee .. '%' }, { name = 'Extra interest', value = rate .. '%' } })
    return Bank.state(src, L('saved'))
end)

action('bankUpgrade', OWNER, function(src, data, s, d, r)
    local kind = data.kind
    local up = type(kind) == 'string' and O.Upgrades[kind]
    if not up then return fail('err_invalid') end
    local price = up.prices[r['up_' .. kind] + 1]
    if not price then return fail('err_maxed') end
    if (d.money.bank or 0) < price or not core:RemoveMoney(src, 'bank', price, 'service:bank_upgrade') then return fail('err_bank') end
    MySQL.update.await('UPDATE rsg_banking_banks SET up_' .. kind .. ' = up_' .. kind .. ' + 1 WHERE bank = ?', { s.key }) -- kind is one of the config keys
    r['up_' .. kind] = r['up_' .. kind] + 1
    Bank.recordFor(src, 'out', price, 'business', s.label)
    Economy.Collect(price, 'sales tax: bank upgrade')
    log(src, 'Bank upgraded', 'info', { { name = 'Bank', value = s.label }, { name = 'Upgrade', value = kind }, { name = 'Price', value = '$' .. price } })
    return Bank.state(src, L('upgraded'))
end)

-- The new member has to be standing in the branch.
action('staffHire', OWNER, function(src, data, s, d, r)
    local target, role = Bank.int(data.id, 1, 65535), data.role
    if role ~= 'teller' and role ~= 'manager' then return fail('err_invalid') end
    local td = target and target ~= src and core:GetPlayerData(target)
    if not td or td.citizenid == d.citizenid or not Bank.near(target, s.coords, 10.0) then return fail('err_nobody') end
    local count = tonumber(MySQL.scalar.await('SELECT COUNT(*) FROM rsg_banking_staff WHERE bank = ? AND citizenid <> ?', { s.key, td.citizenid })) or 0
    if count >= places(r) then return fail('err_staff_full') end
    MySQL.query.await('INSERT INTO rsg_banking_staff (bank, citizenid, name, role) VALUES (?, ?, ?, ?) ON DUPLICATE KEY UPDATE role = VALUES(role), name = VALUES(name)',
        { s.key, td.citizenid, Bank.name(td), role })
    Bank.notify(target, 'hired', 'success', s.label)
    log(src, 'Bank staff hired', 'info', { { name = 'Bank', value = s.label }, { name = 'Name', value = Bank.name(td) }, { name = 'Role', value = role } })
    return Bank.state(src, L('saved'))
end)

action('staffFire', OWNER, function(src, data, s)
    if type(data.citizenid) ~= 'string' then return fail('err_invalid') end
    MySQL.update.await('DELETE FROM rsg_banking_staff WHERE bank = ? AND citizenid = ?', { s.key, data.citizenid })
    log(src, 'Bank staff removed', 'info', { { name = 'Bank', value = s.label }, { name = 'Citizen ID', value = data.citizenid:sub(1, 12) } })
    return Bank.state(src, L('saved'))
end)

action('loanDecide', STAFF, function(src, data, s, d)
    local id = Bank.int(data.id, 1, 2000000000)
    if not id then return fail('err_invalid') end
    -- staff cannot approve their own request
    if MySQL.scalar.await('SELECT 1 FROM rsg_banking_loans WHERE id = ? AND citizenid = ?', { id, d.citizenid }) then return fail('err_access') end
    local ok, err = Bank.decideLoan(id, s.key, data.approve == true)
    if not ok then return fail(err) end
    log(src, data.approve == true and 'Loan approved' or 'Loan rejected', 'info', { { name = 'Bank', value = s.label }, { name = 'Request', value = tostring(id) } })
    return Bank.state(src, L('saved'))
end)

action('bankSell', OWNER, function(src, _, s, d, r)
    local open = tonumber(MySQL.scalar.await("SELECT COUNT(*) FROM rsg_banking_loans WHERE bank = ? AND status IN ('pending', 'active')", { s.key })) or 0
    if open > 0 then return fail('err_open_loans') end
    -- delete only while the vault is still what is being paid out, so a deposit made meanwhile is never lost
    local vault = Bank.ownedBank(s.key).vault
    if MySQL.update.await('DELETE FROM rsg_banking_banks WHERE bank = ? AND owner = ? AND vault = ?', { s.key, d.citizenid, vault }) ~= 1 then return fail('err_wait') end
    local value = math.floor(r.price * O.SellBack)
    local back = value + vault
    release(s.key, true)
    if back > 0 then
        if value > 0 then Bank.ledger(d.citizenid, value, 'refund:bank_purchase') end -- the rest was in the vault already
        if core:AddMoney(src, 'bank', back, 'transfer:bank_sale') then Bank.recordFor(src, 'in', back, 'business', s.label)
        else Bank.send(d.citizenid, back, 'business', s.label) end
    end
    log(src, 'Bank sold', 'alert', { { name = 'Bank', value = s.label }, { name = 'Returned', value = '$' .. back } })
    return Bank.state(src, L('bank_sold', back))
end)
