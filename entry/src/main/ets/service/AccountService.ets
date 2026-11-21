import { common } from '@kit.AbilityKit';
import { authentication } from '@kit.AccountKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { Logger } from '../common/Logger';
import { AccountProfile } from '../model/AccountProfile';

const ACCOUNT_PREFS_NAME: string = 'account';
const KEY_OPEN_ID: string = 'openID';
const KEY_UNION_ID: string = 'unionID';
const KEY_NICKNAME: string = 'nickname';
const KEY_AVATAR: string = 'avatarUri';

/** 用户主动取消授权，无需提示失败。 */
export const ACCOUNT_ERROR_USER_CANCEL: number = 1001502012;

/** 登录结果：区分成功、取消与失败，便于界面给出不同提示。 */
export class AccountLoginResult {
  ok: boolean = false;
  canceled: boolean = false;
  profile: AccountProfile = new AccountProfile();
  errorCode: number = 0;
}

/**
 * 华为账号（Account Kit）登录与头像昵称授权服务。
 *
 * 登录时申请 openid + profile 授权（forceAuthorization=true）：
 * 未登录华为账号或未授权头像昵称时会拉起系统登录/授权页；已授权则直接返回。
 * 本地仅缓存展示资料，不持久化 authorization code 或 idToken。
 */
export class AccountService {
  private static prefs: preferences.Preferences | undefined = undefined;

  static init(context: common.Context): void {
    if (AccountService.prefs !== undefined) {
      return;
    }
    const options: preferences.Options = { name: ACCOUNT_PREFS_NAME };
    try {
      AccountService.prefs = preferences.getPreferencesSync(context, options);
    } catch (err) {
      Logger.warn('Account', `preferences init failed: ${(err as BusinessError).message}`);
    }
  }

  static load(): AccountProfile {
    const profile: AccountProfile = new AccountProfile();
    const prefs: preferences.Preferences | undefined = AccountService.prefs;
    if (prefs === undefined) {
      return profile;
    }
    try {
      profile.openID = prefs.getSync(KEY_OPEN_ID, '') as string;
      profile.unionID = prefs.getSync(KEY_UNION_ID, '') as string;
      profile.nickname = prefs.getSync(KEY_NICKNAME, '') as string;
      profile.avatarUri = prefs.getSync(KEY_AVATAR, '') as string;
    } catch (err) {
      Logger.warn('Account', `preferences read failed: ${(err as BusinessError).message}`);
    }
    return profile;
  }

  /**
   * 登录并获取头像昵称。
   *
   * scopes=openid+profile 申请用户信息；forceAuthorization=true 时未登录/未授权会拉起
   * 系统华为账号登录或授权页。成功后写入 OpenID/UnionID/昵称/头像。
   */
  static async login(context: common.UIAbilityContext): Promise<AccountLoginResult> {
    const result: AccountLoginResult = new AccountLoginResult();
    try {
      const provider: authentication.HuaweiIDProvider = new authentication.HuaweiIDProvider();
      const request: authentication.AuthorizationWithHuaweiIDRequest =
        provider.createAuthorizationWithHuaweiIDRequest();
      // 获取头像昵称需要 profile；openid 用于用户身份标识。
      request.scopes = ['openid', 'profile'];
      // true：用户未登录或未授权时拉起系统登录/授权页面。
      request.forceAuthorization = true;
      const requestState: string = util.generateRandomUUID();
      request.state = requestState;
      const controller: authentication.AuthenticationController =
        new authentication.AuthenticationController(context);
      const response: authentication.AuthenticationResponse = await controller.executeRequest(request);
      // 原生层返回 AuthorizationWithHuaweiIDResponse 结构，直接按请求类型收窄。
      const authResponse: authentication.AuthorizationWithHuaweiIDResponse =
        response as authentication.AuthorizationWithHuaweiIDResponse;
      if ((authResponse.state ?? '') !== requestState) {
        result.errorCode = -2;
        Logger.warn('Account', 'authorization state mismatch');
        return result;
      }
      const credential: authentication.AuthorizationWithHuaweiIDCredential | undefined = authResponse.data;
      if (credential === undefined) {
        result.errorCode = -1;
        Logger.warn('Account', 'authorization returned no credential data');
        return result;
      }
      const profile: AccountProfile = AccountService.load();
      if ((credential.openID ?? '').length > 0) {
        profile.openID = credential.openID ?? '';
      }
      if ((credential.unionID ?? '').length > 0) {
        profile.unionID = credential.unionID ?? '';
      }
      if ((credential.nickName ?? '').length > 0) {
        profile.nickname = credential.nickName ?? '';
      }
      if ((credential.avatarUri ?? '').length > 0) {
        profile.avatarUri = credential.avatarUri ?? '';
      }
      if (!profile.isLoggedIn()) {
        result.errorCode = -1;
        Logger.warn('Account', 'authorization returned empty openID/unionID');
        return result;
      }
      AccountService.save(profile);
      result.profile = profile;
      result.ok = true;
      Logger.info('Account',
        `sign-in succeeded nick=${profile.nickname.length > 0} avatar=${profile.avatarUri.length > 0}`);
    } catch (error) {
      const err = error as BusinessError;
      result.errorCode = err.code;
      result.canceled = err.code === ACCOUNT_ERROR_USER_CANCEL;
      Logger.warn('Account', `sign-in failed: ${err.code} ${err.message}`);
    }
    return result;
  }

  /** 合并并持久化 OpenID / UnionID，保留已有昵称与头像。 */
  static applyCredential(openID: string, unionID: string): AccountProfile {
    const profile: AccountProfile = AccountService.load();
    if (openID.length > 0) {
      profile.openID = openID;
    }
    if (unionID.length > 0) {
      profile.unionID = unionID;
    }
    AccountService.save(profile);
    return profile;
  }

  /**
   * 退出登录：先撤销本应用的华为账号授权（下次登录会重新弹出授权页），再清除本地登录态。
   * 撤销失败（未登录华为账号、离线、频控等）不阻塞本地退出。
   */
  static async logout(context: common.UIAbilityContext): Promise<void> {
    try {
      await AccountService.revokeAuthorization(context);
    } finally {
      AccountService.clearLocal();
    }
  }

  /** 撤销本应用与当前华为账号的授权关系；失败仅记录日志。 */
  private static async revokeAuthorization(context: common.UIAbilityContext): Promise<void> {
    try {
      const provider: authentication.HuaweiIDProvider = new authentication.HuaweiIDProvider();
      const request: authentication.CancelAuthorizationRequest = provider.createCancelAuthorizationRequest();
      const requestState: string = util.generateRandomUUID();
      request.state = requestState;
      const controller: authentication.AuthenticationController =
        new authentication.AuthenticationController(context);
      const response: authentication.AuthenticationResponse = await controller.executeRequest(request);
      const cancelResponse: authentication.CancelAuthorizationResponse =
        response as authentication.CancelAuthorizationResponse;
      if ((cancelResponse.state ?? '') !== requestState) {
        Logger.warn('Account', 'cancel authorization state mismatch');
      }
      Logger.info('Account', 'authorization revoked');
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Account', `cancel authorization failed: ${err.code} ${err.message}`);
    }
  }

  /** 清除本地登录态；华为账号在系统中的登录状态不受影响。 */
  private static clearLocal(): void {
    const prefs: preferences.Preferences | undefined = AccountService.prefs;
    if (prefs === undefined) {
      return;
    }
    try {
      prefs.deleteSync(KEY_OPEN_ID);
      prefs.deleteSync(KEY_UNION_ID);
      prefs.deleteSync(KEY_NICKNAME);
      prefs.deleteSync(KEY_AVATAR);
      prefs.flush().catch((err: BusinessError) => {
        Logger.warn('Account', `preferences flush failed: ${err.message}`);
      });
    } catch (err) {
      Logger.warn('Account', `preferences clear failed: ${(err as BusinessError).message}`);
    }
  }

  private static save(profile: AccountProfile): void {
    const prefs: preferences.Preferences | undefined = AccountService.prefs;
    if (prefs === undefined) {
      return;
    }
    try {
      prefs.putSync(KEY_OPEN_ID, profile.openID);
      prefs.putSync(KEY_UNION_ID, profile.unionID);
      prefs.putSync(KEY_NICKNAME, profile.nickname);
      prefs.putSync(KEY_AVATAR, profile.avatarUri);
      prefs.flush().catch((err: BusinessError) => {
        Logger.warn('Account', `preferences flush failed: ${err.message}`);
      });
    } catch (err) {
      Logger.warn('Account', `preferences write failed: ${(err as BusinessError).message}`);
    }
  }
}
