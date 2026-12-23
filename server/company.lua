-- Company accounts: one per job, run by its bosses at a bank.
local core = exports['rsg-core']
local fail, C = Bank.fail, Config.Company

-- The grade that makes somebody the boss. nil: nobody is, as in a job with a single grade, where every worker would be one.
local function bossGrade(name)
    if C.BossGrade[name] ~= nil then return C.BossGrade[name] or nil end
    local job = (core:GetJobs() or {})[name]
    local top = 0
    for grade in pairs(job and job.grades or {}) do top = math.max(top, tonumber(grade) or 0) end
    return top > 0 and top or nil
end

-- The job the player is working, when they are its boss.
local function companyOf(src)
    if not C.Enabled then return nil end
    local job = core:GetJob(src)
    if not job or C.Excluded[job.name] then return nil end
    local boss = bossGrade(job.name)
    return boss and (job.grade or 0) >= boss and job or nil
end

local function balance(job) return tonumber(MySQL.scalar.await('SELECT balance FROM rsg_banking_company WHERE job = ?', { job })) or 0 end

local function add(job, amount)
    MySQL.query.await('INSERT INTO rsg_banking_company (job, balance) VALUES (?, ?) ON DUPLICATE KEY UPDATE balance = balance + VALUES(balance)', { job, amount })
end
local function take(job, amount)
    return MySQL.update.await('UPDATE rsg_banking_company SET balance = balance - ? WHERE job = ? AND balance >= ?', { amount, job, amount }) == 1
end
local function note(job, who, kind, amount, detail)
    MySQL.insert('INSERT INTO rsg_banking_company_log (job, name, kind, amount, detail, created) VALUES (?, ?, ?, ?, ?, ?)',
        { job, tostring(who):sub(1, 60), kind, amount, tostring(detail or ''):sub(1, 80), os.time() })
end

local function colleagues(src, job)
    local list = {}
    for _, id in ipairs(GetPlayers()) do
        local other = tonumber(id)
        local j = other ~= src and core:GetJob(other)
        if j and j.name == job then
            local d = core:GetPlayerData(other)
            if d then list[#list + 1] = { id = other, name = Bank.name(d), grade = j.grade } end
        end
    end
    return list
end

Bank.providers[#Bank.providers + 1] = function(out, src, s)
    local job = s.mode == 'bank' and companyOf(src)
    if not job then return end
    out.company = { label = job.label, balance = balance(job.name), staff = colleagues(src, job.name),
        log = MySQL.query.await('SELECT name, kind, amount, detail, created FROM rsg_banking_company_log WHERE job = ? ORDER BY id DESC LIMIT 25', { job.name }) or {} }
end

local function action(name, fn)
    Bank.action(name, { bankOnly = true }, function(src, data, _, d)
        local job = companyOf(src)
        if not job then
            Bank.flag(src, 'company action without being its boss')
            return fail('err_access')
        end
        local amount, err = Bank.amount(data)
        if not amount then return fail(err) end
        return fn(src, data, job, amount, d)
    end)
end

local function log(src, title, job, amount, extra)
    Bank.log(Config.LogCompany, 'company', src, title, amount >= Config.LogAlert and 'alert' or 'info',
        { { name = 'Company', value = job.label }, { name = 'Amount', value = '$' .. amount }, { name = 'Detail', value = extra or '-' } })
end

action('companyIn', function(src, _, job, amount, d)
    if (d.money.bank or 0) < amount or not core:RemoveMoney(src, 'bank', amount, 'transfer:company_in') then return fail('err_bank') end
    add(job.name, amount)
    Bank.recordFor(src, 'out', amount, 'company', job.label)
    note(job.name, Bank.name(d), 'in', amount)
    log(src, 'Company deposit', job, amount)
    return Bank.state(src, L('company_in', amount))
end)

action('companyOut', function(src, _, job, amount, d)
    if not take(job.name, amount) then return fail('err_company') end
    if not core:AddMoney(src, 'bank', amount, 'transfer:company_out') then add(job.name, amount) return fail('err_generic') end
    Bank.recordFor(src, 'in', amount, 'company', job.label)
    note(job.name, Bank.name(d), 'out', amount)
    log(src, 'Company withdrawal', job, amount)
    return Bank.state(src, L('company_out', amount))
end)

action('companyPay', function(src, data, job, amount, d)
    local target = Bank.int(data.id, 1, 65535)
    local tj = target and target ~= src and core:GetJob(target)
    local td = tj and tj.name == job.name and core:GetPlayerData(target)
    if not td then return fail('err_nobody') end
    if not take(job.name, amount) then return fail('err_company') end
    if not core:AddMoney(target, 'bank', amount, 'transfer:company_pay') then add(job.name, amount) return fail('err_generic') end
    Bank.recordFor(target, 'in', amount, 'salary', job.label)
    Bank.notify(target, 'received', 'success', amount)
    note(job.name, Bank.name(d), 'pay', amount, Bank.name(td))
    log(src, 'Company payment to staff', job, amount, Bank.name(td))
    return Bank.state(src, L('company_paid', amount, Bank.name(td)))
end)

-- For other server resources (bills, job pay, shops run by a job).
exports('GetCompanyBalance', function(job) return type(job) == 'string' and balance(job) or 0 end)
exports('AddCompanyMoney', function(job, amount, reason)
    amount = math.tointeger(amount)
    if type(job) ~= 'string' or not amount or amount < 1 then return false end
    add(job, amount)
    note(job, GetInvokingResource() or 'resource', 'in', amount, reason)
    return true
end)
exports('RemoveCompanyMoney', function(job, amount, reason)
    amount = math.tointeger(amount)
    if type(job) ~= 'string' or not amount or amount < 1 or not take(job, amount) then return false end
    note(job, GetInvokingResource() or 'resource', 'out', amount, reason)
    return true
end)
