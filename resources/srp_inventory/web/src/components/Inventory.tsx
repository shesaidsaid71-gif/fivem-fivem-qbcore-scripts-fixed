// srp_inventory - components/Inventory.tsx
// The main panel layout: player grid + ground grid side by side, the hotbar and
// weight bar beneath, plus the floating tooltip and right-click context menu.
// Owns only transient UI state (hover/context); all data mutations go to the server.

import { useState, useCallback } from 'react';
import type { ContainerId, InventoryState, Item } from '../types';
import Grid from './Grid';
import Hotbar from './Hotbar';
import WeightBar from './WeightBar';
import Tooltip from './Tooltip';
import ContextMenu, { type ContextTarget } from './ContextMenu';

interface InventoryProps {
  state: InventoryState;
  onClose: () => void;
  onMove: (
    fromContainer: ContainerId,
    fromSlot: number,
    toContainer: ContainerId,
    toSlot: number,
    count: number
  ) => void;
  onUse: (container: ContainerId, slot: number) => void;
  onDrop: (container: ContainerId, slot: number, count: number) => void;
  onGive: (container: ContainerId, slot: number, count: number) => void;
  onUseHotbar: (index: number) => void;
}

// Transient hover state for the tooltip.
interface HoverState {
  item: Item;
  x: number;
  y: number;
}

export default function Inventory({
  state,
  onClose,
  onMove,
  onUse,
  onDrop,
  onGive,
  onUseHotbar
}: InventoryProps) {
  const [hover, setHover] = useState<HoverState | null>(null);
  const [context, setContext] = useState<ContextTarget | null>(null);

  // Tooltip follow-cursor handler shared by all cells.
  const onHover = useCallback((item: Item | null, x: number, y: number) => {
    setHover(item ? { item, x, y } : null);
  }, []);

  // Open the right-click menu; close the tooltip so they don't overlap.
  const onContext = useCallback(
    (container: ContainerId, slot: number, item: Item, x: number, y: number) => {
      setHover(null);
      setContext({ container, slot, item, x, y });
    },
    []
  );

  // Double-click quick-use: hotbar slots route through onUseHotbar so the server
  // applies identical hotbar semantics; other containers use the generic use path.
  const onQuickUse = useCallback(
    (container: ContainerId, slot: number, item: Item) => {
      if (!item.usable) return;
      if (container === 'hotbar') {
        onUseHotbar(slot);
      } else if (container === 'player') {
        onUse(container, slot);
      }
    },
    [onUse, onUseHotbar]
  );

  return (
    <div className="srp-panel">
      <div className="srp-header">
        <div className="srp-title">Inventory</div>
        <button className="srp-close" onClick={onClose} aria-label="Close">
          ✕
        </button>
      </div>

      <div className="srp-columns">
        <section className="srp-column">
          <h2 className="srp-column-title">Backpack</h2>
          <Grid
            container="player"
            data={state.player}
            onMove={onMove}
            onHover={onHover}
            onContext={onContext}
            onQuickUse={onQuickUse}
          />
        </section>

        <section className="srp-column">
          <h2 className="srp-column-title">Ground</h2>
          <Grid
            container="ground"
            data={state.ground}
            onMove={onMove}
            onHover={onHover}
            onContext={onContext}
            onQuickUse={onQuickUse}
          />
        </section>
      </div>

      <div className="srp-footer">
        <Hotbar
          data={state.hotbar}
          onMove={onMove}
          onHover={onHover}
          onContext={onContext}
          onQuickUse={onQuickUse}
        />
        <WeightBar weight={state.weight} maxWeight={state.maxWeight} />
      </div>

      <div className="srp-hint">
        Drag to move · Shift-drag to split · Double-click to use · Right-click for options · Esc to close
      </div>

      {hover && <Tooltip item={hover.item} x={hover.x} y={hover.y} />}

      {context && (
        <ContextMenu
          target={context}
          onUse={onUse}
          onDrop={onDrop}
          onGive={onGive}
          onClose={() => setContext(null)}
        />
      )}
    </div>
  );
}
