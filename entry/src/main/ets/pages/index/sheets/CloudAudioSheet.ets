import { LengthMetrics } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { Theme } from '../../../common/Theme';
import { I18n } from '../../../common/I18n';
import { showAppToast } from '../../../common/Toast';
import { noteFailure } from '../../../common/SafeTask';
import { Logger } from '../../../common/Logger';
import { CLOUD_AUDIO_REFRESH_THROTTLE_MS, TOAST_DEFAULT_MS, TOAST_ERROR_MS } from '../../../common/Timing';
import { formatBytes } from '../../../model/Song';
import { CloudAudioEntry } from '../../../model/CloudAudioEntry';
import { CloudAudioActionResult } from '../../../model/CloudAudioActionResult';
import { AppUiState } from '../../../viewmodel/AppUiState';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { CoverArt } from '../../../components/CoverArt';
import { Icon } from '../../../common/Icons';
import { SheetHeader } from '../../../components/SheetHeader';
import { EmptyStateView } from '../../../components/EmptyStateView';
import {
  SHEET_HEADER_BOTTOM_GAP_LARGE, SHEET_SIDE_PADDING, SHEET_TOP_PADDING, SURFACE_FADE_LENGTH
} from '../../../common/LayoutConstants';

const CLOUD_AUDIO_ROW_GAP: number = 4;
const CLOUD_AUDIO_ACTION_GAP: number = 12;
const CLOUD_AUDIO_GRID_GAP: number = 8;
const CLOUD_AUDIO_TWO_COLUMN_MIN_WIDTH: number = 440;
const CLOUD_AUDIO_THREE_COLUMN_MIN_WIDTH: number = 760;

@ComponentV2
export struct CloudAudioSheet {
  @Require @Param vm: PlayerViewModel;
  @Require @Param appState: AppUiState;
  @Param contentWidth: number = 0;
  @Param bottomInset: number = 0;
  @Param languageVersion: number = 0;
  @Param showBack: boolean = false;
  @Event onClose: () => void = () => {};
  @Event onChanged: () => void = () => {};
  @Local private entries: CloudAudioEntry[] = [];
  @Local private selectedIds: string[] = [];
  @Local private loading: boolean = true;
  @Local private busy: boolean = false;
  private entrySource: ArrayDataSource<CloudAudioEntry> = new ArrayDataSource<CloudAudioEntry>();
  private usageRefreshTimer: number = -1;
  private refreshing: boolean = false;
  /** 刷新期间收到的刷新请求先挂起，结束后补一次，避免同步完成信号被丢弃。 */
  private pendingRefresh: boolean = false;
  /** 面板销毁后不再安排刷新，防止迟到回调操作已卸载组件。 */
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.refresh(true).catch((err: BusinessError) => {
      noteFailure('CloudAudioSheet', 'initial refresh', err);
    });
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.pendingRefresh = false;
    if (this.usageRefreshTimer >= 0) {
      clearTimeout(this.usageRefreshTimer);
      this.usageRefreshTimer = -1;
    }
  }

  private columnCount(): number {
    const width: number = this.contentWidth;
    if (width > 0 && width < CLOUD_AUDIO_TWO_COLUMN_MIN_WIDTH) {
      return 1;
    }
    if (width >= CLOUD_AUDIO_THREE_COLUMN_MIN_WIDTH) {
      return 3;
    }
    return 2;
  }

  private columnsTemplate(): string {
    const count: number = this.columnCount();
    let template: string = '1fr';
    for (let i = 1; i < count; i++) {
      template += ' 1fr';
    }
    return template;
  }

  /** 云同步收尾：无论使用量数字是否变化，都按最新本地云端表刷新一次。 */
  @Monitor('appState.cloudSyncActive')
  onCloudSyncActiveChanged(mon: IMonitor): void {
    if (mon.value<boolean>()?.now === false) {
      Logger.info('CloudAudioSheet', 'cloud sync finished, request refresh');
      this.requestRefresh();
    }
  }

  @Monitor('vm.cloudAudioCount', 'vm.cloudAudioBytes')
  onCloudAudioUsageChanged(mon?: IMonitor): void {
    this.requestRefresh();
  }

  /** 同步新增 cloudOnly 歌曲或本地曲库增删时，管理列表跟随曲库变化。 */
  @Monitor('vm.libraryVersion')
  onLibraryVersionChanged(mon?: IMonitor): void {
    this.requestRefresh();
  }

  private async refresh(syncFirst: boolean = false, silent: boolean = false): Promise<void> {
    if (!silent) {
      this.loading = true;
    }
    this.refreshing = true;
    try {
      if (syncFirst) {
        const synced: boolean = await this.vm.cloudLibrary.refreshCloudAudioManagement();
        if (!synced) {
          showAppToast(this.getUIContext(), I18n.t('cloud_sync_incomplete'), TOAST_DEFAULT_MS);
        }
      }
      this.entries = await this.vm.cloudAudio.getCloudAudioEntries();
      this.entrySource.setItems(this.entries);
      await this.vm.cloudLibrary.refreshCloudAudioUsage();
      this.pruneSelection();
      Logger.info('CloudAudioSheet', `refreshed entries=${this.entries.length}`);
    } finally {
      this.refreshing = false;
      if (!silent) {
        this.loading = false;
      }
      this.flushPendingRefresh();
    }
  }

  /** 云端音频数据变化时节流静默刷新；繁忙时挂起，结束后补一次而不是丢弃。 */
  private requestRefresh(): void {
    if (this.disposed) {
      return;
    }
    if (this.refreshing || this.busy || this.loading) {
      this.pendingRefresh = true;
      return;
    }
    if (this.usageRefreshTimer >= 0) {
      return;
    }
    this.usageRefreshTimer = setTimeout(() => {
      this.usageRefreshTimer = -1;
      this.runThrottledRefresh().catch((err: BusinessError) => {
        noteFailure('CloudAudioSheet', 'throttled refresh', err);
      });
    }, CLOUD_AUDIO_REFRESH_THROTTLE_MS);
  }

  private async runThrottledRefresh(): Promise<void> {
    if (this.disposed) {
      return;
    }
    if (this.refreshing || this.loading || this.busy) {
      this.pendingRefresh = true;
      return;
    }
    await this.refresh(false, true);
    this.flushPendingRefresh();
  }

  /** 当前刷新/操作结束后消费挂起请求；无新数据时第二轮刷新会自然收敛。 */
  private flushPendingRefresh(): void {
    if (this.disposed || !this.pendingRefresh) {
      return;
    }
    if (this.refreshing || this.loading || this.busy) {
      return;
    }
    this.pendingRefresh = false;
    this.requestRefresh();
  }

  /** 刷新后丢弃已不存在的勾选项，避免后续批量操作引用过期条目。 */
  private pruneSelection(): void {
    if (this.selectedIds.length === 0) {
      return;
    }
    const existing: Set<string> = new Set<string>();
    for (const entry of this.entries) {
      existing.add(entry.songId);
    }
    const next: string[] = this.selectedIds.filter((id: string) => existing.has(id));
    if (next.length !== this.selectedIds.length) {
      this.selectedIds = next;
    }
  }

  private isSelected(songId: string): boolean {
    return this.selectedIds.indexOf(songId) >= 0;
  }

  private isTransferring(entry: CloudAudioEntry): boolean {
    if (entry.songId.length === 0) {
      return false;
    }
    return this.vm.cloudAudioUploadingSongId === entry.songId ||
      this.vm.cloudAudioDownloadingIds.indexOf(entry.songId) >= 0;
  }

  @Builder
  EntryCover(entry: CloudAudioEntry) {
    Stack({ alignContent: Alignment.Center }) {
      CoverArt({
        path: entry.coverPath,
        dimension: Theme.ROW_COVER,
        radius: Theme.ROW_COVER / 2,
        version: this.vm.coverVersion
      })

      if (this.isTransferring(entry)) {
        Column()
          .width(Theme.ROW_COVER)
          .height(Theme.ROW_COVER)
          .borderRadius(Theme.ROW_COVER / 2)
          .backgroundColor(Theme.MASK_52)
          .hitTestBehavior(HitTestMode.None)

        LoadingProgress()
          .width(22)
          .height(22)
          .color(Theme.ACCENT)
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width(Theme.ROW_COVER)
    .height(Theme.ROW_COVER)
    // 封面只做视觉，条目名称与操作由整行提供。
    .accessibilityLevel('no-hide-descendants')
  }

  private toggle(songId: string): void {
    if (this.busy) {
      return;
    }
    if (this.isSelected(songId)) {
      this.selectedIds = this.selectedIds.filter((id: string) => id !== songId);
    } else {
      this.selectedIds = this.selectedIds.concat([songId]);
    }
  }

  private allSelected(): boolean {
    return this.entries.length > 0 && this.selectedIds.length === this.entries.length;
  }

  private toggleSelectAll(): void {
    if (this.busy) {
      return;
    }
    if (this.allSelected()) {
      this.selectedIds = [];
      return;
    }
    const ids: string[] = [];
    for (const entry of this.entries) {
      ids.push(entry.songId);
    }
    this.selectedIds = ids;
  }

  private uploadableIds(): string[] {
    const ids: string[] = [];
    for (const entry of this.entries) {
      if (this.isSelected(entry.songId) && entry.canUpload && !entry.uploaded) {
        ids.push(entry.songId);
      }
    }
    return ids;
  }

  private removableIds(): string[] {
    const ids: string[] = [];
    for (const entry of this.entries) {
      if (this.isSelected(entry.songId) && entry.uploaded) {
        ids.push(entry.songId);
      }
    }
    return ids;
  }

  private downloadableIds(): string[] {
    const ids: string[] = [];
    for (const entry of this.entries) {
      if (this.isSelected(entry.songId) && entry.uploaded && entry.cloudOnly) {
        ids.push(entry.songId);
      }
    }
    return ids;
  }

  private async uploadSelected(): Promise<void> {
    const ids: string[] = this.uploadableIds();
    if (ids.length === 0 || this.busy) {
      return;
    }
    this.busy = true;
    try {
      const result: CloudAudioActionResult = await this.vm.cloudAudio.uploadSongsToCloud(ids);
      if (result === CloudAudioActionResult.SUCCESS) {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_upload_done'), TOAST_DEFAULT_MS);
        this.selectedIds = [];
        await this.refresh();
        this.onChanged();
      } else if (result === CloudAudioActionResult.WIFI_REQUIRED) {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_wifi_required'), TOAST_ERROR_MS);
      } else if (result === CloudAudioActionResult.NOTHING_TO_TRANSFER) {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_upload_no_local'), TOAST_ERROR_MS);
      } else if (result === CloudAudioActionResult.NOT_LOGGED_IN) {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_not_logged_in'), TOAST_ERROR_MS);
      } else if (result === CloudAudioActionResult.BUSY) {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_busy'), TOAST_ERROR_MS);
      } else if (result === CloudAudioActionResult.CLOUD_STORAGE_FULL) {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_cloud_full'), TOAST_ERROR_MS);
      } else {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_upload_failed'), TOAST_ERROR_MS);
      }
    } finally {
      this.busy = false;
      this.flushPendingRefresh();
    }
  }

  private async downloadSelected(): Promise<void> {
    const ids: string[] = this.downloadableIds();
    if (ids.length === 0 || this.busy) {
      return;
    }
    this.busy = true;
    try {
      const result: CloudAudioActionResult = await this.vm.cloudAudio.downloadCloudAudioForSongs(ids);
      if (result === CloudAudioActionResult.SUCCESS) {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_download_done'), TOAST_DEFAULT_MS);
        await this.refresh();
        this.onChanged();
      } else if (result === CloudAudioActionResult.WIFI_REQUIRED) {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_wifi_required'), TOAST_ERROR_MS);
      } else if (result === CloudAudioActionResult.NOTHING_TO_TRANSFER) {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_download_no_cloud'), TOAST_ERROR_MS);
      } else if (result === CloudAudioActionResult.NOT_LOGGED_IN) {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_not_logged_in'), TOAST_ERROR_MS);
      } else if (result === CloudAudioActionResult.BUSY) {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_busy'), TOAST_ERROR_MS);
      } else if (result === CloudAudioActionResult.LOCAL_STORAGE_FULL) {
        showAppToast(this.getUIContext(), I18n.t('local_storage_full_download'), TOAST_ERROR_MS);
        await this.refresh();
        this.onChanged();
      } else {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_download_failed'), TOAST_ERROR_MS);
      }
    } finally {
      this.busy = false;
      this.flushPendingRefresh();
    }
  }

  private async removeSelected(): Promise<void> {
    const ids: string[] = this.removableIds();
    if (ids.length === 0 || this.busy) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: I18n.t('cloud_audio_remove_selected'),
      message: I18n.t('cloud_audio_remove_confirm'),
      autoCancel: true,
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('clear'),
        fontColor: Theme.DANGER,
        action: () => {
          this.performRemoveSelected(ids).catch((err: BusinessError) => {
            noteFailure('CloudAudioSheet', 'remove selected', err);
          });
        }
      }
    });
  }

  private async performRemoveSelected(ids: string[]): Promise<void> {
    this.busy = true;
    try {
      const ok: boolean = await this.vm.cloudAudio.removeCloudAudioForSongs(ids);
      if (ok) {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_remove_done'), TOAST_DEFAULT_MS);
        this.selectedIds = [];
        await this.refresh();
        this.onChanged();
      } else {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_remove_failed'), TOAST_ERROR_MS);
      }
    } finally {
      this.busy = false;
      this.flushPendingRefresh();
    }
  }

  @Builder
  EntryRow(entry: CloudAudioEntry) {
    Row({ space: 12 }) {
      Checkbox({ name: entry.songKey })
        .select(this.isSelected(entry.songId))
        .selectedColor(Theme.ACCENT)
        .unselectedColor(Theme.TEXT_3)
        .shape(CheckBoxShape.CIRCLE)
        .width(Theme.CHECK_SIZE)
        .height(Theme.CHECK_SIZE)
        .hitTestBehavior(HitTestMode.None)

      this.EntryCover(entry)

      Column({ space: 2 }) {
        Text(I18n.displaySongTitle(entry.title))
          .width('100%')
          .fontSize(Theme.F_LIST_TITLE)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(I18n.displayArtist(entry.artist))
          .width('100%')
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(entry.uploaded
          ? I18n.t('cloud_audio_uploaded', formatBytes(entry.sizeBytes))
          : I18n.t('cloud_audio_not_uploaded', formatBytes(entry.sizeBytes)))
          .width('100%')
          .fontSize(Theme.F_AUX)
          .fontColor(entry.uploaded ? Theme.ACCENT : Theme.TEXT_3)
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height(Theme.ROW_TWO_LINE)
    .padding({ left: 8, right: 8 })
    .borderRadius(Theme.R_THUMB)
    .backgroundColor(this.isSelected(entry.songId) ? Theme.WHITE_05 : Color.Transparent)
    .onClick(() => {
      this.toggle(entry.songId);
    })
  }

  @Builder
  HeaderTrailing() {
    if (this.entries.length > 0) {
      Button({ type: ButtonType.Capsule, stateEffect: true }) {
        Text(I18n.t(this.allSelected() ? 'cloud_audio_unselect_all' : 'cloud_audio_select_all'))
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_2)
      }
      .height(32)
      .padding({ left: 12, right: 12 })
      .backgroundColor(Theme.WHITE_05)
      .enabled(!this.busy)
      .onClick(() => {
        this.toggleSelectAll();
      })
    }
  }

  @Builder
  ActionBar() {
    Row({ space: CLOUD_AUDIO_ACTION_GAP }) {
      Text(I18n.t('cloud_audio_selected_count', this.selectedIds.length))
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)
        .layoutWeight(1)
        .maxLines(1)

      Button({ type: ButtonType.Normal, stateEffect: true }) {
        Icon({ name: 'upload', iconSize: 20, color: Theme.ON_ACCENT, strokeWidth: 1.8 })
      }
      .width(40)
      .height(40)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.ACCENT)
      .enabled(this.uploadableIds().length > 0 && !this.busy)
      .opacity(this.uploadableIds().length > 0 && !this.busy ? 1 : 0.45)
      .accessibilityText(I18n.t('cloud_audio_upload_selected'))
      .onClick(() => {
        this.uploadSelected().catch((err: BusinessError) => {
          noteFailure('CloudAudioSheet', 'upload selected', err);
        });
      })

      Button({ type: ButtonType.Normal, stateEffect: true }) {
        Icon({ name: 'download', iconSize: 20, color: Theme.ACCENT, strokeWidth: 1.8 })
      }
      .width(40)
      .height(40)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.WHITE_05)
      .enabled(this.downloadableIds().length > 0 && !this.busy)
      .opacity(this.downloadableIds().length > 0 && !this.busy ? 1 : 0.45)
      .accessibilityText(I18n.t('cloud_audio_download_selected'))
      .onClick(() => {
        this.downloadSelected().catch((err: BusinessError) => {
          noteFailure('CloudAudioSheet', 'download selected', err);
        });
      })

      Button({ type: ButtonType.Normal, stateEffect: true }) {
        Icon({ name: 'trash', iconSize: 20, color: Theme.DANGER, strokeWidth: 1.8 })
      }
      .width(40)
      .height(40)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.WHITE_05)
      .enabled(this.removableIds().length > 0 && !this.busy)
      .opacity(this.removableIds().length > 0 && !this.busy ? 1 : 0.45)
      .accessibilityText(I18n.t('cloud_audio_remove_selected'))
      .onClick(() => {
        this.removeSelected();
      })
    }
    .width('100%')
    .height(48)
  }

  build() {
    Column() {
      SheetHeader({
        title: $r('app.string.cloud_audio_title'),
        subtitle: I18n.t('cloud_audio_usage', this.vm.cloudAudioCount,
          formatBytes(this.vm.cloudAudioBytes)),
        bottomGap: SHEET_HEADER_BOTTOM_GAP_LARGE,
        showBack: this.showBack,
        showClose: !this.showBack,
        onBack: () => {
          this.onClose();
        },
        onClose: () => {
          this.onClose();
        },
        trailing: (): void => {
          this.HeaderTrailing()
        }
      })

      if (this.loading) {
        Column() {
          LoadingProgress()
            .width(24)
            .height(24)
            .color(Theme.ACCENT)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.entries.length === 0) {
        EmptyStateView({
          title: I18n.t('cloud_audio_empty'),
          compact: true,
          fill: true,
          showIcon: false,
          gap: 0,
          titleColor: Theme.TEXT_2
        })
      } else {
        Grid() {
          LazyForEach(this.entrySource, (entry: CloudAudioEntry) => {
            GridItem() {
              this.EntryRow(entry)
            }
          }, (entry: CloudAudioEntry) => `${entry.songKey}-${entry.uploaded}-${this.languageVersion}`)
        }
        .columnsTemplate(this.columnsTemplate())
        .columnsGap(CLOUD_AUDIO_GRID_GAP)
        .rowsGap(CLOUD_AUDIO_ROW_GAP)
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(SURFACE_FADE_LENGTH) })
      }

      this.ActionBar()
    }
    .width('100%')
    .height('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_TOP_PADDING,
      bottom: this.bottomInset
    })
  }
}
