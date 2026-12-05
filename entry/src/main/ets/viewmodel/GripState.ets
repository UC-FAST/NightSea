import { motion } from '@kit.MultimodalAwarenessKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { GripSide, gripSideFromStatus } from '../common/GripSide';
import { GripMode } from '../common/GripMode';
import { Logger } from '../common/Logger';
import { getPreferenceAccess, PreferenceAccess } from '../common/PreferenceAccess';

const GRIP_SIDE_KEY: string = 'gripHoldingSide';
const GRIP_MODE_KEY: string = 'gripMode';
const ERR_CAPABILITY_UNSUPPORTED: number = 801;
const ERR_GRIP_SUBSCRIPTION_FAILED: number = 31500002;

/** 应用级握姿状态：只有一份 motion 订阅，UI 读取 mode 与最终索引侧 holdingSide。 */
@ObservedV2
export class GripState {
  private static instance: GripState | undefined = undefined;

  static getInstance(): GripState {
    if (GripState.instance === undefined) {
      GripState.instance = new GripState();
    }
    return GripState.instance;
  }

  @Trace holdingSide: number = GripSide.NONE;
  @Trace mode: GripMode = GripMode.AUTO;
  @Trace supported: boolean = false;
  private started: boolean = false;
  private supportProbed: boolean = false;
  private statusCallback: (status: motion.HoldingHandStatus) => void =
    (status: motion.HoldingHandStatus): void => {
      this.applyStatus(status);
    };

  private static isUnsupportedError(code: number): boolean {
    return code === ERR_CAPABILITY_UNSUPPORTED || code === ERR_GRIP_SUBSCRIPTION_FAILED;
  }

  ensureSupport(): void {
    if (this.started) {
      this.supported = true;
      this.supportProbed = true;
      return;
    }
    if (this.supportProbed) {
      return;
    }
    if (!canIUse('SystemCapability.MultimodalAwareness.Motion')) {
      this.supported = false;
      this.supportProbed = true;
      return;
    }
    const probe: (status: motion.HoldingHandStatus) => void =
      (_status: motion.HoldingHandStatus): void => {
      };
    try {
      motion.on('holdingHandChanged', probe);
    } catch (error) {
      const err = error as BusinessError;
      if (GripState.isUnsupportedError(err.code)) {
        this.supported = false;
        if (this.mode === GripMode.AUTO) {
          this.holdingSide = GripSide.NONE;
        }
      } else {
        this.supported = true;
      }
      Logger.warn('Grip', `holding hand support probe failed: ${err.code} ${err.message}`);
      return;
    }
    try {
      motion.off('holdingHandChanged', probe);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Grip', `holding hand support probe off failed: ${err.code} ${err.message}`);
    }
    this.supported = true;
    this.supportProbed = true;
  }

  start(): void {
    if (this.started) {
      return;
    }
    const store = getPreferenceAccess();
    this.mode = this.loadMode(store);
    if (this.mode !== GripMode.AUTO) {
      this.holdingSide = this.mode === GripMode.LEFT ? GripSide.LEFT : GripSide.RIGHT;
      return;
    }
    if (!canIUse('SystemCapability.MultimodalAwareness.Motion')) {
      this.supported = false;
      this.holdingSide = GripSide.NONE;
      return;
    }
    if (store !== undefined) {
      const saved: number = store.getNumber(GRIP_SIDE_KEY, GripSide.NONE);
      if (saved === GripSide.LEFT || saved === GripSide.RIGHT) {
        this.holdingSide = saved;
      }
    }
    try {
      motion.on('holdingHandChanged', this.statusCallback);
      this.started = true;
      this.supported = true;
      this.supportProbed = true;
      Logger.info('Grip', 'holding hand watch started');
    } catch (error) {
      const err = error as BusinessError;
      if (GripState.isUnsupportedError(err.code)) {
        this.supported = false;
        this.holdingSide = GripSide.NONE;
      } else {
        this.supported = true;
      }
      Logger.warn('Grip', `holding hand watch failed: ${err.code} ${err.message}`);
    }
  }

  stop(): void {
    if (!this.started) {
      return;
    }
    this.started = false;
    try {
      motion.off('holdingHandChanged', this.statusCallback);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Grip', `holding hand unwatch failed: ${err.code} ${err.message}`);
    }
  }

  setMode(mode: GripMode): void {
    if (this.mode === mode) {
      if (mode === GripMode.AUTO) {
        if (!this.started) {
          this.start();
        }
      } else {
        this.holdingSide = mode === GripMode.LEFT ? GripSide.LEFT : GripSide.RIGHT;
      }
      return;
    }
    this.mode = mode;
    const store = getPreferenceAccess();
    if (store !== undefined) {
      store.putNumber(GRIP_MODE_KEY, mode);
    }
    if (mode === GripMode.AUTO) {
      this.start();
      return;
    }
    this.stop();
    this.holdingSide = mode === GripMode.LEFT ? GripSide.LEFT : GripSide.RIGHT;
  }

  isLeft(): boolean {
    return this.holdingSide === GripSide.LEFT;
  }

  private loadMode(store: PreferenceAccess | undefined): GripMode {
    if (store === undefined) {
      return GripMode.AUTO;
    }
    const saved: number = store.getNumber(GRIP_MODE_KEY, GripMode.AUTO);
    if (saved === GripMode.LEFT) {
      return GripMode.LEFT;
    }
    if (saved === GripMode.RIGHT) {
      return GripMode.RIGHT;
    }
    return GripMode.AUTO;
  }

  private applyStatus(status: motion.HoldingHandStatus): void {
    if (this.mode !== GripMode.AUTO) {
      return;
    }
    const side: number = gripSideFromStatus(Number(status));
    if (side === GripSide.NONE || side === this.holdingSide) {
      return;
    }
    this.holdingSide = side;
    const store = getPreferenceAccess();
    if (store !== undefined) {
      store.putNumber(GRIP_SIDE_KEY, side);
    }
  }
}

export const gripState: GripState = GripState.getInstance();
