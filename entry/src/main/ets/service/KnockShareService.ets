import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { harmonyShare, systemShare } from '@kit.ShareKit';
import { I18n } from '../common/I18n';
import { isKnockShareableSong } from '../common/KnockShareRules';
import { Logger } from '../common/Logger';
import { Song } from '../model/Song';
import { ShareService } from './ShareService';
import { SongSourceService } from './SongSourceService';

export class KnockShareService {
  private session: number = 0;
  private active: boolean = false;
  private registering: boolean = false;
  private registered: boolean = false;
  private sharing: boolean = false;
  private context: common.UIAbilityContext | undefined = undefined;
  private getSong: (() => Song | undefined) | undefined = undefined;
  private registry: harmonyShare.SendCapabilityRegistry | undefined = undefined;
  private callback: ((target: harmonyShare.SharableTarget) => void) | undefined = undefined;

  start(context: common.UIAbilityContext, getSong: () => Song | undefined): void {
    this.context = context;
    this.getSong = getSong;
    if (this.active && (this.registered || this.registering)) {
      return;
    }
    this.active = true;
    const token: number = ++this.session;
    if (!this.isSupported()) {
      return;
    }
    this.registering = true;
    void this.registerWithWindow(context, token);
  }

  stop(): void {
    this.active = false;
    this.session++;
    this.registering = false;
    if (this.registered) {
      this.unregister();
    }
    this.registered = false;
    this.registry = undefined;
    this.callback = undefined;
    this.context = undefined;
    this.getSong = undefined;
  }

  private isSupported(): boolean {
    try {
      return canIUse('SystemCapability.Collaboration.HarmonyShare');
    } catch (err) {
      return false;
    }
  }

  private async registerWithWindow(context: common.UIAbilityContext, token: number): Promise<void> {
    let windowId: number = -1;
    try {
      const win: window.Window = await window.getLastWindow(context);
      const id: number = win.getWindowProperties().id;
      if (id >= 0) {
        windowId = id;
      }
    } catch (err) {
      Logger.warn('Share', `knock window unavailable: ${(err as BusinessError).message}`);
    }
    if (!this.active || token !== this.session) {
      return;
    }
    if (windowId >= 0) {
      const registry: harmonyShare.SendCapabilityRegistry = { windowId: windowId };
      if (this.registerListener(registry)) {
        return;
      }
    }
    this.registerListener(undefined);
  }

  private registerListener(registry: harmonyShare.SendCapabilityRegistry | undefined): boolean {
    const callback = (target: harmonyShare.SharableTarget): void => {
      void this.handleTarget(target);
    };
    try {
      if (registry !== undefined) {
        harmonyShare.on('knockShare', registry, callback);
      } else {
        harmonyShare.on('knockShare', callback);
      }
      this.registry = registry;
      this.callback = callback;
      this.registered = true;
      return true;
    } catch (err) {
      Logger.warn('Share', `knock on failed: ${(err as BusinessError).message}`);
      return false;
    } finally {
      this.registering = false;
    }
  }

  private unregister(): void {
    const callback: ((target: harmonyShare.SharableTarget) => void) | undefined = this.callback;
    if (callback === undefined) {
      return;
    }
    try {
      const registry: harmonyShare.SendCapabilityRegistry | undefined = this.registry;
      if (registry !== undefined) {
        harmonyShare.off('knockShare', registry, callback);
      } else {
        harmonyShare.off('knockShare', callback);
      }
    } catch (err) {
      Logger.warn('Share', `knock off failed: ${(err as BusinessError).message}`);
    }
  }

  private async handleTarget(target: harmonyShare.SharableTarget): Promise<void> {
    if (this.sharing) {
      await this.rejectTarget(target);
      return;
    }
    const context: common.UIAbilityContext | undefined = this.context;
    const song: Song | undefined = this.getSong !== undefined ? this.getSong() : undefined;
    if (context === undefined || song === undefined || !isKnockShareableSong(song)) {
      await this.clarifyUnavailable(target);
      return;
    }
    this.sharing = true;
    try {
      await SongSourceService.ensureAccess(song);
      const data: systemShare.SharedData = await ShareService.buildSharedData(context, song);
      await target.share(data);
      Logger.info('Share', `knock shared: ${song.id}`);
    } catch (err) {
      Logger.warn('Share', `knock share failed: ${(err as BusinessError).message}`);
      await this.rejectTarget(target);
    } finally {
      this.sharing = false;
    }
  }

  private async clarifyUnavailable(target: harmonyShare.SharableTarget): Promise<void> {
    try {
      const info: harmonyShare.SharableErrorInfo = {
        message: I18n.t('knock_share_unavailable')
      };
      await target.clarifyNonShare(info);
    } catch (err) {
      Logger.warn('Share', `knock clarify failed: ${(err as BusinessError).message}`);
    }
  }

  private async rejectTarget(target: harmonyShare.SharableTarget): Promise<void> {
    try {
      await target.reject(harmonyShare.SharableErrorCode.NO_CONTENT_ERROR);
    } catch (err) {
      Logger.warn('Share', `knock reject failed: ${(err as BusinessError).message}`);
    }
  }
}
