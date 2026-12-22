import { BusinessError } from '@kit.BasicServicesKit';
import { socket } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { Logger } from '../../common/Logger';
import {
  DlnaConnectionConfig,
  parseHttpUrl
} from './DlnaConnectionRules';
import { fetchDlnaDeviceConfig } from './DlnaDescriptionFetcher';
import {
  buildDlnaDiscoveryCandidate,
  buildSsdpSearchMessage,
  DlnaDiscoveryCandidate,
  DLNA_SSDP_ADDRESS,
  DLNA_SSDP_MX_SECONDS,
  DLNA_SSDP_PORT,
  DLNA_SSDP_SEARCH_TYPES,
  mergeDlnaDiscoveryCandidate,
  parseSsdpResponse
} from './DlnaDiscoveryRules';

const SCAN_DURATION_MS: number = 5000;
const SEARCH_SEND_INTERVAL_MS: number = 1200;
const SEARCH_SEND_COUNT: number = 3;

export interface DlnaDiscoveryListener {
  onDlnaCandidates: (candidates: DlnaDiscoveryCandidate[]) => void;
  onDlnaScanning: (scanning: boolean) => void;
  onDlnaUnavailable: () => void;
}

/** 局域网 UPnP/DLNA MediaServer 发现：SSDP 组播搜索 + 设备描述解析 + 候选去重。 */
export class DlnaDiscoveryService {
  private readonly listener: DlnaDiscoveryListener;
  private socketInstance: socket.MulticastSocket | undefined = undefined;
  private candidates: DlnaDiscoveryCandidate[] = [];
  private pendingLocations: Set<string> = new Set<string>();
  private resolvedLocations: Set<string> = new Set<string>();
  private timers: number[] = [];
  private session: number = 0;
  private active: boolean = false;

  constructor(listener: DlnaDiscoveryListener) {
    this.listener = listener;
  }

  start(): void {
    this.stop();
    this.session++;
    this.active = true;
    this.candidates = [];
    this.pendingLocations.clear();
    this.resolvedLocations.clear();
    this.listener.onDlnaScanning(true);
    const session: number = this.session;
    this.setupSocket(session).catch((err: BusinessError): void => {
      Logger.warn('Dlna', `ssdp setup failed: ${err.code} ${err.message}`);
      if (this.active && session === this.session) {
        this.markUnavailable(session);
      }
    });
    this.timers.push(setTimeout((): void => {
      if (this.active && session === this.session) {
        this.finishScan();
      }
    }, SCAN_DURATION_MS));
  }

  stop(): void {
    if (!this.active && this.socketInstance === undefined && this.timers.length === 0) {
      return;
    }
    this.active = false;
    this.session++;
    this.teardown();
    this.candidates = [];
    this.pendingLocations.clear();
    this.resolvedLocations.clear();
    this.listener.onDlnaScanning(false);
  }

  private async setupSocket(session: number): Promise<void> {
    const instance: socket.MulticastSocket = socket.constructMulticastSocketInstance();
    this.socketInstance = instance;
    instance.on('message', (info: socket.SocketMessageInfo): void => {
      this.handleMessage(info);
    });
    instance.on('error', (err: BusinessError): void => {
      Logger.warn('Dlna', `ssdp socket error: ${err.code} ${err.message}`);
    });
    try {
      await instance.bind({ address: '0.0.0.0', port: 0, family: 1 });
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn('Dlna', `ssdp bind failed: ${err.code} ${err.message}`);
      if (this.active && session === this.session) {
        this.markUnavailable(session);
      }
      return;
    }
    if (!this.active || session !== this.session) {
      return;
    }
    try {
      await instance.addMembership({
        address: DLNA_SSDP_ADDRESS,
        port: DLNA_SSDP_PORT,
        family: 1
      });
    } catch (err) {
      Logger.warn('Dlna', `ssdp add membership skipped: ${(err as BusinessError).message}`);
    }
    if (!this.active || session !== this.session) {
      return;
    }
    for (let round = 0; round < SEARCH_SEND_COUNT; round++) {
      if (round === 0) {
        this.sendSearchMessages(session).catch((err: BusinessError): void => {
          Logger.warn('Dlna', `ssdp search send failed: ${err.code} ${err.message}`);
        });
      } else {
        this.timers.push(setTimeout((): void => {
          if (this.active && session === this.session) {
            this.sendSearchMessages(session).catch((err: BusinessError): void => {
              Logger.warn('Dlna', `ssdp search send failed: ${err.code} ${err.message}`);
            });
          }
        }, round * SEARCH_SEND_INTERVAL_MS));
      }
    }
  }

  private async sendSearchMessages(session: number): Promise<void> {
    const instance: socket.MulticastSocket | undefined = this.socketInstance;
    if (instance === undefined || !this.active || session !== this.session) {
      return;
    }
    for (let i = 0; i < DLNA_SSDP_SEARCH_TYPES.length; i++) {
      const message: string = buildSsdpSearchMessage(DLNA_SSDP_SEARCH_TYPES[i], DLNA_SSDP_MX_SECONDS);
      try {
        await instance.send({
          data: message,
          address: {
            address: DLNA_SSDP_ADDRESS,
            port: DLNA_SSDP_PORT,
            family: 1
          }
        });
      } catch (error) {
        const err: BusinessError = error as BusinessError;
        Logger.warn('Dlna', `ssdp search send failed: ${err.code} ${err.message}`);
        return;
      }
    }
  }

  private handleMessage(info: socket.SocketMessageInfo): void {
    if (!this.active) {
      return;
    }
    let text: string = '';
    try {
      text = util.TextDecoder.create('utf-8', { ignoreBOM: true })
        .decodeToString(new Uint8Array(info.message));
    } catch (err) { // silent-ok: 无法解码的 UDP 响应直接忽略
      return;
    }
    const parsed = parseSsdpResponse(text);
    if (parsed === undefined) {
      return;
    }
    const location: string = parsed.location;
    if (this.resolvedLocations.has(location) || this.pendingLocations.has(location)) {
      return;
    }
    this.pendingLocations.add(location);
    const session: number = this.session;
    fetchDlnaDeviceConfig(location).then((config: DlnaConnectionConfig): void => {
      if (!this.active || session !== this.session) {
        return;
      }
      this.pendingLocations.delete(location);
      this.resolvedLocations.add(location);
      this.acceptConfig(config, location);
    }).catch((err: BusinessError): void => {
      this.pendingLocations.delete(location);
      if (this.active && session === this.session) {
        Logger.warn('Dlna', `description parse failed: ${err.message}`);
      }
    });
  }

  private acceptConfig(config: DlnaConnectionConfig, location: string): void {
    const endpoint = parseHttpUrl(config.controlUrl);
    if (endpoint === undefined) {
      return;
    }
    const candidate: DlnaDiscoveryCandidate = buildDlnaDiscoveryCandidate(
      config.udn, config.friendlyName, config.manufacturer, config.modelName,
      config.descriptionUrl.length > 0 ? config.descriptionUrl : location,
      config.controlUrl, endpoint.host, endpoint.port, endpoint.useTls);
    if (candidate.name.length === 0) {
      candidate.name = config.friendlyName.length > 0 ? config.friendlyName : endpoint.host;
    }
    this.candidates = mergeDlnaDiscoveryCandidate(this.candidates, candidate);
    this.listener.onDlnaCandidates(this.candidates.slice());
  }

  private teardown(): void {
    for (let i = 0; i < this.timers.length; i++) {
      clearTimeout(this.timers[i]);
    }
    this.timers = [];
    const instance: socket.MulticastSocket | undefined = this.socketInstance;
    this.socketInstance = undefined;
    if (instance !== undefined) {
      try {
        instance.off('message');
        instance.off('error');
      } catch (err) { // silent-ok: 解绑 SSDP socket 事件失败不影响清理
      }
      instance.close().catch((err: BusinessError): void => {
        Logger.warn('Dlna', `ssdp close failed: ${err.code} ${err.message}`);
      });
    }
  }

  private finishScan(): void {
    this.active = false;
    this.session++;
    this.teardown();
    this.listener.onDlnaScanning(false);
  }

  private markUnavailable(session: number): void {
    if (session !== this.session) {
      return;
    }
    this.active = false;
    this.session++;
    this.teardown();
    this.candidates = [];
    this.pendingLocations.clear();
    this.resolvedLocations.clear();
    this.listener.onDlnaScanning(false);
    this.listener.onDlnaUnavailable();
  }
}
