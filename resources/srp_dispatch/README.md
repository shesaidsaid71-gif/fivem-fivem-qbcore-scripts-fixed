# srp_dispatch

Live emergency dispatch system with a lightweight NUI **MDT** panel for **QBCore**.

Other resources (e.g. `srp_robbery`) push alerts into dispatch through a single,
stable **server-side export**: `CreateAlert`. On-duty emergency players receive a
flashing map blip + a notification, and can manage open calls from the MDT (`/mdt`).

---

## Dependencies

| Resource   | Why                                            |
|------------|------------------------------------------------|
| `qb-core`  | Core object, players, jobs, permissions        |
| `oxmysql`  | Persisting calls to `dispatch_calls`           |
| `ox_lib`   | `lib.notify`, `lib.callback`, NUI helpers      |
| `ox_target`| Listed for ecosystem parity (no zones here)    |

Make sure these all start **before** `srp_dispatch` in your `server.cfg`.

---

## Install

1. Drop the `srp_dispatch` folder into your `resources` directory.
2. Import the SQL:
   ```sql
   -- run sql/srp_dispatch.sql against your QBCore database
   ```
3. Add to `server.cfg`:
   ```cfg
   ensure qb-core
   ensure oxmysql
   ensure ox_lib
   ensure ox_target
   ensure srp_dispatch
   ```
4. Restart the server (or `ensure srp_dispatch`).

---

## Config options (`config.lua`)

| Key                       | Default                          | Description                                                       |
|---------------------------|----------------------------------|-------------------------------------------------------------------|
| `Config.EmergencyJobs`    | `police, ambulance, sheriff`     | Jobs eligible to receive alerts / open the MDT.                   |
| `Config.DefaultBlip`      | sprite 161, red, scale 1.2       | Blip used when a caller omits `data.blip`.                        |
| `Config.DefaultAlertJobs` | `{ 'police' }`                   | Recipients when a caller omits `data.jobs`.                       |
| `Config.Priorities`       | 1/2/3 → HIGH/MED/LOW             | Priority labels + colour hints.                                   |
| `Config.Limits`           | see file                         | String length cap, blip length/scale clamps, max active calls.    |
| `Config.RespondCooldown`  | `1500` ms                        | Per-source rate-limit for respond/close events.                  |
| `Config.RespondMaxDistance`| `2000.0` m                      | Server-side distance check when a responder attaches.            |
| `Config.MDTKey`           | `F6`                             | Default MDT keybind (rebindable in FiveM Key Bindings).          |
| `Config.MDTCommand`       | `mdt`                            | Command + keymapping name.                                       |
| `Config.TestAlertPermission`| `admin`                        | Permission required for `/testalert`.                            |

---

## The `CreateAlert` export (PUBLIC CONTRACT)

**Server-side only.** Call it from any resource's server code, wrapped in `pcall`
so a missing/stopped `srp_dispatch` never crashes the caller:

```lua
local ok, callId = pcall(function()
    return exports['srp_dispatch']:CreateAlert({
        title       = 'Store Robbery',                          -- string, short headline
        code        = '10-90',                                  -- string, optional police code
        description = 'The 24/7 on Route 68 is being robbed',   -- string, detail line
        coords      = vector3(x, y, z),                         -- vector3, blip location (required)
        jobs        = { 'police' },                             -- table, recipient jobs (default { 'police' })
        blip        = {                                         -- table, optional (fields default from Config)
            sprite = 161,
            colour = 1,
            scale  = 1.2,
            flash  = true,
            length = 300,                                       -- seconds before the blip auto-removes
        },
        priority    = 1,                                        -- 1=high, 2=med, 3=low (optional, default 2)
    })
end)

if not ok or not callId then
    print('[my_resource] srp_dispatch not available; alert skipped.')
end
```

**Returns:** the numeric **call id** (or `nil` on bad input / hard failure).

The server **owns** the id, timestamp, and status. All caller-supplied strings and
numbers are sanitised and clamped before storage or relay — callers cannot inject
arbitrary blip lengths, priorities, or oversized text.

---

## Events & callbacks

### Server net events (called by the client)
| Event                          | Payload   | Guards                                                        |
|--------------------------------|-----------|--------------------------------------------------------------|
| `srp_dispatch:server:respond`  | `callId`  | Player exists, on-duty emergency, cooldown, **distance check**|
| `srp_dispatch:server:close`    | `callId`  | Player exists, on-duty emergency, cooldown                   |

### Client net events (sent by the server)
| Event                          | Payload         | Effect                                |
|--------------------------------|-----------------|---------------------------------------|
| `srp_dispatch:client:newAlert` | `call` table    | Blip + notify + MDT refresh           |
| `srp_dispatch:client:updateCall`| `call` table   | Merge update (e.g. responder attached)|
| `srp_dispatch:client:closeCall`| `callId`        | Remove blip + drop from MDT           |

### Callback (ox_lib)
| Name                       | Returns                                                  |
|----------------------------|---------------------------------------------------------|
| `srp_dispatch:getCalls`    | Array of active calls targeting the requester's job.    |

### Commands
| Command       | Who        | Description                                  |
|---------------|------------|----------------------------------------------|
| `/mdt`        | emergency  | Toggle the MDT panel (also bound to `F6`).   |
| `/testalert`  | admin      | Fire a sample alert at your position.        |

---

## Security / anti-abuse

- **Server decides everything.** Call id, status, timestamp and the recipient list
  are computed server-side from `QBCore.Functions.GetQBPlayers()` + `job.onduty`.
- **Every net event** re-validates: the `Player` exists, has an emergency job, and is
  on duty. `respond` additionally enforces a **server-side distance check**
  (`#(coords - call.coords) < Config.RespondMaxDistance`).
- **Per-source cooldown table** rate-limits respond/close spam.
- **Input clamping/sanitising** on `CreateAlert`: strings are stripped of control
  chars and length-capped; sprite/colour/scale/length/priority are clamped to safe
  ranges; non-table input is rejected without throwing.

---

## In-game test checklist

1. **DB import** — confirm `dispatch_calls` exists.
2. Go **on duty** as `police` (or another `Config.EmergencyJobs`).
3. Run **`/testalert`** as an admin → you should:
   - get a **notification** with the code + description,
   - see a **flashing red blip** at your location (auto-removes after its `length`).
4. Open the MDT with **`/mdt`** (or `F6`) → the test call appears with priority colour,
   code, title, description, time and "responding" count.
5. Click **Waypoint** → a GPS route is set to the call.
6. Click **Respond** → notification "Responding to call #N"; status flips to *enroute*
   for everyone (try with a second on-duty cop to see the live update).
7. Move **>2000m away** and click Respond on a distant call → blocked with
   "You are too far from this call to respond."
8. Click **Close** → the call disappears from the MDT and its blip is removed; the
   `dispatch_calls` row's `status` becomes `closed`.
9. Go **off duty**, run `/mdt` → you are refused ("must be an on-duty emergency worker").
