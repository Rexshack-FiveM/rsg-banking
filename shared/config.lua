Config = {}

-- Money moves between the 'cash' and 'bank' accounts of rsg-core. Amounts are whole numbers.
Config.MinAmount = 1
Config.MaxAmount = 1000000 -- most that can be moved in one transaction
Config.Cooldown = 1500 -- ms between transactions per player

Config.InteractDistance = 1.8 -- metres from a teller spot at which the prompt shows
Config.MarkerDistance = 8.0 -- metres from a teller spot at which the marker is drawn
Config.UseTarget = true -- use rsg-target (hold the target key and click) instead of the marker and E. Falls back to the marker when rsg-target is not running.
Config.TargetRadius = 1.5
Config.OpenKey = 38 -- control used to open the bank (38 = E)
Config.Marker = { type = 29, size = 0.6, r = 34, g = 197, b = 94, a = 160 } -- type 29 is the dollar sign
Config.Command = false -- set to a name (for example 'bank') for a debug command; it still needs the player to stand at a bank

Config.HistoryRows = 10 -- transactions shown in the bank screen
Config.HistoryKeepDays = 30 -- older transactions are deleted when the resource starts

-- Teller spots. Add or move entries freely: name is only used by the blip.
-- blip = false hides the map blip for that bank.
Config.Blip = { sprite = 108, colour = 2, scale = 0.8 }
Config.Banks = {
    { name = 'Fleeca Legion Square', coords = vector3(149.9, -1040.5, 29.37), blip = true },
    { name = 'Fleeca Hawick',        coords = vector3(314.2, -278.6, 54.17),  blip = true },
    { name = 'Fleeca Burton',        coords = vector3(-351.5, -49.5, 49.04),  blip = true },
    { name = 'Fleeca Del Perro',     coords = vector3(-1212.98, -330.8, 37.79), blip = true },
    { name = 'Fleeca Great Ocean',   coords = vector3(-2962.6, 482.6, 15.7),  blip = true },
    { name = 'Fleeca Route 68',      coords = vector3(1175.1, 2706.6, 38.09), blip = true },
    { name = 'Pacific Standard',     coords = vector3(247.0, 222.0, 106.29),  blip = true },
    { name = 'Blaine County Savings', coords = vector3(-113.2, 6469.97, 31.63), blip = true },
}

-- Discord log (rsg-core webhook channel "banking").
Config.LogMin = 0 -- only log transactions of at least this much (0 logs everything)
Config.LogAlert = 100000 -- transactions of this much or more get the alert level
