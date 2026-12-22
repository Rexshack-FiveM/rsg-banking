# rsg-banking documentation

> **For FiveM for GTA V Enhanced only.**

## Overview
A simple bank. Players walk to a teller spot, open the bank screen and move money between their `cash` and `bank` accounts (rsg-core money accounts). The server owns the money; the client only shows the screen.

## Requirements
rsg-core (money accounts, locale and callback helpers) and oxmysql (transaction history).

## How it works
1. **Spots.** Each entry in `Config.Banks` is a teller spot with a map blip. Within `MarkerDistance` a dollar marker is drawn; within `InteractDistance` a help prompt shows and `OpenKey` (E) opens the screen. Not available in a vehicle or when dead.
2. **Open.** The `open` callback checks that the player is alive and within `InteractDistance + 2` metres of a bank (measured from the server-side position), then returns the balances and the last `HistoryRows` transactions.
3. **Deposit / withdraw.** The `deposit` (cash to bank) and `withdraw` (bank to cash) callbacks accept whole amounts between `MinAmount` and `MaxAmount`, check the source account can pay, take the money out and put it into the other account. If the second step fails the first is reversed, so money is never lost. One transaction per `Cooldown` ms per player.
4. **History.** Each transaction is stored in `rsg_banking_transactions` (citizen id, kind, amount, balances after, time). Rows older than `HistoryKeepDays` are deleted when the resource starts.

## Database
`rsg_banking_transactions` is created automatically on start. Manual import: `sql/rsg-banking.sql`.

## Configuration
`shared/config.lua`:
| Option | Purpose |
|---|---|
| `MinAmount`, `MaxAmount` | Smallest and largest amount per transaction |
| `Cooldown` | Milliseconds between transactions per player |
| `InteractDistance`, `MarkerDistance` | Metres at which the prompt and the marker show |
| `OpenKey`, `Marker` | Control that opens the bank (38 = E); marker type, size and colour |
| `Command` | Optional command that opens the screen (still needs the player at a bank) |
| `HistoryRows`, `HistoryKeepDays` | Transactions shown; days they are kept |
| `Blip` | Blip sprite, colour and scale |
| `Banks` | Teller spots: `name`, `coords`, `blip` |

The teller coordinates are approximate positions in front of each bank counter. Stand at the counter and read your coordinates to fine tune them.

## Target
`Config.UseTarget` (default true) and `Config.TargetRadius`. When rsg-target is started, each teller spot becomes a sphere zone with an "Open bank" option (re-registered if rsg-target restarts) and the marker and E prompt are not drawn. The server still checks the player is at a bank (`InteractDistance`), so the target is only a convenience. `/bank` style commands are unchanged.

## Language
Set `setr rsg_locale "xx"` (en, de, el, es, fr, ja, nl, pl, pt-br, ro). Texts are in `locales/`.

## Security
- Amounts are validated on the server (whole number, within limits) and the player's position is checked for every request.
- Callbacks are rate limited by rsg-core's callback helper and by `Cooldown`.
- The NUI only sends an amount; it never sends account names or balances.

## Discord log
Uses the shared webhook system of rsg-core, channel `banking`. Set `set rsg_webhook_banking "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Every deposit and withdrawal (amount, cash and bank after). `Config.LogMin` sets the smallest amount logged and `Config.LogAlert` the amount that gets the alert level.
Entries are embeds with the player, character, job, Discord mention, license and position. Use `/webhooktest {ch}` to check it. See the rsg-core DOCS.md for every option.

## Support
- https://buymeacoffee.com/rexshack
- https://rexshack.tebex.store

## Changes in 1.2.1
- Deleting a character removes its transactions; the screen keeps push-to-talk working while open.

## Colour blindness
Good and bad states use a teal and an orange (and a vermillion for solid buttons with white text) instead of green and red, so they stay apart for red-green colour blindness. State is also shown by a sign, symbol, label or position, not by colour alone.

## Notifications (1.3.0)
Messages to the player now use rsg-core's notification system (needs rsg-core 2.11.0 or newer): each one has a type (info, success, warning or error) and, where it helps, an icon, and players can review them with `/notifications` or silence the quiet ones with `/dnd`. No settings or behaviour changed.

## 1.3.1: fixes

- The close button has a label and the header icon is drawn instead of an emoji. New text key `close`.
