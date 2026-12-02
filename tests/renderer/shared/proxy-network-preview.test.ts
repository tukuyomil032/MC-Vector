import { describe, expect, it } from 'vitest';
import { planProxyBackendPorts } from '@/renderer/shared/proxy-network-preview';

describe('planProxyBackendPorts', () => {
  it('starts at 25566 and skips the proxy port', () => {
    const ports = planProxyBackendPorts(12, 25577);

    expect(ports).toHaveLength(12);
    expect(ports[0]).toBe(25566);
    expect(ports[10]).toBe(25576);
    expect(ports[11]).toBe(25578);
  });

  it('skips the first backend port when that is the proxy port', () => {
    expect(planProxyBackendPorts(2, 25566)).toEqual([25567, 25568]);
  });

  it('does not skip a port when the proxy port is unknown', () => {
    expect(planProxyBackendPorts(2, null)).toEqual([25566, 25567]);
  });

  it('returns no ports for an empty backend selection', () => {
    expect(planProxyBackendPorts(0, 25577)).toEqual([]);
  });

  it('returns null after exhausting valid TCP ports', () => {
    const ports = planProxyBackendPorts(39_971, null);

    expect(ports[39_969]).toBe(65_535);
    expect(ports[39_970]).toBeNull();
  });
});
