-- PIN and bank cards.
local core = exports['rsg-core']
local fail, C, P = Bank.fail, Config.Cards, Config.Pin
local tries = {} -- citizenid -> { n, wait }

local function inventory()
    if GetResourceState('rsg-inventory') ~= 'started' then return nil end
    return exports['rsg-inventory']
end
local function cardsOn() return C.Enabled and inventory() ~= nil end

local tierById = {}
for _, t in ipairs(C.Tiers) do tierById[t.id] = t end

local function hash(cid, pin)
    return MySQL.scalar.await('SELECT SHA2(?, 256)', { GetConvar('rsg_banking_pepper', '') .. ':' .. cid .. ':' .. pin })
end

local function validPin(v) return type(v) == 'string' and v:match('^%d%d%d%d$') ~= nil end

-- True when pin matches. Wrong guesses are counted per character, so relogging does not reset them.
local function check(cid, acc, pin)
    local t = tries[cid] or { n = 0, wait = 0 }
    tries[cid] = t
    if os.time() < t.wait then return false, 'err_pin_wait' end
    if validPin(pin) and hash(cid, pin) == acc.pin then t.n = 0 return true end
    t.n = t.n + 1
    if t.n >= P.MaxTries then t.n, t.wait = 0, os.time() + P.WaitSeconds end
    return false, 'err_pin'
end

-- Does the player carry the newest card of this account?
local function holdsCard(src, acc)
    local inv = inventory()
    if not inv or acc.card_serial == '' then return false end
    return #(inv:GetSlotsWithItem(src, C.Item, { serial = acc.card_serial }) or {}) > 0
end

function Bank.atmAccess(src, d)
    if not cardsOn() or not C.RequiredAtAtm then return true end
    local acc = Bank.account(d.citizenid, Bank.name(d))
    if not acc or not holdsCard(src, acc) then return false, 'err_card' end
    return true
end

function Bank.atmLimits(cid)
    local tier = MySQL.scalar.await('SELECT card_tier FROM rsg_banking_accounts WHERE citizenid = ?', { cid })
    local t = cardsOn() and C.RequiredAtAtm and tierById[tier]
    if t then return t.limit, t.daily end
    return Config.Atm.Limit, Config.Atm.Daily
end

Bank.providers[#Bank.providers + 1] = function(out, src, s, d, acc)
    if s.mode == 'atm' then out.limit, out.daily = Bank.atmLimits(d.citizenid) end
    if not cardsOn() then return end
    out.card = { tier = acc.card_tier ~= '' and acc.card_tier or nil, design = acc.card_design, held = holdsCard(src, acc) }
    if s.mode == 'bank' then
        out.tiers, out.designs = {}, C.Designs
        for i, t in ipairs(C.Tiers) do out.tiers[i] = { id = t.id, price = t.price, score = t.score, limit = t.limit, daily = t.daily } end
    end
end

Bank.action('unlock', { noAuth = true }, function(src, data, s, d)
    local acc = Bank.account(d.citizenid, Bank.name(d))
    local ok, err = check(d.citizenid, acc, data.pin)
    if not ok then return fail(err) end
    s.authed = true
    return Bank.state(src)
end)

-- A forgotten PIN is reset in person at a bank, for a fee.
Bank.action('pinReset', { noAuth = true, bankOnly = true }, function(src, _, s, d)
    if s.authed then return fail('err_invalid') end
    if P.ResetFee > 0 then
        if (d.money.bank or 0) < P.ResetFee or not core:RemoveMoney(src, 'bank', P.ResetFee, 'fee:pin') then return fail('err_bank') end
        Bank.recordFor(src, 'out', P.ResetFee, 'fee')
        Economy.Deposit(P.ResetFee, 'pin reset fee')
    end
    MySQL.update.await("UPDATE rsg_banking_accounts SET pin = '' WHERE citizenid = ?", { d.citizenid })
    s.authed, tries[d.citizenid] = true, nil
    Bank.log(Config.LogCards, 'pin', src, 'PIN reset at a bank', 'warn')
    return Bank.state(src, L('pin_removed'))
end)

-- new = '' removes the PIN.
Bank.action('pinSet', { bankOnly = true }, function(src, data, _, d)
    local acc = Bank.account(d.citizenid, Bank.name(d))
    if acc.pin ~= '' then
        local ok, err = check(d.citizenid, acc, data.old)
        if not ok then return fail(err) end
    end
    local value = ''
    if data.new ~= '' then
        if not validPin(data.new) then return fail('err_pin_format') end
        value = hash(d.citizenid, data.new)
    end
    MySQL.update.await('UPDATE rsg_banking_accounts SET pin = ? WHERE citizenid = ?', { value, d.citizenid })
    Bank.log(Config.LogCards, 'pin', src, value == '' and 'PIN removed' or 'PIN set', 'info')
    return Bank.state(src, L(value == '' and 'pin_removed' or 'pin_saved'))
end)

local function serial()
    local chars, s = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789', ''
    for _ = 1, 12 do local i = math.random(#chars) s = s .. chars:sub(i, i) end
    return s
end

-- Orders a card (or a replacement, or another tier). The old card stops working. A PIN is needed.
Bank.action('cardOrder', { bankOnly = true }, function(src, data, _, d)
    local inv = cardsOn() and inventory()
    if not inv then return fail('err_invalid') end
    local tier = type(data.tier) == 'string' and tierById[data.tier]
    local design = Bank.int(data.design, 1, C.Designs)
    if not tier or not design then return fail('err_invalid') end
    local acc = Bank.account(d.citizenid, Bank.name(d))
    if acc.pin == '' then return fail('err_pin_first') end
    if acc.score < tier.score then return fail('err_score') end
    if (d.money.bank or 0) < tier.price then return fail('err_bank') end
    local id = serial()
    if not inv:CanCarryItem(src, C.Item, 1) then return fail('err_inventory') end
    if tier.price > 0 and not core:RemoveMoney(src, 'bank', tier.price, 'service:bankcard') then return fail('err_bank') end
    if not inv:AddItem(src, C.Item, 1, { serial = id, number = acc.number, holder = acc.name, tier = tier.id }) then
        if tier.price > 0 then core:AddMoney(src, 'bank', tier.price, 'refund:bankcard') end
        return fail('err_inventory')
    end
    MySQL.update.await('UPDATE rsg_banking_accounts SET card_serial = ?, card_tier = ?, card_design = ? WHERE citizenid = ?', { id, tier.id, design, d.citizenid })
    if tier.price > 0 then
        Bank.recordFor(src, 'out', tier.price, 'card')
        Economy.Collect(tier.price, 'sales tax: bank card')
    end
    Bank.log(Config.LogCards, 'card', src, 'Bank card issued', 'info', { { name = 'Tier', value = tier.id }, { name = 'Price', value = '$' .. tier.price } })
    return Bank.state(src, L('card_issued'))
end)

-- The card item is created the first time the resource runs.
CreateThread(function()
    if not C.Enabled then return end
    local t = 0
    while GetResourceState('rsg-inventory') ~= 'started' and t < 100 do Wait(200) t = t + 1 end
    if GetResourceState('rsg-inventory') ~= 'started' then return end
    Wait(2000)
    local ok, row = pcall(MySQL.scalar.await, 'SELECT name FROM rsg_items WHERE name = ?', { C.Item })
    if ok and not row then
        exports['rsg-inventory']:AddItemDefinition(C.Item, { label = 'Bank card', weight = 5, stack = 1, category = 'valuable', description = 'Needed at cash machines. Only the newest card of an account works.' })
    end
end)
