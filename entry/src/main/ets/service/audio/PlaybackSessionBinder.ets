import { common, wantAgent } from '@kit.AbilityKit';
import { avSession } from '@kit.AVSessionKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { Song } from '../../model/Song';
import { lyricLineWithAux } from '../../model/Lyrics';
import { FormCardService } from '../FormCardService';
import { AvSessionMetadataWriter } from './AvSessionMetadataWriter';
import { cardLyricDelay, isCardPlaying } from './PlaybackSessionRules';

const STATE_UPDATE_THROTTLE_MS: number = 1000;
const CARD_LYRIC_MIN_INTERVAL_MS: number = 1000;

/** 播控会话绑定器对 AudioService 的最小依赖。 */
export interface PlaybackSessionHost {
  getContext: () => common.UIAbilityContext | undefined;
  getSong: () => Song | undefined;
  getState: () => string;
  isAutoPlay: () => boolean;
  getPosition: () => number;
  getDuration: () => number;
  getSpeed: () => number;
  getLoopMode: () => avSession.LoopMode;
  getPlayMode: () => number;
  isDesktopLyricEnabled: () => boolean;
  syncDesktopLyricVisibility: () => void;
  /** initSession 开始（任何 await 之前）：重置投播与桌面歌词的会话相关状态。 */
  onSessionInitStart: () => void;
  /** 会话激活、首帧元数据与播放状态写入之后。 */
  onSessionReady: (session: avSession.AVSession) => void;
  onPlayCommand: () => void;
  onPauseCommand: () => void;
  onNextCommand: () => void;
  onPreviousCommand: () => void;
  onSeekCommand: (timeMs: number) => void;
  onLoopCommand: (mode: avSession.LoopMode, isTarget: boolean) => void;
  onFavoriteCommand: (assetId: string) => void;
}

/**
 * AVSession 生命周期 + 播控中心播放状态/元数据 + 服务卡片快照与歌词行推送。
 * 播放器状态（state/position/duration/autoPlay）仍由 AudioService 持有，经 host 只读获取。
 */
export class PlaybackSessionBinder {
  private host: PlaybackSessionHost;
  private session: avSession.AVSession | undefined = undefined;
  private sessionReady: boolean = false;
  private sessionInitializing: boolean = false;
  private sessionToken: number = 0;
  private lastStateUpdate: number = 0;
  private lastCardSongId: string = '';
  private lastCardPlaying: boolean = false;
  private lastCardFavorite: boolean = false;
  private lastCardDesktopLyric: boolean = false;
  private lastCardLoopMode: number = 2;
  private lastCardLyric: string = '';
  private lastCardNextLyric: string = '';
  private currentLyricLine: string = '';
  private currentNextLyric: string = '';
  private currentTranslation: string = '';
  private currentRomaji: string = '';
  private currentDesktopLyric: string = '';
  private cardLyricTimer: number = -1;
  private lastCardLyricPushAt: number = 0;
  private currentFavorite: boolean = false;
  readonly avSessionMetadataWriter: AvSessionMetadataWriter;

  constructor(host: PlaybackSessionHost) {
    this.host = host;
    this.avSessionMetadataWriter = new AvSessionMetadataWriter(
      () => this.session,
      () => this.host.getSong(),
      () => this.host.getDuration(),
      (force: boolean) => this.syncFormCard(force));
  }

  getSession(): avSession.AVSession | undefined {
    return this.session;
  }

  isReady(): boolean {
    return this.sessionReady;
  }

  /** 仅记录收藏状态，不推送；由调用方随后统一刷新。 */
  setFavorite(favorite: boolean): void {
    this.currentFavorite = favorite;
  }

  /** 会话未就绪且未在创建时才创建。 */
  ensureSession(): void {
    if (this.sessionReady || this.sessionInitializing) {
      return;
    }
    this.sessionInitializing = true;
    this.initSession();
  }

  /** release 开头：作废在途 initSession。 */
  invalidateSessionToken(): void {
    this.sessionToken++;
  }

  markNotReady(): void {
    this.sessionReady = false;
  }

  /** release 末尾：摘下会话（同步），销毁仅在存在会话时由调用方 await。 */
  takeSession(): avSession.AVSession | undefined {
    const session: avSession.AVSession | undefined = this.session;
    this.session = undefined;
    return session;
  }

  async destroyTakenSession(session: avSession.AVSession): Promise<void> {
    try {
      await session.destroy();
    } catch (err) {
      Logger.warn('Audio', `destroy session failed: ${(err as BusinessError).message}`);
    }
  }

  private async initSession(): Promise<void> {
    this.host.onSessionInitStart();
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      this.sessionInitializing = false;
      return;
    }
    const token: number = ++this.sessionToken;
    let session: avSession.AVSession | undefined = undefined;
    try {
      session = await avSession.createAVSession(context, I18n.t('app_name_short'), 'audio');
      if (token !== this.sessionToken) {
        await session.destroy();
        return;
      }
      this.session = session;
      try {
        await this.bindLaunchAbility(session);
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('Cast', `bind launch ability failed: ${err.code} ${err.message}`);
      }
      session.on('play', () => {
        this.host.onPlayCommand();
      });
      session.on('pause', () => {
        this.host.onPauseCommand();
      });
      session.on('playNext', () => {
        this.host.onNextCommand();
      });
      session.on('playPrevious', () => {
        this.host.onPreviousCommand();
      });
      session.on('seek', (timeMs: number) => {
        this.host.onSeekCommand(timeMs);
      });
      session.on('setLoopMode', (mode: avSession.LoopMode) => {
        this.host.onLoopCommand(mode, false);
      });
      session.on('setTargetLoopMode', (mode: avSession.LoopMode) => {
        this.host.onLoopCommand(mode, true);
      });
      try {
        session.on('toggleFavorite', (assetId: string) => {
          this.host.onFavoriteCommand(assetId);
        });
      } catch (err) {
        Logger.warn('Audio', `favorite command unavailable: ${(err as BusinessError).message}`);
      }
      session.setSupportedLoopModes([
        avSession.LoopMode.LOOP_MODE_SEQUENCE,
        avSession.LoopMode.LOOP_MODE_SINGLE,
        avSession.LoopMode.LOOP_MODE_LIST,
        avSession.LoopMode.LOOP_MODE_SHUFFLE
      ]).catch((err: BusinessError) => {
        Logger.warn('Audio', `supported loop modes failed: ${err.message}`);
      });
      await session.activate();
      if (token !== this.sessionToken) {
        await session.destroy();
        return;
      }
      try {
        await this.declareCastAbility(session);
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('Cast', `declare cast ability failed: ${err.code} ${err.message}`);
      }
      await this.avSessionMetadataWriter.prepareEmptyArtwork();
      if (token !== this.sessionToken) {
        await session.destroy();
        return;
      }
      this.sessionReady = true;
      this.avSessionMetadataWriter.updateMetadata();
      this.updateSessionState();
      this.host.onSessionReady(session);
    } catch (err) {
      this.sessionReady = false;
      if (this.session === session) {
        this.session = undefined;
      }
      if (session !== undefined) {
        try {
          await session.destroy();
        } catch (destroyErr) {
          Logger.warn('Audio', `destroy failed session failed: ${(destroyErr as BusinessError).message}`);
        }
      }
      Logger.error('Audio', `create session failed: ${(err as BusinessError).message}`);
    } finally {
      this.sessionInitializing = false;
    }
  }

  private async bindLaunchAbility(session: avSession.AVSession): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    const info: wantAgent.WantAgentInfo = {
      wants: [{
        bundleName: context.abilityInfo.bundleName,
        abilityName: context.abilityInfo.name
      }],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 1002,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    try {
      const agent = await wantAgent.getWantAgent(info);
      await session.setLaunchAbility(agent);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `bind launch ability failed: ${err.code} ${err.message}`);
    }
  }

  private async declareCastAbility(session: avSession.AVSession): Promise<void> {
    const extras: Record<string, Object> = { 'requireAbilityList': ['url-cast'] };
    try {
      await session.setExtras(extras);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `declare cast ability failed: ${err.code} ${err.message}`);
    }
  }

  /** 同步当前歌曲收藏状态到播控中心，并刷新爱心按钮。 */
  setFavoriteState(favorite: boolean): void {
    this.currentFavorite = favorite;
    this.updateSessionState();
    this.syncFormCard(false);
  }

  /** 封面异步补齐后刷新播控中心/卡片元数据。 */
  refreshMetadata(): void {
    this.avSessionMetadataWriter.updateMetadata();
  }

  private resolveDesktopLyric(desktopText: string, singleLine: string, romaji: string,
    translation: string): string {
    return desktopText.length > 0 ? desktopText : lyricLineWithAux(singleLine, romaji, translation);
  }

  /** 同步完整 LRC 与当前行到播控中心（任务栏下拉菜单）。 */
  setLyrics(lyric: string, singleLine: string, nextLine: string, translation: string,
    romaji: string, desktopText: string): void {
    this.currentLyricLine = singleLine;
    this.currentNextLyric = nextLine;
    this.currentTranslation = translation;
    this.currentRomaji = romaji;
    this.currentDesktopLyric = this.resolveDesktopLyric(desktopText, singleLine, romaji, translation);
    this.avSessionMetadataWriter.setLyrics(lyric, this.currentDesktopLyric);
    this.scheduleCardLyricSync(true);
  }

  /** 歌词行变化时只更新当前行，避免重复加载封面。 */
  updateLyricLine(singleLine: string, nextLine: string, translation: string,
    romaji: string, desktopText: string): void {
    const desktopLyric: string = this.resolveDesktopLyric(desktopText, singleLine, romaji, translation);
    if (singleLine === this.currentLyricLine && nextLine === this.currentNextLyric &&
      translation === this.currentTranslation && romaji === this.currentRomaji &&
      desktopLyric === this.currentDesktopLyric) {
      return;
    }
    this.currentLyricLine = singleLine;
    this.currentNextLyric = nextLine;
    this.currentTranslation = translation;
    this.currentRomaji = romaji;
    this.currentDesktopLyric = desktopLyric;
    this.avSessionMetadataWriter.updateLyricLine(this.currentDesktopLyric);
    this.scheduleCardLyricSync(false);
  }

  /** 卡片歌词最小 1 秒节流；定时器期间的行变化在触发时取最新行。 */
  private scheduleCardLyricSync(immediate: boolean): void {
    if (this.cardLyricTimer >= 0) {
      return;
    }
    const elapsed: number = Date.now() - this.lastCardLyricPushAt;
    const delay: number = cardLyricDelay(immediate, elapsed, CARD_LYRIC_MIN_INTERVAL_MS);
    this.cardLyricTimer = setTimeout(() => {
      this.cardLyricTimer = -1;
      this.lastCardLyricPushAt = Date.now();
      FormCardService.updateLyric(this.host.getContext(), this.currentLyricLine, this.currentNextLyric);
    }, delay);
  }

  /** 新歌/停止时清空卡片歌词，避免上一首残留。 */
  resetCardLyric(): void {
    if (this.cardLyricTimer >= 0) {
      clearTimeout(this.cardLyricTimer);
      this.cardLyricTimer = -1;
    }
    this.currentLyricLine = '';
    this.currentNextLyric = '';
    this.currentTranslation = '';
    this.currentRomaji = '';
    this.currentDesktopLyric = '';
    this.lastCardLyricPushAt = 0;
    FormCardService.updateLyric(this.host.getContext(), '', '');
  }

  /** 切后台再回前台时重新对齐播控中心状态（投播状态由 AudioService 随后补查）。 */
  syncState(): void {
    this.avSessionMetadataWriter.updateMetadata();
    this.updateSessionState();
  }

  updateSessionPosition(): void {
    const now: number = Date.now();
    if (now - this.lastStateUpdate < STATE_UPDATE_THROTTLE_MS) {
      return;
    }
    this.lastStateUpdate = now;
    this.updateSessionState();
  }

  updateSessionState(): void {
    this.syncFormCard(false);
    const session: avSession.AVSession | undefined = this.session;
    if (session === undefined) {
      return;
    }
    const state: string = this.host.getState();
    let stateValue: avSession.PlaybackState = avSession.PlaybackState.PLAYBACK_STATE_INITIAL;
    if (state === 'playing') {
      stateValue = avSession.PlaybackState.PLAYBACK_STATE_PLAY;
    } else if (state === 'paused' || state === 'completed') {
      stateValue = avSession.PlaybackState.PLAYBACK_STATE_PAUSE;
    } else if (state === 'prepared') {
      stateValue = avSession.PlaybackState.PLAYBACK_STATE_PREPARE;
    } else if (state === 'stopped') {
      stateValue = avSession.PlaybackState.PLAYBACK_STATE_STOP;
    }
    const position: avSession.PlaybackPosition = {
      elapsedTime: this.host.getPosition(),
      updateTime: Date.now()
    };
    const playbackState: avSession.AVPlaybackState = {
      state: stateValue,
      position: position,
      speed: this.host.getSpeed(),
      duration: this.host.getDuration(),
      loopMode: this.host.getLoopMode(),
      isFavorite: this.currentFavorite
    };
    session.setAVPlaybackState(playbackState)
      .catch((err: BusinessError) => Logger.warn('Audio', `state failed: ${err.message}`));
    this.host.syncDesktopLyricVisibility();
  }

  syncFormCard(force: boolean): void {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined && this.lastCardSongId.length === 0) {
      // 冷启动尚未播放过任何歌曲：保留上次卡片快照，避免清空
      return;
    }
    const songId: string = song !== undefined ? song.id : '';
    const playing: boolean = isCardPlaying(this.host.getState(), this.host.isAutoPlay());
    const favorite: boolean = this.currentFavorite;
    const desktopLyric: boolean = this.host.isDesktopLyricEnabled();
    const loopMode: number = this.host.getPlayMode();
    const lyric: string = this.currentLyricLine;
    const nextLyric: string = this.currentNextLyric;
    if (!force && songId === this.lastCardSongId && playing === this.lastCardPlaying &&
      favorite === this.lastCardFavorite && desktopLyric === this.lastCardDesktopLyric &&
      loopMode === this.lastCardLoopMode && lyric === this.lastCardLyric &&
      nextLyric === this.lastCardNextLyric) {
      return;
    }
    this.lastCardSongId = songId;
    this.lastCardPlaying = playing;
    this.lastCardFavorite = favorite;
    this.lastCardDesktopLyric = desktopLyric;
    this.lastCardLoopMode = loopMode;
    this.lastCardLyric = lyric;
    this.lastCardNextLyric = nextLyric;
    FormCardService.publishPlaybackStateToWidgets(this.host.getContext(), song, playing, favorite, desktopLyric, loopMode, lyric, nextLyric);
  }

  /** release 时写入暂停态卡片快照（不更新去重缓存，与原实现一致）。 */
  syncReleasedCard(cardSong: Song): void {
    FormCardService.publishPlaybackStateToWidgets(this.host.getContext(), cardSong, false, this.currentFavorite,
      this.host.isDesktopLyricEnabled(), this.host.getPlayMode(), this.currentLyricLine,
      this.currentNextLyric);
  }
}
