# srp_hud

A clean, modern, **low-resmon** status + vehicle HUD for **QBCore**, built with vanilla NUI (no build step).

Author: Henny Wijnfles
Version: 1.0.0

---

## Purpose

`srp_hud` draws two compact clusters in the bottom-right corner of the screen:

- **Status cluster** — health, armor, hunger, thirst, stress, stamina, and oxygen (oxygen only appears while underwater).
- **Vehicle cluster** — current speed (km/h or mph), fuel, current gear, a seatbelt indicator, and an engine-health bar. It only appears while you are in a vehicle.

The HUD is intentionally minimal (rounded bars, simple glyph icons) and is engineered to keep resmon near zero by:

- running the status loop on a slow, configurable tick (`Config.UpdateMs`, default 250ms),
- running the vehicle loop at 100ms **only while in a vehicle** (500ms idle otherwise),
- **caching the last value of every field and only calling `SendNUIMessage` when something actually changed**,
- hiding the entire vehicle div when you are on foot.

There is **no server script** — this resource only listens to events that the core and other resources already emit, so it never touches money, jobs, or rewards. Nothing to exploit here.

---

## Dependencies

These must be started **before** `srp_hud` in your `server.cfg`:

- `qb-core`
- `ox_lib`

(`ox_target` and `oxmysql` are part of the standard stack but are **not** used by this resource.)

---

## Install

1. Drop the `srp_hud` folder into your `resources` directory.
2. Add it to your `server.cfg` **after** its dependencies:

   ```cfg
   ensure qb-core
   ensure ox_lib
   ensure srp_hud
   ```

3. (Optional) If you run a fuel resource other than the built-in native fuel, see **Fuel resource swap** below.
4. Restart the server (or `ensure srp_hud`).

---

## Config options (`config.lua`)

| Option                | Default  | Description                                                                 |
|-----------------------|----------|-----------------------------------------------------------------------------|
| `Config.UseMph`       | `false`  | `false` = km/h, `true` = mph. Affects both the value and the unit label.    |
| `Config.UpdateMs`     | `250`    | Status-loop refresh interval in ms. Higher = lower resmon.                  |
| `Config.ShowStress`   | `true`   | Show the stress pill.                                                        |
| `Config.ShowStamina`  | `true`   | Show the stamina pill.                                                       |
| `Config.ShowOxygen`   | `true`   | Show the oxygen pill (only ever visible while underwater).                   |
| `Config.ShowVehicleHud`| `true`  | Master switch for the entire vehicle cluster + loop.                         |
| `Config.SeatbeltKey`  | `"B"`    | Default key to toggle the seatbelt (rebindable in Settings > Key Bindings). |

---

## Seatbelt behaviour

- Press the seatbelt key (default **B**) while in a vehicle to toggle the belt.
- **Belt OFF** sets `SetPedConfigFlag(ped, 32, false)` and tunes `SetFlyThroughWindscreenParams`, so the ped **can fly through the windscreen on hard crashes** (realism).
- **Belt ON** sets the flag back to `true`, locking the ped in.
- The belt always resets to **OFF** when you enter a new vehicle.
- A subtle frontend beep + an `ox_lib` notify confirm each toggle, and the on-screen indicator turns green (on) / pulsing red (off).

You can rebind the key in **Settings > Key Bindings > FiveM** (it is registered via `RegisterKeyMapping`).

---

## Fuel resource swap

By default the vehicle HUD reads fuel with the native `GetVehicleFuelLevel(veh)`.
If you use **LegacyFuel** or **ox_fuel**, open `client/vehicle.lua`, find the `getFuel` function, and replace the single line:

```lua
-- Native (default):
return GetVehicleFuelLevel(veh)

-- LegacyFuel:
-- return exports['LegacyFuel']:GetFuel(veh)

-- ox_fuel:
-- return exports['ox_fuel']:GetFuel(veh)
```

---

## Events this resource listens to

These are **inbound** events fired by qb-core / qb-smallresources (or your own scripts). `srp_hud` does not require you to add anything if you run a standard QBCore stack.

| Event                              | Args                | Purpose                                  |
|------------------------------------|---------------------|------------------------------------------|
| `hud:client:UpdateNeeds`           | `hunger, thirst`    | Update hunger/thirst (0–100).            |
| `hud:client:UpdateStress`          | `stress`            | Update stress (0–100).                   |
| `QBCore:Client:OnPlayerLoaded`     | —                   | Show HUD, prime needs from metadata.     |
| `QBCore:Client:OnPlayerUnload`     | —                   | Hide HUD.                                |
| `QBCore:Player:SetPlayerData`      | `PlayerData`        | Refresh needs from updated metadata.     |

If your framework uses different need events, trigger the two `hud:client:*` events above with the right values.

### Exports

None. This resource is self-contained and presentation-only.

---

## NUI message protocol (for developers)

The Lua client talks to the NUI via `SendNUIMessage`. Lua only sends **changed** fields, so the JS treats every field as optional.

```text
{ action = 'hudVisible',     value = true|false }
{ action = 'status',         payload = { health, armor, hunger, thirst, stress, stamina, oxygen } }  -- each 0..100, missing = unchanged
{ action = 'vehicleVisible', value = true|false }
{ action = 'vehicle',        payload = { speed, fuel, gear, belt, engine } }                          -- missing = unchanged
{ action = 'config',         useMph = true|false }                                                    -- sets the unit label once
```

---

## In-game test checklist

1. **Spawn in** — the status cluster (health/armor/hunger/thirst) appears bottom-right.
2. **Take damage** — the red health bar drops; pick up body armor and the blue armor bar fills.
3. **Eat / drink** — hunger/thirst bars react to `hud:client:UpdateNeeds`.
4. **Sprint** — the green stamina bar fills as you tire (it represents fatigue), then drains as you recover.
5. **Trigger stress** (e.g. shooting, if your stress resource is active) — the purple stress bar rises.
6. **Swim underwater** — the cyan oxygen pill appears and drains; it disappears when you surface.
7. **Enter a vehicle** — the vehicle cluster appears above the status cluster; speed, gear, fuel, and engine update live.
8. **Press B** (or your bound key) — the belt indicator turns green and you hear a beep; press again to turn it red.
9. **Crash hard with the belt OFF** — you fly through the windscreen. With the belt ON, you stay put.
10. **Exit the vehicle** — the vehicle cluster disappears.
11. **Open `txAdmin`/console resmon** — `srp_hud` should sit at/near `0.00ms` idle and stay very low in a vehicle.
