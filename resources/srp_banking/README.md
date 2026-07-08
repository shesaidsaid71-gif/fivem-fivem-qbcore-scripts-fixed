# srp_banking

A server-authoritative banking resource for QBCore. Adds ATM and bank interactions with a
clean NUI for checking balances, depositing, withdrawing, transferring money to other online
players, and viewing recent transaction history.

> Author: Henny Wijnfles · Version 1.0.0

## Purpose

- Attach **"Use ATM"** to ATM prop models and **"Open bank"** to bank building zones via `ox_target`.
- Open a modern NUI showing **cash** and **bank** balances with **Deposit / Withdraw / Transfer / History** tabs.
- **All money decisions happen on the server.** The client only renders what the server returns and forwards user intent. Amounts, balances and rewards are never trusted from the client.

## Dependencies

| Resource   | Why                                                   |
|------------|-------------------------------------------------------|
| `qb-core`  | Player object, money functions, citizenid             |
| `oxmysql`  | Transaction ledger persistence                        |
| `ox_lib`   | Callbacks, notifications, shared init                  |
| `ox_target`| ATM/bank interaction zones                            |

## Install

1. Place the `srp_banking` folder in your `resources` directory.
2. Import the database table:
   ```
   mysql -u <user> -p <database> < resources/srp_banking/sql/srp_banking.sql
   ```
   (or run the file through your DB tool / `txAdmin` SQL panel).
3. Ensure the dependencies above are started **before** this resource.
4. Add to your `server.cfg`:
   ```
   ensure srp_banking
   ```
5. Restart the server (or `ensure srp_banking`).

## Config options (`config.lua`)

| Option                 | Type    | Description                                                                 |
|------------------------|---------|-----------------------------------------------------------------------------|
| `Config.AtmProps`      | table   | Prop model names/hashes that get the "Use ATM" target option.               |
| `Config.BankLocations` | table   | `{ coords = vector3, label = string }` entries; each gets an "Open bank" zone and a header label. |
| `Config.UseDistance`   | number  | Interaction distance and basis for the server-side proximity check.         |
| `Config.MaxTransaction`| number  | Hard cap for a single deposit/withdraw (server clamps).                      |
| `Config.MaxTransfer`   | number  | Hard cap for a single transfer (server clamps).                             |
| `Config.AllowTransfer` | boolean | Master switch for player-to-player transfers. When `false`, the Transfer tab is hidden and the server rejects all transfers. |
| `Config.RateLimitMs`   | number  | Minimum milliseconds between two money operations from the same source.     |

## Events / Exports / Callbacks

This resource exposes its functionality through **ox_lib callbacks** (server-validated). There are no public exports.

### Server callbacks (registered)

| Name                     | Args                       | Returns                                  |
|--------------------------|----------------------------|------------------------------------------|
| `srp_banking:getData`    | –                          | `{ cash, bank, history }` (last 20 rows) |
| `srp_banking:deposit`    | `amount`                   | `{ ok, cash, bank, reason? }`            |
| `srp_banking:withdraw`   | `amount`                   | `{ ok, cash, bank, reason? }`            |
| `srp_banking:transfer`   | `targetStateId, amount`    | `{ ok, cash, bank, reason? }`            |

### Net events

| Name                  | Direction        | Purpose                                  |
|-----------------------|------------------|------------------------------------------|
| `srp_banking:notify`  | server → client  | Notifies a transfer recipient in-game.   |

### NUI message protocol

Client (Lua) → page:
- `{ action = 'open', label, allowTransfer, maxTransaction, maxTransfer }`
- `{ action = 'close' }`

Page → client (NUI callbacks): `getData`, `deposit`, `withdraw`, `transfer`, `close`.

## Security / anti-abuse

The server is the single source of truth for all money:

- **Player existence** is checked on every callback (`QBCore.Functions.GetPlayer`).
- **Amounts are sanitized**: coerced to positive integers, rejecting zero, negatives, NaN/inf and fractions, then clamped to `MaxTransaction` / `MaxTransfer`.
- **Balances are re-read server-side** before every move; the client's claimed balance is ignored.
- **Server-side distance check**: the source ped must be near a configured location before any operation.
- **Per-source rate limit** (`Config.RateLimitMs`) blocks a tampered NUI from hammering the database.
- **Transfers** require `Config.AllowTransfer`, a valid online recipient, and reject self-transfers; funds are removed from the sender first and only then credited to the receiver. Both legs are logged.

## In-game test checklist

1. **Import SQL** and `ensure srp_banking`; confirm no console errors.
2. Walk to an **ATM prop** → target shows **"Use ATM"**; selecting it opens the NUI.
3. Walk into a **bank zone** → target shows **"Open bank"**; the header shows the bank label.
4. **Deposit**: with cash on hand, deposit an amount → cash drops, bank rises, history shows a green `Deposit`.
5. **Withdraw**: withdraw within your bank balance → bank drops, cash rises, history shows a red `Withdrawal`.
6. **Over-limit / invalid**: try `0`, a negative, a fraction, or more than your balance → rejected with a reason banner, no money changes.
7. **Transfer** (with `AllowTransfer = true` and a second online player): send to their state id → your bank drops, theirs rises, the recipient gets a notification, and both histories log the transfer.
8. **Self-transfer / offline recipient**: rejected with a clear reason.
9. **Spam**: click a button rapidly → throttled by the rate limit ("Slow down").
10. **Close**: press the X or `ESC` → focus is released and you regain control.
