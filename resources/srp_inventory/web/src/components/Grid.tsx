// srp_inventory - components/Grid.tsx
// Renders a fixed grid of SlotCell for one container. It owns no state; it simply
// maps slot indices 1..slots to either an item or an empty cell.

import type { ContainerId, ContainerState, Item } from '../types';
import SlotCell from './SlotCell';

interface GridProps {
  container: ContainerId;
  data: ContainerState;
  onMove: (
    fromContainer: ContainerId,
    fromSlot: number,
    toContainer: ContainerId,
    toSlot: number,
    count: number
  ) => void;
  onHover: (item: Item | null, x: number, y: number) => void;
  onContext: (container: ContainerId, slot: number, item: Item, x: number, y: number) => void;
  onQuickUse: (container: ContainerId, slot: number, item: Item) => void;
}

export default function Grid({
  container,
  data,
  onMove,
  onHover,
  onContext,
  onQuickUse
}: GridProps) {
  // Build a 1-based slot list so empty slots are still drop targets.
  const cells = [];
  for (let slot = 1; slot <= data.slots; slot++) {
    const item = data.items[String(slot)];
    cells.push(
      <SlotCell
        key={`${container}-${slot}`}
        container={container}
        slot={slot}
        item={item}
        onMove={onMove}
        onHover={onHover}
        onContext={onContext}
        onQuickUse={onQuickUse}
      />
    );
  }

  return <div className="srp-grid">{cells}</div>;
}
