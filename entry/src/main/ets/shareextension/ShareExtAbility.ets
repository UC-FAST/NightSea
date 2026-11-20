import { ShareExtensionAbility, UIExtensionContentSession, Want, wantConstant } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'NightSea';
const TARGET_BUNDLE = 'com.mkdir800.nightsea';
const TARGET_ABILITY = 'EntryAbility';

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
      parameters: params
    };

    this.context.startAbility(target).then(() => {
      hilog.info(DOMAIN, TAG, 'share extension forwarded %{public}d uri(s)', uris.length);
      ShareExtAbility.closeSession(session);
    }).catch((err: BusinessError) => {
      hilog.error(DOMAIN, TAG, 'share extension forward failed: %{public}s', err.message);
      ShareExtAbility.closeSession(session);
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
    return uris;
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
