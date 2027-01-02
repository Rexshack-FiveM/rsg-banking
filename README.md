# rsg-banking 2.0.1

> **For FiveM for GTA V Enhanced only.** Not tested on a live server.

A full bank: branches and cash machines, transfers, savings, bank cards and PINs, loans with a credit score, company accounts, player owned banks and an in game creator.

## Features
- **Branches and ATMs.** Eight branches from the config, every ATM prop on the map, plus any you add in game.
- **Accounts.** Deposit, withdraw, an 8 digit account number, transfers to other players (held until login if they are offline), full history with a money in / money out chart, savings with optional interest.
- **Cards and PIN.** A PIN locks the account and is asked at ATMs. Order a card (6 designs) in Standard, Gold or Platinum; higher tiers need a better credit score and allow bigger withdrawals.
- **Loans.** Instalments from the bank account, a credit score that raises what you can borrow, early repayment, default after missed payments.
- **Company accounts.** One per job, for its bosses: deposit, withdraw and pay staff.
- **Player owned banks.** Buy a branch, run its vault, set the withdrawal fee and extra loan interest, approve loans, hire tellers and managers, buy upgrades, sell it again.
- **Creator.** `/bankcreator` (ACE `rsg.admin`) adds branches and ATMs where you stand.

## Install
1. Requires rsg-core (2.11.0 or newer) and oxmysql. rsg-inventory is needed for bank cards; rsg-target and rsg-economy are optional. Add `ensure rsg-banking` to server.cfg after them.
2. Tables are created automatically. Manual import: `sql/rsg-banking.sql`.
3. Edit `shared/config.lua`: banks, limits, card tiers, loans, companies, owned banks.
4. Optional: `set rsg_banking_pepper "a long random text"` in server.cfg, **before** anyone sets a PIN. Changing it later makes existing PINs wrong.

Upgrading from 1.x: the history table gains two columns by itself. Keep each bank's `id` in the config once the server is live.

Language: `setr rsg_locale "en"` (en, de, el, es, fr, ja, nl, pl, pt-br, ro).

See DOCS.md for details.

## Discord log
Channel `banking` through rsg-core: `set rsg_webhook_banking "https://discord.com/api/webhooks/..."` (or `set rsg_webhook`). Money moves, cards and PIN changes, loans, company accounts, bank ownership and the creator. Switches are at the bottom of the config.

## 2.0.1: fixes

- A job with a single grade (taxi, pizza, tow, salvage) no longer makes every worker the boss of its company account. Set `Config.Company.BossGrade` for such a job if you want one.

## 2.0.2: job ranks
`Config.Company.BossGrade[job] = false` means that nobody is the boss of that company account. It is set for `taxi`, `pizza`, `tow`, `salvage`, `garbage`, `mechanic` and `realestate`, because their highest rank can now be reached by promotion.

## 2.1.0: mortgages
The Loans page shows the mortgages of rsg-housing 1.1.0, and they use the credit score.

## 2.1.2: newspaper round and forklift jobs
`Config.Company.BossGrade` is also `false` for `newspaper` and `forklift`: nobody is the boss of those company accounts, because their highest rank can be reached by promotion.

## Support
- https://buymeacoffee.com/rexshack
- https://rexshack.tebex.store

## 2.1.3: armoured van and medicine courier jobs
`Config.Company.BossGrade` is also `false` for `armouredvan` and `medcourier`, because their highest rank can be reached by promotion.

## 2.1.4: fixes
Money on its way to the savings always comes back when it could not be saved, also when the player left meanwhile. Needs rsg-core 2.24.0.

## 2.1.5: fixes
Money from a loan, the savings, the vault or a refund goes to the character by citizen ID, so it still arrives when the player leaves the server in that moment. Needs rsg-core 2.24.0.

## 2.2.0: the owner on the map
The icon on the map shows who owns the business: Bank (Mia Jones). It changes for everybody online as soon as it is bought, sold or taken back. A branch without an owner keeps the name "Bank". `Config.BlipOwner` sets how it is written; `false` leaves the owner out.

## 2.2.1: ATM robberies
A cash machine that was pulled out with a tow truck (rsg-atmrobbery) cannot be used.

## 2.2.2: bounty hunting job
`Config.Company.BossGrade` is also `false` for `bountyhunter`, because its highest rank can be reached by promotion.

## License
Copyright (C) 2026 RexShack. Released under the [GNU General Public License v3.0](LICENSE) (GPLv3).
