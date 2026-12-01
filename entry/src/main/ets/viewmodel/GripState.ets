import { motion } from '@kit.MultimodalAwarenessKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { GripSide, gripSideFromStatus } from '../common/GripSide';
import { Logger } from '../common/Logger';
import { getPreferenceAccess } from '../common/PreferenceAccess';

const GRIP_SIDE_KEY: string = 'gripHoldingSide';
const GRIP_ENABLED_KEY: string = 'gripEnabled';
const ERR_CAPABILITY_UNSUPPORTED: number = 801;
const ERR_GRIP_SUBSCRIPTION_FAILED: number = 31500002;

/** 应用级握姿状态：只有一份 motion 订阅，UI 只读取 holdingSide。 */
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
  @Trace enabled: boolean = false;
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
        this.holdingSide = GripSide.NONE;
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
    if (store !== undefined) {
      this.enabled = store.getNumber(GRIP_ENABLED_KEY, 0) !== 0;
    }
    if (!canIUse('SystemCapability.MultimodalAwareness.Motion')) {
      this.supported = false;
      this.holdingSide = GripSide.NONE;
      return;
    }
    if (!this.enabled) {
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

  setEnabled(enabled: boolean): void {
    if (enabled === this.enabled) {
      return;
    }
    this.enabled = enabled;
    const store = getPreferenceAccess();
    if (store !== undefined) {
      store.putNumber(GRIP_ENABLED_KEY, enabled ? 1 : 0);
    }
    if (enabled) {
      this.start();
    } else {
      this.stop();
      this.holdingSide = GripSide.NONE;
    }
  }

  isLeft(): boolean {
    return this.holdingSide === GripSide.LEFT;
  }

  private applyStatus(status: motion.HoldingHandStatus): void {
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
