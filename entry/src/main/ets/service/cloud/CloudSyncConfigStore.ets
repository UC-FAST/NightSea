import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';

const SYNC_PREFS_NAME: string = 'cloud_sync';
const KEY_LAST_SYNC_AT: string = 'lastSyncAt';
const KEY_LAST_PLAYLIST_SYNC_AT: string = 'lastPlaylistSyncAt';
const KEY_PLAYLIST_TABLE_VERSION: string = 'playlistTableVersion';
const KEY_SONG_META_OWNED: string = 'songMetaOwnedKeys';
const KEY_AUDIO_WIFI_ONLY: string = 'audioWifiOnlyEnabled';
const KEY_AUTO_UPLOAD_IMPORTED: string = 'autoUploadImportedEnabled';
const KEY_CLOUD_SYNC_ENABLED: string = 'cloudSyncEnabled';
const KEY_RESUME_SYNC_ON_LOGIN: string = 'resumeSyncOnLogin';
const KEY_PENDING_PLAYLIST_DELETES: string = 'pendingPlaylistDeletes';

export class CloudSyncCachedConfig {
  lastSyncAt: number = 0;
  lastPlaylistSyncAt: number = 0;
  audioWifiOnlyEnabled: boolean = false;
  autoUploadImportedEnabled: boolean = true;
  cloudSyncEnabled: boolean = false;
  pendingPlaylistDeletes: string[] = [];
}

/** cloud_sync 偏好读写：同步时间、开关、待删歌单、owned song keys。 */
export class CloudSyncConfigStore {
  private prefs: preferences.Preferences | undefined = undefined;

  load(context: common.UIAbilityContext): CloudSyncCachedConfig {
    const result: CloudSyncCachedConfig = new CloudSyncCachedConfig();
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      result.lastSyncAt = prefs.getSync(KEY_LAST_SYNC_AT, 0) as number;
      result.lastPlaylistSyncAt = prefs.getSync(KEY_LAST_PLAYLIST_SYNC_AT, 0) as number;
      result.audioWifiOnlyEnabled = (prefs.getSync(KEY_AUDIO_WIFI_ONLY, 0) as number) === 1;
      result.autoUploadImportedEnabled = (prefs.getSync(KEY_AUTO_UPLOAD_IMPORTED, 1) as number) === 1;
      result.cloudSyncEnabled = (prefs.getSync(KEY_CLOUD_SYNC_ENABLED, 0) as number) === 1;
      const pendingDeletes: string = prefs.getSync(KEY_PENDING_PLAYLIST_DELETES, '') as string;
      result.pendingPlaylistDeletes = CloudSyncConfigStore.parseIdList(pendingDeletes);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `load cached state failed: ${err.code} ${err.message}`);
    }
    return result;
  }

  saveLastSyncAt(context: common.UIAbilityContext, lastSyncAt: number,
    lastPlaylistSyncAt: number): void {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(KEY_LAST_SYNC_AT, lastSyncAt);
      prefs.putSync(KEY_LAST_PLAYLIST_SYNC_AT, lastPlaylistSyncAt);
      prefs.flush().catch((error: BusinessError) => {
        Logger.warn('CloudSync', `flush last sync time failed: ${error.message}`);
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save last sync time failed: ${err.code} ${err.message}`);
    }
  }

  setAudioWifiOnly(context: common.UIAbilityContext, enabled: boolean): void {
    this.putBoolean(context, KEY_AUDIO_WIFI_ONLY, enabled);
  }

  setAutoUploadImported(context: common.UIAbilityContext, enabled: boolean): void {
    this.putBoolean(context, KEY_AUTO_UPLOAD_IMPORTED, enabled);
  }

  setCloudSyncEnabled(context: common.UIAbilityContext, enabled: boolean): void {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(KEY_CLOUD_SYNC_ENABLED, enabled ? 1 : 0);
      // 开关是关键且低频的用户意图，同步落盘避免进程在异步 flush 前退出导致下次启动回弹。
      prefs.flushSync();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save cloudSyncEnabled failed: ${err.code} ${err.message}`);
    }
  }

  getResumeSyncOnLogin(context: common.UIAbilityContext): boolean {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      return (prefs.getSync(KEY_RESUME_SYNC_ON_LOGIN, 0) as number) === 1;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read resumeSyncOnLogin failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  setResumeSyncOnLogin(context: common.UIAbilityContext, resume: boolean): void {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(KEY_RESUME_SYNC_ON_LOGIN, resume ? 1 : 0);
      prefs.flushSync();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save resumeSyncOnLogin failed: ${err.code} ${err.message}`);
    }
  }

  savePendingPlaylistDeletes(context: common.UIAbilityContext, ids: string[]): void {
    this.putString(context, KEY_PENDING_PLAYLIST_DELETES, ids.join('\u001F'));
  }

  getPlaylistTableVersion(context: common.UIAbilityContext): number {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      return prefs.getSync(KEY_PLAYLIST_TABLE_VERSION, 0) as number;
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
      const raw: string = prefs.getSync(KEY_SONG_META_OWNED, '') as string;
      if (raw.length === 0) {
        return keys;
      }
      const parts: string[] = raw.split('\u001F');
      for (let i = 0; i < parts.length; i++) {
        if (parts[i].length > 0) {
          keys.add(parts[i]);
        }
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
      prefs.putSync(KEY_SONG_META_OWNED, parts.join('\u001F'));
      prefs.flush().catch((error: BusinessError) => {
        Logger.warn('CloudSync', `flush owned songmeta keys failed: ${error.message}`);
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save owned songmeta keys failed: ${err.code} ${err.message}`);
    }
  }

  private ensurePrefs(context: common.UIAbilityContext): preferences.Preferences {
    const cached: preferences.Preferences | undefined = this.prefs;
    if (cached !== undefined) {
      return cached;
    }
    const options: preferences.Options = { name: SYNC_PREFS_NAME };
    this.prefs = preferences.getPreferencesSync(context, options);
    return this.prefs;
  }

  private putBoolean(context: common.UIAbilityContext, key: string, enabled: boolean): void {
    this.putNumber(context, key, enabled ? 1 : 0);
  }

  private putNumber(context: common.UIAbilityContext, key: string, value: number): void {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(key, value);
      this.flush(key, prefs);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save ${key} failed: ${err.code} ${err.message}`);
    }
  }

  private putString(context: common.UIAbilityContext, key: string, value: string): void {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(key, value);
      this.flush(key, prefs);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save ${key} failed: ${err.code} ${err.message}`);
    }
  }

  private flush(key: string, prefs: preferences.Preferences): void {
    prefs.flush().catch((error: BusinessError) => {
      Logger.warn('CloudSync', `flush ${key} failed: ${error.message}`);
    });
  }

  private static parseIdList(raw: string): string[] {
    const result: string[] = [];
    if (raw.length === 0) {
      return result;
    }
    const parts: string[] = raw.split('\u001F');
    for (let i = 0; i < parts.length; i++) {
      const value: string = parts[i].trim();
      if (value.length > 0 && result.indexOf(value) < 0) {
        result.push(value);
      }
    }
    return result;
  }
}
