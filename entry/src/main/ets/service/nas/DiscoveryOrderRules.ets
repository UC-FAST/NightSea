/** 跨协议发现顺序 key 前缀：WebDAV、DLNA 与 SMB 候选在合并列表中共享一份到达顺序。 */
export const WEBDAV_DISCOVERY_ORDER_PREFIX: string = 'webdav:';
export const DLNA_DISCOVERY_ORDER_PREFIX: string = 'dlna:';
export const SMB_DISCOVERY_ORDER_PREFIX: string = 'smb:';

export function webdavDiscoveryOrderKey(instanceKey: string): string {
  return `${WEBDAV_DISCOVERY_ORDER_PREFIX}${instanceKey}`;
}

export function dlnaDiscoveryOrderKey(instanceKey: string): string {
  return `${DLNA_DISCOVERY_ORDER_PREFIX}${instanceKey}`;
}

export function smbDiscoveryOrderKey(instanceKey: string): string {
  return `${SMB_DISCOVERY_ORDER_PREFIX}${instanceKey}`;
}

function containsKey(list: string[], key: string): boolean {
  for (let i = 0; i < list.length; i++) {
    if (list[i] === key) {
      return true;
    }
  }
  return false;
}

/** 按到达顺序追加尚未记录过的 key；已有 key 保持原位置，不修改入参。 */
export function appendDiscoveryOrder(current: string[], arrivedKeys: string[]): string[] {
  const result: string[] = [];
  for (let i = 0; i < current.length; i++) {
    const key: string = current[i];
    if (key.length > 0 && !containsKey(result, key)) {
      result.push(key);
    }
  }
  for (let i = 0; i < arrivedKeys.length; i++) {
    const key: string = arrivedKeys[i];
    if (key.length > 0 && !containsKey(result, key)) {
      result.push(key);
    }
  }
  return result;
}

/**
 * 解析最终展示顺序：先按已记录的到达顺序保留仍存在的 key，
 * 再把未记录的现存 key 兜底追加（webdavKeys → dlnaKeys → smbKeys），避免漏行。
 * order/webdavKeys/dlnaKeys/smbKeys 均为带协议前缀的 key。
 */
export function resolveDiscoveryOrder(order: string[], webdavKeys: string[],
  dlnaKeys: string[], smbKeys: string[] = []): string[] {
  const result: string[] = [];
  for (let i = 0; i < order.length; i++) {
    const key: string = order[i];
    if (key.length === 0 || containsKey(result, key)) {
      continue;
    }
    if (containsKey(webdavKeys, key) || containsKey(dlnaKeys, key) || containsKey(smbKeys, key)) {
      result.push(key);
    }
  }
  for (let i = 0; i < webdavKeys.length; i++) {
    const key: string = webdavKeys[i];
    if (key.length > 0 && !containsKey(result, key)) {
      result.push(key);
    }
  }
  for (let i = 0; i < dlnaKeys.length; i++) {
    const key: string = dlnaKeys[i];
    if (key.length > 0 && !containsKey(result, key)) {
      result.push(key);
    }
  }
  for (let i = 0; i < smbKeys.length; i++) {
    const key: string = smbKeys[i];
    if (key.length > 0 && !containsKey(result, key)) {
      result.push(key);
    }
  }
  return result;
}
