// srp_inventory - util/fetchNui.ts
// Typed helper for posting NUI callbacks back to the Lua client.
// In CFX, fetch('https://<resource>/<cb>') is intercepted by RegisterNUICallback.
// In a plain browser (npm run dev) there is no host, so we resolve to a mock so the
// UI stays interactive while designing.

// Detect the resource name CFX injects; falls back for browser dev.
function getResourceName(): string {
  // GetParentResourceName is provided by the CFX NUI runtime only.
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  const w = window as any;
  if (typeof w.GetParentResourceName === 'function') {
    return w.GetParentResourceName();
  }
  return 'srp_inventory';
}

// Heuristic: are we running inside the FiveM NUI or a normal browser tab?
export function isBrowserDev(): boolean {
  return !(window as unknown as { invokeNative?: unknown }).invokeNative;
}

/**
 * Post a callback to the Lua client and return its JSON response.
 * @param cb   the RegisterNUICallback name (e.g. 'move', 'close')
 * @param data payload object forwarded to Lua
 */
export async function fetchNui<TResponse = unknown, TData = unknown>(
  cb: string,
  data?: TData
): Promise<TResponse> {
  // Browser dev: short-circuit with a benign response so handlers don't throw.
  if (isBrowserDev()) {
    return { ok: true } as unknown as TResponse;
  }

  const resource = getResourceName();
  const resp = await fetch(`https://${resource}/${cb}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json; charset=UTF-8' },
    body: JSON.stringify(data ?? {})
  });

  // CFX always responds with JSON from cb(...); guard against empty bodies.
  const text = await resp.text();
  return (text ? JSON.parse(text) : {}) as TResponse;
}
