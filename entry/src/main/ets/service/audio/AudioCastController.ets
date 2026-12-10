import { common } from '@kit.AbilityKit';
import { avSession } from '@kit.AVSessionKit';
import { image } from '@kit.ImageKit';
import { media } from '@kit.MediaKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { Song } from '../../model/Song';
import { PlayModeType } from '../../model/PlayMode';
import { clampCastStartPosition, isRemoteCastCategory } from '../../model/CastMath';
import { SongSourceService } from '../SongSourceService';
import { toPlayMode } from './AudioMappings';

const LOOP_COMMAND_DEBOUNCE_MS: number = 300;
/** 线上出现投播兼容问题时置 false，可让投播入口整体隐藏。 */
const CAST_FEATURE_ENABLED: boolean = true;

/** 投播控制器对 AudioService 的最小依赖。 */
export interface AudioCastHost {
  getSession: () => avSession.AVSession | undefined;
  getContext: () => common.UIAbilityContext | undefined;
  getPlaybackDuration: () => number;
  getLyric: () => string;
  getArtwork: (song: Song) => Promise<image.PixelMap | undefined>;
  getAlbumCoverUri: (song: Song) => string;
  beforePicker: () => void;
  onOutputDeviceChanged: (deviceId: string, deviceName: string, isRemoteCast: boolean) => void;
  onCastPlaybackState: (state: avSession.AVPlaybackState) => void;
  onCastSeekDone: (positionMs: number) => void;
  onCastCompleted: () => void;
  onCastPlayNext: () => void;
  onCastPlayPrevious: () => void;
  onLoopCommand: (mode: PlayModeType, isTarget: boolean) => void;
}

interface CastSource {
  fd: number;
  size: number;
}

/**
 * 音频投播：系统选择器、AVCastController、AVQueueItem、远端事件与指令。
 * 蓝牙 A2DP 属于本机音频路由（castCategory = CATEGORY_LOCAL），不会进入控制器。
 */
export class AudioCastController {
  private host: AudioCastHost;
  private castPicker: avSession.AVCastPickerHelper | undefined = undefined;
  private lastLoopCommandAt: number = 0;

  private controller: avSession.AVCastController | undefined = undefined;
  private preparedItem: avSession.AVQueueItem | undefined = undefined;
  private itemStarted: boolean = false;
  private activeFd: number = -1;
  private nextFd: number = -1;
  private castItemSeq: number = 0;
  private itemToken: number = 0;
  private commandQueue: Promise<void> = Promise.resolve();
  private deviceWatcher:
    ((state: avSession.ConnectionState, info: avSession.OutputDeviceInfo) => void) | undefined = undefined;
  private lastDeviceKey: string = '';

  constructor(host: AudioCastHost) {
    this.host = host;
  }

  isCastSupported(): boolean {
    if (!CAST_FEATURE_ENABLED) {
      return false;
    }
    try {
      return canIUse('SystemCapability.Multimedia.AVSession.AVCast');
    } catch (err) {
      return false;
    }
  }

  async openCastPicker(): Promise<void> {
    if (this.host.getSession() === undefined) {
      throw new Error('audio session not ready');
    }
    if (!this.isCastSupported()) {
      throw new Error('cast unsupported');
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      throw new Error('context unavailable');
    }
    if (this.castPicker === undefined) {
      this.castPicker = new avSession.AVCastPickerHelper(context);
    }
    this.host.beforePicker();
    await this.castPicker.select({ sessionType: 'audio' });
  }

  installOutputDeviceWatcher(session: avSession.AVSession): void {
    this.uninstallOutputDeviceWatcher(session);
    this.deviceWatcher = (state: avSession.ConnectionState,
      info: avSession.OutputDeviceInfo): void => {
      this.handleOutputDeviceChange(state, info);
    };
    try {
      session.on('outputDeviceChange', this.deviceWatcher);
    } catch (err) {
      Logger.warn('Cast', `watch output device failed: ${(err as BusinessError).message}`);
    }
    session.getOutputDevice().then((info: avSession.OutputDeviceInfo): void => {
      this.handleOutputDeviceInfo(info);
    }).catch((err: BusinessError) => {
      Logger.warn('Cast', `get output device failed: ${err.message}`);
    });
  }

  uninstallOutputDeviceWatcher(session: avSession.AVSession): void {
    const watcher = this.deviceWatcher;
    this.deviceWatcher = undefined;
    if (watcher === undefined) {
      return;
    }
    try {
      session.off('outputDeviceChange', watcher);
    } catch (err) {
      Logger.warn('Cast', `unwatch output device failed: ${(err as BusinessError).message}`);
    }
  }

  isItemStarted(): boolean {
    return this.itemStarted;
  }

  startItem(song: Song, startPosition: number, autoPlay: boolean): Promise<void> {
    const token: number = ++this.itemToken;
    const task: Promise<void> = this.commandQueue.then((): Promise<void> => {
      return this.runStartItem(token, song, startPosition, autoPlay);
    });
    this.commandQueue = task.catch((err: BusinessError): void => {
      Logger.warn('Cast', `start item failed: ${err.message}`);
    });
    return task;
  }

  async play(): Promise<void> {
    try {
      const controller: avSession.AVCastController = await this.ensureController();
      const item: avSession.AVQueueItem | undefined = this.preparedItem;
      if (!this.itemStarted && item !== undefined) {
        await controller.start(item);
        this.itemStarted = true;
        return;
      }
      const command: avSession.AVCastControlCommand = { command: 'play' };
      await controller.sendControlCommand(command);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cast', `play failed: ${err.code} ${err.message}`);
    }
  }

  async pause(): Promise<void> {
    if (!this.itemStarted) {
      return;
    }
    try {
      const controller: avSession.AVCastController = await this.ensureController();
      const command: avSession.AVCastControlCommand = { command: 'pause' };
      await controller.sendControlCommand(command);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cast', `pause failed: ${err.code} ${err.message}`);
    }
  }

  async seek(positionMs: number): Promise<void> {
    if (!this.itemStarted) {
      return;
    }
    try {
      const controller: avSession.AVCastController = await this.ensureController();
      const command: avSession.AVCastControlCommand = {
        command: 'seek',
        parameter: positionMs
      };
      await controller.sendControlCommand(command);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cast', `seek failed: ${err.code} ${err.message}`);
    }
  }

  async setLoopMode(mode: avSession.LoopMode): Promise<void> {
    try {
      const controller: avSession.AVCastController = await this.ensureController();
      const command: avSession.AVCastControlCommand = {
        command: 'setLoopMode',
        parameter: mode
      };
      await controller.sendControlCommand(command);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cast', `set loop mode failed: ${err.code} ${err.message}`);
    }
  }

  async setSpeed(speed: media.PlaybackSpeed): Promise<void> {
    try {
      const controller: avSession.AVCastController = await this.ensureController();
      const command: avSession.AVCastControlCommand = {
        command: 'setSpeed',
        parameter: speed
      };
      await controller.sendControlCommand(command);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cast', `set speed failed: ${err.code} ${err.message}`);
    }
  }

  async getPlaybackState(): Promise<avSession.AVPlaybackState | undefined> {
    const controller: avSession.AVCastController | undefined = this.controller;
    if (controller === undefined) {
      return undefined;
    }
    try {
      return await controller.getAVPlaybackState();
    } catch (err) {
      Logger.warn('Cast', `get playback state failed: ${(err as BusinessError).message}`);
      return undefined;
    }
  }

  stop(): Promise<void> {
    this.itemToken++;
    const task: Promise<void> = this.commandQueue.then((): Promise<void> => {
      return this.runStop();
    });
    this.commandQueue = task.catch((err: BusinessError): void => {
      Logger.warn('Cast', `stop casting failed: ${err.message}`);
    });
    return task;
  }

  reset(): void {
    this.itemToken++;
    this.closeFd(this.activeFd);
    this.closeFd(this.nextFd);
    this.activeFd = -1;
    this.nextFd = -1;
    this.preparedItem = undefined;
    this.itemStarted = false;
    this.lastDeviceKey = '';
    void this.releaseController();
  }

  handleLoopCommand(mode: avSession.LoopMode, isTarget: boolean): void {
    const now: number = Date.now();
    if (now - this.lastLoopCommandAt < LOOP_COMMAND_DEBOUNCE_MS) {
      return;
    }
    this.lastLoopCommandAt = now;
    this.host.onLoopCommand(toPlayMode(mode), isTarget);
  }

  private async runStartItem(token: number, song: Song, startPosition: number,
    autoPlay: boolean): Promise<void> {
    if (token !== this.itemToken) {
      return;
    }
    const controller: avSession.AVCastController = await this.ensureController();
    if (token !== this.itemToken) {
      await this.releaseController();
      return;
    }
    const duration: number = song.durationMs > 0 ? song.durationMs : this.host.getPlaybackDuration();
    const position: number = clampCastStartPosition(startPosition, duration);
    const source: CastSource = await this.openSource(song);
    if (token !== this.itemToken) {
      this.closeFd(source.fd);
      return;
    }
    this.nextFd = source.fd;
    try {
      const artwork: image.PixelMap | undefined = await this.host.getArtwork(song);
      if (token !== this.itemToken) {
        this.closeNextFd();
        return;
      }
      const coverUri: string = this.host.getAlbumCoverUri(song);
      let item: avSession.AVQueueItem =
        this.buildItem(song, source, position, duration, artwork, coverUri, 2);
      try {
        await controller.prepare(item);
      } catch (firstError) {
        if (token !== this.itemToken) {
          this.closeNextFd();
          return;
        }
        Logger.warn('Cast', `prepare with cover uri failed: ${(firstError as BusinessError).message}`);
        item = this.buildItem(song, source, position, duration, artwork, '', 1);
        try {
          await controller.prepare(item);
        } catch (secondError) {
          if (token !== this.itemToken) {
            this.closeNextFd();
            return;
          }
          Logger.warn('Cast', `prepare with artwork failed: ${(secondError as BusinessError).message}`);
          item = this.buildItem(song, source, position, duration, undefined, '', 0);
          await controller.prepare(item);
        }
      }
      if (token !== this.itemToken) {
        this.replaceActiveFd();
        return;
      }
      if (autoPlay) {
        await controller.start(item);
      }
      this.replaceActiveFd();
      if (token !== this.itemToken) {
        return;
      }
      this.preparedItem = item;
      this.itemStarted = autoPlay;
      Logger.info('Cast', `item ready asset=${song.id} autoPlay=${autoPlay} ` +
        `coverUri=${coverUri.length > 0} artwork=${artwork !== undefined}`);
    } catch (error) {
      const err = error as BusinessError;
      this.closeNextFd();
      throw new Error(err.message);
    }
  }

  private async runStop(): Promise<void> {
    const session: avSession.AVSession | undefined = this.host.getSession();
    if (session !== undefined) {
      try {
        await session.stopCasting();
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('Cast', `stopCasting failed: ${err.code} ${err.message}`);
      }
    }
    await this.releaseController();
    this.closeFd(this.activeFd);
    this.closeFd(this.nextFd);
    this.activeFd = -1;
    this.nextFd = -1;
    this.preparedItem = undefined;
    this.itemStarted = false;
    this.lastDeviceKey = '';
  }

  private async ensureController(): Promise<avSession.AVCastController> {
    if (this.controller !== undefined) {
      return this.controller;
    }
    const session: avSession.AVSession | undefined = this.host.getSession();
    if (session === undefined) {
      throw new Error('audio session not ready');
    }
    let controller: avSession.AVCastController;
    try {
      controller = await session.getAVCastController();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cast', `get controller failed: ${err.code} ${err.message}`);
      throw new Error(err.message);
    }
    this.controller = controller;
    this.bindControllerEvents(controller);
    Logger.info('Cast', 'controller ready');
    return controller;
  }

  private bindControllerEvents(controller: avSession.AVCastController): void {
    try {
      controller.off('playbackStateChange');
    } catch (err) {
      Logger.warn('Cast', `off playback state failed: ${(err as BusinessError).message}`);
    }
    try {
      controller.off('seekDone');
    } catch (err) {
      Logger.warn('Cast', `off seek done failed: ${(err as BusinessError).message}`);
    }
    try {
      controller.off('endOfStream');
    } catch (err) {
      Logger.warn('Cast', `off end of stream failed: ${(err as BusinessError).message}`);
    }
    try {
      controller.off('playNext');
    } catch (err) {
      Logger.warn('Cast', `off play next failed: ${(err as BusinessError).message}`);
    }
    try {
      controller.off('playPrevious');
    } catch (err) {
      Logger.warn('Cast', `off play previous failed: ${(err as BusinessError).message}`);
    }
    try {
      controller.on('playbackStateChange', 'all', (state: avSession.AVPlaybackState): void => {
        this.host.onCastPlaybackState(state);
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cast', `on playback state failed: ${err.code} ${err.message}`);
    }
    try {
      controller.on('seekDone', (positionMs: number): void => {
        this.host.onCastSeekDone(positionMs);
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cast', `on seek done failed: ${err.code} ${err.message}`);
    }
    try {
      controller.on('endOfStream', (): void => {
        this.host.onCastCompleted();
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cast', `on end of stream failed: ${err.code} ${err.message}`);
    }
    try {
      controller.on('playNext', (): void => {
        this.host.onCastPlayNext();
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cast', `on play next failed: ${err.code} ${err.message}`);
    }
    try {
      controller.on('playPrevious', (): void => {
        this.host.onCastPlayPrevious();
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cast', `on play previous failed: ${err.code} ${err.message}`);
    }
  }

  private async releaseController(): Promise<void> {
    const controller: avSession.AVCastController | undefined = this.controller;
    this.controller = undefined;
    if (controller === undefined) {
      return;
    }
    try {
      controller.off('playbackStateChange');
      controller.off('seekDone');
      controller.off('endOfStream');
      controller.off('playNext');
      controller.off('playPrevious');
    } catch (err) {
      Logger.warn('Cast', `off controller events failed: ${(err as BusinessError).message}`);
    }
    try {
      await controller.release();
    } catch (err) {
      Logger.warn('Cast', `release controller failed: ${(err as BusinessError).message}`);
    }
  }

  private handleOutputDeviceChange(state: avSession.ConnectionState,
    info: avSession.OutputDeviceInfo): void {
    if (state === avSession.ConnectionState.STATE_DISCONNECTED) {
      this.notifyDevice('', '', false);
      return;
    }
    if (state !== avSession.ConnectionState.STATE_CONNECTED) {
      Logger.info('Cast', `output device event state=${state}`);
      return;
    }
    this.handleOutputDeviceInfo(info);
  }

  private handleOutputDeviceInfo(info: avSession.OutputDeviceInfo): void {
    let remoteDevice: avSession.DeviceInfo | undefined = undefined;
    let localDevice: avSession.DeviceInfo | undefined = undefined;
    for (let i = 0; i < info.devices.length; i++) {
      const device: avSession.DeviceInfo = info.devices[i];
      Logger.info('Cast', `device name=${device.deviceName} type=${device.deviceType} ` +
        `category=${device.castCategory} protocols=${device.supportedProtocols ?? 0}`);
      if (isRemoteCastCategory(device.castCategory)) {
        if (remoteDevice === undefined) {
          remoteDevice = device;
        }
      } else if (localDevice === undefined) {
        localDevice = device;
      }
    }
    const selected: avSession.DeviceInfo | undefined =
      remoteDevice !== undefined ? remoteDevice : localDevice;
    if (selected === undefined) {
      this.notifyDevice('', '', false);
      return;
    }
    this.notifyDevice(selected.deviceId, selected.deviceName, remoteDevice !== undefined);
  }

  private notifyDevice(deviceId: string, deviceName: string, isRemoteCast: boolean): void {
    const key: string = `${deviceId}|${isRemoteCast}`;
    if (key === this.lastDeviceKey) {
      return;
    }
    this.lastDeviceKey = key;
    this.host.onOutputDeviceChanged(deviceId, deviceName, isRemoteCast);
  }

  private async openSource(song: Song): Promise<CastSource> {
    await SongSourceService.ensureAccess(song);
    const file: fileIo.File = SongSourceService.openReadOnly(song);
    try {
      const stat: fileIo.Stat = fileIo.statSync(file.fd);
      const source: CastSource = { fd: file.fd, size: stat.size };
      return source;
    } catch (error) {
      try {
        fileIo.closeSync(file.fd);
      } catch (closeError) {
        Logger.warn('Cast', 'close failed source fd failed');
      }
      const err = error as BusinessError;
      throw new Error(err.message);
    }
  }

  private buildItem(song: Song, source: CastSource, startPosition: number, duration: number,
    artwork: image.PixelMap | undefined, coverUri: string,
    optionalLevel: number): avSession.AVQueueItem {
    const fdSrc: media.AVFileDescriptor = { fd: source.fd, offset: 0, length: source.size };
    const description: avSession.AVMediaDescription = {
      assetId: song.id,
      title: I18n.displaySongTitle(song.title),
      artist: I18n.displayArtist(song.artist),
      subtitle: I18n.displayAlbum(song.album),
      mediaType: 'AUDIO',
      fdSrc: fdSrc,
      startPosition: startPosition
    };
    if (duration > 0) {
      description.duration = duration;
    }
    if (optionalLevel >= 1 && artwork !== undefined) {
      description.mediaImage = artwork;
    }
    if (optionalLevel >= 2) {
      const lyric: string = this.host.getLyric();
      if (lyric.length > 0) {
        description.lyricContent = lyric;
      }
      if (coverUri.length > 0) {
        description.albumCoverUri = coverUri;
      }
    }
    const item: avSession.AVQueueItem = {
      itemId: ++this.castItemSeq,
      description: description
    };
    return item;
  }

  private replaceActiveFd(): void {
    const previous: number = this.activeFd;
    this.activeFd = this.nextFd;
    this.nextFd = -1;
    this.closeFd(previous);
  }

  private closeNextFd(): void {
    this.closeFd(this.nextFd);
    this.nextFd = -1;
  }

  private closeFd(fd: number): void {
    if (fd < 0) {
      return;
    }
    try {
      fileIo.closeSync(fd);
    } catch (err) {
      Logger.warn('Cast', `close fd failed: ${(err as BusinessError).message}`);
    }
  }
}
