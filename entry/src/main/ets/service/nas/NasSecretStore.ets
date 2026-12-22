import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { Logger } from '../../common/Logger';
import {
  legacyRemoteSecretAlias,
  remoteSecretAlias
} from '../../common/LocalStorageNamingRules';

const ASSET_NOT_FOUND: number = 24000002;

function encodeText(text: string): Uint8Array {
  return new util.TextEncoder().encodeInto(text);
}

function decodeText(bytes: Uint8Array): string {
  try {
    return util.TextDecoder.create('utf-8', { ignoreBOM: true }).decodeToString(bytes);
  } catch (err) {
    return '';
  }
}

function aliasOnlyByText(aliasText: string): asset.AssetMap {
  const query: asset.AssetMap = new Map<asset.Tag, asset.Value>();
  query.set(asset.Tag.ALIAS, encodeText(aliasText));
  return query;
}

function aliasMapByText(aliasText: string): asset.AssetMap {
  const query: asset.AssetMap = aliasOnlyByText(aliasText);
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
  return query;
}

async function queryAliasExists(aliasText: string): Promise<boolean | undefined> {
  try {
    const results: asset.AssetMap[] = await asset.query(aliasMapByText(aliasText));
    return Array.isArray(results) && results.length > 0;
  } catch (err) {
    const error: BusinessError = err as BusinessError;
    if (error.code === ASSET_NOT_FOUND) {
      return false;
    }
    Logger.warn('Nas', `query secret failed: ${error.code} ${error.message}`);
    return undefined;
  }
}

async function readAliasSecret(aliasText: string): Promise<string> {
  try {
    const results: asset.AssetMap[] = await asset.query(aliasMapByText(aliasText));
    if (!Array.isArray(results) || results.length === 0) {
      return '';
    }
    const secret: asset.Value | undefined = results[0].get(asset.Tag.SECRET);
    if (secret instanceof Uint8Array) {
      return decodeText(secret);
    }
    return '';
  } catch (err) {
    const error: BusinessError = err as BusinessError;
    if (error.code !== ASSET_NOT_FOUND) {
      Logger.warn('Nas', `load secret failed: ${error.code} ${error.message}`);
    }
    return '';
  }
}

async function removeAliasSecret(aliasText: string): Promise<void> {
  try {
    await asset.remove(aliasOnlyByText(aliasText));
  } catch (err) {
    const error: BusinessError = err as BusinessError;
    if (error.code !== ASSET_NOT_FOUND) {
      Logger.warn('Nas', `remove secret failed: ${error.code} ${error.message}`);
    }
  }
}

/** NAS 密码使用 Asset Store Kit 保存，避免明文写入 Preferences；新别名 nightsea.remote. 优先，旧别名只读回退。 */
export class NasSecretStore {
  static async save(connectionId: string, password: string): Promise<void> {
    if (connectionId.length === 0 || password.length === 0) {
      return;
    }
    const attributes: asset.AssetMap = aliasOnlyByText(remoteSecretAlias(connectionId));
    attributes.set(asset.Tag.SECRET, encodeText(password));
    attributes.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    attributes.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    try {
      await asset.add(attributes);
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn('Nas', `save secret failed: ${err.code} ${err.message}`);
      throw new Error(err.message);
    }
  }

  /** 本机是否保存了该连接的 secret（新别名优先、旧别名回退）；查询失败返回 undefined。 */
  static async has(connectionId: string): Promise<boolean | undefined> {
    if (connectionId.length === 0) {
      return false;
    }
    const next: boolean | undefined = await queryAliasExists(remoteSecretAlias(connectionId));
    if (next === true) {
      return true;
    }
    if (next === undefined) {
      return undefined;
    }
    // 版本兼容保留（后续删除）：新别名不存在时回退旧别名 nightsea.webdav.。
    return await queryAliasExists(legacyRemoteSecretAlias(connectionId));
  }

  /** 诊断：新别名 nightsea.remote. 是否存在；查询失败返回 undefined。 */
  static async hasCurrentAlias(connectionId: string): Promise<boolean | undefined> {
    if (connectionId.length === 0) {
      return false;
    }
    return await queryAliasExists(remoteSecretAlias(connectionId));
  }

  /** 诊断：版本兼容旧别名 nightsea.webdav. 是否存在（后续删除）；查询失败返回 undefined。 */
  static async hasLegacyAlias(connectionId: string): Promise<boolean | undefined> {
    if (connectionId.length === 0) {
      return false;
    }
    return await queryAliasExists(legacyRemoteSecretAlias(connectionId));
  }

  /** 读取密码：新别名优先，缺失时回退旧别名并尽力自愈写回新别名。 */
  static async load(connectionId: string): Promise<string> {
    if (connectionId.length === 0) {
      return '';
    }
    const next: string = await readAliasSecret(remoteSecretAlias(connectionId));
    if (next.length > 0) {
      return next;
    }
    // 版本兼容保留（后续删除）：回退读取旧别名 nightsea.webdav.；读到旧密码时自愈写新别名。
    const legacy: string = await readAliasSecret(legacyRemoteSecretAlias(connectionId));
    if (legacy.length > 0) {
      try {
        await NasSecretStore.save(connectionId, legacy);
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        Logger.warn('Nas', `self-heal legacy secret failed: ${error.code} ${error.message}`);
      }
    }
    return legacy;
  }

  /** 删除连接密码：同时清理新别名与旧别名，避免残留旧密码。 */
  static async remove(connectionId: string): Promise<void> {
    if (connectionId.length === 0) {
      return;
    }
    await removeAliasSecret(remoteSecretAlias(connectionId));
    // 版本兼容保留（后续删除）：同时清理旧别名 nightsea.webdav.。
    await removeAliasSecret(legacyRemoteSecretAlias(connectionId));
  }

  /** 版本兼容迁移（后续删除）：旧 nightsea.webdav. 别名密码复制到新 nightsea.remote. 并回读校验，保留旧别名一版。 */
  static async migrateLegacyAliases(connectionIds: string[]): Promise<void> {
    const unique: Set<string> = new Set<string>();
    for (let i = 0; i < connectionIds.length; i++) {
      const id: string = connectionIds[i];
      if (id.length > 0 && !unique.has(id)) {
        unique.add(id);
      }
    }
    const ids: string[] = [];
    unique.forEach((id: string) => {
      ids.push(id);
    });
    for (let i = 0; i < ids.length; i++) {
      await NasSecretStore.migrateLegacyAlias(ids[i]);
    }
  }

  private static async migrateLegacyAlias(connectionId: string): Promise<void> {
    // 版本兼容迁移（后续删除）：新别名已存在或查询失败时不迁移，仅处理旧别名。
    const existing: boolean | undefined = await queryAliasExists(remoteSecretAlias(connectionId));
    if (existing !== false) {
      return;
    }
    const legacySecret: string = await readAliasSecret(legacyRemoteSecretAlias(connectionId));
    if (legacySecret.length === 0) {
      return;
    }
    try {
      await NasSecretStore.save(connectionId, legacySecret);
      const verified: string = await readAliasSecret(remoteSecretAlias(connectionId));
      if (verified !== legacySecret) {
        Logger.warn('Nas', `migrate secret verify mismatch connection=${connectionId}`);
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('Nas', `migrate secret failed: ${error.code} ${error.message}`);
    }
  }
}
