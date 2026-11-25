import { common } from '@kit.AbilityKit';
import { avSession } from '@kit.AVSessionKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { PlayModeType } from '../../model/PlayMode';
import { toPlayMode } from './AudioMappings';

const LOOP_COMMAND_DEBOUNCE_MS: number = 300;

/** 投播能力、输出设备监听与播控中心循环模式命令。 */
export class AudioCastController {
  private getContext: () => common.UIAbilityContext | undefined;
  private getSession: () => avSession.AVSession | undefined;
  private onOutputDeviceChanged: (name: string, remote: boolean) => void;
  private onLoopCommand: (mode: PlayModeType, isTarget: boolean) => void;
  private beforePicker: () => void;

  private castPicker: avSession.AVCastPickerHelper | undefined = undefined;
  private lastLoopCommandAt: number = 0;

  constructor(getContext: () => common.UIAbilityContext | undefined,
    getSession: () => avSession.AVSession | undefined,
    onOutputDeviceChanged: (name: string, remote: boolean) => void,
    onLoopCommand: (mode: PlayModeType, isTarget: boolean) => void,
    beforePicker: () => void) {
    this.getContext = getContext;
    this.getSession = getSession;
    this.onOutputDeviceChanged = onOutputDeviceChanged;
    this.onLoopCommand = onLoopCommand;
    this.beforePicker = beforePicker;
  }

  isCastSupported(): boolean {
    try {
      return canIUse('SystemCapability.Multimedia.AVSession.AVCast');
    } catch (err) {
      return false;
    }
  }

  async openCastPicker(): Promise<void> {
    if (this.getSession() === undefined) {
      throw new Error('audio session not ready');
    }
    if (!this.isCastSupported()) {
      throw new Error('cast unsupported');
    }
    const context: common.UIAbilityContext | undefined = this.getContext();
    if (context === undefined) {
      throw new Error('context unavailable');
    }
    if (this.castPicker === undefined) {
      this.castPicker = new avSession.AVCastPickerHelper(context);
    }
    this.beforePicker();
    await this.castPicker.select({ sessionType: 'audio' });
  }

  installOutputDeviceWatcher(session: avSession.AVSession): void {
    try {
      session.on('outputDeviceChange', (state: avSession.ConnectionState,
        device: avSession.OutputDeviceInfo) => {
        this.notifyOutputDevice(device);
      });
    } catch (err) {
      Logger.warn('Audio', `watch output device failed: ${(err as BusinessError).message}`);
    }
    try {
      session.getOutputDevice().then((device: avSession.OutputDeviceInfo) => {
        this.notifyOutputDevice(device);
      }).catch((err: BusinessError) => {
        Logger.warn('Audio', `get output device failed: ${err.message}`);
      });
    } catch (err) {
      Logger.warn('Audio', `get output device failed: ${(err as BusinessError).message}`);
    }
  }

  handleLoopCommand(mode: avSession.LoopMode, isTarget: boolean): void {
    const now: number = Date.now();
    if (now - this.lastLoopCommandAt < LOOP_COMMAND_DEBOUNCE_MS) {
      return;
    }
    this.lastLoopCommandAt = now;
    this.onLoopCommand(toPlayMode(mode), isTarget);
  }

  private notifyOutputDevice(info: avSession.OutputDeviceInfo): void {
    if (info.devices.length === 0) {
      return;
    }
    const device: avSession.DeviceInfo = info.devices[0];
    this.onOutputDeviceChanged(device.deviceName ?? '', this.isRemoteAudioDevice(device));
  }

  private isRemoteAudioDevice(device: avSession.DeviceInfo): boolean {
    const protocols: number = device.supportedProtocols ?? 0;
    return protocols !== 0;
  }
}
