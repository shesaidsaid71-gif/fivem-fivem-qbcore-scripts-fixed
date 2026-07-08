// srp_inventory - components/Hotbar.tsx
// The 5-slot quick-use bar. Reuses SlotCell so drag/drop, tooltip and context-menu
// behave identically to the main grid. A double-click (or number key in-game)
// triggers the slot via onQuickUse.

import type { ContainerState, ContainerId, Item } from '../types';
import SlotCell from './SlotCell';

interface HotbarProps {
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

export default function Hotbar({ data, onMove, onHover, onContext, onQuickUse }: HotbarProps) {
  const cells = [];
  for (let slot = 1; slot <= data.slots; slot++) {
    const item = data.items[String(slot)];
    cells.push(
      <div key={`hotbar-${slot}`} className="srp-hotbar-cell">
        {/* The keycap shows which number key triggers this slot in-game. */}
        <span className="srp-hotbar-key">{slot}</span>
        <SlotCell
          container="hotbar"
          slot={slot}
          item={item}
          onMove={onMove}
          onHover={onHover}
          onContext={onContext}
          onQuickUse={onQuickUse}
        />
      </div>
    );
  }

  return (
    <div className="srp-hotbar">
      <div className="srp-hotbar-title">Hotbar</div>
      <div className="srp-hotbar-row">{cells}</div>
    </div>
  );
}
