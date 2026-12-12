/** 远端音频流地址与请求头；仅在内存中使用，不持久化。 */
export class WebDavStreamSource {
  url: string = '';
  headers: Record<string, string> = {};
  allowSelfSigned: boolean = false;
}
