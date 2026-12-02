import { useI18nStore } from '@/i18n';
import ProxySetupView from '@/renderer/components/ProxySetupView';
import type { MinecraftServer } from '@/renderer/shared/server declaration';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { confirmMock } = vi.hoisted(() => ({ confirmMock: vi.fn() }));
vi.mock('@/renderer/components/AppFeedbackProvider', () => ({
  useAppFeedback: () => ({ confirm: confirmMock }),
}));

const servers = [
  { id: 'server-1', name: 'Lobby', software: 'Paper', version: '1.21.4', port: 25565 },
  { id: 'server-2', name: 'Survival', software: 'Paper', version: '1.21.4', port: 25566 },
  { id: 'proxy-1', name: 'Edge Proxy', software: 'Velocity', version: '3.4.0', port: 25577 },
] as unknown as MinecraftServer[];

describe('ProxySetupView', () => {
  beforeEach(() => {
    useI18nStore.setState({ currentLocale: 'en' });
    confirmMock.mockReset().mockResolvedValue(true);
  });

  it('shows the combined proxy diagram and only offers eligible backend servers', () => {
    render(<ProxySetupView servers={servers} onBuildNetwork={vi.fn()} onOpenHelp={vi.fn()} />);

    expect(screen.getByTestId('proxy-view')).toBeInTheDocument();
    expect(screen.getByText('Players')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Velocity' })).toHaveAttribute(
      'aria-pressed',
      'true',
    );
    expect(screen.getByText('Recommended: modern and fast')).toBeInTheDocument();
    expect(screen.getByText('0 of 2 selected')).toBeInTheDocument();
    expect(screen.getByText('Press servers on the right to connect them')).toBeInTheDocument();
    expect(screen.queryByRole('checkbox', { name: 'Edge Proxy' })).not.toBeInTheDocument();
    expect(screen.getByRole('spinbutton', { name: 'Proxy Port' })).toHaveValue('25577');
  });

  it('shows an empty backend state when every server is filtered out', () => {
    render(<ProxySetupView servers={[servers[2]]} onBuildNetwork={vi.fn()} onOpenHelp={vi.fn()} />);

    expect(screen.getByText('No available backend servers')).toBeInTheDocument();
    expect(screen.queryByRole('checkbox', { name: 'Select all' })).not.toBeInTheDocument();
  });

  it('selects a backend tile and previews its current and planned ports', () => {
    render(<ProxySetupView servers={servers} onBuildNetwork={vi.fn()} onOpenHelp={vi.fn()} />);

    fireEvent.click(screen.getByRole('checkbox', { name: 'Lobby' }));

    const lobbyTile = screen.getByLabelText('Lobby').closest('label');
    expect(screen.getByRole('checkbox', { name: 'Lobby' })).toBeChecked();
    expect(lobbyTile).toHaveAttribute('title', 'Press to disconnect');
    expect(within(lobbyTile as HTMLElement).getByText('25565')).toBeInTheDocument();
    expect(within(lobbyTile as HTMLElement).getByText('25566')).toBeInTheDocument();
    expect(screen.getByText('Velocity :25577 → 1 servers')).toBeInTheDocument();
  });

  it('keeps the connector origin centered in the viewport while backend tiles scroll', () => {
    const longServerList = Array.from({ length: 8 }, (_, index) => ({
      id: `backend-${index + 1}`,
      name: `Backend ${index + 1}`,
      software: 'Paper',
      version: '1.21.4',
      port: 25565 + index,
    })) as MinecraftServer[];
    render(
      <ProxySetupView servers={longServerList} onBuildNetwork={vi.fn()} onOpenHelp={vi.fn()} />,
    );

    fireEvent.click(screen.getByRole('checkbox', { name: 'Backend 8' }));
    const scroller = screen.getByLabelText('Backend Servers');
    const connector = scroller.querySelector('svg path');
    expect(connector?.getAttribute('d')).toContain('M 0 215 ');

    Object.defineProperty(scroller, 'scrollTop', { configurable: true, value: 80 });
    fireEvent.scroll(scroller);

    const path = connector?.getAttribute('d') ?? '';
    expect(path).toContain('M 0 295 ');
    expect(295 - scroller.scrollTop).toBe(215);
  });

  it('keeps backend IDs in server list order and asks once before building', async () => {
    const onBuildNetwork = vi.fn();
    render(
      <ProxySetupView servers={servers} onBuildNetwork={onBuildNetwork} onOpenHelp={vi.fn()} />,
    );

    fireEvent.click(screen.getByRole('checkbox', { name: 'Survival' }));
    fireEvent.click(screen.getByRole('checkbox', { name: 'Lobby' }));
    fireEvent.click(screen.getByRole('button', { name: 'Build Network' }));

    await waitFor(() => expect(onBuildNetwork).toHaveBeenCalledOnce());
    expect(confirmMock).toHaveBeenCalledOnce();
    expect(onBuildNetwork).toHaveBeenCalledWith({
      proxySoftware: 'Velocity',
      proxyPort: 25577,
      backendServerIds: ['server-1', 'server-2'],
    });
  });

  it('keeps only backend IDs that are still listed when building', async () => {
    const onBuildNetwork = vi.fn();
    const { rerender } = render(
      <ProxySetupView servers={servers} onBuildNetwork={onBuildNetwork} onOpenHelp={vi.fn()} />,
    );
    fireEvent.click(screen.getByRole('checkbox', { name: 'Lobby' }));
    fireEvent.click(screen.getByRole('checkbox', { name: 'Survival' }));

    rerender(
      <ProxySetupView
        servers={servers.filter((server) => server.id !== 'server-1')}
        onBuildNetwork={onBuildNetwork}
        onOpenHelp={vi.fn()}
      />,
    );
    expect(screen.getByText('1 of 1 selected')).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: 'Build Network' }));

    await waitFor(() => expect(onBuildNetwork).toHaveBeenCalledOnce());
    expect(onBuildNetwork).toHaveBeenCalledWith(
      expect.objectContaining({ backendServerIds: ['server-2'] }),
    );
  });

  it('uses the one-confirm warning flow for fewer than two backends', async () => {
    const onBuildNetwork = vi.fn();
    render(
      <ProxySetupView servers={servers} onBuildNetwork={onBuildNetwork} onOpenHelp={vi.fn()} />,
    );
    fireEvent.click(screen.getByRole('checkbox', { name: 'Lobby' }));
    fireEvent.click(screen.getByRole('button', { name: 'Build Network' }));

    await waitFor(() => expect(onBuildNetwork).toHaveBeenCalledOnce());
    expect(confirmMock).toHaveBeenCalledOnce();
    expect(confirmMock).toHaveBeenCalledWith({
      title: 'Proxy Configuration',
      description: 'Only 1 or fewer servers selected. Build network anyway?',
      body: "Start configuration? This will rewrite each server's server.properties.",
      confirmLabel: 'Build Network',
    });
  });

  it('does not build when the confirm is canceled', async () => {
    confirmMock.mockResolvedValue(false);
    const onBuildNetwork = vi.fn();
    render(
      <ProxySetupView servers={servers} onBuildNetwork={onBuildNetwork} onOpenHelp={vi.fn()} />,
    );

    fireEvent.click(screen.getByRole('checkbox', { name: 'Lobby' }));
    fireEvent.click(screen.getByRole('button', { name: 'Build Network' }));

    await waitFor(() => expect(confirmMock).toHaveBeenCalledOnce());
    expect(onBuildNetwork).not.toHaveBeenCalled();
  });

  it('disables every control while the build is running', async () => {
    let finish: () => void = () => {};
    const onBuildNetwork = vi.fn(
      () =>
        new Promise<void>((resolve) => {
          finish = resolve;
        }),
    );
    render(
      <ProxySetupView servers={servers} onBuildNetwork={onBuildNetwork} onOpenHelp={vi.fn()} />,
    );

    fireEvent.click(screen.getByRole('checkbox', { name: 'Lobby' }));
    fireEvent.click(screen.getByRole('button', { name: 'Build Network' }));

    expect(await screen.findByRole('button', { name: 'Building...' })).toBeInTheDocument();
    expect(screen.getByRole('checkbox', { name: 'Lobby' })).toBeDisabled();
    expect(screen.getByRole('button', { name: 'Velocity' })).toBeDisabled();
    expect(screen.getByRole('spinbutton', { name: 'Proxy Port' })).toBeDisabled();
    expect(screen.getByTestId('proxy-view-help-button')).toBeDisabled();

    finish();
    expect(await screen.findByRole('button', { name: 'Build Network' })).toBeInTheDocument();
    expect(screen.getByRole('checkbox', { name: 'Lobby' })).toBeEnabled();
  });

  it('disables Build Network while the port draft is invalid, then clamps on blur', () => {
    render(<ProxySetupView servers={servers} onBuildNetwork={vi.fn()} onOpenHelp={vi.fn()} />);
    const port = screen.getByRole('spinbutton', { name: 'Proxy Port' });

    fireEvent.change(port, { target: { value: '65536' } });

    expect(screen.getByRole('button', { name: 'Build Network' })).toBeDisabled();
    fireEvent.blur(port);
    expect(screen.getByRole('button', { name: 'Build Network' })).toBeEnabled();
    expect(port).toHaveValue('65535');
  });
});
