// srp_inventory - App.tsx
// Top-level UI controller. Owns:
//   - subscribing to Lua state (useNuiState)
//   - Escape-to-close (postMessage close + fetchNui('close'))
//   - dispatching user intents to Lua (move/use/drop/give/useHotbar)
// All intents are fire-and-forget: the SERVER validates and pushes back a fresh
// setState, so we never mutate inventory locally beyond optimistic drag feedback.

import { useCallback, useEffect } from 'react';
import { useNuiState } from './util/nui';
import { fetchNui } from './util/fetchNui';
import type { ContainerId } from './types';
import Inventory from './components/Inventory';

export default function App() {
  const { visible, setVisible, state } = useNuiState();

  // Tell Lua to close, and optimistically hide the shell.
  const close = useCallback(() => {
    setVisible(false);
    void fetchNui('close');
  }, [setVisible]);

  // Global Escape handler while the UI is open.
  useEffect(() => {
    if (!visible) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        e.preventDefault();
        close();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [visible, close]);

  // ---- Intent dispatchers (all forward to the authoritative server) ----

  const onMove = useCallback(
    (
      fromContainer: ContainerId,
      fromSlot: number,
      toContainer: ContainerId,
      toSlot: number,
      count: number
    ) => {
      void fetchNui('move', { fromContainer, fromSlot, toContainer, toSlot, count });
    },
    []
  );

  const onUse = useCallback((container: ContainerId, slot: number) => {
    void fetchNui('useItem', { container, slot });
  }, []);

  const onDrop = useCallback((container: ContainerId, slot: number, count: number) => {
    void fetchNui('dropItem', { container, slot, count });
  }, []);

  const onGive = useCallback((container: ContainerId, slot: number, count: number) => {
    void fetchNui('giveItem', { container, slot, count });
  }, []);

  const onUseHotbar = useCallback((index: number) => {
    void fetchNui('useHotbar', { index });
  }, []);

  if (!visible || !state) return null;

  return (
    <div className="srp-overlay" onContextMenu={(e) => e.preventDefault()}>
      <Inventory
        state={state}
        onClose={close}
        onMove={onMove}
        onUse={onUse}
        onDrop={onDrop}
        onGive={onGive}
        onUseHotbar={onUseHotbar}
      />
    </div>
  );
}
