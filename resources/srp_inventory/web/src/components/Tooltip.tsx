// srp_inventory - components/Tooltip.tsx
// Floating hover tooltip showing an item's label, per-unit + total weight,
// description and count. Positioned next to the cursor via fixed coordinates.

import type { Item } from '../types';

interface TooltipProps {
  item: Item;
  x: number;
  y: number;
}

// Format grams into a compact "1.5 kg" / "500 g" string.
function fmtWeight(grams: number): string {
  if (grams >= 1000) return `${(grams / 1000).toFixed(2)} kg`;
  return `${grams} g`;
}

export default function Tooltip({ item, x, y }: TooltipProps) {
  return (
    <div className="srp-tooltip" style={{ left: x + 16, top: y + 16 }}>
      <div className="srp-tooltip-header">
        <span className="srp-tooltip-name">{item.label}</span>
        <span className="srp-tooltip-count">x{item.count}</span>
      </div>
      <div className="srp-tooltip-desc">{item.description}</div>
      <div className="srp-tooltip-meta">
        <span>Unit: {fmtWeight(item.weight)}</span>
        <span>Total: {fmtWeight(item.weight * item.count)}</span>
      </div>
      <div className="srp-tooltip-tags">
        {item.usable && <span className="srp-tag srp-tag-use">Usable</span>}
        {item.stackable && <span className="srp-tag srp-tag-stack">Stackable</span>}
      </div>
    </div>
  );
}
