import { connection, socket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { isIpv4Literal, isPrivateLanIpv4 } from './MusicWebProtocol';

function isWifiOrEthernetBearer(types: connection.NetBearType[]): boolean {
  if (types === undefined || types.length === 0) {
    return false;
  }
  for (let i = 0; i < types.length; i++) {
    const type: connection.NetBearType = types[i];
    if (type === connection.NetBearType.BEARER_WIFI || type === connection.NetBearType.BEARER_ETHERNET) {
      return true;
    }
  }
  return false;
}

function privateIpv4sOf(props: connection.ConnectionProperties): string[] {
  const result: string[] = [];
  const links: connection.LinkAddress[] = props.linkAddresses;
  if (links === undefined || links.length === 0) {
    return result;
  }
  for (let i = 0; i < links.length; i++) {
    const link: connection.LinkAddress = links[i];
    if (link === undefined || link.address === undefined) {
      continue;
    }
    const raw: string = link.address.address ?? '';
    if (isIpv4Literal(raw) && isPrivateLanIpv4(raw) && result.indexOf(raw) < 0) {
      result.push(raw);
    }
  }
  return result;
}

function preferredLanIpv4(candidates: string[]): string {
  for (let i = 0; i < candidates.length; i++) {
    if (candidates[i].startsWith('192.168.')) {
      return candidates[i];
    }
  }
  return candidates.length > 0 ? candidates[0] : '';
}

/**
 * 热点主机（手机开个人热点）常见网关地址，按命中概率排序；
 * 全部为 RFC 1918 私有地址，仅用作本机地址探测候选。
 */
const HOTSPOT_GATEWAY_CANDIDATES: string[] = [
  '192.168.43.1', // HarmonyOS / Android 默认热点网关
  '192.168.49.1',
  '192.168.137.1', // Windows 移动热点
  '172.20.10.1', // iPhone 热点
  '192.168.8.1',
  '192.168.0.1',
  '192.168.1.1',
  '192.168.2.1',
  '10.42.0.1' // Linux 热点
];

/** 判断 IPv4 是否为本机接口地址：bind 成功即为本机地址。 */
async function isLocalIpv4(address: string): Promise<boolean> {
  const tcp: socket.TCPSocket = socket.constructTCPSocketInstance();
  try {
    tcp.on('error', (_err: BusinessError): void => {
      // silent-ok: 本机地址探测失败由 bind Promise 统一处理
    });
    await tcp.bind({ address: address, port: 0, family: 1 });
    return true;
  } catch (err) { // silent-ok: 地址非本机时 bind 失败属预期探测结果
    return false;
  } finally {
    try {
      tcp.off('error');
    } catch (err) { // silent-ok: 探测 socket 解绑失败不影响清理
    }
    // silent-ok: 探测 socket 关闭失败不影响结果
    tcp.close().catch((_err: BusinessError): void => {
    });
  }
}

/** 热点主机场景：按常见网关顺序探测本机地址，命中即返回，全部失败返回空串。 */
async function probeHotspotGateway(): Promise<string> {
  for (let i = 0; i < HOTSPOT_GATEWAY_CANDIDATES.length; i++) {
    const candidate: string = HOTSPOT_GATEWAY_CANDIDATES[i];
    if (await isLocalIpv4(candidate)) {
      return candidate;
    }
  }
  return '';
}

/**
 * 取可作为局域网服务器地址的本地 IPv4：遍历全部网络（默认网络优先），仅接受承载类型含
 * Wi-Fi（BEARER_WIFI）或以太网（BEARER_ETHERNET）的网络（排除蜂窝/VPN/蓝牙），
 * 取其中的 RFC 1918 私有 IPv4（优先 192.168.*）；常规网络无候选时回退探测热点主机常见网关地址
 * （手机自开个人热点时 AP 网卡不在网络列表中），仍无则返回空串。
 */
export async function resolveLanIpv4(): Promise<string> {
  const candidates: string[] = [];
  const seenNetIds: number[] = [];
  const summaries: string[] = [];
  try {
    const handles: connection.NetHandle[] = [];
    try {
      const all: connection.NetHandle[] = await connection.getAllNets();
      if (all !== undefined) {
        for (let i = 0; i < all.length; i++) {
          handles.push(all[i]);
        }
      }
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn('MusicWeb', `getAllNets failed: ${err.code} ${err.message}`);
    }
    try {
      const def: connection.NetHandle = await connection.getDefaultNet();
      if (def !== undefined && def.netId !== 0) {
        handles.unshift(def);
      }
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn('MusicWeb', `getDefaultNet failed: ${err.code} ${err.message}`);
    }
    for (let i = 0; i < handles.length; i++) {
      const handle: connection.NetHandle = handles[i];
      if (handle === undefined || handle.netId === 0 || seenNetIds.indexOf(handle.netId) >= 0) {
        continue;
      }
      seenNetIds.push(handle.netId);
      try {
        const caps: connection.NetCapabilities = await connection.getNetCapabilities(handle);
        const types: connection.NetBearType[] = caps.bearerTypes;
        const props: connection.ConnectionProperties = await connection.getConnectionProperties(handle);
        const ips: string[] = privateIpv4sOf(props);
        summaries.push(
          `net=${handle.netId} bearers=[${types.join(',')}] iface=${props.interfaceName} ips=[${ips.join(',')}]`);
        if (!isWifiOrEthernetBearer(types)) {
          continue;
        }
        for (let j = 0; j < ips.length; j++) {
          if (candidates.indexOf(ips[j]) < 0) {
            candidates.push(ips[j]);
          }
        }
      } catch (error) {
        const err: BusinessError = error as BusinessError;
        Logger.warn('MusicWeb', `net ${handle.netId} query failed: ${err.code} ${err.message}`);
      }
    }
  } catch (error) {
    const err: BusinessError = error as BusinessError;
    Logger.warn('MusicWeb', `resolve ip failed: ${err.code} ${err.message}`);
    return '';
  }
  let chosen: string = preferredLanIpv4(candidates);
  let probeHit: string = '';
  if (chosen.length === 0) {
    probeHit = await probeHotspotGateway();
    chosen = probeHit;
  }
  Logger.info('MusicWeb',
    `lan candidates=[${candidates.join(',')}] chosen=${chosen} hotspotProbe=${probeHit} | ${summaries.join(' ; ')}`);
  return chosen;
}
