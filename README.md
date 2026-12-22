# rsg-banking

> **For FiveM for GTA V Enhanced only.** Not tested on a live server.

Visit a bank to deposit cash into your bank account and withdraw it again.

- Eight bank locations are marked on the map. Walk up to the teller spot (green dollar marker) and press **E**.
- Choose **Deposit** or **Withdraw**, type an amount (or use the quick buttons: 100, 500, 1000, All) and confirm.
- Your cash, bank balance and your last transactions are shown on the screen.
- The server moves the money between `cash` and `bank` and checks that you are standing at a bank, so the screen cannot be abused from outside.

## Install
1. Requires rsg-core and oxmysql. Add `ensure rsg-banking` to server.cfg after them.
2. The table `rsg_banking_transactions` is created automatically on start. To import it by hand, use `sql/rsg-banking.sql`.
3. Edit `shared/config.lua` to add or move banks, change limits, key and marker.

Language: `setr rsg_locale "en"` (en, de, el, es, fr, ja, nl, pl, pt-br, ro).

See DOCS.md for details.

## Discord log
Uses the shared webhook system of rsg-core, channel `banking`. Set `set rsg_webhook_banking "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Every deposit and withdrawal (amount, cash and bank after). `Config.LogMin` sets the smallest amount logged and `Config.LogAlert` the amount that gets the alert level.

## Target
With rsg-target running, hold the target key (Left Alt), aim at a teller spot and click "Open bank". Without it, or with `Config.UseTarget = false`, the marker and E are used.

## 1.3.1: fixes

- The close button has a label and the header icon is drawn instead of an emoji. New text key `close`.

## Support
- https://buymeacoffee.com/rexshack
- https://rexshack.tebex.store

## Notifications (1.3.0)
Messages to the player now use rsg-core's notification system (needs rsg-core 2.11.0 or newer): each one has a type (info, success, warning or error) and, where it helps, an icon, and players can review them with `/notifications` or silence the quiet ones with `/dnd`. No settings or behaviour changed.
