# srp_robbery

Store register robberies for QBCore with server-authoritative rewards, per-store + global
cooldowns, a minimum on-duty-police gate, and police dispatch alerts via `srp_dispatch`.

Players target a store register (`ox_target`), choose **Rob the register**, and run a long,
cancellable progress bar. The **server decides everything** — whether the robbery may start,
how much cash is paid, and when cooldowns apply. The client only renders UX.

---

## Dependencies

- [qb-core](https://github.com/qbcore-framework/qb-core)
- [oxmysql](https://github.com/overextended/oxmysql)
- [ox_lib](https://github.com/overextended/ox_lib)
- [ox_target](https://github.com/overextended/ox_target)
- `srp_dispatch` *(optional but recommended)* — provides the `CreateAlert` export for police
  alerts. If it is missing, robberies still work and the resource logs a warning instead.

---

## Install

1. Drop the `srp_robbery` folder into your server `resources/` directory.
2. Import the database table:
   ```
   mysql -u <user> -p <database> < sql/srp_robbery.sql
   ```
   (or run the contents of `sql/srp_robbery.sql` in your DB tool of choice).
3. Add to your `server.cfg`, after its dependencies:
   ```
   ensure qb-core
   ensure oxmysql
   ensure ox_lib
   ensure ox_target
   ensure srp_dispatch   # optional, load before srp_robbery for dispatch alerts
   ensure srp_robbery
   ```
4. Edit `config.lua` to taste (store coords are example defaults — verify them on your map).

---

## Config options (`config.lua`)

| Key                  | Type        | Description                                                              |
|----------------------|-------------|--------------------------------------------------------------------------|
| `Config.MinCopsOnline` | number    | Minimum **on-duty** police required online to start a robbery.           |
| `Config.RewardMin`     | number    | Lower bound of the randomised cash reward.                               |
| `Config.RewardMax`     | number    | Upper bound of the randomised cash reward.                               |
| `Config.RobberyDuration` | number  | Progress-bar duration in **milliseconds**.                               |
| `Config.StoreCooldown` | number    | Per-store cooldown in **seconds** after a successful robbery.            |
| `Config.GlobalCooldown`| number    | Global cooldown in **seconds** across all stores (applied on start).     |
| `Config.RobberyRange`  | number    | Server-side distance (metres) checked at both start and completion.      |
| `Config.Stores`        | table     | Array of `{ name, coords, zoneSize?, heading? }` store registers.        |

---

## Events & exports

### Client → Server

- **`srp_robbery:tryStart`** *(ox_lib callback)* — `lib.callback.await('srp_robbery:tryStart', false, storeId)`
  Returns `{ allowed = boolean, reason = string? }`. The server validates player, distance,
  cooldowns and the cop gate, and (if allowed) locks the store and fires the dispatch alert.
- **`srp_robbery:complete`** *(net event)* — `storeId`. Server re-validates ownership, distance and
  paid-state, then grants a server-decided reward and writes a log row.
- **`srp_robbery:cancel`** *(net event)* — `storeId`. Releases the active lock if the player aborts
  the bar (ownership-validated).

### Server → Client

- **`ox_lib:notify`** — used to send result notifications (success / error) to the player.

### Consumed export (`srp_dispatch`)

Called server-side, wrapped in `pcall`:
```lua
exports['srp_dispatch']:CreateAlert({
    title = 'Store Robbery', code = '10-90',
    description = storeName .. ' is being robbed',
    coords = storeCoords, jobs = { 'police' },
    blip = { sprite = 161, colour = 1, scale = 1.2, flash = true, length = 300 },
    priority = 1,
})
```

---

## Security / anti-abuse

All of the following are enforced **on the server** and visible in `server/main.lua`:

- **Never trusts the client for money** — reward is randomised and clamped server-side.
- **Distance checks at both `tryStart` and `complete`** using the real ped position.
- **Per-store cooldown** and **global cooldown** prevent chaining/spam.
- **Minimum on-duty cops gate** counted across `GetQBPlayers()`.
- **Ownership lock** — only the citizenid that started a robbery can complete it; duplicate /
  hijacked completes are rejected, and `paid` is set before money is granted to block double payouts.
- **Per-source rate limit** on `tryStart` to stop event spam.
- **Drop cleanup** — locks and rate-limit entries are released when a player disconnects.

---

## In-game test checklist

1. Import the SQL and `ensure srp_robbery` — no console errors on start.
2. Walk up to a configured store register — the **Rob the register** `ox_target` option appears.
3. With **fewer** than `MinCopsOnline` cops on duty: selecting it shows a "Not enough police" notify.
4. With **enough** on-duty cops: the progress bar runs; `srp_dispatch` shows a `10-90` Store Robbery alert.
5. Walk away mid-bar — it cancels, you get a "stopped" notify, and the store unlocks (can retry).
6. Complete the bar while standing still — you receive cash within `RewardMin`–`RewardMax`.
7. Immediately try the same store again — blocked by the **per-store cooldown**.
8. Try a different store right after — blocked by the **global cooldown**.
9. Check the `srp_robbery_log` table — a row exists with your citizenid, store name and reward.
10. Stop `srp_dispatch` and rob again — robbery still works; console logs a dispatch warning.
