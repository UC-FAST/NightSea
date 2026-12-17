import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { WebDavError, WebDavErrorKind } from '../../model/WebDavConnection';
import {
  DlnaConnectionConfig,
  isValidDlnaDescriptionUrl,
  parseDlnaDeviceDescription
} from './DlnaConnectionRules';
import { webDavErrorKindForCode, webDavErrorKindForHttpStatus } from '../webdav/WebDavErrorMapping';

const DESCRIPTION_CONNECT_TIMEOUT_MS: number = 8000;
const DESCRIPTION_READ_TIMEOUT_MS: number = 15000;

/** 拉取并解析 DLNA 设备描述文档；连接表单保存/测试与发现服务共用。 */
export async function fetchDlnaDeviceConfig(descriptionUrl: string): Promise<DlnaConnectionConfig> {
  const trimmed: string = descriptionUrl.trim();
  if (!isValidDlnaDescriptionUrl(trimmed)) {
    throw new WebDavError(WebDavErrorKind.PROTOCOL, 'invalid description url');
  }
  const request: http.HttpRequest = http.createHttp();
  try {
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      connectTimeout: DESCRIPTION_CONNECT_TIMEOUT_MS,
      readTimeout: DESCRIPTION_READ_TIMEOUT_MS,
      expectDataType: http.HttpDataType.STRING,
      usingCache: false
    };
    const response: http.HttpResponse = await request.request(trimmed, options);
    const status: number = response.responseCode;
    if (status !== 200) {
      throw new WebDavError(webDavErrorKindForHttpStatus(status), `http ${status}`);
    }
    if (typeof response.result !== 'string') {
      throw new WebDavError(WebDavErrorKind.PROTOCOL, 'non-text description response');
    }
    const xml: string = response.result as string;
    const parsed = parseDlnaDeviceDescription(xml, trimmed);
    if (!parsed.valid) {
      throw new WebDavError(WebDavErrorKind.PROTOCOL, 'no content directory service');
    }
    return parsed.config;
  } catch (err) {
    if (err instanceof WebDavError) {
      throw err;
    }
    const error: BusinessError = err as BusinessError;
    Logger.warn('Dlna', `fetch description failed: ${error.code} ${error.message}`);
    throw new WebDavError(webDavErrorKindForCode(error.code), error.message);
  } finally {
    request.destroy();
  }
}
