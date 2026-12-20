import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { SyncOperationError } from '../../common/SyncOperationError';
import { fileIo } from '@kit.CoreFileKit';
import { Logger } from '../../common/Logger';

const SYNC_PREFS_NAME: string = 'cloud_sync';
/** 关键开关的独立小镜像：主 preferences 被判损坏时用它恢复用户意图。 */
const SYNC_INTENT_PREFS_NAME: string = 'cloud_sync_intent';
const BROKEN_PREFS_MARKER: string = '.broken';
const KEY_LAST_SYNC_AT: string = 'lastSyncAt';
const KEY_LAST_PLAYLIST_SYNC_AT: string = 'lastPlaylistSyncAt';
const KEY_PLAYLIST_TABLE_VERSION: string = 'playlistTableVersion';
const KEY_SONG_META_OWNED: string = 'songMetaOwnedKeys';
const KEY_AUDIO_WIFI_ONLY: string = 'audioWifiOnlyEnabled';
const KEY_AUTO_UPLOAD_IMPORTED: string = 'autoUploadImportedEnabled';
const KEY_CLOUD_SYNC_ENABLED: string = 'cloudSyncEnabled';
const KEY_RESUME_SYNC_ON_LOGIN: string = 'resumeSyncOnLogin';
const KEY_SYNC_ACCOUNT_ID: string = 'syncAccountId';
const KEY_PENDING_PLAYLIST_DELETES: string = 'pendingPlaylistDeletes';
const KEY_STATE_AUDIT: string = 'stateAudit';
const MAX_AUDIT_LINES: number = 8;
/** 列表字段分隔符：必须是合法 XML 字符，避免 preferences 文件被判损坏。 */
const LIST_SEPARATOR: string = ',';
/** 旧版本使用的 U+001F 分隔符；仅用于兼容读取，不能再写入。 */
const LEGACY_LIST_SEPARATOR: string = '\u001F';

export class CloudSyncCachedConfig {
  lastSyncAt: number = 0;
  lastPlaylistSyncAt: number = 0;
  audioWifiOnlyEnabled: boolean = true;
  autoUploadImportedEnabled: boolean = true;
  cloudSyncEnabled: boolean = false;
  pendingPlaylistDeletes: string[] = [];
  /** 关键开关是否成功读出；false 表示读取失败，调用方不得当成“用户关闭”。 */
  loaded: boolean = false;
  /** 开关是否从镜像/损坏备份恢复；用于日志与审计。 */
  recovered: boolean = false;
  recoveredFrom: string = '';
}

/** 恢复出的用户开关意图与来源（mirror / broken）。 */
class RecoveredSyncIntent {
  value: boolean = false;
  source: string = '';
}

/** cloud_sync 偏好读写：同步时间、开关、待删歌单、owned song keys。 */
export class CloudSyncConfigStore {
  private static readonly WRITE_RETRY_COUNT: number = 3;

  private prefs: preferences.Preferences | undefined = undefined;
  private mirrorPrefs: preferences.Preferences | undefined = undefined;

  loadAndReconcileCache(context: common.UIAbilityContext): CloudSyncCachedConfig {
    const result: CloudSyncCachedConfig = new CloudSyncCachedConfig();
    let recovered: RecoveredSyncIntent | undefined = undefined;
    let hasIntentKey: boolean = false;
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      hasIntentKey = prefs.hasSync(KEY_CLOUD_SYNC_ENABLED);
      if (hasIntentKey) {
        result.cloudSyncEnabled = CloudSyncConfigStore.parseBooleanValue(
          prefs.getSync(KEY_CLOUD_SYNC_ENABLED, 0), false);
      } else {
        // 主文件被系统重建（如 cloud_sync.broken）时，缺失不等于用户关闭。
        recovered = this.recoverIntent(context);
        if (recovered !== undefined) {
          result.cloudSyncEnabled = recovered.value;
        }
      }
      result.loaded = true;
      result.lastSyncAt = CloudSyncConfigStore.readNumber(prefs, KEY_LAST_SYNC_AT, 0);
      result.lastPlaylistSyncAt = CloudSyncConfigStore.readNumber(prefs, KEY_LAST_PLAYLIST_SYNC_AT, 0);
      result.audioWifiOnlyEnabled = CloudSyncConfigStore.readBoolean(prefs, KEY_AUDIO_WIFI_ONLY, true);
      result.autoUploadImportedEnabled =
        CloudSyncConfigStore.readBoolean(prefs, KEY_AUTO_UPLOAD_IMPORTED, true);
      result.pendingPlaylistDeletes = CloudSyncConfigStore.parseIdList(
        CloudSyncConfigStore.readString(prefs, KEY_PENDING_PLAYLIST_DELETES, ''));
    } catch (error) {
      const err = error as BusinessError;
      if (!hasIntentKey && recovered === undefined) {
        recovered = this.recoverIntent(context);
      }
      if (recovered !== undefined) {
        result.cloudSyncEnabled = recovered.value;
        result.loaded = true;
      } else {
        result.loaded = false;
      }
      Logger.warn('CloudSync', `load cached state failed: ${err.code} ${err.message}`);
    }
    if (recovered !== undefined) {
      result.recovered = true;
      result.recoveredFrom = recovered.source;
      this.persistRecoveredIntent(context, recovered.value);
      Logger.warn('CloudSync',
        `recovered cloudSyncEnabled=${recovered.value} source=${recovered.source}`);
    } else if (result.loaded && hasIntentKey) {
      this.syncMirror(context, result.cloudSyncEnabled);
    }
    return result;
  }

  /** 主文件缺少开关键时恢复用户意图：优先独立镜像，其次系统保留的 .broken 备份。 */
  private recoverIntent(context: common.UIAbilityContext): RecoveredSyncIntent | undefined {
    const mirror: preferences.Preferences | undefined = this.ensureMirrorPrefs(context);
    if (mirror !== undefined) {
      try {
        if (mirror.hasSync(KEY_CLOUD_SYNC_ENABLED)) {
          const recovered: RecoveredSyncIntent = new RecoveredSyncIntent();
          recovered.value = CloudSyncConfigStore.parseBooleanValue(
            mirror.getSync(KEY_CLOUD_SYNC_ENABLED, 0), false);
          recovered.source = 'mirror';
          return recovered;
        }
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('CloudSync', `read intent mirror failed: ${err.code} ${err.message}`);
      }
    }
    const brokenPath: string = this.findLatestBrokenPrefs(context);
    if (brokenPath.length > 0) {
      try {
        const text: string = fileIo.readTextSync(brokenPath);
        const parsed: number = CloudSyncConfigStore.parseEnabledFromPrefsXml(text);
        if (parsed >= 0) {
          const recovered: RecoveredSyncIntent = new RecoveredSyncIntent();
          recovered.value = parsed === 1;
          recovered.source = 'broken';
          return recovered;
        }
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('CloudSync', `read broken prefs failed: ${err.code} ${err.message}`);
      }
    }
    return undefined;
  }

  private findLatestBrokenPrefs(context: common.UIAbilityContext): string {
    try {
      const names: string[] = fileIo.listFileSync(context.preferencesDir);
      const prefix: string = `${SYNC_PREFS_NAME}${BROKEN_PREFS_MARKER}`;
      let latest: string = '';
      let latestMtime: number = -1;
      for (let i = 0; i < names.length; i++) {
        if (!names[i].startsWith(prefix)) {
          continue;
        }
        const path: string = `${context.preferencesDir}/${names[i]}`;
        try {
          const mtime: number = fileIo.statSync(path).mtime;
          if (mtime > latestMtime) {
            latestMtime = mtime;
            latest = path;
          }
        } catch (error) { // silent-ok: 备份文件不可读时跳过该候选
        }
      }
      return latest;
    } catch (error) {
      return '';
    }
  }

  private static parseEnabledFromPrefsXml(text: string): number {
    const doubleToken: string = `<double key="${KEY_CLOUD_SYNC_ENABLED}" value="`;
    let index: number = text.indexOf(doubleToken);
    if (index >= 0) {
      const start: number = index + doubleToken.length;
      const end: number = text.indexOf('"', start);
      if (end > start) {
        const raw: number = Number(text.substring(start, end));
        if (!Number.isNaN(raw)) {
          return raw === 1 ? 1 : 0;
        }
      }
    }
    const boolToken: string = `<boolean key="${KEY_CLOUD_SYNC_ENABLED}" value="`;
    index = text.indexOf(boolToken);
    if (index >= 0) {
      const start: number = index + boolToken.length;
      const end: number = text.indexOf('"', start);
      if (end > start) {
        return text.substring(start, end) === 'true' ? 1 : 0;
      }
    }
    return -1;
  }

  private persistRecoveredIntent(context: common.UIAbilityContext, enabled: boolean): void {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(KEY_CLOUD_SYNC_ENABLED, enabled ? 1 : 0);
      this.flushSyncWithRetry(KEY_CLOUD_SYNC_ENABLED, prefs);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `persist recovered intent failed: ${err.code} ${err.message}`);
    }
    this.saveMirror(context, enabled);
  }

  /** 主文件开关可信时顺带对齐镜像，避免镜像长期缺失。 */
  private syncMirror(context: common.UIAbilityContext, enabled: boolean): void {
    const mirror: preferences.Preferences | undefined = this.ensureMirrorPrefs(context);
    if (mirror === undefined) {
      return;
    }
    try {
      const mirrorEnabled: boolean = mirror.hasSync(KEY_CLOUD_SYNC_ENABLED) &&
        CloudSyncConfigStore.parseBooleanValue(mirror.getSync(KEY_CLOUD_SYNC_ENABLED, 0), false);
      if (mirror.hasSync(KEY_CLOUD_SYNC_ENABLED) && mirrorEnabled === enabled) {
        return;
      }
      mirror.putSync(KEY_CLOUD_SYNC_ENABLED, enabled ? 1 : 0);
      mirror.flushSync();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `sync intent mirror failed: ${err.code} ${err.message}`);
    }
  }

  /** 每次用户意图写盘后同步镜像；主文件损坏时下次启动可恢复。 */
  private saveMirror(context: common.UIAbilityContext, enabled: boolean): void {
    const mirror: preferences.Preferences | undefined = this.ensureMirrorPrefs(context);
    if (mirror === undefined) {
      return;
    }
    try {
      mirror.putSync(KEY_CLOUD_SYNC_ENABLED, enabled ? 1 : 0);
      mirror.flushSync();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save intent mirror failed: ${err.code} ${err.message}`);
    }
  }

  private ensureMirrorPrefs(context: common.UIAbilityContext): preferences.Preferences | undefined {
    if (this.mirrorPrefs !== undefined) {
      return this.mirrorPrefs;
    }
    try {
      const options: preferences.Options = { name: SYNC_INTENT_PREFS_NAME };
      this.mirrorPrefs = preferences.getPreferencesSync(context, options);
      return this.mirrorPrefs;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `open intent mirror failed: ${err.code} ${err.message}`);
      return undefined;
    }
  }

  saveLastSyncAt(context: common.UIAbilityContext, lastSyncAt: number,
    lastPlaylistSyncAt: number): void {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(KEY_LAST_SYNC_AT, lastSyncAt);
      prefs.putSync(KEY_LAST_PLAYLIST_SYNC_AT, lastPlaylistSyncAt);
      this.flushSyncWithRetry(KEY_LAST_SYNC_AT, prefs);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save last sync time failed: ${err.code} ${err.message}`);
    }
  }

  setAudioWifiOnlyEnabled(context: common.UIAbilityContext, enabled: boolean): void {
    this.putBoolean(context, KEY_AUDIO_WIFI_ONLY, enabled);
  }

  setAutoUploadImportedEnabled(context: common.UIAbilityContext, enabled: boolean): void {
    this.putBoolean(context, KEY_AUTO_UPLOAD_IMPORTED, enabled);
  }

  /** 关键用户意图：同步落盘并回读校验，失败时重试，避免下次启动回弹。 */
  setCloudSyncEnabled(context: common.UIAbilityContext, enabled: boolean): boolean {
    const target: number = enabled ? 1 : 0;
    let lastMessage: string = '';
    for (let attempt = 0; attempt < CloudSyncConfigStore.WRITE_RETRY_COUNT; attempt++) {
      try {
        const prefs: preferences.Preferences = this.ensurePrefs(context);
        prefs.putSync(KEY_CLOUD_SYNC_ENABLED, target);
        if (!this.flushSyncWithRetry(KEY_CLOUD_SYNC_ENABLED, prefs)) {
          lastMessage = 'flushSync failed';
          continue;
        }
        const verified: boolean = CloudSyncConfigStore.parseBooleanValue(
          prefs.getSync(KEY_CLOUD_SYNC_ENABLED, -1), !enabled);
        if (verified === enabled) {
          this.saveMirror(context, enabled);
          return true;
        }
        lastMessage = 'value verification mismatch';
      } catch (error) {
        const err = error as BusinessError;
        lastMessage = `${err.code} ${err.message}`;
      }
    }
    this.saveMirror(context, enabled);
    Logger.error('CloudSync', `save cloudSyncEnabled=${enabled} failed: ${lastMessage}`);
    return false;
  }

  getResumeSyncOnLogin(context: common.UIAbilityContext): boolean {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      return CloudSyncConfigStore.readBoolean(prefs, KEY_RESUME_SYNC_ON_LOGIN, false);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read resumeSyncOnLogin failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  setResumeSyncOnLogin(context: common.UIAbilityContext, resume: boolean): boolean {
    return this.putBoolean(context, KEY_RESUME_SYNC_ON_LOGIN, resume);
  }

  /** 最近一次绑定云同步的账号 ID（openID，缺失时用 unionID）；用于识别账号切换。 */
  getSyncAccountId(context: common.UIAbilityContext): string {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      return CloudSyncConfigStore.readString(prefs, KEY_SYNC_ACCOUNT_ID, '');
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read sync account failed: ${err.code} ${err.message}`);
      return '';
    }
  }

  setSyncAccountId(context: common.UIAbilityContext, id: string): boolean {
    if (id.length === 0) {
      return false;
    }
    return this.putString(context, KEY_SYNC_ACCOUNT_ID, id);
  }

  /** 账号切换时清除账号相关的同步标记；保留账号 ID、表结构版本与审计。 */
  clearAccountScopedSyncState(context: common.UIAbilityContext): void {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(KEY_LAST_SYNC_AT, 0);
      prefs.putSync(KEY_LAST_PLAYLIST_SYNC_AT, 0);
      prefs.putSync(KEY_SONG_META_OWNED, '');
      prefs.putSync(KEY_PENDING_PLAYLIST_DELETES, '');
      prefs.putSync(KEY_RESUME_SYNC_ON_LOGIN, 0);
      if (!this.flushSyncWithRetry('account-scoped reset', prefs)) {
        Logger.warn('CloudSync', 'clear account-scoped sync state flush failed');
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `clear account sync state failed: ${err.code} ${err.message}`);
    }
  }

  savePendingPlaylistDeletes(context: common.UIAbilityContext, ids: string[]): void {
    this.putString(context, KEY_PENDING_PLAYLIST_DELETES, ids.join(LIST_SEPARATOR));
  }

  getPlaylistTableVersion(context: common.UIAbilityContext): number {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      return CloudSyncConfigStore.readNumber(prefs, KEY_PLAYLIST_TABLE_VERSION, 0);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read playlist table version failed: ${err.code} ${err.message}`);
      return 0;
    }
  }

  setPlaylistTableVersion(context: common.UIAbilityContext, version: number): void {
    this.putNumber(context, KEY_PLAYLIST_TABLE_VERSION, version);
  }

  loadOwnedSongKeys(context: common.UIAbilityContext): Set<string> {
    const keys: Set<string> = new Set<string>();
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      const raw: string = CloudSyncConfigStore.readString(prefs, KEY_SONG_META_OWNED, '');
      const parts: string[] = CloudSyncConfigStore.splitList(raw);
      for (let i = 0; i < parts.length; i++) {
        keys.add(parts[i]);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `load owned songmeta keys failed: ${err.code} ${err.message}`);
    }
    return keys;
  }

  saveOwnedSongKeys(context: common.UIAbilityContext, keys: Set<string>): void {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      const parts: string[] = [];
      keys.forEach((key: string) => {
        parts.push(key);
      });
      prefs.putSync(KEY_SONG_META_OWNED, parts.join(LIST_SEPARATOR));
      this.flushSyncWithRetry(KEY_SONG_META_OWNED, prefs);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save owned songmeta keys failed: ${err.code} ${err.message}`);
    }
  }

  /** 读取上次运行留下的状态变更审计；用于偶发丢失后的取证。 */
  readStateAudit(context: common.UIAbilityContext): string {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      return CloudSyncConfigStore.readString(prefs, KEY_STATE_AUDIT, '');
    } catch (error) {
      return '';
    }
  }

  /** 追加一条状态变更审计（最多保留最近 8 条），与关键写入一样同步落盘。 */
  appendStateAudit(context: common.UIAbilityContext, event: string): void {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      const previous: string = CloudSyncConfigStore.readString(prefs, KEY_STATE_AUDIT, '');
      const lines: string[] = previous.length > 0 ? previous.split('\n') : [];
      lines.push(`${Date.now()}|${event}`);
      while (lines.length > MAX_AUDIT_LINES) {
        lines.shift();
      }
      prefs.putSync(KEY_STATE_AUDIT, lines.join('\n'));
      this.flushSyncWithRetry(KEY_STATE_AUDIT, prefs);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `append state audit failed: ${err.code} ${err.message}`);
    }
  }

  private ensurePrefs(context: common.UIAbilityContext): preferences.Preferences {
    const cached: preferences.Preferences | undefined = this.prefs;
    if (cached !== undefined) {
      return cached;
    }
    const options: preferences.Options = { name: SYNC_PREFS_NAME };
    try {
      const prefs: preferences.Preferences = preferences.getPreferencesSync(context, options);
      this.prefs = prefs;
      return prefs;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `ensure prefs failed: ${err.code} ${err.message}`);
      throw new SyncOperationError(err.code, err.message);
    }
  }

  private putBoolean(context: common.UIAbilityContext, key: string, enabled: boolean): boolean {
    return this.putNumber(context, key, enabled ? 1 : 0);
  }

  private putNumber(context: common.UIAbilityContext, key: string, value: number): boolean {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(key, value);
      return this.flushSyncWithRetry(key, prefs);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save ${key} failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  private putString(context: common.UIAbilityContext, key: string, value: string): boolean {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(key, value);
      return this.flushSyncWithRetry(key, prefs);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save ${key} failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  /** 统一同步写入：cloud_sync 内不再使用异步 flush，避免写入乱序覆盖开关意图。 */
  private flushSyncWithRetry(key: string, prefs: preferences.Preferences): boolean {
    for (let attempt = 0; attempt < CloudSyncConfigStore.WRITE_RETRY_COUNT; attempt++) {
      try {
        prefs.flushSync();
        return true;
      } catch (error) {
        if (attempt === CloudSyncConfigStore.WRITE_RETRY_COUNT - 1) {
          const err = error as BusinessError;
          Logger.error('CloudSync', `flushSync ${key} failed: ${err.code} ${err.message}`);
        }
      }
    }
    return false;
  }

  private static readBoolean(prefs: preferences.Preferences, key: string, defValue: boolean): boolean {
    try {
      return CloudSyncConfigStore.parseBooleanValue(prefs.getSync(key, defValue ? 1 : 0), defValue);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read ${key} failed: ${err.code} ${err.message}`);
      return defValue;
    }
  }

  private static readNumber(prefs: preferences.Preferences, key: string, defValue: number): number {
    try {
      const raw: preferences.ValueType = prefs.getSync(key, defValue);
      return typeof raw === 'number' ? raw : defValue;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read ${key} failed: ${err.code} ${err.message}`);
      return defValue;
    }
  }

  private static readString(prefs: preferences.Preferences, key: string, defValue: string): string {
    try {
      const raw: preferences.ValueType = prefs.getSync(key, defValue);
      return typeof raw === 'string' ? raw : defValue;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read ${key} failed: ${err.code} ${err.message}`);
      return defValue;
    }
  }

  private static parseBooleanValue(raw: preferences.ValueType, defValue: boolean): boolean {
    if (typeof raw === 'boolean') {
      return raw;
    }
    if (typeof raw === 'number') {
      return raw === 1;
    }
    return defValue;
  }

  private static splitList(raw: string): string[] {
    const result: string[] = [];
    if (raw.length === 0) {
      return result;
    }
    const normalized: string = raw.split(LEGACY_LIST_SEPARATOR).join(LIST_SEPARATOR);
    const parts: string[] = normalized.split(LIST_SEPARATOR);
    for (let i = 0; i < parts.length; i++) {
      const value: string = parts[i].trim();
      if (value.length > 0 && result.indexOf(value) < 0) {
        result.push(value);
      }
    }
    return result;
  }

  private static parseIdList(raw: string): string[] {
    return CloudSyncConfigStore.splitList(raw);
  }
}
