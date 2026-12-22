import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { connection, mdns, socket } from '@kit.NetworkKit';
import { Logger } from '../../common/Logger';
import {
  buildSmbDiscoveryCandidate,
  ipv4SubnetProbeTargets,
  mergeSmbDiscoveryCandidate,
  parseIpv4ToInt,
  removeSmbDiscoveryCandidate,
  SMB_DISCOVERY_PORT,
  SMB_MDNS_SERVICE_TYPE,
  SMB_PROBE_BUDGET_MS,
  SMB_PROBE_CONCURRENCY,
  SMB_PROBE_TIMEOUT_MS,
  SmbDiscoveryCandidate
} from './SmbDiscoveryRules';

/** SMB 发现服务状态回调；UI 只通过该接口接收结果，不直接持有 SDK 对象。 */
export interface SmbDiscoveryListener {
  onSmbCandidates: (candidates: SmbDiscoveryCandidate[]) => void;
  onSmbScanning: (scanning: boolean) => void;
}

interface SmbMdnsBinding {
  serviceType: string;
  service: mdns.DiscoveryService;
  onFound: (info: mdns.LocalServiceInfo) => void;
  onLost: (info: mdns.LocalServiceInfo) => void;
}

/**
 * 局域网 SMB 主机发现：mDNS `_smb._tcp` 查询 + 同网段 IPv4 TCP 445 端口探测。
 * 仅做 TCP 建连探测，不发送任何凭据或 SMB 报文；停止/重扫会关闭全部活动探测连接。
 */
export class SmbDiscoveryService {
  private readonly listener: SmbDiscoveryListener;
  private binding: SmbMdnsBinding | undefined = undefined;
  private context: common.UIAbilityContext | undefined = undefined;
  private candidates: SmbDiscoveryCandidate[] = [];
  private resolvingKeys: Set<string> = new Set<string>();
  private mdnsCandidateKeys: Map<string, string> = new Map<string, string>();
  private activeProbes: Set<socket.TCPSocket> = new Set<socket.TCPSocket>();
  private probeQueue: string[] = [];
  private probeCursor: number = 0;
  private probeRun: number = 0;
  private probeFinished: boolean = true;
  private budgetTimer: number = -1;
  private session: number = 0;
  private active: boolean = false;
  private mdnsStarted: boolean = false;

  constructor(listener: SmbDiscoveryListener) {
    this.listener = listener;
  }

  start(context: common.UIAbilityContext): void {
    this.stop();
    this.session++;
    this.active = true;
    this.context = context;
    this.candidates = [];
    this.resolvingKeys.clear();
    this.mdnsCandidateKeys.clear();
    this.probeFinished = false;
    this.probeRun++;
    this.listener.onSmbScanning(true);
    this.startMdns(context);
    const session: number = this.session;
    const run: number = this.probeRun;
    this.startSubnetProbe(session, run).catch((err: BusinessError): void => {
      Logger.warn('SmbDiscovery', `subnet probe failed: ${err.code} ${err.message}`);
      if (this.active && session === this.session && run === this.probeRun) {
        this.probeFinished = true;
        this.refreshScanning();
      }
    });
  }

  stop(): void {
    const hadState: boolean = this.active || this.mdnsStarted || this.activeProbes.size > 0 || this.budgetTimer >= 0;
    this.active = false;
    this.session++;
    this.probeRun++;
    this.probeFinished = true;
    this.clearBudgetTimer();
    this.cleanupMdns();
    this.closeActiveProbes();
    this.probeQueue = [];
    this.probeCursor = 0;
    this.candidates = [];
    this.resolvingKeys.clear();
    this.mdnsCandidateKeys.clear();
    if (hadState) {
      this.listener.onSmbScanning(false);
    }
  }

  private refreshScanning(): void {
    if (!this.active) {
      return;
    }
    this.listener.onSmbScanning(this.mdnsStarted || !this.probeFinished);
  }

  private startMdns(context: common.UIAbilityContext): void {
    this.mdnsStarted = false;
    try {
      const service: mdns.DiscoveryService = mdns.createDiscoveryService(context, SMB_MDNS_SERVICE_TYPE);
      const binding: SmbMdnsBinding = {
        serviceType: SMB_MDNS_SERVICE_TYPE,
        service: service,
        onFound: (info: mdns.LocalServiceInfo): void => {
          this.handleServiceFound(info);
        },
        onLost: (info: mdns.LocalServiceInfo): void => {
          this.handleServiceLost(info);
        }
      };
      this.binding = binding;
      service.on('serviceFound', binding.onFound);
      service.on('serviceLost', binding.onLost);
      service.startSearchingMDNS();
      this.mdnsStarted = true;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('SmbDiscovery', `mdns start ${SMB_MDNS_SERVICE_TYPE} failed: ${error.code} ${error.message}`);
      this.cleanupMdns();
      this.refreshScanning();
    }
  }

  private cleanupMdns(): void {
    const binding: SmbMdnsBinding | undefined = this.binding;
    this.binding = undefined;
    this.mdnsStarted = false;
    if (binding === undefined) {
      return;
    }
    try {
      binding.service.off('serviceFound', binding.onFound);
      binding.service.off('serviceLost', binding.onLost);
      binding.service.stopSearchingMDNS();
    } catch (err) { // silent-ok: 停止并解绑 mDNS 发现失败不影响后续清理
    }
  }

  private handleServiceFound(info: mdns.LocalServiceInfo): void {
    if (!this.active) {
      return;
    }
    const resolveKey: string = info.serviceName.trim();
    if (resolveKey.length === 0 || this.resolvingKeys.has(resolveKey)) {
      return;
    }
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return;
    }
    const session: number = this.session;
    this.resolvingKeys.add(resolveKey);
    mdns.resolveLocalService(context, info).then((resolved: mdns.LocalServiceInfo): void => {
      this.resolvingKeys.delete(resolveKey);
      if (!this.active || session !== this.session) {
        return;
      }
      this.acceptMdnsInfo(resolved, resolveKey);
    }).catch((err: BusinessError): void => {
      this.resolvingKeys.delete(resolveKey);
      if (!this.active || session !== this.session) {
        return;
      }
      Logger.warn('SmbDiscovery', `mdns resolve failed: ${err.code} ${err.message}`);
      this.acceptMdnsInfo(info, resolveKey);
    });
  }

  private acceptMdnsInfo(info: mdns.LocalServiceInfo, resolveKey: string): void {
    const host: string = info.host !== undefined && info.host.address !== undefined ? info.host.address : '';
    const servicePort: number = info.port !== undefined ? info.port : 0;
    const hostPort: number = info.host !== undefined && info.host.port !== undefined ? info.host.port : 0;
    const port: number = servicePort > 0 ? servicePort : hostPort;
    const candidate: SmbDiscoveryCandidate | undefined =
      buildSmbDiscoveryCandidate(info.serviceName, host, port, true);
    if (candidate === undefined) {
      return;
    }
    this.mdnsCandidateKeys.set(resolveKey, candidate.instanceKey);
    this.candidates = mergeSmbDiscoveryCandidate(this.candidates, candidate);
    this.emitCandidates();
  }

  private handleServiceLost(info: mdns.LocalServiceInfo): void {
    if (!this.active) {
      return;
    }
    const resolveKey: string = info.serviceName.trim();
    const instanceKey: string | undefined = this.mdnsCandidateKeys.get(resolveKey);
    if (instanceKey === undefined) {
      return;
    }
    this.mdnsCandidateKeys.delete(resolveKey);
    const next: SmbDiscoveryCandidate[] = removeSmbDiscoveryCandidate(this.candidates, instanceKey);
    if (next.length !== this.candidates.length) {
      this.candidates = next;
      this.emitCandidates();
    }
  }

  private emitCandidates(): void {
    this.listener.onSmbCandidates(this.candidates.slice());
  }

  private async resolveProbeTargets(): Promise<string[]> {
    try {
      const handle: connection.NetHandle = await connection.getDefaultNet();
      if (handle === undefined || handle.netId === 0) {
        return [];
      }
      const properties: connection.ConnectionProperties = await connection.getConnectionProperties(handle);
      const links: connection.LinkAddress[] = properties.linkAddresses;
      if (links === undefined || links.length === 0) {
        return [];
      }
      for (let i = 0; i < links.length; i++) {
        const link: connection.LinkAddress = links[i];
        if (link === undefined || link.address === undefined) {
          continue;
        }
        const rawAddress: string = link.address.address ?? '';
        if (parseIpv4ToInt(rawAddress) === undefined) {
          continue;
        }
        const targets: string[] = ipv4SubnetProbeTargets(rawAddress, link.prefixLength);
        if (targets.length > 0) {
          return targets;
        }
      }
      return [];
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn('SmbDiscovery', `resolve probe targets failed: ${err.code} ${err.message}`);
      return [];
    }
  }

  private async startSubnetProbe(session: number, run: number): Promise<void> {
    const targets: string[] = await this.resolveProbeTargets();
    if (!this.active || session !== this.session || run !== this.probeRun) {
      return;
    }
    if (targets.length === 0) {
      this.probeFinished = true;
      this.refreshScanning();
      return;
    }
    this.probeQueue = targets;
    this.probeCursor = 0;
    this.budgetTimer = setTimeout((): void => {
      this.expireProbeBudget(session, run);
    }, SMB_PROBE_BUDGET_MS);
    const workerCount: number = Math.min(SMB_PROBE_CONCURRENCY, targets.length);
    const workers: Promise<void>[] = [];
    for (let i = 0; i < workerCount; i++) {
      workers.push(this.probeWorker(session, run));
    }
    await Promise.all(workers);
    if (this.active && session === this.session && run === this.probeRun) {
      this.clearBudgetTimer();
      this.probeFinished = true;
      this.refreshScanning();
    }
  }

  private async probeWorker(session: number, run: number): Promise<void> {
    while (this.active && session === this.session && run === this.probeRun) {
      if (this.probeCursor >= this.probeQueue.length) {
        return;
      }
      const host: string = this.probeQueue[this.probeCursor];
      this.probeCursor++;
      await this.probeHost(host, session, run);
    }
  }

  private async probeHost(host: string, session: number, run: number): Promise<void> {
    const tcp: socket.TCPSocket = socket.constructTCPSocketInstance();
    this.activeProbes.add(tcp);
    try {
      tcp.on('error', (_err: BusinessError): void => {
        // silent-ok: 445 探测失败（主机不可达/端口关闭/超时）由 connect Promise 统一处理
      });
      await tcp.connect({
        address: {
          address: host,
          port: SMB_DISCOVERY_PORT,
          family: 1
        },
        timeout: SMB_PROBE_TIMEOUT_MS
      });
      if (!this.active || session !== this.session || run !== this.probeRun) {
        return;
      }
      const candidate: SmbDiscoveryCandidate | undefined =
        buildSmbDiscoveryCandidate(host, host, SMB_DISCOVERY_PORT, false);
      if (candidate === undefined) {
        return;
      }
      this.candidates = mergeSmbDiscoveryCandidate(this.candidates, candidate);
      this.emitCandidates();
    } catch (err) { // silent-ok: 445 端口关闭/超时/取消属正常探测结果，不逐条记录
    } finally {
      this.activeProbes.delete(tcp);
      try {
        tcp.off('error');
      } catch (err) { // silent-ok: 探测 socket 解绑失败不影响清理
      }
      // silent-ok: 探测 socket 关闭失败不影响候选结果
      tcp.close().catch((_err: BusinessError): void => {
      });
    }
  }

  private expireProbeBudget(session: number, run: number): void {
    if (!this.active || session !== this.session || run !== this.probeRun) {
      return;
    }
    this.budgetTimer = -1;
    this.probeRun++;
    this.probeFinished = true;
    this.probeQueue = [];
    this.probeCursor = 0;
    this.closeActiveProbes();
    this.refreshScanning();
  }

  private clearBudgetTimer(): void {
    if (this.budgetTimer >= 0) {
      clearTimeout(this.budgetTimer);
      this.budgetTimer = -1;
    }
  }

  private closeActiveProbes(): void {
    const probes: socket.TCPSocket[] = [];
    this.activeProbes.forEach((probe: socket.TCPSocket): void => {
      probes.push(probe);
    });
    this.activeProbes.clear();
    for (let i = 0; i < probes.length; i++) {
      try {
        // silent-ok: 关闭活动探测 socket 失败不影响后续清理
        probes[i].close().catch((_err: BusinessError): void => {
        });
      } catch (err) { // silent-ok: socket 已关闭时忽略
      }
    }
  }
}
