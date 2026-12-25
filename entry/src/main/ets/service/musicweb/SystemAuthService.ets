import { userAuth } from '@kit.UserAuthenticationKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { mapUserAuthResultCode, SystemAuthOutcome } from './SystemAuthRules';

const MUSIC_WEB_AUTH_LOG_SCOPE: string = 'MusicWeb';
const SYSTEM_AUTH_TIMEOUT_MS: number = 60 * 1000;
const SYSTEM_AUTH_CHALLENGE_BYTES: number = 16;
const SYSTEM_AUTH_TITLE_MAX_LENGTH: number = 100;

/**
 * UserAuthenticationKit 封装：拉起系统指纹/人脸/锁屏密码验证控件。
 * 单飞、60s 本地超时、关闭验证结果复用；不解析或保存系统 token。
 */
class SystemAuthService {
  private activeInstance: userAuth.UserAuthInstance | undefined = undefined;
  private activeCallback: userAuth.IAuthCallback | undefined = undefined;
  private activeResolve: ((outcome: SystemAuthOutcome) => void) | undefined = undefined;
  private activeTimer: number = -1;
  private activeRunning: boolean = false;
  private activeSettled: boolean = false;

  /** 是否存在任一已录入且支持 ATL2 的系统认证方式（PIN/指纹/人脸）。 */
  hasUsableCredential(): boolean {
    const types: userAuth.UserAuthType[] = this.authTypes();
    for (let i = 0; i < types.length; i++) {
      try {
        userAuth.getAvailableStatus(types[i], userAuth.AuthTrustLevel.ATL2);
        return true;
      } catch (error) { // silent-ok: 该认证方式不支持或未录入，继续检查下一种
      }
    }
    return false;
  }

  authenticate(title: string): Promise<SystemAuthOutcome> {
    if (this.activeRunning) {
      return Promise.resolve(SystemAuthOutcome.BUSY);
    }
    const safeTitle: string = this.normalizeTitle(title);
    let instance: userAuth.UserAuthInstance | undefined = undefined;
    try {
      const authParam: userAuth.AuthParam = {
        challenge: this.createChallenge(),
        authType: this.authTypes(),
        authTrustLevel: userAuth.AuthTrustLevel.ATL2,
        skipLockedBiometricAuth: true
      };
      const widgetParam: userAuth.WidgetParam = {
        title: safeTitle
      };
      instance = userAuth.getUserAuthInstance(authParam, widgetParam);
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn(MUSIC_WEB_AUTH_LOG_SCOPE, `userAuth create failed: ${err.code} ${err.message}`);
      return Promise.resolve(mapUserAuthResultCode(err.code));
    }
    const authInstance: userAuth.UserAuthInstance = instance;
    this.activeRunning = true;
    this.activeSettled = false;
    this.activeInstance = authInstance;
    return new Promise<SystemAuthOutcome>((resolve: (outcome: SystemAuthOutcome) => void): void => {
      this.activeResolve = resolve;
      const callback: userAuth.IAuthCallback = {
        onResult: (result: userAuth.UserAuthResult): void => {
          this.settle(mapUserAuthResultCode(result.result), false);
        }
      };
      this.activeCallback = callback;
      try {
        authInstance.on('result', callback);
        authInstance.start();
      } catch (error) {
        const err: BusinessError = error as BusinessError;
        Logger.warn(MUSIC_WEB_AUTH_LOG_SCOPE, `userAuth start failed: ${err.code} ${err.message}`);
        this.settle(mapUserAuthResultCode(err.code), true);
        return;
      }
      this.activeTimer = setTimeout((): void => {
        this.activeTimer = -1;
        this.settle(SystemAuthOutcome.TIMEOUT, true);
      }, SYSTEM_AUTH_TIMEOUT_MS);
    });
  }

  /** 取消进行中的验证（退后台/停止服务器/网页取消/释放资源）。 */
  cancelActive(): void {
    this.settle(SystemAuthOutcome.CANCELED, true);
  }

  private authTypes(): userAuth.UserAuthType[] {
    const types: userAuth.UserAuthType[] = [
      userAuth.UserAuthType.PIN,
      userAuth.UserAuthType.FACE,
      userAuth.UserAuthType.FINGERPRINT
    ];
    return types;
  }

  private normalizeTitle(title: string): string {
    const trimmed: string = title.trim();
    if (trimmed.length === 0) {
      return 'Verify your identity';
    }
    return trimmed.length > SYSTEM_AUTH_TITLE_MAX_LENGTH
      ? trimmed.substring(0, SYSTEM_AUTH_TITLE_MAX_LENGTH) : trimmed;
  }

  private createChallenge(): Uint8Array {
    try {
      const random: cryptoFramework.Random = cryptoFramework.createRandom();
      const blob: cryptoFramework.DataBlob = random.generateRandomSync(SYSTEM_AUTH_CHALLENGE_BYTES);
      return blob.data;
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn(MUSIC_WEB_AUTH_LOG_SCOPE, `userAuth challenge failed: ${err.code}`);
      return new Uint8Array(0);
    }
  }

  private settle(outcome: SystemAuthOutcome, shouldCancel: boolean): void {
    if (!this.activeRunning || this.activeSettled) {
      return;
    }
    this.activeSettled = true;
    const instance: userAuth.UserAuthInstance | undefined = this.activeInstance;
    const callback: userAuth.IAuthCallback | undefined = this.activeCallback;
    if (shouldCancel && instance !== undefined) {
      try {
        instance.cancel();
      } catch (error) { // silent-ok: 认证已完成或控件已关闭时 cancel 抛错可忽略
      }
    }
    if (instance !== undefined && callback !== undefined) {
      try {
        instance.off('result', callback);
      } catch (error) { // silent-ok: 取消订阅失败不影响本次结算
      }
    }
    if (this.activeTimer >= 0) {
      clearTimeout(this.activeTimer);
      this.activeTimer = -1;
    }
    const resolve: ((outcome: SystemAuthOutcome) => void) | undefined = this.activeResolve;
    this.activeInstance = undefined;
    this.activeCallback = undefined;
    this.activeResolve = undefined;
    this.activeRunning = false;
    this.activeSettled = false;
    if (resolve !== undefined) {
      resolve(outcome);
    }
  }
}

export const systemAuthService: SystemAuthService = new SystemAuthService();
