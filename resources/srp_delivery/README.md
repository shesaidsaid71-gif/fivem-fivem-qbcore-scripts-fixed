# srp_delivery

A courier / delivery **job** for QBCore with persistent XP, levels, scaling payouts and
strict server-side anti-abuse. Players talk to a job NPC, get a randomised route of
drop-off stops, deliver packages one by one, and earn cash + XP that scales with level.

---

## Purpose

- Give players a simple, repeatable solo job loop.
- Reward progression: higher level = higher per-stop payout (up to a hard cap).
- Demonstrate a **server-authoritative** design — the client never decides money, XP, or
  whether a delivery is valid.

---

## Dependencies

These must be started **before** `srp_delivery` in your `server.cfg`:

- [`qb-core`](https://github.com/qbcore-framework/qb-core)
- [`oxmysql`](https://github.com/overextended/oxmysql)
- [`ox_lib`](https://github.com/overextended/ox_lib)
- [`ox_target`](https://github.com/overextended/ox_target)

---

## Install

1. Copy the `srp_delivery` folder into your server's `resources/` directory.
2. Import the database table (optional — the server auto-creates it on first use):
   ```
   mysql -u <user> -p <database> < resources/srp_delivery/sql/srp_delivery.sql
   ```
3. Add to your `server.cfg` (after the dependencies above):
   ```
   ensure srp_delivery
   ```
4. Restart the server (or `ensure srp_delivery`).

---

## Configuration (`config.lua`)

| Key | Description |
| --- | --- |
| `Config.Ped.model` | Hash of the job NPC ped model. |
| `Config.Ped.coords` | `vector4` (x, y, z, heading) where the NPC spawns. |
| `Config.Locations` | Array of `vector4` drop-off points to draw routes from. |
| `Config.StopsPerRoute` | Number of stops in a single route. |
| `Config.StopRadius` | Server distance gate (units) the ped must be within to deliver. |
| `Config.BasePay` | Base cash per stop at level 1. |
| `Config.PayPerLevel` | Fractional pay increase per level (e.g. `0.10` = +10% of base/level). |
| `Config.MaxPay` | Hard cap on per-stop payout. |
| `Config.EndBonus` | Bank bonus paid when the whole route is completed. |
| `Config.XpPerStop` | XP awarded per successful delivery. |
| `Config.XpPerLevel` | XP threshold multiplier; need `level * XpPerLevel` to level up. |
| `Config.MaxLevel` | Level cap. |
| `Config.MinSecondsBetweenStops` | Minimum seconds between deliveries (anti-spam). |

**Payout formula (server):**
`payout = floor(BasePay * (1 + (level - 1) * PayPerLevel))`, clamped to `MaxPay`.

---

## Events / Exports / Callbacks

This resource exposes **no public exports**. All client↔server communication goes through
`ox_lib` callbacks, all registered and validated server-side:

| Callback | Direction | Purpose |
| --- | --- | --- |
| `srp_delivery:start` | client → server | Validates the player at the NPC, builds a route, returns the stop coords + level/XP. |
| `srp_delivery:deliver` | client → server | Validates and commits a delivery at a stop index; returns payout/XP/level/finished. |
| `srp_delivery:end` | client → server | Ends the current shift and clears server route state. |

The client also listens for the standard `ox_lib:notify` and uses `ox_target` on the ped.

---

## Database

Table `player_delivery_xp`:

| Column | Type | Notes |
| --- | --- | --- |
| `citizenid` | `VARCHAR(50)` | Primary key, one row per character. |
| `xp` | `INT` | Current XP toward the next level. |
| `level` | `INT` | Current level (1..`MaxLevel`). |

---

## Security / anti-abuse

All authority is in `server/main.lua`. Every `srp_delivery:deliver` call is rejected unless:

1. The `Player` exists for the source.
2. The player has an **active route** (events from idle players are ignored).
3. The submitted stop index is a **valid positive integer in range**.
4. The index equals the player's **current expected stop** — no skipping or replaying.
5. At least `MinSecondsBetweenStops` have passed since their last delivery (per-source
   cooldown table) — blocks spam.
6. The player's ped is within `StopRadius` of the stop coords — blocks teleport / coord
   spoofing.

Only after all checks pass does the server compute the payout (from the DB-backed level,
never from the client) and call `AddMoney`. XP and level are persisted on every change.
Per-source state is cleared on `playerDropped`.

---

## In-game test checklist

1. **Spawn:** Ensure the resource and confirm the NPC ped appears at `Config.Ped.coords`
   with a map blip.
2. **Start shift:** ox_target the ped → "Start shift". You should get a notify and a
   GPS route blip to the first drop-off.
3. **Deliver:** Drive to the marker, stand in it, press **[E]**, complete the progress bar.
   Confirm you receive cash and a "Lvl X" notify, and the route advances to the next stop.
4. **Anti-spam:** Immediately try to deliver again at the next stop within
   `MinSecondsBetweenStops`; the server should reject it (and log a cooldown message).
5. **Anti-teleport:** Try triggering a delivery from far away (or with the marker out of
   range) — it should be rejected with a distance log.
6. **Complete route:** Finish the last stop and confirm the **bank bonus** notify and that
   the shift resets to idle.
7. **Level up:** Deliver enough stops to cross `level * XpPerLevel`; confirm the level in
   the notify increases and that per-stop payout grows (until `MaxPay`).
8. **Persistence:** Relog and start a new shift — your level should carry over from the
   `player_delivery_xp` table.
9. **End early:** Start a shift, then ox_target → "End shift"; the blip/marker clear and the
   server drops your route state.
