/*
  srp_hud :: html/script.js
  Vanilla NUI controller. Receives messages from the Lua client and paints bars.

  MESSAGE PROTOCOL (must match client/main.lua & client/vehicle.lua):
    { action: 'hudVisible',     value: true|false }
        -> show/hide the whole HUD root.
    { action: 'status',         payload: { health, armor, hunger, thirst,
                                            stress, stamina, oxygen } }
        -> each field is 0..100. A MISSING field is left unchanged.
        -> stress/stamina/oxygen: a field equal to null/undefined hides that pill;
           any numeric value reveals it.
    { action: 'vehicleVisible', value: true|false }
        -> show/hide the vehicle cluster.
    { action: 'vehicle',        payload: { speed, fuel, gear, belt, engine } }
        -> speed:int, fuel:0..100, gear:string, belt:bool, engine:0..100.
           Missing fields are left unchanged.

  Because Lua only sends CHANGED values, this file must treat every field as
  optional and never assume a full payload.
*/

(function () {
    'use strict';

    // Cache DOM references once (cheaper than re-querying every message).
    const el = {
        root: document.getElementById('hud-root'),

        vehCluster: document.getElementById('vehicle-cluster'),
        speed: document.getElementById('veh-speed'),
        unit: document.getElementById('veh-unit'),
        gear: document.getElementById('veh-gear'),
        belt: document.getElementById('belt-indicator'),
        beltText: document.getElementById('belt-text'),
        barFuel: document.getElementById('bar-fuel'),
        barEngine: document.getElementById('bar-engine'),

        barHealth: document.getElementById('bar-health'),
        barArmor: document.getElementById('bar-armor'),
        barHunger: document.getElementById('bar-hunger'),
        barThirst: document.getElementById('bar-thirst'),
        barStress: document.getElementById('bar-stress'),
        barStamina: document.getElementById('bar-stamina'),
        barOxygen: document.getElementById('bar-oxygen'),

        pillStress: document.getElementById('pill-stress'),
        pillStamina: document.getElementById('pill-stamina'),
        pillOxygen: document.getElementById('pill-oxygen'),
    };

    // Clamp a value to 0..100 so a bad number can never overflow the bar.
    function clamp(v) {
        v = Number(v);
        if (isNaN(v)) return 0;
        if (v < 0) return 0;
        if (v > 100) return 100;
        return v;
    }

    // Set a vertical "pill" fill height (status bars grow bottom-up).
    function setPill(node, value) {
        if (!node) return;
        node.style.height = clamp(value) + '%';
    }

    // Set a horizontal "vbar" fill width and toggle the low-warning color.
    function setVBar(node, value, lowThreshold) {
        if (!node) return;
        const v = clamp(value);
        node.style.width = v + '%';
        if (typeof lowThreshold === 'number') {
            node.classList.toggle('low', v <= lowThreshold);
        }
    }

    // ---- STATUS handling ----
    function handleStatus(p) {
        if (p.health  !== undefined) setPill(el.barHealth, p.health);
        if (p.armor   !== undefined) setPill(el.barArmor, p.armor);
        if (p.hunger  !== undefined) setPill(el.barHunger, p.hunger);
        if (p.thirst  !== undefined) setPill(el.barThirst, p.thirst);

        // Stress / stamina / oxygen are optional pills.
        // A defined numeric value reveals the pill; we only hide on explicit null.
        if ('stress' in p) {
            if (p.stress === null) {
                el.pillStress.classList.add('hidden');
            } else {
                el.pillStress.classList.remove('hidden');
                setPill(el.barStress, p.stress);
            }
        }
        if ('stamina' in p) {
            if (p.stamina === null) {
                el.pillStamina.classList.add('hidden');
            } else {
                el.pillStamina.classList.remove('hidden');
                setPill(el.barStamina, p.stamina);
            }
        }
        if ('oxygen' in p) {
            if (p.oxygen === null) {
                el.pillOxygen.classList.add('hidden');
            } else {
                el.pillOxygen.classList.remove('hidden');
                setPill(el.barOxygen, p.oxygen);
            }
        }
    }

    // ---- VEHICLE handling ----
    function handleVehicle(p) {
        if (p.speed !== undefined) {
            el.speed.textContent = p.speed;
        }
        if (p.fuel !== undefined) {
            setVBar(el.barFuel, p.fuel, 20); // warn red at <=20%
        }
        if (p.engine !== undefined) {
            setVBar(el.barEngine, p.engine, 30); // warn red at <=30%
        }
        if (p.gear !== undefined) {
            el.gear.textContent = p.gear;
        }
        if (p.belt !== undefined) {
            if (p.belt) {
                el.belt.classList.remove('off');
                el.belt.classList.add('on');
                el.beltText.textContent = 'BELT';
            } else {
                el.belt.classList.remove('on');
                el.belt.classList.add('off');
                el.beltText.textContent = 'BELT';
            }
        }
    }

    // Lua tells us which unit to display via config-driven speed values;
    // we set the unit label once on first vehicle reveal based on a global hint.
    // (Speed is already converted in Lua, so JS only needs the label.)
    function setUnitLabel(useMph) {
        el.unit.textContent = useMph ? 'mph' : 'km/h';
    }

    // ---- Main NUI message dispatcher ----
    window.addEventListener('message', function (event) {
        const data = event.data;
        if (!data || !data.action) return;

        switch (data.action) {
            case 'hudVisible':
                el.root.classList.toggle('hidden', !data.value);
                break;

            case 'status':
                if (data.payload) handleStatus(data.payload);
                break;

            case 'vehicleVisible':
                el.vehCluster.classList.toggle('hidden', !data.value);
                break;

            case 'vehicle':
                if (data.payload) handleVehicle(data.payload);
                break;

            case 'config':
                // Optional one-time hint to set the speed unit label.
                if (typeof data.useMph === 'boolean') setUnitLabel(data.useMph);
                break;

            default:
                break;
        }
    });
})();
