import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import type { MinecraftServer } from '@/renderer/shared/server declaration';
import ServerSettings from '@/renderer/components/properties/ServerSettings';
import { notify } from '@/renderer/shared/notify';
import { hasUnsavedViewChanges } from '@/renderer/components/properties/use-unsaved-changes-guard';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  getNgrokSnapshotMock,
  onNgrokStatusChangeMock,
  clearNgrokTokenMock,
  hasNgrokTokenMock,
  setNgrokTokenMock,
  startNgrokMock,
  stopNgrokMock,
  getJavaVersionsMock,
} = vi.hoisted(() => ({
  getNgrokSnapshotMock: vi.fn(),
  onNgrokStatusChangeMock: vi.fn(),
  clearNgrokTokenMock: vi.fn(),
  hasNgrokTokenMock: vi.fn(),
  setNgrokTokenMock: vi.fn(),
  startNgrokMock: vi.fn(),
  stopNgrokMock: vi.fn(),
  getJavaVersionsMock: vi.fn(),
}));

vi.mock('@/i18n', () => ({
  useTranslation: () => ({ t: (key: string) => key }),
}));
vi.mock('@/lib/ngrok-commands', () => ({
  getNgrokSnapshot: getNgrokSnapshotMock,
  clearNgrokToken: clearNgrokTokenMock,
  hasNgrokToken: hasNgrokTokenMock,
  onNgrokStatusChange: onNgrokStatusChangeMock,
  setNgrokToken: setNgrokTokenMock,
  startNgrok: startNgrokMock,
  stopNgrok: stopNgrokMock,
}));
vi.mock('@/lib/java-commands', () => ({
  getJavaVersions: getJavaVersionsMock,
}));
vi.mock('@/lib/file-commands', () => ({
  deleteItem: vi.fn(),
  getManagedDirectorySize: vi.fn(async () => ({ bytes: 0, complete: true })),
  listFiles: vi.fn(async () => []),
}));
vi.mock('@/lib/clipboard-commands', () => ({
  copyToClipboard: vi.fn(),
}));
vi.mock('@/renderer/shared/notify', () => ({
  notify: { error: vi.fn(), success: vi.fn(), info: vi.fn(), warning: vi.fn() },
}));
vi.mock('@/renderer/components/JavaManagerModal', () => ({
  default: () => null,
}));
vi.mock('@/renderer/components/VersionUpgradeWizard', () => ({
  default: () => null,
}));

const server = {
  id: 'server-a',
  name: 'Server A',
  version: '1.21',
  software: 'Paper',
  port: 25565,
  memory: 2048,
  path: '/servers/server-a',
  status: 'offline',
} as MinecraftServer;

function settingsElement(current: MinecraftServer, onSave = vi.fn().mockResolvedValue(undefined)) {
  return (
    <ServerSettings
      server={current}
      onSave={onSave}
      onServerVersionChanged={vi.fn()}
      onOpenNgrokGuide={vi.fn()}
    />
  );
}

// Arc dialogs and motion mount slowly in jsdom, and the full suite runs in parallel, so allow more time per test.
vi.setConfig({ testTimeout: 20_000 });

beforeEach(() => {
  onNgrokStatusChangeMock.mockReset().mockResolvedValue(() => {});
  getNgrokSnapshotMock
    .mockReset()
    .mockResolvedValue({ status: 'stopped', url: null, serverId: null, recentLog: [] });
  clearNgrokTokenMock.mockReset().mockResolvedValue(undefined);
  hasNgrokTokenMock.mockReset().mockResolvedValue(true);
  setNgrokTokenMock.mockReset().mockResolvedValue(undefined);
  startNgrokMock.mockReset().mockResolvedValue(undefined);
  stopNgrokMock.mockReset().mockResolvedValue(undefined);
  getJavaVersionsMock.mockReset().mockResolvedValue([]);
});

describe('ServerSettings ngrok token', () => {
  it('keeps the stored token when the change-token dialog is cancelled', async () => {
    render(settingsElement(server));

    fireEvent.click(
      await screen.findByRole('button', { name: 'serverSettings.ngrok.changeToken' }),
    );
    expect(await screen.findByText('serverSettings.ngrok.tokenRequired.title')).toBeInTheDocument();
    fireEvent.click(
      screen.getByRole('button', { name: 'serverSettings.ngrok.tokenRequired.cancel' }),
    );

    await waitFor(() =>
      expect(
        screen.queryByText('serverSettings.ngrok.tokenRequired.title'),
      ).not.toBeInTheDocument(),
    );
    expect(clearNgrokTokenMock).not.toHaveBeenCalled();
    expect(setNgrokTokenMock).not.toHaveBeenCalled();
  });
});

describe('ServerSettings edits across server updates', () => {
  it('displays the current JAR identity and saves only the latest profile values', async () => {
    const onSave = vi.fn().mockResolvedValue(undefined);
    const { rerender } = render(settingsElement(server, onSave));
    const software = screen.getByLabelText('serverSettings.serverSoftware');
    const version = screen.getByLabelText('serverSettings.version');
    const save = screen.getByTestId('server-settings-save-button');

    expect(software).toHaveAttribute('readonly');
    expect(version).toHaveAttribute('readonly');

    rerender(settingsElement({ ...server, software: 'Purpur', version: '1.21.4' }, onSave));
    expect(software).toHaveValue('Purpur');
    expect(version).toHaveValue('1.21.4');
    expect(save).toBeDisabled();

    fireEvent.change(screen.getByTestId('server-settings-name-input'), {
      target: { value: 'Renamed' },
    });
    fireEvent.click(save);
    await waitFor(() =>
      expect(onSave).toHaveBeenCalledWith(
        expect.objectContaining({ name: 'Renamed', software: 'Purpur', version: '1.21.4' }),
      ),
    );
  });

  it('keeps an unsaved name when the server status changes', () => {
    const { rerender } = render(settingsElement(server));
    const nameInput = screen.getByTestId('server-settings-name-input') as HTMLInputElement;
    fireEvent.change(nameInput, { target: { value: 'Edited name' } });

    rerender(settingsElement({ ...server, status: 'online' }));

    expect(nameInput).toHaveValue('Edited name');
  });

  it('follows a server port change when the port field was not edited', () => {
    const { rerender } = render(settingsElement(server));

    rerender(settingsElement({ ...server, port: 25600 }));

    expect(screen.getByLabelText('serverSettings.port')).toHaveValue('25600');
  });

  it('keeps an edited port when the saved server port changes underneath it', () => {
    const { rerender } = render(settingsElement(server));
    const portInput = screen.getByLabelText('serverSettings.port');
    fireEvent.change(portInput, { target: { value: '25700' } });
    // NumberField commits a typed value on blur or Enter.
    fireEvent.blur(portInput);

    rerender(settingsElement({ ...server, port: 25600 }));

    expect(screen.getByLabelText('serverSettings.port')).toHaveValue('25700');
  });
});

describe('ServerSettings unsaved changes', () => {
  it('enables save only after a field differs from the saved server, and guards the window', () => {
    render(settingsElement(server));
    const save = screen.getByTestId('server-settings-save-button');
    expect(save).toBeDisabled();
    expect(hasUnsavedViewChanges()).toBe(false);

    fireEvent.change(screen.getByTestId('server-settings-name-input'), {
      target: { value: 'Renamed' },
    });

    expect(save).toBeEnabled();
    expect(screen.getByText('serverSettings.unsavedChanges')).toBeInTheDocument();
    expect(hasUnsavedViewChanges()).toBe(true);
    const event = new Event('beforeunload', { cancelable: true });
    window.dispatchEvent(event);
    expect(event.defaultPrevented).toBe(true);
  });
});

describe('ServerSettings auto restart and auto backup fields', () => {
  it('disables the restart limits while auto restart is off, and enables them when it is switched on', () => {
    render(settingsElement({ ...server, autoRestartOnCrash: false }));
    const retries = screen.getByLabelText('serverSettings.autoRestart.maxRetries');
    const delay = screen.getByLabelText('serverSettings.autoRestart.delaySeconds');
    expect(retries).toBeDisabled();
    expect(delay).toBeDisabled();

    fireEvent.click(screen.getByTestId('auto-restart-toggle'));

    expect(retries).not.toBeDisabled();
    expect(delay).not.toBeDisabled();
  });

  it('disables the backup schedule fields while auto backup is off', () => {
    render(settingsElement({ ...server, autoBackupEnabled: false }));

    expect(screen.getByLabelText('serverSettings.autoBackup.intervalMinutes')).toBeDisabled();
    expect(screen.getByLabelText('serverSettings.autoBackup.retainCount')).toBeDisabled();
    expect(screen.getByLabelText('serverSettings.autoBackup.retainDays')).toBeDisabled();
  });
});

it('restores a running tunnel when settings mounts again', async () => {
  getNgrokSnapshotMock.mockResolvedValue({
    status: 'connected',
    url: 'tcp://0.tcp.ngrok.io:12345',
    serverId: server.id,
    recentLog: ['connected'],
  });
  render(settingsElement(server));
  expect(await screen.findByTestId('ngrok-online-badge')).toBeInTheDocument();
  expect(screen.getByText('0.tcp.ngrok.io:12345')).toBeInTheDocument();
});

it('reports tunnel start failures through the existing toast', async () => {
  startNgrokMock.mockRejectedValueOnce(new Error('Tunnel could not start'));
  render(settingsElement(server));
  fireEvent.click(await screen.findByTestId('ngrok-toggle'));
  await waitFor(() => expect(notify.error).toHaveBeenCalledWith('Error: Tunnel could not start'));
});

it('does not show another server tunnel as active', async () => {
  getNgrokSnapshotMock.mockResolvedValue({
    status: 'connected',
    url: 'tcp://0.tcp.ngrok.io:12345',
    serverId: 'another-server',
    recentLog: [],
  });
  render(settingsElement(server));
  await waitFor(() => expect(getNgrokSnapshotMock).toHaveBeenCalled());
  expect(screen.queryByTestId('ngrok-online-badge')).not.toBeInTheDocument();
});

it('shows the tunnel as on while ngrok downloads for this server', async () => {
  render(settingsElement(server));
  await waitFor(() => expect(onNgrokStatusChangeMock).toHaveBeenCalled());
  const listener = onNgrokStatusChangeMock.mock.calls[0][0] as (data: {
    status: string;
    serverId?: string;
  }) => void;
  act(() => listener({ status: 'downloading', serverId: server.id }));
  expect(await screen.findByTestId('ngrok-online-badge')).toBeInTheDocument();
});
