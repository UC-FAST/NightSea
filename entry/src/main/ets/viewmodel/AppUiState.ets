/**
 * 应用级 UI 状态（V2）。
 *
 * 取代原来散落在 AppStorage 里的跨页面标志位。
 * 使用 @ObservedV2 单例而不是 AppStorageV2：服务层（CloudSyncService / 文件夹同步 /
 * EntryAbility）不是组件，需要直接写这些字段；@ObservedV2 的观测挂在对象自身。
 *
 * 迁移期 AppStorage 仍保留同名键，供尚未迁移的 V1 组件读取（单一写入点，两处投影）。
 */
@ObservedV2
export class AppUiState {
  /** 延迟创建：确保 @ObservedV2 装饰器已生效后再实例化单例。 */
  private static instance: AppUiState | undefined = undefined;

  static getInstance(): AppUiState {
    if (AppUiState.instance === undefined) {
      AppUiState.instance = new AppUiState();
    }
    return AppUiState.instance;
  }

  @Trace languageVersion: number = 0;
  @Trace cloudSyncActive: boolean = false;
  @Trace cloudSyncEnabled: boolean = false;
  @Trace cloudSyncStateLoaded: boolean = false;
  @Trace cloudLastSyncAt: number = 0;
  @Trace cloudSourceFilterAvailable: boolean = false;
  @Trace cloudAudioCount: number = 0;
  @Trace cloudAudioBytes: number = 0;
  @Trace cloudAudioDownloadingIds: string[] = [];
  @Trace cloudSyncProgressTable: string = '';
  @Trace cloudSyncProgressDone: number = 0;
  @Trace cloudSyncProgressTotal: number = 0;
  @Trace foldExpanded: boolean = false;
  @Trace foldableDevice: boolean = false;
  @Trace appColorMode: number = 0;

  /** 唯一语言版本写入口：系统语言变化时通知所有列表重建。 */
  bumpLanguage(): void {
    this.languageVersion = Date.now();
  }
}

export const appUiState: AppUiState = AppUiState.getInstance();
