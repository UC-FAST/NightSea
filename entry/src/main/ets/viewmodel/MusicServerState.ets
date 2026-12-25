/**
 * 本地音乐 Web 服务器 UI 状态（V2 可观察模块单例）。
 * 由 MusicServerController 写入，设置页「播放」组直接读取。
 */
@ObservedV2
export class MusicServerState {
  private static instance: MusicServerState | undefined = undefined;

  static getInstance(): MusicServerState {
    if (MusicServerState.instance === undefined) {
      MusicServerState.instance = new MusicServerState();
    }
    return MusicServerState.instance;
  }

  /** 当前存在可用的局域网私有 IPv4（RFC 1918 且 Wi-Fi/以太网承载，或热点主机网关探测命中）：仅有此时在设置页展示服务器节能模式与音乐服务器两行；否则控制器会关闭 enabled 并持久化。 */
  @Trace available: boolean = false;
  /** 音乐服务器开关（持久化 musicServerEnabled）。 */
  @Trace enabled: boolean = false;
  /** 低功耗模式（音乐服务器）开关（持久化 lowPowerMode）。 */
  @Trace lowPower: boolean = false;
  /** 启动/停止处理中：开关显示 spinner 并禁止重复触发。 */
  @Trace busy: boolean = false;
  @Trace running: boolean = false;
  /** 运行中的服务器地址 http://<ip>:<port>/；未运行为空串。 */
  @Trace address: string = '';
}

export const musicServerState: MusicServerState = MusicServerState.getInstance();
