// srp_inventory - components/ContextMenu.tsx
// Right-click menu offering Use / Drop / Give. Each action calls back into the
// parent which forwards the intent to Lua (and ultimately the server).

import { useEffect, useRef } from 'react';
import type { ContainerId, Item } from '../types';

export interface ContextTarget {
  container: ContainerId;
  slot: number;
  item: Item;
  x: number;
  y: number;
}

interface ContextMenuProps {
  target: ContextTarget;
  onUse: (container: ContainerId, slot: number) => void;
  onDrop: (container: ContainerId, slot: number, count: number) => void;
  onGive: (container: ContainerId, slot: number, count: number) => void;
  onClose: () => void;
}

export default function ContextMenu({ target, onUse, onDrop, onGive, onClose }: ContextMenuProps) {
  const ref = useRef<HTMLDivElement>(null);

  // Dismiss on any outside click.
  useEffect(() => {
    const onDown = (e: MouseEvent) => {
      if (ref.current && !ref.current.contains(e.target as Node)) {
        onClose();
      }
    };
    window.addEventListener('mousedown', onDown);
    return () => window.removeEventListener('mousedown', onDown);
  }, [onClose]);

  const { container, slot, item } = target;
  // Ground items can't be "used"/"given" from here; they're picked up by dragging.
  const onGround = container === 'ground';

  return (
    <div ref={ref} className="srp-context" style={{ left: target.x, top: target.y }}>
      <div className="srp-context-title">{item.label}</div>

      {!onGround && item.usable && (
        <button
          className="srp-context-btn"
          onClick={() => {
            onUse(container, slot);
            onClose();
          }}
        >
          Use
        </button>
      )}

      {!onGround && (
        <>
          <button
            className="srp-context-btn"
            onClick={() => {
              // Drop one unit by default; splitting is done via drag.
              onDrop(container, slot, 1);
              onClose();
            }}
          >
            Drop 1
          </button>
          <button
            className="srp-context-btn"
            onClick={() => {
              onDrop(container, slot, item.count);
              onClose();
            }}
          >
            Drop All
          </button>
          <button
            className="srp-context-btn"
            onClick={() => {
              onGive(container, slot, 1);
              onClose();
            }}
          >
            Give 1
          </button>
        </>
      )}

      {onGround && <div className="srp-context-hint">Drag to your bag to pick up.</div>}
    </div>
  );
}
