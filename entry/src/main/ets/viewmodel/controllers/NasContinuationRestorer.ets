import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../../common/I18n';
import { Logger } from '../../common/Logger';
import { ContinuationSnapshot, normalizeContinuationPlaybackSpeed } from '../../model/ContinuationSnapshot';
import { Song } from '../../model/Song';
import { isSelfSignedTlsConnection, NasConnection } from '../../model/NasConnection';
import { NasProbeOutcome } from '../../service/nas/NasConnectionProbe';
import { ContinuationAuthPromptState } from '../ContinuationAuthPromptState';
import {
  buildNasContinuationSong, clampContinuationPosition, findNasConnectionForContinuation
} from './ContinuationNasRules';

/** NAS 接续目标端恢复所需的最小宿主接口。 */
export interface NasContinuationHost {
  isInitialized: () => boolean;
  nasConnections: () => NasConnection[];
  refreshNasBrowseConnections: () => NasConnection[];
  probeNasConnection: (connectionId: string) => Promise<NasProbeOutcome>;
  saveNasCredential: (connection: NasConnection, username: string,
    password: string) => Promise<NasConnection | undefined>;
  restoreNasPlayback: (song: Song, positionMs: number, playing: boolean, speed: number) => void;
  notify: (message: string) => void;
}

/** 应用接续目标端 NAS 在线恢复：连接匹配、连接预检、认证失败引导补密码与失败提示。 */
export class NasContinuationRestorer {
  private host: NasContinuationHost;
  private authPrompt: ContinuationAuthPromptState;
  private token: number = 0;
  private pendingSnapshot: ContinuationSnapshot | undefined = undefined;
  private pendingConnection: NasConnection | undefined = undefined;

  constructor(host: NasContinuationHost, authPrompt: ContinuationAuthPromptState) {
    this.host = host;
    this.authPrompt = authPrompt;
    this.authPrompt.setHandlers(
      (username: string, password: string): Promise<boolean> => this.submitAuthPrompt(username, password),
      (): void => this.cancelAuthPrompt());
  }

  /** 新接续到达：作废旧任务并关闭旧登录框，重新开始 NAS 恢复。 */
  apply(snapshot: ContinuationSnapshot): void {
    const token: number = ++this.token;
    this.clearPendingAuth();
    this.startRestore(snapshot, token).catch((err: BusinessError) => {
      Logger.warn('Continue', `nas restore failed: ${err.message}`);
    });
  }

  /** 取消/被本地接续取代：作废在途任务与登录框。 */
  cancel(): void {
    this.token++;
    this.clearPendingAuth();
  }

  private clearPendingAuth(): void {
    this.pendingSnapshot = undefined;
    this.pendingConnection = undefined;
    this.authPrompt.hide();
  }

  private notifyKey(key: string): void {
    this.host.notify(I18n.t(key));
  }

  private async startRestore(snapshot: ContinuationSnapshot, token: number): Promise<void> {
    if (!this.host.isInitialized()) {
      return;
    }
    if (snapshot.sourcePath.trim().length === 0) {
      this.notifyKey('continue_nas_unavailable');
      return;
    }
    let connection: NasConnection | undefined =
      findNasConnectionForContinuation(this.host.nasConnections(), snapshot);
    if (connection === undefined) {
      connection = findNasConnectionForContinuation(this.host.refreshNasBrowseConnections(), snapshot);
    }
    if (token !== this.token || !this.host.isInitialized()) {
      return;
    }
    if (connection === undefined) {
      this.notifyKey('continue_nas_connection_missing');
      return;
    }
    if (isSelfSignedTlsConnection(connection)) {
      this.notifyKey('webdav_stream_self_signed_unsupported');
      return;
    }
    const outcome: NasProbeOutcome = await this.probeConnection(connection.id);
    if (token !== this.token || !this.host.isInitialized()) {
      return;
    }
    if (outcome === NasProbeOutcome.OK) {
      this.finishRestore(snapshot, connection);
      return;
    }
    if (outcome === NasProbeOutcome.AUTH) {
      this.pendingSnapshot = snapshot;
      this.pendingConnection = connection;
      this.authPrompt.show(connection);
      return;
    }
    this.notifyKey('continue_nas_unavailable');
  }

  private async probeConnection(connectionId: string): Promise<NasProbeOutcome> {
    try {
      return await this.host.probeNasConnection(connectionId);
    } catch (error) {
      Logger.warn('Continue', `probe nas connection failed: ${(error as BusinessError).message}`);
      return NasProbeOutcome.UNAVAILABLE;
    }
  }

  private finishRestore(snapshot: ContinuationSnapshot, connection: NasConnection): void {
    const song: Song = buildNasContinuationSong(snapshot, connection);
    const position: number = clampContinuationPosition(snapshot.positionMs, snapshot.durationMs);
    const speed: number = normalizeContinuationPlaybackSpeed(snapshot.playbackSpeed);
    this.host.restoreNasPlayback(song, position, snapshot.playing, speed);
    Logger.info('Continue',
      `restored nas ${song.id} at ${position}ms playing=${snapshot.playing} speed=${speed}`);
  }

  private async submitAuthPrompt(username: string, password: string): Promise<boolean> {
    const snapshot: ContinuationSnapshot | undefined = this.pendingSnapshot;
    const connection: NasConnection | undefined = this.pendingConnection;
    if (snapshot === undefined || connection === undefined) {
      return false;
    }
    const trimmedUsername: string = username.trim();
    if (trimmedUsername.length === 0 || password.length === 0) {
      this.authPrompt.authPromptError = I18n.t('webdav_login_required');
      return false;
    }
    if (this.authPrompt.authPromptBusy) {
      return false;
    }
    const token: number = this.token;
    this.authPrompt.authPromptBusy = true;
    this.authPrompt.authPromptError = '';
    try {
      let updated: NasConnection | undefined = undefined;
      try {
        updated = await this.host.saveNasCredential(connection, trimmedUsername, password);
      } catch (error) {
        Logger.warn('Continue', `save nas credential failed: ${(error as BusinessError).message}`);
        updated = undefined;
      }
      if (token !== this.token || this.pendingSnapshot !== snapshot) {
        return false;
      }
      if (updated === undefined) {
        this.authPrompt.authPromptError = I18n.t('webdav_io_failed');
        return false;
      }
      const outcome: NasProbeOutcome = await this.probeConnection(updated.id);
      if (token !== this.token || this.pendingSnapshot !== snapshot) {
        return false;
      }
      if (outcome === NasProbeOutcome.AUTH) {
        this.authPrompt.authPromptError = I18n.t('webdav_auth_failed');
        return false;
      }
      if (outcome !== NasProbeOutcome.OK) {
        this.authPrompt.authPromptError = I18n.t('webdav_connect_failed');
        return false;
      }
      this.clearPendingAuth();
      if (this.host.isInitialized()) {
        this.finishRestore(snapshot, updated);
      }
      return true;
    } finally {
      if (token === this.token) {
        this.authPrompt.authPromptBusy = false;
      }
    }
  }

  private cancelAuthPrompt(): void {
    this.token++;
    this.clearPendingAuth();
  }
}
