/**
 * 应用级 UI 状态（V2）。
 *
 * 取代原来散落在 AppStorage 里的跨页面标志位。
 * 使用 @ObservedV2 单例而不是 AppStorageV2：服务层（CloudTableSyncService / 文件夹同步 /
 * EntryAbility）不是组件，需要直接写这些字段；@ObservedV2 的观测挂在对象自身。
 *
 * 所有跨页面读取方直接读取本单例，不再向 AppStorage 投影。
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
  /** 系统字号缩放版本：变化时组件重新测量依赖字体宽度的固定宽度元素。 */
  @Trace fontScaleVersion: number = 0;
  @Trace cloudSyncActive: boolean = false;
  @Trace cloudSyncEnabled: boolean = false;
  @Trace cloudSyncStateLoaded: boolean = false;
  @Trace cloudLastSyncAt: number = 0;
  @Trace cloudLibraryAvailable: boolean = false;
  @Trace cloudAudioCount: number = 0;
  @Trace cloudAudioBytes: number = 0;
  @Trace cloudAudioDownloadingIds: string[] = [];
  @Trace cloudSyncProgressTable: string = '';
  @Trace cloudSyncProgressDone: number = 0;
  @Trace cloudSyncProgressTotal: number = 0;
  @Trace foldExpanded: boolean = false;
  @Trace foldableDevice: boolean = false;
  @Trace appColorMode: number = 0;

  private downloadingSetSource: string[] | undefined = undefined;
  private downloadingSet: Set<string> = new Set<string>();

  /** O(1) 判断云音频是否正在下载：按数组引用惰性重建内部 Set。 */
  isCloudAudioDownloading(id: string): boolean {
    if (this.downloadingSetSource !== this.cloudAudioDownloadingIds) {
      this.downloadingSetSource = this.cloudAudioDownloadingIds;
      this.downloadingSet.clear();
      for (let i = 0; i < this.cloudAudioDownloadingIds.length; i++) {
        this.downloadingSet.add(this.cloudAudioDownloadingIds[i]);
      }
    }
    return this.downloadingSet.has(id);
  }

  /** 唯一语言版本写入口：系统语言变化时通知所有列表重建。 */
  bumpLanguage(): void {
    this.languageVersion = Date.now();
  }

  /** 系统字号缩放变化时通知依赖文字宽度的组件重新测量。 */
  bumpFontScale(): void {
    this.fontScaleVersion = Date.now();
  }
}

export const appUiState: AppUiState = AppUiState.getInstance();
