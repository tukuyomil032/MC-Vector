const BACKEND_PORT_START = 25566;

/** Returns backend ports in build order, skipping the proxy listener and exhausting at 65535. */
export function planProxyBackendPorts(
  count: number,
  proxyPort: number | null,
): Array<number | null> {
  const ports: Array<number | null> = [];
  let nextPort = BACKEND_PORT_START;

  for (let index = 0; index < Math.max(0, Math.floor(count)); index += 1) {
    if (nextPort === proxyPort) nextPort += 1;
    ports.push(nextPort <= 65535 ? nextPort : null);
    nextPort += 1;
  }

  return ports;
}
