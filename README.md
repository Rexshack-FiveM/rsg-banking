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

## Support
- https://buymeacoffee.com/rexshack
- https://rexshack.tebex.store
