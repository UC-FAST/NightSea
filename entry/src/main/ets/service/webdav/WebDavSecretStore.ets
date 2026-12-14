import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { Logger } from '../../common/Logger';

const ALIAS_PREFIX: string = 'nightsea.webdav.';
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

function aliasOf(connectionId: string): Uint8Array {
  return encodeText(`${ALIAS_PREFIX}${connectionId}`);
}

function aliasOnly(connectionId: string): asset.AssetMap {
  const query: asset.AssetMap = new Map<asset.Tag, asset.Value>();
  query.set(asset.Tag.ALIAS, aliasOf(connectionId));
  return query;
}

/** WebDAV 密码使用 Asset Store Kit 保存，避免明文写入 Preferences。 */
export class WebDavSecretStore {
  static async save(connectionId: string, password: string): Promise<void> {
    if (connectionId.length === 0 || password.length === 0) {
      return;
    }
    const attributes: asset.AssetMap = aliasOnly(connectionId);
    attributes.set(asset.Tag.SECRET, encodeText(password));
    attributes.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    attributes.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    await asset.add(attributes);
  }

  /** 本机是否保存了该连接的 secret；查询失败返回 undefined，避免误判为空密码。 */
  static async has(connectionId: string): Promise<boolean | undefined> {
    if (connectionId.length === 0) {
      return false;
    }
    const query: asset.AssetMap = aliasOnly(connectionId);
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const results: asset.AssetMap[] = await asset.query(query);
      return Array.isArray(results) && results.length > 0;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      if (error.code === ASSET_NOT_FOUND) {
        return false;
      }
      Logger.warn('WebDav', `query secret failed: ${error.code} ${error.message}`);
      return undefined;
    }
  }

  static async load(connectionId: string): Promise<string> {
    if (connectionId.length === 0) {
      return '';
    }
    const query: asset.AssetMap = aliasOnly(connectionId);
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    const results: asset.AssetMap[] = await asset.query(query);
    if (!Array.isArray(results) || results.length === 0) {
      return '';
    }
    const secret: asset.Value | undefined = results[0].get(asset.Tag.SECRET);
    if (secret instanceof Uint8Array) {
      return decodeText(secret);
    }
    return '';
  }

  static async remove(connectionId: string): Promise<void> {
    if (connectionId.length === 0) {
      return;
    }
    try {
      await asset.remove(aliasOnly(connectionId));
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      if (error.code !== ASSET_NOT_FOUND) {
        Logger.warn('WebDav', `remove secret failed: ${error.code} ${error.message}`);
      }
    }
  }
}
