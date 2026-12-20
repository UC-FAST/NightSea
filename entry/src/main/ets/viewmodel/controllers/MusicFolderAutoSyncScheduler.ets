import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { noteFailure } from '../../common/BackgroundFailure';
import { AUTO_FOLDER_SYNC_MIN_INTERVAL_MS, AUTO_FOLDER_SYNC_START_DELAY_MS } from '../../common/FolderSyncTiming';
import { SettingsAccess } from '../../common/SettingsAccess';
import { systemTimerScheduler, TimerScheduler } from '../../common/TimerScheduler';
import { MusicFolderService } from '../../service/MusicFolderService';
import {
  LEGACY_AUTO_SYNC_FOLDER_KEYS_KEY,
  MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY,
  pickPrefsRawValue
} from '../../common/LocalStorageNamingRules';
import { dedupeFolderKeys, toggleFolderKey } from './PlayerPreferenceRules';

export interface MusicFolderAutoSyncHost {
  isInitialized: () => boolean;
  isMusicFolderSyncing: () => boolean;
  isImporting: () => boolean;
  getMusicFolderUris: () => string[];
  getMusicFolderAutoSyncKeys: () => string[];
  setMusicFolderAutoSyncKeys: (keys: string[]) => void;
  setFolderAutoSyncing: (syncing: boolean) => void;
  syncMusicFoldersAuto: (uris: string[]) => Promise<void>;
}

/**
 * 逐文件夹自动同步：开关持久化、回前台/冷启动调度与 15 秒节流。
 * 可观察状态（musicFolderAutoSyncKeys / musicFolderAutoSyncing）仍在 PlayerViewModel，经 host 读写。
 */
export class MusicFolderAutoSyncScheduler {
  private settings: SettingsAccess;
  private host: MusicFolderAutoSyncHost;
  private timers: TimerScheduler;
  private nowMs: () => number;
  /** 冷启动时 onForeground 早于 init 完成：先记下，init 收尾补触发。 */
  private pendingForegroundAutoSync: boolean = false;
  private autoSyncTimer: number = -1;
  /** 上次实际启动自动同步的时间，用于 15 秒节流。 */
  private lastAutoFolderSyncAttemptAt: number = 0;

  constructor(settings: SettingsAccess, host: MusicFolderAutoSyncHost,
    timers: TimerScheduler = systemTimerScheduler, nowMs?: () => number) {
    this.settings = settings;
    this.host = host;
    this.timers = timers;
    this.nowMs = nowMs !== undefined ? nowMs : (): number => Date.now();
  }

  isEnabled(uri: string): boolean {
    return this.host.getMusicFolderAutoSyncKeys().indexOf(MusicFolderService.dedupKey(uri)) >= 0;
  }

  /** 逐文件夹自动同步开关：持久化设置并在后续自动同步调度中生效。 */
  setEnabled(uri: string, enabled: boolean): void {
    const key: string = MusicFolderService.dedupKey(uri);
    const next: string[] | undefined = toggleFolderKey(this.host.getMusicFolderAutoSyncKeys(), key, enabled);
    if (next === undefined) {
      return;
    }
    this.host.setMusicFolderAutoSyncKeys(next);
    this.settings.putString(MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY, JSON.stringify(next));
  }

  /** 文件夹确认已从列表移除后清理其自动同步状态；仍在列表时不动。 */
  pruneKey(uri: string): void {
    const key: string = MusicFolderService.dedupKey(uri);
    const musicFolderUris: string[] = this.host.getMusicFolderUris();
    for (let i = 0; i < musicFolderUris.length; i++) {
      if (MusicFolderService.dedupKey(musicFolderUris[i]) === key) {
        return;
      }
    }
    this.setEnabled(uri, false);
  }

  loadKeys(): string[] {
    const newRaw: string = this.settings.getString(MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY, '');
    // 版本兼容保留（后续删除）：旧键 autoSyncFolderKeys 只读回退，读到有效值后前向写入新键。
    const legacyRaw: string = this.settings.getString(LEGACY_AUTO_SYNC_FOLDER_KEYS_KEY, '');
    const raw: string = pickPrefsRawValue(newRaw, legacyRaw);
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: string[] = JSON.parse(raw) as string[];
      if (!Array.isArray(parsed)) {
        return [];
      }
      const keys: string[] = dedupeFolderKeys(parsed);
      if (newRaw.length === 0 && legacyRaw.length > 0 && keys.length > 0) {
        this.settings.putString(MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY, JSON.stringify(keys));
      }
      return keys;
    } catch (err) {
      Logger.warn('ViewModel',
        `read ${MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY} failed: ${(err as BusinessError).message}`);
      return [];
    }
  }

  schedule(): void {
    if (this.autoSyncTimer >= 0) {
      return;
    }
    this.autoSyncTimer = this.timers.setTimeout(() => {
      this.autoSyncTimer = -1;
      this.run();
    }, AUTO_FOLDER_SYNC_START_DELAY_MS);
  }

  cancelScheduled(): void {
    if (this.autoSyncTimer >= 0) {
      this.timers.clearTimeout(this.autoSyncTimer);
      this.autoSyncTimer = -1;
    }
  }

  /** init 尚未完成时的回前台：记下，init 收尾补触发。 */
  deferUntilInitialized(): void {
    this.pendingForegroundAutoSync = true;
  }

  /** init 收尾：若回前台早于 init 完成，补触发一次调度。 */
  flushPendingAfterInit(): void {
    if (this.pendingForegroundAutoSync) {
      this.pendingForegroundAutoSync = false;
      this.schedule();
    }
  }

  clearPending(): void {
    this.pendingForegroundAutoSync = false;
  }

  /** 进入后台：丢弃待补触发并取消已排定的自动同步。 */
  onBackground(): void {
    this.pendingForegroundAutoSync = false;
    this.cancelScheduled();
  }

  /** release：清空待触发、自动同步标记、定时器与节流时间。 */
  reset(): void {
    this.pendingForegroundAutoSync = false;
    this.host.setFolderAutoSyncing(false);
    this.cancelScheduled();
    this.lastAutoFolderSyncAttemptAt = 0;
  }

  private run(): void {
    if (!this.host.isInitialized() || this.host.isMusicFolderSyncing() || this.host.isImporting()) {
      return;
    }
    const now: number = this.nowMs();
    if (now - this.lastAutoFolderSyncAttemptAt < AUTO_FOLDER_SYNC_MIN_INTERVAL_MS) {
      return;
    }
    const musicFolderUris: string[] = this.host.getMusicFolderUris();
    const uris: string[] = [];
    for (let i = 0; i < musicFolderUris.length; i++) {
      if (this.isEnabled(musicFolderUris[i])) {
        uris.push(musicFolderUris[i]);
      }
    }
    if (uris.length === 0) {
      return;
    }
    this.lastAutoFolderSyncAttemptAt = now;
    this.host.setFolderAutoSyncing(true);
    Logger.info('ViewModel', `auto sync folders=${uris.length}`);
    void this.host.syncMusicFoldersAuto(uris)
      .catch((err: BusinessError) => {
        noteFailure('ViewModel', 'auto sync folders', err);
      })
      .finally(() => {
        this.host.setFolderAutoSyncing(false);
      });
  }
}
