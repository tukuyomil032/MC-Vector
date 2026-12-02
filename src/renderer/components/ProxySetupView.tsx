import { Button } from '@/components/arc/button/button';
import { NumberField } from '@/components/arc/number-field/number-field';
import { ArrowRight, Droplet, Link2, Network, Users, Zap } from 'lucide-react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { useState } from 'react';
import { useTranslation } from '../../i18n';
import { motionTokens } from '@/components/arc/motion-tokens';
import { EmptyLine } from './ui/EmptyLine';
import type { MinecraftServer } from '../shared/server declaration';
import { planProxyBackendPorts } from '../shared/proxy-network-preview';
import { useAppFeedback } from './AppFeedbackProvider';
import styles from './ProxySetupView.module.css';

interface ProxySetupViewProps {
  servers: MinecraftServer[];
  onBuildNetwork: (config: ProxyNetworkConfig) => Promise<void> | void;
  onOpenHelp: () => void;
}

export interface ProxyNetworkConfig {
  proxySoftware: string;
  proxyPort: number;
  backendServerIds: string[];
}

const SERVER_TILE_HEIGHT = 64;
const SERVER_TILE_GAP = 10;
const CONNECTION_VIEWPORT_MAX_HEIGHT = 430;

const softwareOptions = [
  { value: 'Velocity', noteKey: 'velocity', Icon: Zap },
  { value: 'Waterfall', noteKey: 'waterfall', Icon: Droplet },
  { value: 'BungeeCord', noteKey: 'bungeecord', Icon: Link2 },
] as const;
type ProxySoftware = (typeof softwareOptions)[number]['value'];

export default function ProxySetupView({
  servers,
  onBuildNetwork,
  onOpenHelp,
}: ProxySetupViewProps) {
  const { t } = useTranslation();
  const { confirm } = useAppFeedback();
  const reducedMotion = useReducedMotion() ?? false;
  const [proxySoftware, setProxySoftware] = useState<ProxySoftware>('Velocity');
  const [proxyPort, setProxyPort] = useState(25577);
  const [portIsValid, setPortIsValid] = useState(true);
  const [selectedBackendIds, setSelectedBackendIds] = useState<string[]>([]);
  const [isBuilding, setIsBuilding] = useState(false);
  const [connectionScrollTop, setConnectionScrollTop] = useState(0);

  const backendCandidates = servers.filter(
    (server) =>
      !['Velocity', 'Waterfall', 'BungeeCord'].includes(server.software) &&
      !server.name.toLowerCase().includes('proxy'),
  );
  const selectedIds = new Set(selectedBackendIds);
  const listedSelectedIds = backendCandidates
    .map((server) => server.id)
    .filter((id) => selectedIds.has(id));
  const selectedServers = backendCandidates.filter((server) => selectedIds.has(server.id));
  const selectedCount = listedSelectedIds.length;
  const plannedPorts = planProxyBackendPorts(selectedCount, portIsValid ? proxyPort : null);
  const plannedPortById = new Map(
    selectedServers.map((server, index) => [server.id, plannedPorts[index]]),
  );

  const contentHeight = Math.max(
    SERVER_TILE_HEIGHT,
    backendCandidates.length * (SERVER_TILE_HEIGHT + SERVER_TILE_GAP) - SERVER_TILE_GAP,
  );
  const connectionViewportHeight = Math.min(contentHeight, CONNECTION_VIEWPORT_MAX_HEIGHT);
  const connectionCanvasHeight = Math.max(contentHeight, connectionViewportHeight);
  const selectedIndices = backendCandidates.flatMap((server, index) =>
    selectedIds.has(server.id) ? [index] : [],
  );

  const toggleBackend = (serverId: string) => {
    setSelectedBackendIds((previous) =>
      previous.includes(serverId)
        ? previous.filter((id) => id !== serverId)
        : [...previous, serverId],
    );
  };

  const handlePortInput = (target: EventTarget) => {
    if (!(target instanceof HTMLInputElement) || target.id !== 'proxy-setup-port') return;
    const parsedPort = Number(target.value);
    setPortIsValid(
      /^\d+$/.test(target.value) &&
        Number.isInteger(parsedPort) &&
        parsedPort >= 1 &&
        parsedPort <= 65535,
    );
  };

  const handleBuild = async () => {
    if (isBuilding || !portIsValid) return;
    // One confirm covers the whole build. Fewer than two backends adds its warning above the rewrite notice.
    const fewBackends = listedSelectedIds.length < 2;
    const confirmed = await confirm({
      title: t('proxySetup.dialogTitle'),
      description: fewBackends
        ? t('proxySetup.confirmFewServers')
        : t('proxy.confirmRewriteProperties'),
      body: fewBackends ? t('proxy.confirmRewriteProperties') : undefined,
      confirmLabel: t('proxySetup.buildNetwork'),
    });
    if (!confirmed) return;
    setIsBuilding(true);
    try {
      await onBuildNetwork({
        proxySoftware,
        proxyPort,
        backendServerIds: listedSelectedIds,
      });
    } finally {
      setIsBuilding(false);
    }
  };

  const selectedSoftware =
    softwareOptions.find((option) => option.value === proxySoftware) ?? softwareOptions[0];

  return (
    <section className={styles.root} data-testid="proxy-view">
      <div className={styles.diagramViewport}>
        <div className={styles.diagram}>
          <div className={styles.playersNode}>
            <span className={styles.playersIcon} aria-hidden="true">
              <Users size={22} strokeWidth={1.8} />
            </span>
            <span className={styles.playersLabel}>{t('proxySetup.players')}</span>
          </div>

          <span className={styles.incomingLine} aria-hidden="true" />

          <section
            className={styles.proxyCard}
            id="proxy-setup-software"
            aria-labelledby="proxy-setup-title"
          >
            <div className={styles.cardTitle}>
              <Network size={18} strokeWidth={1.8} aria-hidden="true" />
              <h2 id="proxy-setup-title">{t('proxySetup.dialogTitle')}</h2>
            </div>

            <div
              className={styles.softwareTiles}
              role="group"
              aria-label={t('proxySetup.proxySoftware')}
            >
              {softwareOptions.map(({ value, Icon }) => {
                const isSelected = proxySoftware === value;
                return (
                  <button
                    key={value}
                    className={styles.softwareTile}
                    type="button"
                    aria-pressed={isSelected}
                    aria-label={value}
                    disabled={isBuilding}
                    onClick={() => setProxySoftware(value)}
                  >
                    <Icon size={20} strokeWidth={1.8} aria-hidden="true" />
                    <span>{value}</span>
                  </button>
                );
              })}
            </div>

            <div
              className={styles.portField}
              onChangeCapture={(event) => handlePortInput(event.target)}
              onBlurCapture={(event) => {
                handlePortInput(event.target);
                if (
                  event.target instanceof HTMLInputElement &&
                  event.target.id === 'proxy-setup-port'
                ) {
                  setPortIsValid(true);
                }
              }}
            >
              <NumberField
                id="proxy-setup-port"
                label={t('proxySetup.proxyPort')}
                hint={t('proxySetup.portHint')}
                value={proxyPort}
                min={1}
                max={65535}
                formatOptions={{ useGrouping: false }}
                onValueChange={setProxyPort}
                disabled={isBuilding}
              />
            </div>

            <p className={styles.softwareNote}>
              {t(`proxySetup.note.${selectedSoftware.noteKey}`)}
            </p>
          </section>

          <div
            className={styles.connectionScroller}
            style={{ height: `${connectionViewportHeight}px` }}
            onScroll={(event) => setConnectionScrollTop(event.currentTarget.scrollTop)}
            aria-label={t('proxySetup.backendServers')}
          >
            <div
              className={styles.connectionCanvas}
              style={{ height: `${connectionCanvasHeight}px` }}
            >
              <svg
                className={styles.connectors}
                viewBox={`0 0 100 ${connectionCanvasHeight}`}
                preserveAspectRatio="none"
                aria-hidden="true"
              >
                <AnimatePresence initial={false}>
                  {selectedIndices.map((index) => {
                    const maxScrollTop = Math.max(
                      0,
                      connectionCanvasHeight - connectionViewportHeight,
                    );
                    const sourceY =
                      Math.min(connectionScrollTop, maxScrollTop) + connectionViewportHeight / 2;
                    const targetY =
                      index * (SERVER_TILE_HEIGHT + SERVER_TILE_GAP) + SERVER_TILE_HEIGHT / 2;
                    return (
                      <motion.path
                        key={backendCandidates[index].id}
                        d={`M 0 ${sourceY} C 55 ${sourceY}, 45 ${targetY}, 100 ${targetY}`}
                        initial={reducedMotion ? false : { opacity: 0, pathLength: 0 }}
                        animate={{ opacity: 1, pathLength: 1 }}
                        exit={{ opacity: 0, pathLength: 0 }}
                        transition={
                          reducedMotion
                            ? { duration: 0 }
                            : {
                                duration: motionTokens.duration.standard,
                                ease: [...motionTokens.ease.enter],
                              }
                        }
                      />
                    );
                  })}
                </AnimatePresence>
              </svg>

              <div className={styles.backendColumn}>
                {backendCandidates.length === 0 ? (
                  <div className={styles.emptyBackend}>
                    <EmptyLine title={t('proxySetup.noBackendServers')} />
                  </div>
                ) : (
                  backendCandidates.map((server) => {
                    const isSelected = selectedIds.has(server.id);
                    const plannedPort = plannedPortById.get(server.id);
                    return (
                      <label
                        className={`${styles.backendTile} ${isSelected ? styles.backendSelected : ''}`}
                        key={server.id}
                        htmlFor={`proxy-backend-${server.id}`}
                        title={t(isSelected ? 'proxySetup.disconnect' : 'proxySetup.connect')}
                      >
                        <input
                          className={styles.backendCheck}
                          type="checkbox"
                          id={`proxy-backend-${server.id}`}
                          aria-label={server.name}
                          checked={isSelected}
                          disabled={isBuilding}
                          title={t(isSelected ? 'proxySetup.disconnect' : 'proxySetup.connect')}
                          onChange={() => toggleBackend(server.id)}
                        />
                        <span className={styles.backendCopy}>
                          <span className={styles.serverHeading}>
                            <span
                              className={styles.statusDot}
                              data-status={server.status}
                              aria-hidden="true"
                            />
                            <span className={styles.serverName}>{server.name}</span>
                          </span>
                          {isSelected ? (
                            <span className={styles.portPreview}>
                              <span>{server.port ?? '—'}</span>
                              <ArrowRight size={13} strokeWidth={1.8} aria-hidden="true" />
                              <span className={plannedPort == null ? styles.noPlannedPort : ''}>
                                {plannedPort ?? t('proxySetup.portUnavailable')}
                              </span>
                            </span>
                          ) : (
                            <span className={styles.backendDetail}>
                              {server.software} {server.version}
                            </span>
                          )}
                        </span>
                      </label>
                    );
                  })
                )}
              </div>
            </div>
          </div>
        </div>
      </div>

      <footer className={styles.summaryBar}>
        <div className={styles.summaryCopy} aria-live="polite">
          <span className={styles.summaryHeadline}>
            {t('proxySetup.summary', {
              software: proxySoftware,
              port: proxyPort,
              count: selectedCount,
            })}
          </span>
          <span className={styles.selectedCount}>
            {t('proxySetup.selectedCount', {
              selected: selectedCount,
              total: backendCandidates.length,
            })}
          </span>
          {selectedCount === 0 && (
            <span className={styles.pickHint}>{t('proxySetup.pickHint')}</span>
          )}
        </div>
        <div className={styles.actions}>
          <Button
            type="button"
            variant="secondary"
            data-testid="proxy-view-help-button"
            disabled={isBuilding}
            onClick={onOpenHelp}
          >
            {t('proxySetup.viewHelp')}
          </Button>
          <Button
            type="button"
            variant="primary"
            loading={isBuilding}
            disabled={isBuilding || !portIsValid}
            onClick={handleBuild}
          >
            {isBuilding ? t('proxySetup.building') : t('proxySetup.buildNetwork')}
          </Button>
        </div>
      </footer>
    </section>
  );
}
