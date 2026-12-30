-- Loans and the credit score. A loan from a branch with an owner is paid out of its vault and repaid into it.
local core = exports['rsg-core']
local fail, LC = Bank.fail, Config.Loans
local HOUR = 3600

local function limitFor(score, owned)
    local max = 0
    for _, l in ipairs(LC.Limits) do if score >= l.score and l.max > max then max = l.max end end
    if owned then max = math.floor(max * (1 + owned.up_lending * Config.Owned.Upgrades.lending.add)) end
    return max
end

local function quote(amount, term, extra)
    local instalment = math.ceil(math.ceil(amount * (100 + term.rate + (extra or 0)) / 100) / term.n)
    return instalment, instalment * term.n
end

-- What is still owed, and what it costs to clear it now (part of the unearned interest is forgiven).
local function owing(r)
    local left = math.max(0, r.total - r.paid)
    local unearned = math.floor((r.total - r.principal) * left / math.max(1, r.total))
    return left, left - math.floor(unearned * LC.SettleDiscount / 100)
end

local function current(cid)
    return MySQL.single.await("SELECT * FROM rsg_banking_loans WHERE citizenid = ? AND status IN ('pending', 'active', 'defaulted') ORDER BY id DESC LIMIT 1", { cid })
end

Bank.providers[#Bank.providers + 1] = function(out, _, s, d, acc)
    if not LC.Enabled or s.mode ~= 'bank' then return end
    local owned = Bank.ownedBank(s.key)
    local r = current(d.citizenid)
    local wait = math.max(0, (tonumber(acc.created) or 0) + LC.MinAccountHours * HOUR - os.time())
    local info = { wait = wait > 0 and math.ceil(wait / HOUR) or nil, min = LC.Min, max = limitFor(acc.score, owned), own = owned and owned.owner == d.citizenid or false, terms = {}, hours = LC.IntervalHours }
    for i, t in ipairs(LC.Terms) do info.terms[i] = { n = t.n, rate = t.rate + (owned and owned.rate_extra or 0) } end
    if r then
        local left, settle = owing(r)
        if r.status == 'defaulted' then settle = left end -- no discount for a loan in default
        info.current = { status = r.status, principal = r.principal, total = r.total, paid = r.paid, instalment = math.min(r.instalment, left), left = left, settle = settle,
            missed = r.missed, nextIn = r.status == 'active' and math.max(0, r.next_due - os.time()) or nil }
    end
    if GetResourceState('rsg-housing') == 'started' then
        local ok, list = pcall(function() return exports['rsg-housing']:GetMortgages(d.citizenid) end)
        if ok and list and #list > 0 then info.mortgages = list end
    end
    out.loan = info
end

-- For mortgages (rsg-housing). The score, with an account made when there is none yet.
exports('GetCreditScore', function(cid)
    local acc = type(cid) == 'string' and Bank.account(cid)
    return acc and tonumber(acc.score) or nil
end)
-- what: a name from Config.Credit: OnTime, PaidOff, Missed or Default.
exports('ChangeCredit', function(cid, what)
    local delta = what ~= 'Start' and Config.Credit[what]
    if type(cid) ~= 'string' or not delta then return false end
    Bank.score(cid, delta)
    return true
end)

Bank.action('loanApply', { bankOnly = true }, function(src, data, s, d)
    if not LC.Enabled then return fail('err_invalid') end
    local amount, term = Bank.int(data.amount, 1, 2000000000), LC.Terms[Bank.int(data.term, 1, #LC.Terms) or 0]
    if not amount or not term then return fail('err_amount') end
    local acc = Bank.account(d.citizenid, Bank.name(d))
    local owned = Bank.ownedBank(s.key)
    if owned and owned.owner == d.citizenid then return fail('err_own_bank') end
    if current(d.citizenid) then return fail('err_has_loan') end
    if os.time() - (tonumber(acc.created) or 0) < LC.MinAccountHours * HOUR then return fail('err_new_account') end
    if amount < LC.Min then return fail('err_min') end
    if amount > limitFor(acc.score, owned) then return fail('err_loan_limit') end
    if owned and owned.vault < amount then return fail('err_vault') end
    local instalment, total = quote(amount, term, owned and owned.rate_extra)
    local now = os.time()
    local status = owned and 'pending' or 'active'
    local id = MySQL.insert.await('INSERT INTO rsg_banking_loans (citizenid, name, bank, principal, total, instalment, terms, next_due, status, created) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        { d.citizenid, Bank.name(d), owned and s.key or '', amount, total, instalment, term.n, now + LC.IntervalHours * HOUR, status, now })
    if not id then return fail('err_generic') end
    Bank.log(Config.LogLoans, 'loan', src, owned and 'Loan requested' or 'Loan paid out', amount >= Config.LogAlert and 'alert' or 'info',
        { { name = 'Amount', value = '$' .. amount }, { name = 'To repay', value = '$' .. total }, { name = 'Bank', value = s.label } })
    if not owned then
        if not core:PayCharacter(d.citizenid, 'bank', amount, 'loan:disburse') then
            MySQL.update.await('DELETE FROM rsg_banking_loans WHERE id = ?', { id })
            return fail('err_generic')
        end
        Bank.recordFor(src, 'in', amount, 'loan')
        return Bank.state(src, L('loan_paid_out', amount))
    end
    if owned.auto_approve == 1 and Bank.decideLoan(id, s.key, true) then return Bank.state(src, L('loan_paid_out', amount)) end
    Bank.tellStaff(s.key, 'loan_request', Bank.name(d), amount)
    return Bank.state(src, L('loan_sent'))
end)

-- Approve or reject a request at an owned branch. Returns true, or false and an error key.
function Bank.decideLoan(id, bank, approve)
    local r = MySQL.single.await("SELECT * FROM rsg_banking_loans WHERE id = ? AND bank = ? AND status = 'pending'", { id, bank })
    if not r then return false, 'err_no_loan' end
    if not approve then
        if MySQL.update.await("UPDATE rsg_banking_loans SET status = 'rejected' WHERE id = ? AND status = 'pending'", { id }) ~= 1 then return false, 'err_no_loan' end
        local src = Bank.srcOf(r.citizenid)
        if src then Bank.notify(src, 'loan_rejected', 'warn') end
        return true
    end
    -- claim the request first, then the money: two clicks can never pay twice
    if MySQL.update.await("UPDATE rsg_banking_loans SET status = 'active', next_due = ?, created = ? WHERE id = ? AND status = 'pending'",
        { os.time() + LC.IntervalHours * HOUR, os.time(), id }) ~= 1 then return false, 'err_no_loan' end
    if MySQL.update.await('UPDATE rsg_banking_banks SET vault = vault - ? WHERE bank = ? AND vault >= ?', { r.principal, bank, r.principal }) ~= 1 then
        MySQL.update.await("UPDATE rsg_banking_loans SET status = 'pending' WHERE id = ?", { id })
        return false, 'err_vault'
    end
    if not Bank.send(r.citizenid, r.principal, 'loan', '') then
        MySQL.update.await('UPDATE rsg_banking_banks SET vault = vault + ? WHERE bank = ?', { r.principal, bank })
        MySQL.update.await("UPDATE rsg_banking_loans SET status = 'pending' WHERE id = ?", { id })
        return false, 'err_generic'
    end
    return true
end

-- Takes a payment off a loan. part leaves the account, credit is how much of the debt it clears.
-- timed: taken by the instalment timer on its date (this is what earns credit score).
local function apply(src, r, part, credit, timed)
    local d = core:GetPlayerData(src)
    local vault = r.bank ~= '' and Bank.isOwned(r.bank) -- repaid into the vault: that money only moves
    if not d or (d.money.bank or 0) < part or not core:RemoveMoney(src, 'bank', part, vault and 'transfer:loan_repayment' or 'loan:repayment') then return false end
    Bank.recordFor(src, 'out', part, 'repay')
    local paid = math.min(r.total, r.paid + credit)
    local done = paid >= r.total
    local interval = LC.IntervalHours * HOUR
    local due = done and 0 or (timed and math.max(r.next_due + interval, os.time() + math.floor(interval / 2)) or r.next_due + interval)
    local status = done and 'paid' or r.status
    MySQL.update.await('UPDATE rsg_banking_loans SET paid = ?, missed = 0, next_due = ?, status = ? WHERE id = ?', { paid, due, status, r.id })
    if vault then Bank.toVault(r.bank, part) end
    if r.status == 'active' then
        if timed and r.missed == 0 then Bank.score(r.citizenid, Config.Credit.OnTime) end
        -- the bonus is only for loans that ran for a while, so borrowing and repaying at once earns nothing
        if done and os.time() - r.created >= interval then Bank.score(r.citizenid, Config.Credit.PaidOff) end
    end
    if done then Bank.notify(src, 'loan_done', 'success') end
    return true
end

Bank.action('loanPay', { bankOnly = true }, function(src, data, _, d)
    local r = current(d.citizenid)
    if not r or r.status == 'pending' then return fail('err_no_loan') end
    local left, settle = owing(r)
    if r.status == 'defaulted' then settle = left end
    local all = data.all == true or r.status == 'defaulted'
    local part = all and settle or math.min(r.instalment, left)
    if not apply(src, r, part, all and left or part, false) then return fail('err_bank') end
    Bank.log(Config.LogLoans, 'repay', src, 'Loan repayment', 'info', { { name = 'Paid', value = '$' .. part }, { name = 'Kind', value = all and 'whole loan' or 'one instalment' } })
    return Bank.state(src, L('loan_repaid', part))
end)

Bank.action('loanCancel', { bankOnly = true }, function(src, _, _, d)
    if MySQL.update.await("DELETE FROM rsg_banking_loans WHERE citizenid = ? AND status = 'pending'", { d.citizenid }) == 0 then return fail('err_no_loan') end
    return Bank.state(src, L('loan_cancelled'))
end)

local function collect()
    local due = MySQL.query.await("SELECT id, citizenid FROM rsg_banking_loans WHERE status = 'active' AND next_due <= ?", { os.time() }) or {}
    for _, r in ipairs(due) do
        local src = Bank.srcOf(r.citizenid)
        local d = src and core:GetPlayerData(src)
        if d and not d.metadata.dead and Bank.lock(src) then
            local ok, err = pcall(function()
                -- read again under the lock: the player may have just paid
                local row = MySQL.single.await("SELECT * FROM rsg_banking_loans WHERE id = ? AND status = 'active' AND next_due <= ?", { r.id, os.time() })
                if not row or core:GetCitizenId(src) ~= row.citizenid then return end
                local part = math.min(row.instalment, row.total - row.paid)
                if apply(src, row, part, part, true) then return end
                local missed = row.missed + 1
                if missed >= LC.MaxMissed then
                    MySQL.update.await("UPDATE rsg_banking_loans SET status = 'defaulted', missed = ? WHERE id = ?", { missed, row.id })
                    Bank.score(row.citizenid, Config.Credit.Default)
                    Bank.notify(src, 'loan_default', 'error')
                    Bank.log(Config.LogLoans, 'default', src, 'Loan defaulted', 'alert', { { name = 'Still owed', value = '$' .. (row.total - row.paid) } })
                else
                    MySQL.update.await('UPDATE rsg_banking_loans SET missed = ?, next_due = ? WHERE id = ?', { missed, os.time() + LC.RetryHours * HOUR, row.id })
                    Bank.score(row.citizenid, Config.Credit.Missed)
                    Bank.notify(src, 'loan_missed', 'warn', part, missed, LC.MaxMissed)
                end
            end)
            Bank.unlock(src)
            if not ok then print(('^1[rsg-banking] loan collection failed: %s^0'):format(tostring(err))) end
        end
    end
end

CreateThread(function()
    if not LC.Enabled then return end
    while not Bank.ready do Wait(500) end
    while true do
        Wait(60000)
        local ok, err = pcall(collect)
        if not ok then print(('^1[rsg-banking] loan check failed: %s^0'):format(tostring(err))) end
    end
end)
