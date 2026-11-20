import { ShareExtensionAbility, UIExtensionContentSession, Want, wantConstant } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'NightSea';
const TARGET_BUNDLE = 'com.mkdir800.nightsea';
const TARGET_ABILITY = 'EntryAbility';
/** 转发耗时过长时关闭分享页，避免系统分享面板停留在空白状态。 */
const FORWARD_TIMEOUT_MS: number = 3000;

/**
 * 系统分享面板的分享详情页入口。
 * 扩展进程不持有播放器，收到 URI 后显式转发给主 EntryAbility 导入。
 */
export default class ShareExtAbility extends ShareExtensionAbility {
  onSessionCreate(want: Want, session: UIExtensionContentSession): void {
    const uris: string[] = ShareExtAbility.collectUris(want);
    if (uris.length === 0) {
      hilog.warn(DOMAIN, TAG, 'share extension: no import uri');
      ShareExtAbility.closeSession(session);
      return;
    }

    const params: Record<string, Object> = {};
    params[wantConstant.Params.PARAMS_STREAM] = uris;
    const target: Want = {
      bundleName: TARGET_BUNDLE,
      abilityName: TARGET_ABILITY,
      uri: uris[0],
      parameters: params,
      // 原分享 Want 的临时读权限不会自动继承，必须显式带上。
      flags: (want.flags !== undefined ? want.flags : 0) |
        wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION
    };

    let closed: boolean = false;
    const closeOnce: () => void = () => {
      if (closed) {
        return;
      }
      closed = true;
      ShareExtAbility.closeSession(session);
    };
    const timer: number = setTimeout(() => {
      hilog.warn(DOMAIN, TAG, 'share extension forward timed out');
      closeOnce();
    }, FORWARD_TIMEOUT_MS);
    this.context.startAbility(target).then(() => {
      clearTimeout(timer);
      hilog.info(DOMAIN, TAG, 'share extension forwarded %{public}d uri(s)', uris.length);
      closeOnce();
    }).catch((err: BusinessError) => {
      clearTimeout(timer);
      hilog.error(DOMAIN, TAG, 'share extension forward failed: %{public}s', err.message);
      closeOnce();
    });
  }

  /** 分享 Want 可能通过 uri 或 ability.params.stream 传文件。 */
  private static collectUris(want: Want): string[] {
    const uris: string[] = [];
    if (want.uri !== undefined && want.uri.length > 0) {
      uris.push(want.uri);
    }
    const params: Record<string, Object> | undefined = want.parameters;
    if (params !== undefined) {
      const stream: Object | undefined = params[wantConstant.Params.PARAMS_STREAM];
      if (Array.isArray(stream)) {
        const list: string[] = stream as string[];
        for (let i = 0; i < list.length; i++) {
          if (typeof list[i] === 'string' && list[i].length > 0) {
            uris.push(list[i]);
          }
        }
      } else if (typeof stream === 'string' && stream.length > 0) {
        uris.push(stream);
      }
    }
    const unique: string[] = [];
    for (let i = 0; i < uris.length; i++) {
      if (unique.indexOf(uris[i]) < 0) {
        unique.push(uris[i]);
      }
    }
    return unique;
  }

  private static closeSession(session: UIExtensionContentSession): void {
    try {
      session.terminateSelf(() => {
      });
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'share extension close failed: %{public}s',
        (err as BusinessError).message);
    }
  }
}
