import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { mdns } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { Logger } from '../../common/Logger';
import {
  buildDiscoveryCandidate,
  discoveryInstanceKey,
  mergeDiscoveryCandidate,
  normalizeDiscoveryServiceType,
  removeDiscoveryCandidate,
  WEBDAV_DISCOVERY_SERVICE_TYPES,
  WebDavDiscoveryAttribute,
  WebDavDiscoveryCandidate,
  WebDavDiscoveryRecord
} from './WebDavDiscoveryRules';

/** 发现服务状态回调；UI 只通过该接口接收结果，不直接持有 SDK 对象。 */
export interface WebDavDiscoveryListener {
  onDiscoveryCandidates: (candidates: WebDavDiscoveryCandidate[]) => void;
  onDiscoveryScanning: (scanning: boolean) => void;
  onDiscoveryUnavailable: () => void;
}

interface WebDavDiscoveryBinding {
  serviceType: string;
  service: mdns.DiscoveryService;
  onFound: (info: mdns.LocalServiceInfo) => void;
  onLost: (info: mdns.LocalServiceInfo) => void;
}

/**
 * 局域网 WebDAV 服务发现：查询 _webdav._tcp / _webdavs._tcp，resolve 后产出候选。
 * 仅前台连接表单期间运行；会话号用于丢弃停止后迟到的 resolve 回调。
 */
export class WebDavDiscoveryService {
  private readonly listener: WebDavDiscoveryListener;
  private bindings: WebDavDiscoveryBinding[] = [];
  private context: common.UIAbilityContext | undefined = undefined;
  private candidates: WebDavDiscoveryCandidate[] = [];
  private resolvingKeys: Set<string> = new Set<string>();
  private session: number = 0;
  private active: boolean = false;

  constructor(listener: WebDavDiscoveryListener) {
    this.listener = listener;
  }

  start(context: common.UIAbilityContext): void {
    this.stop();
    this.session++;
    this.active = true;
    this.context = context;
    this.candidates = [];
    this.resolvingKeys.clear();
    this.listener.onDiscoveryScanning(true);
    let startedCount: number = 0;
    for (let i = 0; i < WEBDAV_DISCOVERY_SERVICE_TYPES.length; i++) {
      const serviceType: string = WEBDAV_DISCOVERY_SERVICE_TYPES[i];
      try {
        const service: mdns.DiscoveryService = mdns.createDiscoveryService(context, serviceType);
        const binding: WebDavDiscoveryBinding = {
          serviceType: serviceType,
          service: service,
          onFound: (info: mdns.LocalServiceInfo): void => {
            this.handleServiceFound(info);
          },
          onLost: (info: mdns.LocalServiceInfo): void => {
            this.handleServiceLost(info);
          }
        };
        this.bindings.push(binding);
        service.on('serviceFound', binding.onFound);
        service.on('serviceLost', binding.onLost);
        service.startSearchingMDNS();
        startedCount++;
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        Logger.warn('WebDav', `mdns start ${serviceType} failed: ${error.code} ${error.message}`);
      }
    }
    if (startedCount === 0) {
      this.markUnavailable();
    }
  }

  stop(): void {
    if (!this.active) {
      return;
    }
    this.active = false;
    this.session++;
    this.cleanupBindings();
    this.candidates = [];
    this.resolvingKeys.clear();
    this.listener.onDiscoveryScanning(false);
  }

  private markUnavailable(): void {
    this.active = false;
    this.session++;
    this.cleanupBindings();
    this.candidates = [];
    this.resolvingKeys.clear();
    this.listener.onDiscoveryScanning(false);
    this.listener.onDiscoveryUnavailable();
  }

  private cleanupBindings(): void {
    for (let i = 0; i < this.bindings.length; i++) {
      const binding: WebDavDiscoveryBinding = this.bindings[i];
      try {
        binding.service.off('serviceFound', binding.onFound);
        binding.service.off('serviceLost', binding.onLost);
        binding.service.stopSearchingMDNS();
      } catch (err) { // silent-ok: 停止并解绑 mDNS 发现失败不影响后续清理
      }
    }
    this.bindings = [];
  }

  private handleServiceFound(info: mdns.LocalServiceInfo): void {
    if (!this.active) {
      return;
    }
    const instanceKey: string = discoveryInstanceKey(info.serviceType, info.serviceName);
    if (this.resolvingKeys.has(instanceKey)) {
      return;
    }
    for (let i = 0; i < this.candidates.length; i++) {
      if (this.candidates[i].instanceKey === instanceKey) {
        return;
      }
    }
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return;
    }
    const session: number = this.session;
    this.resolvingKeys.add(instanceKey);
    mdns.resolveLocalService(context, info).then((resolved: mdns.LocalServiceInfo): void => {
      this.resolvingKeys.delete(instanceKey);
      if (!this.active || session !== this.session) {
        return;
      }
      this.acceptResolvedService(resolved, info);
    }).catch((err: BusinessError): void => {
      this.resolvingKeys.delete(instanceKey);
      if (!this.active || session !== this.session) {
        return;
      }
      Logger.warn('WebDav', `mdns resolve failed: ${err.code} ${err.message}`);
      this.acceptResolvedService(info, info);
    });
  }

  private handleServiceLost(info: mdns.LocalServiceInfo): void {
    if (!this.active) {
      return;
    }
    const instanceKey: string = discoveryInstanceKey(info.serviceType, info.serviceName);
    const next: WebDavDiscoveryCandidate[] = removeDiscoveryCandidate(this.candidates, instanceKey);
    if (next.length !== this.candidates.length) {
      this.candidates = next;
      this.emitCandidates();
    }
  }

  private acceptResolvedService(resolved: mdns.LocalServiceInfo, fallback: mdns.LocalServiceInfo): void {
    let candidate: WebDavDiscoveryCandidate | undefined =
      buildDiscoveryCandidate(this.toRecord(resolved));
    if (candidate === undefined) {
      candidate = buildDiscoveryCandidate(this.toRecord(fallback));
    }
    if (candidate === undefined) {
      return;
    }
    this.candidates = mergeDiscoveryCandidate(this.candidates, candidate);
    this.emitCandidates();
  }

  private emitCandidates(): void {
    this.listener.onDiscoveryCandidates(this.candidates.slice());
  }

  private toRecord(info: mdns.LocalServiceInfo): WebDavDiscoveryRecord {
    const record: WebDavDiscoveryRecord = new WebDavDiscoveryRecord();
    record.serviceType = normalizeDiscoveryServiceType(info.serviceType);
    record.serviceName = info.serviceName;
    record.host = info.host?.address ?? '';
    const servicePort: number | undefined = info.port;
    const hostPort: number | undefined = info.host?.port;
    record.port = servicePort !== undefined && servicePort > 0 ? servicePort : (hostPort ?? 0);
    record.attributes = this.decodeAttributes(info.serviceAttribute);
    return record;
  }

  private decodeAttributes(attributes: mdns.ServiceAttribute[] | undefined): WebDavDiscoveryAttribute[] {
    const result: WebDavDiscoveryAttribute[] = [];
    if (attributes === undefined) {
      return result;
    }
    for (let i = 0; i < attributes.length; i++) {
      const raw: mdns.ServiceAttribute = attributes[i];
      const item: WebDavDiscoveryAttribute = new WebDavDiscoveryAttribute();
      item.key = raw.key;
      try {
        item.value = util.TextDecoder.create('utf-8', { ignoreBOM: true })
          .decodeToString(new Uint8Array(raw.value));
      } catch (err) { // silent-ok: TXT 属性解码失败时按空值处理
        item.value = '';
      }
      result.push(item);
    }
    return result;
  }
}
