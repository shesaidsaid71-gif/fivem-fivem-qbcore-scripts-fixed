// srp_inventory - components/SlotCell.tsx
// A single inventory cell. Handles HTML5 drag source/target wiring, hover tooltip
// triggers and right-click context-menu triggers. It renders an item (icon + count
// + mini weight) or an empty slot. No business logic lives here — every drop emits
// an onMove intent the parent forwards to the server.

import { useState } from 'react';
import type { ContainerId, DragPayload, Item } from '../types';

interface SlotCellProps {
  container: ContainerId;
  slot: number;
  item?: Item;
  // Emit a move when something is dropped onto this cell.
  onMove: (
    fromContainer: ContainerId,
    fromSlot: number,
    toContainer: ContainerId,
    toSlot: number,
    count: number
  ) => void;
  // Tooltip + context-menu callbacks bubble cursor position up to <Inventory/>.
  onHover: (item: Item | null, x: number, y: number) => void;
  onContext: (container: ContainerId, slot: number, item: Item, x: number, y: number) => void;
  // Quick-use on double click.
  onQuickUse: (container: ContainerId, slot: number, item: Item) => void;
}

// Minimal emoji fallback per item (no image assets are shipped with the resource).
const ICONS: Record<string, string> = {
  water: '💧',
  bread: '🍞',
  phone: '📱',
  lockpick: '🗝️',
  bandage: '🩹',
  money: '💵',
  radio: '📻',
  repairkit: '🧰'
};

export default function SlotCell({
  container,
  slot,
  item,
  onMove,
  onHover,
  onContext,
  onQuickUse
}: SlotCellProps) {
  const [over, setOver] = useState(false);

  // --- Drag source ---
  const handleDragStart = (e: React.DragEvent) => {
    if (!item) return;
    // Hold Shift to move only half the stack (a simple split UX); else move all.
    const count = e.shiftKey && item.count > 1 ? Math.floor(item.count / 2) : item.count;
    const payload: DragPayload = { fromContainer: container, fromSlot: slot, count };
    e.dataTransfer.setData('application/json', JSON.stringify(payload));
    e.dataTransfer.effectAllowed = 'move';
  };

  // --- Drop target ---
  const handleDragOver = (e: React.DragEvent) => {
    e.preventDefault(); // required to allow a drop
    e.dataTransfer.dropEffect = 'move';
    if (!over) setOver(true);
  };

  const handleDragLeave = () => setOver(false);

  const handleDrop = (e: React.DragEvent) => {
    e.preventDefault();
    setOver(false);
    const raw = e.dataTransfer.getData('application/json');
    if (!raw) return;
    let payload: DragPayload;
    try {
      payload = JSON.parse(raw) as DragPayload;
    } catch {
      return;
    }
    // Ignore dropping a slot onto itself.
    if (payload.fromContainer === container && payload.fromSlot === slot) return;
    onMove(payload.fromContainer, payload.fromSlot, container, slot, payload.count);
  };

  return (
    <div
      className={`srp-slot${over ? ' srp-slot-over' : ''}${item ? ' srp-slot-filled' : ''}`}
      draggable={!!item}
      onDragStart={handleDragStart}
      onDragOver={handleDragOver}
      onDragLeave={handleDragLeave}
      onDrop={handleDrop}
      onMouseEnter={(e) => item && onHover(item, e.clientX, e.clientY)}
      onMouseMove={(e) => item && onHover(item, e.clientX, e.clientY)}
      onMouseLeave={() => onHover(null, 0, 0)}
      onContextMenu={(e) => {
        e.preventDefault();
        if (item) onContext(container, slot, item, e.clientX, e.clientY);
      }}
      onDoubleClick={() => item && onQuickUse(container, slot, item)}
    >
      <span className="srp-slot-index">{slot}</span>
      {item && (
        <>
          <span className="srp-slot-icon">{ICONS[item.item] ?? '📦'}</span>
          <span className="srp-slot-label">{item.label}</span>
          {item.count > 1 && <span className="srp-slot-count">{item.count}</span>}
        </>
      )}
    </div>
  );
}
