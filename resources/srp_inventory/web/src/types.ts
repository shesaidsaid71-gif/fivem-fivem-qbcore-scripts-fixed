// srp_inventory - types.ts
// Shared shape of the data flowing Lua -> NUI. These mirror BuildState() in
// server/main.lua exactly. The server is authoritative, so the client only renders
// what it receives and never derives weight/labels on its own.

// The three logical containers the UI knows about.
export type ContainerId = 'player' | 'hotbar' | 'ground';

// A single item stack occupying one slot.
export interface Item {
  item: string;        // registry key, e.g. "water"
  count: number;       // how many in this stack
  label: string;       // human label from the server registry
  weight: number;      // grams PER UNIT (server-provided)
  stackable: boolean;
  usable: boolean;
  image?: string;      // filename hint (no assets shipped; UI uses an emoji fallback)
  description: string;
}

// A container: a fixed slot count plus a sparse map of occupied slots.
// `items` is keyed by the 1-based slot index as a STRING (JSON object keys).
export interface ContainerState {
  slots: number;
  items: Record<string, Item>;
}

// The complete UI state pushed by the server.
export interface InventoryState {
  player: ContainerState;
  hotbar: ContainerState;
  ground: ContainerState;
  weight: number;      // current total weight (grams) across weight-limited containers
  maxWeight: number;   // cap (grams)
}

// Payload carried during an HTML5 drag operation (serialized into dataTransfer).
export interface DragPayload {
  fromContainer: ContainerId;
  fromSlot: number;
  count: number;       // how many the drag intends to move (full stack by default)
}
