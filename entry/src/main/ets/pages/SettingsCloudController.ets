import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { noteFailure } from '../common/SafeTask';
import { I18n } from '../common/I18n';
import { FORCE_SYNC_ARM_MS, TOAST_DEFAULT_MS, TOAST_ERROR_MS, TOAST_LONG_MS } from '../common/Timing';
import {
  canOfferForceSync, failedSyncTables, isSyntheticSyncMessage, syncFailureMessageKey
} from '../common/CloudSyncPresentation';
import { AccountProfile } from '../model/AccountProfile';
import {
  CloudSyncPhase, CloudSyncSnapshot, CLOUD_SYNC_CODE_DISABLED, CLOUD_SYNC_CODE_SUCCESS
} from '../model/CloudSyncState';
import { AccountLoginResult, AccountService } from '../service/AccountService';
import { cloudSyncService } from '../service/CloudSyncService';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';

export interface SettingsCloudHost {
  getContext: () => common.UIAbilityContext;
  getAccount: () => AccountProfile;
  setAccount: (account: AccountProfile) => void;
  isAccountBusy: () => boolean;
  setAccountBusy: (busy: boolean) => void;
  getSyncBusy: () => boolean;
  setSyncBusy: (busy: boolean) => void;
  isCloudSyncActive: () => boolean;
  getCloudSyncEnabled: () => boolean;
  isForceUploadArmed: () => boolean;
  setForceUploadArmed: (armed: boolean) => void;
  isSyncFailed: () => boolean;
  setSyncFailed: (failed: boolean) => void;
  getSyncFailedAt: () => number;
  setSyncFailedAt: (at: number) => void;
  getLastSyncAt: () => number;
  isSyncToggleBusy: () => boolean;
  setSyncToggleBusy: (busy: boolean) => void;
  showToast: (message: string, duration: number) => void;
  requestForceUploadConfirm: () => void;
}

export class SettingsCloudController {
  private vm: PlayerViewModel | undefined = undefined;
  private host: SettingsCloudHost = {
    getContext: (): common.UIAbilityContext => {
      throw new Error('SettingsCloudController is not bound');
    },
    getAccount: (): AccountProfile => new AccountProfile(),
    setAccount: (account: AccountProfile): void => {
    },
    isAccountBusy: (): boolean => false,
    setAccountBusy: (busy: boolean): void => {
    },
    getSyncBusy: (): boolean => false,
    setSyncBusy: (busy: boolean): void => {
    },
    isCloudSyncActive: (): boolean => false,
    getCloudSyncEnabled: (): boolean => false,
    isForceUploadArmed: (): boolean => false,
    setForceUploadArmed: (armed: boolean): void => {
    },
    isSyncFailed: (): boolean => false,
    setSyncFailed: (failed: boolean): void => {
    },
    getSyncFailedAt: (): number => 0,
    setSyncFailedAt: (at: number): void => {
    },
    getLastSyncAt: (): number => 0,
    isSyncToggleBusy: (): boolean => false,
    setSyncToggleBusy: (busy: boolean): void => {
    },
    showToast: (message: string, duration: number): void => {
    },
    requestForceUploadConfirm: (): void => {
    }
  };
  private forceUploadTimer: number = -1;
  private disposed: boolean = false;

  bind(vm: PlayerViewModel, host: SettingsCloudHost): void {
    this.disposed = false;
    this.vm = vm;
    this.host = host;
  }

  private showToastIfActive(message: string, duration: number): void {
    if (!this.disposed) {
      this.host.showToast(message, duration);
    }
  }

  initialize(): void {
    if (this.vm === undefined) {
      return;
    }
    AccountService.init(this.host.getContext());
    this.host.setAccount(AccountService.load());
    if (!cloudSyncService.isStateLoaded()) {
      cloudSyncService.ensureCachedStateLoaded(this.host.getContext());
    }
    this.vm.cloudLibrary.refreshCloudAudioUsage().catch((err: BusinessError) => {
      noteFailure('SettingsCloud', 'refreshCloudAudioUsage', err);
    });
    if (this.host.getCloudSyncEnabled() && canOfferForceSync(cloudSyncService.getSnapshot())) {
      this.armSyncFailure();
    }
  }

  onLastSyncAtChanged(): void {
    if (this.host.isSyncFailed() && this.host.getLastSyncAt() > this.host.getSyncFailedAt()) {
      this.clearSyncFailure();
    }
  }

  async login(): Promise<void> {
    if (this.vm === undefined || this.host.isAccountBusy()) {
      return;
    }
    this.host.setAccountBusy(true);
    try {
      const result: AccountLoginResult = await AccountService.login(this.host.getContext());
      if (result.ok) {
        if (!this.disposed) {
          this.host.setAccount(result.profile);
        }
        await this.vm.cloudLibrary.onAccountLoggedIn();
        this.showToastIfActive(I18n.t('account_login_success'), TOAST_DEFAULT_MS);
        return;
      }
      if (result.canceled) {
        return;
      }
      const message: string = result.errorCode > 0
        ? I18n.t('account_login_failed_code', result.errorCode)
        : I18n.t('account_login_failed');
      this.showToastIfActive(message, TOAST_ERROR_MS);
    } finally {
      if (!this.disposed) {
        this.host.setAccountBusy(false);
      }
    }
  }

  async logout(): Promise<void> {
    if (this.vm === undefined || this.host.isAccountBusy()) {
      return;
    }
    this.host.setAccountBusy(true);
    const context: common.UIAbilityContext = this.host.getContext();
    try {
      await cloudSyncService.pauseForLogout(context);
      await AccountService.logout(context);
      if (!this.disposed) {
        this.host.setAccount(new AccountProfile());
      }
      this.vm.cloudLibrary.onAccountLoggedOut();
      await this.vm.cloudLibrary.purgeCloudOnlySongsForLogout();
      this.showToastIfActive(I18n.t('account_logged_out'), TOAST_DEFAULT_MS);
    } finally {
      if (!this.disposed) {
        this.host.setAccountBusy(false);
      }
    }
  }

  private async disableAfterCloudRejected(context: common.UIAbilityContext): Promise<void> {
    if (!this.disposed) {
      this.clearSyncFailure();
    }
    cloudSyncService.markCloudSyncEnabled(context, false, 'cloud-disabled');
    await cloudSyncService.applyCloudSyncEnabled(context, false);
    const vm: PlayerViewModel | undefined = this.vm;
    if (vm !== undefined) {
      vm.cloudLibrary.onCloudSyncDisabled();
      vm.handleCloudSyncDisabled();
      vm.cloudLibrary.refreshSourceFilterAvailable();
    }
    this.showToastIfActive(I18n.t('cloud_sync_disabled'), TOAST_LONG_MS);
  }

  async toggle(enabled: boolean): Promise<void> {
    if (this.vm === undefined || this.host.isSyncToggleBusy()) {
      return;
    }
    const context: common.UIAbilityContext = this.host.getContext();
    if (!cloudSyncService.isStateLoaded()) {
      cloudSyncService.ensureCachedStateLoaded(context);
      if (!cloudSyncService.isStateLoaded()) {
        Logger.warn('CloudSync', 'toggle ignored: cached state not loaded');
        return;
      }
    }
    // 程序化/重复回调：与当前真实状态一致时直接忽略，避免重复写盘。
    if (enabled === cloudSyncService.isEnabled()) {
      return;
    }
    if (this.disposed) {
      return;
    }
    this.host.setSyncToggleBusy(true);
    // 先同步记录用户意图并更新 UI，再准备数据；实际启停由 applyCloudSyncEnabled 完成，避免重复写审计。
    cloudSyncService.markCloudSyncEnabled(context, enabled, 'settings');
    try {
      if (!enabled) {
        if (!this.disposed) {
          this.clearSyncFailure();
        }
        this.showToastIfActive(I18n.t('cloud_sync_turned_off'), TOAST_DEFAULT_MS);
      } else {
        try {
          await this.vm.cloudLibrary.prepareLocalPlaylistsForSync();
        } catch (err) {
          const error: BusinessError = err as BusinessError;
          noteFailure('SettingsCloud', 'prepareLocalPlaylistsForSync', error);
        }
      }
      const applied: boolean =
        await cloudSyncService.applyCloudSyncEnabled(context, enabled);
      if (enabled && !applied) {
        // 启动准备失败（init/建表/注册）时回退开关，避免显示开启但实际没有云表。
        cloudSyncService.markCloudSyncEnabled(context, false, 'enable-failed');
        if (!this.disposed) {
          this.clearSyncFailure();
        }
        this.vm.cloudLibrary.onCloudSyncDisabled();
        this.vm.handleCloudSyncDisabled();
        this.vm.cloudLibrary.refreshSourceFilterAvailable();
        this.showToastIfActive(I18n.t('cloud_sync_incomplete'), TOAST_LONG_MS);
        return;
      }
      if (enabled && cloudSyncService.getSnapshot().code === CLOUD_SYNC_CODE_DISABLED) {
        await this.disableAfterCloudRejected(context);
        return;
      }
      if (!enabled) {
        this.vm.cloudLibrary.onCloudSyncDisabled();
        this.vm.handleCloudSyncDisabled();
      }
      this.vm.cloudLibrary.refreshSourceFilterAvailable();
    } finally {
      if (!this.disposed) {
        this.host.setSyncToggleBusy(false);
      }
    }
  }

  isSyncRunning(): boolean {
    return this.host.getSyncBusy() || this.host.isCloudSyncActive();
  }

  isForceMode(): boolean {
    return this.host.isSyncFailed() || this.host.isForceUploadArmed();
  }

  syncRowTitle(): string {
    return this.host.isSyncFailed() ? I18n.t('cloud_sync_force_a11y') : I18n.t('cloud_sync_manual');
  }

  syncRowSubtitle(progressTable: string = '', progressDone: number = 0,
    progressTotal: number = 0): string {
    if (this.isSyncRunning()) {
      if (progressTable.length > 0) {
        if (progressTotal > 0) {
          const progress: string = `${Math.min(progressDone, progressTotal)}/${progressTotal}`;
          return I18n.t('cloud_sync_progress', this.syncTableName(progressTable), progress);
        }
        return I18n.t('cloud_sync_progress_table', this.syncTableName(progressTable));
      }
      return I18n.t('syncing');
    }
    if (this.host.isSyncFailed()) {
      return I18n.t('cloud_sync_failed_force_hint');
    }
    return I18n.t('cloud_sync_last_time', this.formatSyncTime(this.host.getLastSyncAt()));
  }

  private syncTableName(table: string): string {
    if (table === 'playlists') {
      return I18n.t('cloud_sync_table_playlists');
    }
    if (table === 'songmeta') {
      return I18n.t('cloud_sync_table_songmeta');
    }
    if (table === 'songfiles') {
      return I18n.t('cloud_sync_table_songfiles');
    }
    if (table === 'songcovers') {
      return I18n.t('cloud_sync_table_songcovers');
    }
    if (table === 'songlyrics') {
      return I18n.t('cloud_sync_table_songlyrics');
    }
    if (table === 'blockedstates') {
      return I18n.t('cloud_sync_table_blockedstates');
    }
    if (table === 'playlists_migrate') {
      return I18n.t('cloud_sync_table_playlists_migrate');
    }
    if (table === 'playlistmembers') {
      return I18n.t('cloud_sync_table_playlistmembers');
    }
    if (table === 'nasconnections') {
      return I18n.t('cloud_sync_table_nasconnections');
    }
    return table;
  }

  async syncManually(): Promise<void> {
    const vm = this.vm;
    if (vm === undefined || this.host.getSyncBusy() || !this.host.getAccount().isLoggedIn()) {
      return;
    }
    if (!this.host.getCloudSyncEnabled()) {
      this.showToastIfActive(I18n.t('cloud_sync_turned_off'), TOAST_DEFAULT_MS);
      return;
    }
    if (this.isForceMode()) {
      this.host.requestForceUploadConfirm();
      return;
    }
    const context: common.UIAbilityContext = this.host.getContext();
    this.host.setSyncBusy(true);
    try {
      const ready: boolean = await cloudSyncService.init(context);
      if (!ready || !cloudSyncService.hasTables()) {
        this.showToastIfActive(I18n.t('cloud_sync_no_data'), TOAST_DEFAULT_MS);
        return;
      }
      const startedAt: number = Date.now();
      const idle: boolean = await cloudSyncService.syncNowAndWait(context);
      const snapshot: CloudSyncSnapshot = cloudSyncService.getSnapshot();
      Logger.warn('CloudSync',
        `manual sync result idle=${idle} phase=${snapshot.phase} code=${snapshot.code} ` +
          `message=${snapshot.message} failedTables=${failedSyncTables(snapshot)}`);
      if (snapshot.phase === CloudSyncPhase.SUCCESS && snapshot.lastSyncAt >= startedAt) {
        this.clearSyncFailure();
        await vm.cloudLibrary.reloadPlaylistsFromCloud();
        await vm.cloudLibrary.refreshCloudAudioUsage();
        this.armForceUpload();
        this.showToastIfActive(this.buildSyncSuccessMessage(snapshot), TOAST_LONG_MS);
      } else if (!idle) {
        this.showToastIfActive(I18n.t('cloud_sync_still_running'), TOAST_ERROR_MS);
      } else if (snapshot.phase === CloudSyncPhase.SUCCESS) {
        this.clearSyncFailure();
        this.showToastIfActive(I18n.t('cloud_sync_up_to_date'), TOAST_DEFAULT_MS);
      } else if (snapshot.phase === CloudSyncPhase.NO_TABLES) {
        this.clearSyncFailure();
        this.showToastIfActive(I18n.t('cloud_sync_no_data'), TOAST_DEFAULT_MS);
      } else if (snapshot.phase === CloudSyncPhase.SYNCING) {
        this.showToastIfActive(I18n.t('cloud_sync_syncing'), TOAST_DEFAULT_MS);
      } else if (snapshot.code === 3) {
        this.clearSyncFailure();
        this.showToastIfActive(I18n.t('cloud_sync_disabled'), TOAST_LONG_MS);
      } else {
        if (canOfferForceSync(snapshot)) {
          this.armSyncFailure();
        } else {
          this.clearSyncFailure();
        }
        this.showToastIfActive(this.syncFailureMessage(snapshot), TOAST_LONG_MS);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `manual sync failed: code=${err.code} message=${err.message}`);
      this.showToastIfActive(I18n.t('cloud_sync_failed_reason', err.message), TOAST_ERROR_MS);
    } finally {
      if (!this.disposed) {
        this.host.setSyncBusy(false);
      }
    }
  }

  async forceUpload(): Promise<void> {
    const vm = this.vm;
    if (vm === undefined || this.host.getSyncBusy() || !this.host.getAccount().isLoggedIn()) {
      return;
    }
    if (!this.host.getCloudSyncEnabled()) {
      this.showToastIfActive(I18n.t('cloud_sync_turned_off'), TOAST_DEFAULT_MS);
      return;
    }
    this.host.setSyncBusy(true);
    try {
      const count: number = await vm.playlistManager.forceUploadLocalData();
      Logger.info('CloudSync', `force upload result count=${count}`);
      if (count > 0) {
        this.clearSyncFailure();
        await vm.cloudLibrary.refreshCloudAudioUsage();
        this.showToastIfActive(I18n.t('cloud_sync_force_done'), TOAST_LONG_MS);
      } else if (count === 0) {
        this.clearSyncFailure();
        this.showToastIfActive(I18n.t('cloud_sync_force_empty'), TOAST_DEFAULT_MS);
      } else {
        this.armSyncFailure();
        this.showToastIfActive(I18n.t('cloud_sync_force_failed'), TOAST_ERROR_MS);
      }
    } finally {
      if (!this.disposed) {
        this.host.setSyncBusy(false);
      }
    }
  }

  dispose(): void {
    this.disposed = true;
    this.disarmForceUpload();
  }

  private formatSyncTime(timestamp: number): string {
    if (timestamp <= 0) {
      return I18n.t('cloud_sync_never');
    }
    const now: Date = new Date();
    const diffMs: number = now.getTime() - timestamp;
    if (diffMs < 60000) {
      return I18n.t('cloud_sync_time_just_now');
    }
    if (diffMs < 3600000) {
      return I18n.t('cloud_sync_time_minutes_ago', Math.floor(diffMs / 60000));
    }
    const date: Date = new Date(timestamp);
    const pad = (value: number): string => value < 10 ? `0${value}` : `${value}`;
    const clock: string = `${pad(date.getHours())}:${pad(date.getMinutes())}`;
    const todayStart: number = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    const dateStart: number = new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
    if (dateStart === todayStart) {
      return I18n.t('cloud_sync_time_today', clock);
    }
    const yesterdayStart: number =
      new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1).getTime();
    if (dateStart === yesterdayStart) {
      return I18n.t('cloud_sync_time_yesterday', clock);
    }
    return `${pad(date.getMonth() + 1)}-${pad(date.getDate())} ${clock}`;
  }

  private buildSyncSuccessMessage(snapshot: CloudSyncSnapshot): string {
    if (snapshot.failed > 0 || snapshot.remained > 0) {
      return I18n.t('cloud_sync_partial');
    }
    if (snapshot.total <= 0) {
      return I18n.t('cloud_sync_up_to_date');
    }
    return I18n.t('cloud_sync_complete');
  }

  private syncFailureMessage(snapshot: CloudSyncSnapshot): string {
    const key: string = syncFailureMessageKey(snapshot.code, failedSyncTables(snapshot));
    if (key.length > 0) {
      return I18n.t(key);
    }
    if (snapshot.message.length > 0 && !isSyntheticSyncMessage(snapshot.message)) {
      return I18n.t('cloud_sync_failed_reason', snapshot.message);
    }
    if (snapshot.code !== CLOUD_SYNC_CODE_SUCCESS) {
      return I18n.t('cloud_sync_failed_code', snapshot.code);
    }
    return I18n.t('cloud_sync_incomplete');
  }

  private cancelForceUploadTimer(): void {
    if (this.forceUploadTimer >= 0) {
      clearTimeout(this.forceUploadTimer);
      this.forceUploadTimer = -1;
    }
  }

  private armForceUpload(): void {
    if (this.disposed) {
      return;
    }
    this.host.setForceUploadArmed(true);
    this.cancelForceUploadTimer();
    this.forceUploadTimer = setTimeout(() => {
      this.forceUploadTimer = -1;
      this.host.setForceUploadArmed(false);
    }, FORCE_SYNC_ARM_MS);
  }

  private armSyncFailure(): void {
    if (this.disposed) {
      return;
    }
    this.host.setSyncFailed(true);
    this.host.setSyncFailedAt(Date.now());
    this.host.setForceUploadArmed(true);
    this.cancelForceUploadTimer();
    this.forceUploadTimer = setTimeout(() => {
      this.forceUploadTimer = -1;
      this.clearSyncFailure();
    }, FORCE_SYNC_ARM_MS);
    Logger.info('CloudSync', 'force sync armed after failure');
  }

  private clearSyncFailure(): void {
    if (this.disposed) {
      return;
    }
    const wasFailed: boolean = this.host.isSyncFailed();
    this.host.setSyncFailed(false);
    this.host.setSyncFailedAt(0);
    this.host.setForceUploadArmed(false);
    this.cancelForceUploadTimer();
    if (wasFailed) {
      Logger.info('CloudSync', 'force sync state cleared');
    }
  }

  private disarmForceUpload(): void {
    this.host.setForceUploadArmed(false);
    this.cancelForceUploadTimer();
  }
}
