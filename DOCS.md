# rsg-banking documentation

> **For FiveM for GTA V Enhanced only.**

## How it works
The client only asks; the server owns every amount. `open` checks the player is at a branch (server position) or next to the ATM point, and starts a session. Every later action checks the session, that the player is alive and still there, the PIN, a per player lock and a cooldown.

## Branches, ATMs and the creator
`Config.Banks` entries have `id` (never change it on a live server: ownership and loans point at it), `name`, `coords`, `blip`, `ownable`. `/bankcreator` adds branches or ATMs at the admin's position (stored in `rsg_banking_locations`); config entries cannot be removed there, and an owned branch cannot be removed. An ATM added in the creator can spawn a prop.

ATM props already on the map work everywhere (`Config.Atm.Models`). **Limit:** the server cannot see map props, so it only checks that the point the client reports is next to the player. A modified client could open the ATM screen anywhere; that screen only allows deposit and withdraw, within the card limits, and still needs the card and PIN when required.

## Accounts, transfers and savings
Each character gets an 8 digit number. Transfers take `Economy.Fee('transfer')` on top. Money for an offline player waits in `rsg_banking_pending` and is paid at login. Savings are a separate balance; `Config.Savings.InterestPercent` is 0 by default because interest creates new money. History also records bank money moved by other resources (wages, shops, the phone) and is kept `HistoryKeepDays`; the chart covers `ChartDays`.

## PIN and cards
The PIN is stored as a salted SHA-256 hash. Wrong guesses are counted per character (`Config.Pin`). A forgotten PIN is reset at a branch for `ResetFee`. Cards use the item `bankcard` (created automatically); only the newest card of an account works. With `Config.Cards.RequiredAtAtm` the ATM needs the card, and the tier sets the limit per withdrawal and per day.

## Loans and credit score
Score 0 to 1000, starting at `Config.Credit.Start`. `Config.Loans.Limits` sets what each score may borrow. One open loan per character. Instalments are taken from the bank every `IntervalHours`, only while the borrower is online. Paid on time: `Credit.OnTime`. Missed: `Credit.Missed` and a retry; after `MaxMissed` the loan is in default, the score drops and it must be paid off in full. Paying ahead earns no score.

`Loans.MinAccountHours` (48) stops players borrowing on a new character, sending the money away and deleting it. Deleting a character with an unpaid loan is logged with an alert.

## Company accounts
Shown to the boss of the job being worked: the job's highest grade, or `Config.Company.BossGrade[job]`. A job with only one grade (taxi, pizza, tow, salvage) has no boss unless you set `BossGrade` for it, because every worker would be one. `false` means nobody is. Staff payments go to online players working that job.

Server exports for other resources: `GetCompanyBalance(job)`, `AddCompanyMoney(job, amount, reason)`, `RemoveCompanyMoney(job, amount, reason)`. The last two return true or false. They do not take money from any player; take it first.

## Player owned banks
| Role | Can |
|---|---|
| Owner | Everything: vault in and out, settings, upgrades, staff, loans, selling |
| Manager | Vault deposits, settings, loan requests |
| Teller | Loan requests |

Withdrawal fees and loan repayments go to the vault (what does not fit goes to the treasury). Loans at an owned branch are paid from the vault and need approval unless automatic. Nobody can approve their own request, and owners cannot borrow from their own branch. A branch cannot be sold while it has running or waiting loans; defaulted loans do not block a sale. Selling returns `SellBack` of the price plus the vault.

## Money and the economy
Moves between a player's own balances and other players use `transfer:` reasons (neutral). Money removed: `fee:withdraw`, `fee:transfer`, `fee:pin`, `service:bankcard`, `service:bank_upgrade`, `shop:bank_purchase`, `loan:repayment`. Money created: `loan:disburse` (branches without an owner) and savings interest.

## Database
`rsg_banking_transactions`, `rsg_banking_accounts`, `rsg_banking_pending`, `rsg_banking_loans`, `rsg_banking_company`, `rsg_banking_company_log`, `rsg_banking_banks`, `rsg_banking_staff`, `rsg_banking_locations`. Created on start; manual import in `sql/rsg-banking.sql`.

## Discord log
Channel `banking`. Events: `deposit`, `withdraw`, `transfer`, `savings` (`LogMin`, `LogAlert`), `pin`, `card` (`LogCards`), `loan`, `repay`, `default`, `deleted_debt` (`LogLoans`), `company` (`LogCompany`), `owned` (`LogOwned`), `creator` (`LogCreator`).

## Target
With rsg-target running and `Config.UseTarget`, branches are sphere zones and ATM props have a "Use cash machine" option. Otherwise a marker and E.

## Language
`setr rsg_locale "xx"` (en, de, el, es, fr, ja, nl, pl, pt-br, ro).

## 2.0.1: fixes

- A job with a single grade (taxi, pizza, tow, salvage) no longer makes every worker the boss of its company account. Set `Config.Company.BossGrade` for such a job if you want one.

## 2.0.2: job ranks
`Config.Company.BossGrade[job] = false` means that nobody is the boss of that company account. It is set for `taxi`, `pizza`, `tow`, `salvage`, `garbage`, `mechanic` and `realestate`, because their highest rank can now be reached by promotion.

## 2.1.0: mortgages
Homes can be bought with a mortgage in rsg-housing 1.1.0, which holds the debt and takes the payments. This resource provides the credit score: below `Config.Mortgage.MinScore` (rsg-housing) the bank refuses, and the payments change the score with the values of `Config.Credit`. The Loans page of a branch lists running mortgages. They are apart from the one loan a character can have here.

Also fixed: percentages on the bank page showed two percent signs.

Server exports: `GetCreditScore(citizenid)` and `ChangeCredit(citizenid, 'OnTime' | 'PaidOff' | 'Missed' | 'Default')`.

## 2.1.1: economy
- Interest is reported to rsg-economy as money created (`bank:interest`).
- Fees and loan repayments that go to the vault of an owned branch are neutral (`transfer:fee_<kind>`, `transfer:loan_repayment`): the money only moves. What does not fit in the vault is `fee:bank`.
- Selling a branch reports the part of the price paid back as `refund:bank_purchase`.
- Savings, waiting payments and vaults that go with a deleted character are `character:deleted`.

## 2.1.2: newspaper round and forklift jobs
`Config.Company.BossGrade` is also `false` for `newspaper` and `forklift`: nobody is the boss of those company accounts, because their highest rank can be reached by promotion.

## Owner on the map (2.2.0)
The icon on the map shows who owns the business: Bank (Mia Jones). It changes for everybody online as soon as it is bought, sold or taken back. A branch without an owner keeps the name "Bank". `Config.BlipOwner` sets how it is written; `false` leaves the owner out. The server sends the name saved with the purchase (`owner_name`). Not tested in game yet.

## Support
- https://buymeacoffee.com/rexshack
- https://rexshack.tebex.store

## 2.1.3: armoured van and medicine courier jobs
`Config.Company.BossGrade` is also `false` for `armouredvan` and `medcourier`, because their highest rank can be reached by promotion.

## 2.1.4: fixes
Money on its way to the savings always comes back when it could not be saved, also when the player left meanwhile. Needs rsg-core 2.24.0.

## 2.1.5: fixes
Money from a loan, the savings, the vault or a refund goes to the character by citizen ID, so it still arrives when the player leaves the server in that moment. Needs rsg-core 2.24.0.

## 2.2.1: ATM robberies
A cash machine that was pulled out with a tow truck (rsg-atmrobbery) cannot be used.

## 2.2.2: bounty hunting job
`Config.Company.BossGrade` is also `false` for `bountyhunter`, because its highest rank can be reached by promotion.
