# srp_inventory

A server-authoritative QBCore inventory with a custom **React 18 + TypeScript** NUI.
Drag & drop between a backpack grid, a shared ground grid and a 5-slot hotbar, with a
live weight system and DB persistence. The server decides everything — the client only
sends intents and renders the state it gets back.

---

## Features

- **React + TypeScript UI** built with Vite (no extra DnD library — native HTML5 drag & drop).
- **Drag / swap / split** items between the backpack, ground and hotbar (Shift-drag splits a stack).
- **5-slot hotbar** triggered by number keys `1`–`5` in-game or double-click in the UI.
- **Weight system** computed server-side; the weight bar turns amber at 75% and red at 90%.
- **Hover tooltip** (label, per-unit + total weight, description, count) and a **right-click context menu** (Use / Drop / Give).
- **Server-authoritative & DB-persisted** per `citizenid` via `oxmysql`.
- Anti-abuse: Player existence checks, per-source cooldown, numeric clamping, server-side distance checks for ground/give.

## Dependencies

- `qb-core`
- `oxmysql`
- `ox_lib`
- `ox_target`

## Install

1. Drop `srp_inventory` into your `resources` folder.
2. Import the SQL: run `sql/srp_inventory.sql` against your database (creates `player_inventory`).
3. Build the UI (the orchestrator usually does this for you):
   ```bash
   cd web
   npm install
   npm run build
   ```
   This produces `web/dist/index.html` and `web/dist/assets/*`, which `fxmanifest.lua` serves.
4. Add `ensure srp_inventory` to your `server.cfg` (after qb-core, oxmysql, ox_lib, ox_target).

## Config options (`config.lua`)

| Key | Default | Meaning |
| --- | --- | --- |
| `Config.OpenKey` | `'I'` | Default keybind to toggle the inventory (rebindable in the pause menu). |
| `Config.Slots` | `30` | Backpack slot count. |
| `Config.HotbarSlots` | `5` | Hotbar slot count. |
| `Config.GroundSlots` | `30` | Shared ground grid slot count. |
| `Config.MaxWeight` | `120000` | Carry cap in grams (player + hotbar). |
| `Config.GroundRadius` | `5.0` | Proximity envelope for ground interactions. |
| `Config.ActionCooldown` | `120` | Minimum ms between accepted actions per source (anti-spam). |
| `Config.Items` | _table_ | Item registry: `label`, `weight`, `stackable`, `usable`, `image`, `description`. |
| `Config.StarterItems` | _table_ | Loadout granted on a citizen's first load. |

> Weight and stackability are read **only** from `Config.Items` on the server. The client can never inflate weight or fake an item.

## Events & exports

### Server events (client → server intents)
- `srp_inventory:server:move` `{ fromContainer, fromSlot, toContainer, toSlot, count }`
- `srp_inventory:server:use` `{ container, slot }`
- `srp_inventory:server:drop` `{ container, slot, count }`
- `srp_inventory:server:give` `{ container, slot, count }`
- `srp_inventory:server:useHotbar` `{ index }`

### Callback
- `srp_inventory:getState` — returns the full authoritative `InventoryState`.

### Client event (server → client)
- `srp_inventory:client:setState` — pushes the new authoritative state into the NUI.

### Hook for other resources
- `srp_inventory:server:itemUsed` `(src, itemName, metadata)` — fired server-side when a usable item is used. Listen here to apply effects (e.g. heal on `bandage`).

### Export
- `exports['srp_inventory']:AddItem(src, item, count, container?, metadata?)` → `boolean`
  Grants items the authoritative way (validates registry + weight cap). `container` defaults to `'player'`.

## NUI ⇆ Lua message protocol

**Lua → NUI** (`SendNUIMessage`):
- `{ action = 'open' }` — show the shell
- `{ action = 'close' }` — hide the shell
- `{ action = 'setState', state = <InventoryState> }` — replace UI state

**NUI → Lua** (`fetchNui` / `RegisterNUICallback`): `move`, `useItem`, `dropItem`, `giveItem`, `useHotbar`, `close`.

## Browser dev (UI only)

```bash
cd web
npm install
npm run dev
```
`fetchNui` and `util/nui.ts` detect a plain browser and seed a mock inventory so you can
design the UI without the game running.

## In-game test checklist

1. Connect, press **I** — the inventory opens with your starter loadout.
2. **Drag** an item to an empty backpack slot — it moves; release focus with **Esc**.
3. **Shift-drag** a stack of bread/water onto an empty slot — it splits in half.
4. **Drag** an item onto the **Ground** column — it drops; drag it back to pick it up.
5. **Double-click** water in the hotbar (or press **1**) — you get a "used" notification and one is consumed.
6. **Right-click** an item → **Give 1** while standing next to another player — they receive it.
7. Load up heavy items (repair kits) — the **weight bar** turns amber then red, and over-cap moves are rejected.
8. Reconnect — your inventory is exactly as you left it (DB persisted).
