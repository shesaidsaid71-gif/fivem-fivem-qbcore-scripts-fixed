// srp_inventory - util/nui.ts
// Receives messages FROM Lua (SendNUIMessage) and exposes them as React state.
//
// Protocol (Lua -> NUI window 'message' events):
//   { action: 'open' }                       -> show the UI shell
//   { action: 'close' }                      -> hide the UI shell
//   { action: 'setState', state: <state> }   -> replace the whole inventory state
//
// A dev mock is provided so `npm run dev` renders a populated UI in the browser.

import { useEffect, useState, useCallback } from 'react';
import type { InventoryState } from '../types';
import { isBrowserDev } from './fetchNui';

// Message envelope shape coming from Lua.
interface NuiMessage {
  action: 'open' | 'close' | 'setState';
  state?: InventoryState;
}

// A representative mock so the UI is fully interactive in a plain browser.
const MOCK_STATE: InventoryState = {
  maxWeight: 120000,
  weight: 0, // recomputed below
  player: {
    slots: 30,
    items: {
      '1': { item: 'water', count: 2, label: 'Water Bottle', weight: 500, stackable: true, usable: true, image: 'water.png', description: 'A refreshing bottle of water.' },
      '2': { item: 'bread', count: 2, label: 'Bread', weight: 300, stackable: true, usable: true, image: 'bread.png', description: 'A loaf of bread.' },
      '3': { item: 'phone', count: 1, label: 'Phone', weight: 1000, stackable: false, usable: true, image: 'phone.png', description: 'A smartphone.' },
      '4': { item: 'bandage', count: 5, label: 'Bandage', weight: 100, stackable: true, usable: true, image: 'bandage.png', description: 'A clean bandage.' },
      '6': { item: 'lockpick', count: 3, label: 'Lockpick', weight: 200, stackable: true, usable: true, image: 'lockpick.png', description: 'A flimsy lockpick.' }
    }
  },
  hotbar: {
    slots: 5,
    items: {
      '1': { item: 'water', count: 1, label: 'Water Bottle', weight: 500, stackable: true, usable: true, image: 'water.png', description: 'A refreshing bottle of water.' }
    }
  },
  ground: {
    slots: 30,
    items: {
      '1': { item: 'radio', count: 1, label: 'Radio', weight: 800, stackable: false, usable: true, image: 'radio.png', description: 'A handheld radio.' }
    }
  }
};

// Sum the weight of the two limited containers (mirrors the server formula).
function recompute(state: InventoryState): number {
  let total = 0;
  for (const c of ['player', 'hotbar'] as const) {
    for (const key of Object.keys(state[c].items)) {
      const it = state[c].items[key];
      total += it.weight * it.count;
    }
  }
  return total;
}

/**
 * Hook returning the current inventory state and whether the UI is visible.
 * Subscribes to Lua window messages; falls back to a mock in browser dev.
 */
export function useNuiState() {
  const [visible, setVisible] = useState<boolean>(false);
  const [state, setState] = useState<InventoryState | null>(null);

  const handle = useCallback((event: MessageEvent<NuiMessage>) => {
    const data = event.data;
    if (!data || typeof data.action !== 'string') return;

    switch (data.action) {
      case 'open':
        setVisible(true);
        break;
      case 'close':
        setVisible(false);
        break;
      case 'setState':
        if (data.state) {
          // Trust the server's weight, but if absent (dev), recompute defensively.
          const incoming = { ...data.state };
          if (typeof incoming.weight !== 'number') {
            incoming.weight = recompute(incoming);
          }
          setState(incoming);
        }
        break;
    }
  }, []);

  useEffect(() => {
    window.addEventListener('message', handle);
    return () => window.removeEventListener('message', handle);
  }, [handle]);

  // Browser dev bootstrap: open immediately with the mock data.
  useEffect(() => {
    if (isBrowserDev()) {
      const seeded = { ...MOCK_STATE, weight: recompute(MOCK_STATE) };
      setState(seeded);
      setVisible(true);
    }
  }, []);

  return { visible, setVisible, state, setState };
}
