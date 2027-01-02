Config = {}

-- Money moves between the 'cash' and 'bank' accounts of rsg-core. Amounts are whole numbers.
Config.MinAmount = 1
Config.MaxAmount = 1000000 -- most that can be moved in one transaction
Config.Cooldown = 1000 -- ms between money actions per player

Config.InteractDistance = 1.8 -- metres from a teller spot or ATM at which the prompt shows
Config.MarkerDistance = 8.0 -- metres at which the marker is drawn
Config.UseTarget = true -- use rsg-target (hold the target key and click) instead of the marker and E. Falls back to the marker when rsg-target is not running.
Config.TargetRadius = 1.5
Config.OpenKey = 38 -- control used to open the bank (38 = E)
Config.Marker = { type = 29, size = 0.6, r = 45, g = 212, b = 191, a = 160 } -- type 29 is the dollar sign
Config.Command = false -- set to a name (for example 'bank') for a debug command; it still needs the player to stand at a bank

Config.HistoryRows = 40 -- transactions sent to the screen
Config.HistoryKeepDays = 30 -- older transactions are deleted when the resource starts
Config.ChartDays = 7 -- days in the money in / money out chart

-- Bank branches. id must stay the same once a server is live (ownership and loans point at it). ownable = players may buy it.
-- Admins can add more branches and ATMs in game with /bankcreator; those are stored in the database.
Config.Blip = { sprite = 108, colour = 2, scale = 0.8 }
Config.BlipOwner = '%s (%s)' -- name on the map once it has an owner: the word Bank, then the owner. false leaves the owner out
Config.Banks = {
    { id = 'legion',   name = 'Fleeca Legion Square',  coords = vector3(149.9, -1040.5, 29.37),    blip = true, ownable = true },
    { id = 'hawick',   name = 'Fleeca Hawick',         coords = vector3(314.2, -278.6, 54.17),     blip = true, ownable = true },
    { id = 'burton',   name = 'Fleeca Burton',         coords = vector3(-351.5, -49.5, 49.04),     blip = true, ownable = true },
    { id = 'delperro', name = 'Fleeca Del Perro',      coords = vector3(-1212.98, -330.8, 37.79),  blip = true, ownable = true },
    { id = 'ocean',    name = 'Fleeca Great Ocean',    coords = vector3(-2962.6, 482.6, 15.7),     blip = true, ownable = true },
    { id = 'route68',  name = 'Fleeca Route 68',       coords = vector3(1175.1, 2706.6, 38.09),    blip = true, ownable = true },
    { id = 'pacific',  name = 'Pacific Standard',      coords = vector3(247.0, 222.0, 106.29),     blip = true, ownable = false },
    { id = 'blaine',   name = 'Blaine County Savings', coords = vector3(-113.2, 6469.97, 31.63),   blip = true, ownable = true },
}

-- ATMs: the game's ATM props work everywhere. The server cannot see map props, so it only checks that the point the
-- client reports is next to the player; ATMs therefore offer balance, deposit and withdraw only, with card limits.
Config.Atm = {
    Enabled = true,
    Models = { 'prop_atm_01', 'prop_atm_02', 'prop_atm_03', 'prop_fleeca_atm' },
    Scenario = 'PROP_HUMAN_ATM', -- ped animation while using one (false for none)
    Limit = 2500, Daily = 10000, -- per withdrawal and per day when no card is required
}

-- Bank cards (needs rsg-inventory). The card item is created on first start. score = credit score needed to order the tier.
Config.Cards = {
    Enabled = true,
    Item = 'bankcard',
    RequiredAtAtm = true,
    Designs = 6, -- card looks the player can choose from
    Tiers = {
        { id = 'standard', price = 100,  score = 0,   limit = 2500,  daily = 10000 },
        { id = 'gold',     price = 1000, score = 650, limit = 10000, daily = 40000 },
        { id = 'platinum', price = 5000, score = 800, limit = 25000, daily = 100000 },
    },
}

-- PIN: 4 digits. Locks the account screen and is asked at ATMs. A bank can reset a forgotten PIN for ResetFee.
Config.Pin = { MaxTries = 3, WaitSeconds = 120, ResetFee = 250 }

-- Savings. Interest is paid to online players every IntervalMinutes (0 = no interest; interest creates new money).
Config.Savings = { Enabled = true, InterestPercent = 0.0, IntervalMinutes = 60, MaxInterest = 500 }

-- Transfers go by account number. A player who is offline receives the money when they next log in.
Config.Transfers = { Enabled = true, NoteLength = 40 }

-- Loans. Instalments are taken from the bank only while the borrower is online.
Config.Loans = {
    Enabled = true,
    Min = 500,
    MinAccountHours = 48, -- how old a character's account must be before it may borrow (stops borrow and delete farming)
    Terms = { { n = 4, rate = 5 }, { n = 8, rate = 9 }, { n = 12, rate = 14 } }, -- instalments and interest in percent
    Limits = { { score = 0, max = 2500 }, { score = 450, max = 10000 }, { score = 600, max = 30000 }, { score = 750, max = 100000 } },
    IntervalHours = 24, -- time between instalments
    RetryHours = 2,     -- after a missed one
    MaxMissed = 3,      -- missed in a row before the loan is marked defaulted
    SettleDiscount = 50, -- percent of the remaining interest forgiven on early repayment
}
Config.Credit = { Start = 500, OnTime = 10, PaidOff = 40, Missed = -30, Default = -200 }

-- Company accounts: one per job. Only bosses (the job's highest grade, or BossGrade[job]) see them. A job with a single grade
-- has no boss, or every worker could empty its account.
-- false: nobody is the boss. The jobs below promote people by themselves (rsg-jobcentre), so their highest grade is not a boss.
Config.Company = { Enabled = true, BossGrade = { taxi = false, pizza = false, newspaper = false, forklift = false, armouredvan = false, medcourier = false, bountyhunter = false, tow = false, salvage = false, garbage = false, mechanic = false, realestate = false }, Excluded = { unemployed = true } }

-- Player owned banks.
Config.Owned = {
    Enabled = true,
    Price = 250000,    -- config banks; banks made in the creator have their own price
    MaxPerPlayer = 1,
    SellBack = 0.5,    -- part of the price returned on selling (the vault is returned as well)
    MaxWithdrawFee = 3.0, -- percent the owner may charge on withdrawals at their branch
    MaxRateExtra = 10,    -- percent points the owner may add to loan interest
    MaxStaff = 3,         -- before upgrades
    Vault = 500000,       -- vault capacity before upgrades
    Upgrades = {          -- price of each level
        vault   = { prices = { 50000, 100000, 200000 }, add = 500000 },  -- capacity per level
        lending = { prices = { 75000, 150000, 300000 }, add = 0.25 },    -- loan limit bonus per level (0.25 = +25%)
        staff   = { prices = { 25000, 50000 }, add = 2 },                -- staff places per level
    },
}

-- In game creator: /bankcreator
Config.Creator = { Command = 'bankcreator', Ace = 'rsg.admin', MaxLocations = 200, Props = { 'prop_atm_01', 'prop_atm_02', 'prop_atm_03', 'prop_fleeca_atm' } }

-- Discord log (rsg-core webhook channel "banking").
Config.LogMin = 0 -- only log deposits, withdrawals and transfers of at least this much (0 logs everything)
Config.LogAlert = 100000 -- this much or more gets the alert level
Config.LogCards, Config.LogLoans, Config.LogCompany, Config.LogOwned, Config.LogCreator = true, true, true, true, true
