import { LengthMetrics } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { Theme } from '../../../common/Theme';
import { I18n } from '../../../common/I18n';
import { showAppToast } from '../../../common/Toast';
import { showConfirmDialog } from '../../../common/Dialog';
import { noteFailure } from '../../../common/BackgroundFailure';
import { Logger } from '../../../common/Logger';
import { CLOUD_AUDIO_REFRESH_THROTTLE_MS } from '../../../common/CloudSyncTiming';
import { TOAST_DEFAULT_MS, TOAST_ERROR_MS, TOAST_LONG_MS } from '../../../common/UiTiming';
import { Debouncer } from '../../../common/Debouncer';
import { SEARCH_DEBOUNCE_MS, SEARCH_FOCUS_DELAY_MS } from '../../../common/SearchTiming';
import { formatBytes } from '../../../model/Song';
import {
  CloudAudioEntry, filterCloudAudioEntriesByQuery, filterUploadedCloudAudioEntries
} from '../../../model/CloudAudioEntry';
import { CloudAudioActionResult } from '../../../model/CloudAudioActionResult';
import { AppUiState } from '../../../viewmodel/AppUiState';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { CoverArt } from '../../../components/CoverArt';
import { Icon } from '../../../common/Icons';
import { SheetPadPreset, SheetScaffold } from '../../../components/SheetScaffold';
import { SearchField } from '../../../components/SearchField';
import { TapButton } from '../../../components/TapButton';
import { EmptyStateView } from '../../../components/EmptyStateView';
import {
  HEADER_CONTROL_SIZE, SEARCH_CANCEL_LEADING_PADDING, SEARCH_CANCEL_TRAILING_PADDING, SEARCH_ROW_GAP,
  SEARCH_TRANSLATE_OFFSET
} from '../../../common/library/LibraryConstants';
import {
  SHEET_HEADER_BOTTOM_GAP_LARGE, SURFACE_FADE_LENGTH
} from '../../../common/LayoutConstants';

const CLOUD_AUDIO_ROW_GAP: number = 4;
const CLOUD_AUDIO_ACTION_GAP: number = 12;
const CLOUD_AUDIO_GRID_GAP: number = 8;
const CLOUD_AUDIO_TWO_COLUMN_MIN_WIDTH: number = 440;
const CLOUD_AUDIO_THREE_COLUMN_MIN_WIDTH: number = 760;
const CLOUD_AUDIO_HEADER_ACTION_GAP: number = 8;
const CLOUD_AUDIO_SEARCH_INPUT_ID: string = 'cloudAudioSearchInput';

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
  @Local private downloadableCountValue: number = 0;
  @Local private removableCountValue: number = 0;
  @Local private loading: boolean = true;
  @Local private busy: boolean = false;
  @Local private showSearchBar: boolean = false;
  @Local private searchText: string = '';
  @Local private visibleEntries: CloudAudioEntry[] = [];
  private appliedQuery: string = '';
  private searchDebouncer: Debouncer = new Debouncer(SEARCH_DEBOUNCE_MS);
  private searchFocusTimer: number = -1;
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
    this.searchDebouncer.cancel();
    this.clearSearchFocusTimer();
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
        const synced: boolean = await this.vm.cloudLibrary.syncAndReloadCloudAudioManagement();
        if (!synced) {
          showAppToast(this.getUIContext(), I18n.t('cloud_sync_incomplete'), TOAST_LONG_MS);
        }
      }
      const all: CloudAudioEntry[] = await this.vm.cloudAudio.getCloudAudioEntries();
      this.entries = filterUploadedCloudAudioEntries(all);
      if (this.entries.length === 0) {
        this.resetSearchForEmptyEntries();
      }
      this.applyFilter();
      await this.vm.cloudLibrary.refreshCloudAudioUsage();
      this.pruneSelection();
      this.syncSelectionDerived();
      Logger.info('CloudAudioSheet',
        `refreshed entries=${this.entries.length} visible=${this.visibleEntries.length}`);
    } finally {
      this.refreshing = false;
      if (!silent) {
        this.loading = false;
      }
      this.flushPendingRefresh();
    }
  }

  private applyFilter(): void {
    this.visibleEntries = filterCloudAudioEntriesByQuery(this.entries, this.appliedQuery);
    this.entrySource.setItems(this.visibleEntries);
  }

  private resetSearchForEmptyEntries(): void {
    this.clearSearchFocusTimer();
    this.searchDebouncer.cancel();
    this.showSearchBar = false;
    this.searchText = '';
    this.appliedQuery = '';
  }

  private openSearch(): void {
    if (this.loading || this.entries.length === 0 || this.showSearchBar) {
      return;
    }
    this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.showSearchBar = true;
    });
    this.scheduleSearchFocus();
  }

  private scheduleSearchFocus(): void {
    this.clearSearchFocusTimer();
    this.searchFocusTimer = setTimeout(() => {
      this.searchFocusTimer = -1;
      if (this.disposed || !this.showSearchBar) {
        return;
      }
      try {
        this.getUIContext().getFocusController().requestFocus(CLOUD_AUDIO_SEARCH_INPUT_ID);
      } catch (err) { // silent-ok: 搜索框在延迟聚焦前已收起或面板已销毁
      }
    }, SEARCH_FOCUS_DELAY_MS);
  }

  private clearSearchFocusTimer(): void {
    if (this.searchFocusTimer >= 0) {
      clearTimeout(this.searchFocusTimer);
      this.searchFocusTimer = -1;
    }
  }

  private closeSearch(): void {
    this.clearSearchFocusTimer();
    this.searchDebouncer.cancel();
    this.getUIContext().getFocusController().clearFocus();
    this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.showSearchBar = false;
    });
    this.searchText = '';
    if (this.appliedQuery.length > 0) {
      this.appliedQuery = '';
      this.applyFilter();
    }
  }

  private clearSearchInput(): void {
    this.searchDebouncer.cancel();
    this.searchText = '';
    if (this.appliedQuery.length > 0) {
      this.appliedQuery = '';
      this.applyFilter();
    }
  }

  private onSearchValueChange(value: string): void {
    this.searchText = value;
    this.searchDebouncer.schedule(() => {
      const next: string = this.searchText.trim();
      if (next === this.appliedQuery) {
        return;
      }
      this.appliedQuery = next;
      this.applyFilter();
    });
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
  private setSelection(ids: string[]): void {
    this.selectedIds = ids;
    this.syncSelectionDerived();
    if (this.visibleEntries.length > 0) {
      this.entrySource.notifyRange(0, this.visibleEntries.length - 1);
    }
  }

  private syncSelectionDerived(): void {
    let downloadable: number = 0;
    let removable: number = 0;
    for (let i = 0; i < this.entries.length; i++) {
      const entry: CloudAudioEntry = this.entries[i];
      if (this.selectedIds.indexOf(entry.songId) < 0 || !entry.uploaded) {
        continue;
      }
      removable++;
      if (entry.cloudOnly) {
        downloadable++;
      }
    }
    this.removableCountValue = removable;
    this.downloadableCountValue = downloadable;
  }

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
      this.setSelection(next);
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
      this.appState.isCloudAudioDownloading(entry.songId);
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
      this.setSelection(this.selectedIds.filter((id: string) => id !== songId));
    } else {
      this.setSelection(this.selectedIds.concat([songId]));
    }
  }

  private allSelected(): boolean {
    if (this.visibleEntries.length === 0) {
      return false;
    }
    for (let i = 0; i < this.visibleEntries.length; i++) {
      if (!this.isSelected(this.visibleEntries[i].songId)) {
        return false;
      }
    }
    return true;
  }

  private toggleSelectAll(): void {
    if (this.busy) {
      return;
    }
    if (this.allSelected()) {
      const visible: Set<string> = new Set<string>();
      for (let i = 0; i < this.visibleEntries.length; i++) {
        visible.add(this.visibleEntries[i].songId);
      }
      this.setSelection(this.selectedIds.filter((id: string): boolean => !visible.has(id)));
      return;
    }
    const ids: string[] = this.selectedIds.slice();
    for (let i = 0; i < this.visibleEntries.length; i++) {
      const id: string = this.visibleEntries[i].songId;
      if (ids.indexOf(id) < 0) {
        ids.push(id);
      }
    }
    this.setSelection(ids);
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
    showConfirmDialog(this.getUIContext(), {
      title: I18n.t('cloud_audio_remove_selected'),
      message: I18n.t('cloud_audio_remove_confirm'),
      confirmLabel: I18n.t('clear'),
      cancelLabel: I18n.t('cancel'),
      onConfirm: () => {
        this.performRemoveSelected(ids).catch((err: BusinessError) => {
          noteFailure('CloudAudioSheet', 'remove selected', err);
        });
      }
    });
  }

  private async performRemoveSelected(ids: string[]): Promise<void> {
    this.busy = true;
    try {
      const ok: boolean = await this.vm.cloudAudio.removeCloudAudioForSongs(ids);
      if (ok) {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_remove_done'), TOAST_DEFAULT_MS);
        this.setSelection([]);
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
        Text(I18n.t('cloud_audio_uploaded', formatBytes(entry.sizeBytes)))
          .width('100%')
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.ACCENT)
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Checkbox({ name: entry.songKey })
        .select(this.isSelected(entry.songId))
        .selectedColor(Theme.ACCENT)
        .unselectedColor(Theme.TEXT_3)
        .shape(CheckBoxShape.CIRCLE)
        .width(Theme.CHECK_SIZE)
        .height(Theme.CHECK_SIZE)
        .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height(Theme.ROW_TWO_LINE)
    .padding({ left: 8, right: 8 })
    .borderRadius(Theme.R_THUMB)
    .onClick(() => {
      this.toggle(entry.songId);
    })
  }

  @Builder
  HeaderTrailing() {
    if (this.entries.length > 0) {
      Row({ space: CLOUD_AUDIO_HEADER_ACTION_GAP }) {
        if (!this.showSearchBar && !this.loading) {
          TapButton({
            iconName: 'search',
            hitSize: Theme.HIT_SIZE,
            bg: Theme.WHITE_08,
            iconSize: Theme.ICON_SIZE_SMALL,
            color: Theme.TEXT_2,
            accessibilityLabel: I18n.t('search_a11y'),
            onTap: () => {
              this.openSearch();
            }
          })
        }
        if (this.visibleEntries.length > 0) {
          TapButton({
            iconName: 'select-all',
            hitSize: Theme.HIT_SIZE,
            bg: Theme.WHITE_08,
            iconSize: Theme.ICON_SIZE_SMALL,
            color: Theme.TEXT_2,
            disabled: this.busy,
            accessibilityLabel: I18n.t(this.allSelected()
              ? 'cloud_audio_unselect_all' : 'cloud_audio_select_all'),
            onTap: () => {
              this.toggleSelectAll();
            }
          })
        }
      }
    }
  }

  @Builder
  SearchHeader() {
    Row({ space: SEARCH_ROW_GAP }) {
      SearchField({
        value: this.searchText,
        inputId: CLOUD_AUDIO_SEARCH_INPUT_ID,
        placeholder: I18n.t('cloud_audio_search_placeholder'),
        onValueChange: (value: string) => {
          this.onSearchValueChange(value);
        }
      })
        .layoutWeight(1)

      Button({ type: ButtonType.Normal, stateEffect: true }) {
        Text($r('app.string.cancel'))
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_2)
      }
      .padding({ left: SEARCH_CANCEL_LEADING_PADDING, right: SEARCH_CANCEL_TRAILING_PADDING })
      .backgroundColor(Color.Transparent)
      .accessibilityText($r('app.string.cancel'))
      .accessibilityLevel('yes')
      .onClick(() => {
        this.closeSearch();
      })
    }
    .width('100%')
    .height(HEADER_CONTROL_SIZE)
    .alignItems(VerticalAlign.Center)
    .margin({ bottom: SHEET_HEADER_BOTTOM_GAP_LARGE })
    .transition(TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: -SEARCH_TRANSLATE_OFFSET }))
      .animation({ duration: Theme.D_TRANSITION, curve: Theme.EASE }))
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
        Icon({ name: 'download', iconSize: 20, color: Theme.ACCENT, strokeWidth: 1.8 })
      }
      .width(40)
      .height(40)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.WHITE_05)
      .enabled(this.downloadableCountValue > 0 && !this.busy)
      .opacity(this.downloadableCountValue > 0 && !this.busy ? 1 : 0.45)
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
      .enabled(this.removableCountValue > 0 && !this.busy)
      .opacity(this.removableCountValue > 0 && !this.busy ? 1 : 0.45)
      .accessibilityText(I18n.t('cloud_audio_remove_selected'))
      .onClick(() => {
        this.removeSelected();
      })
    }
    .width('100%')
    .height(48)
  }

  @Builder
  CloudAudioContent() {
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
      if (this.visibleEntries.length === 0) {
        EmptyStateView({
          iconName: 'search',
          title: I18n.t('no_matching_songs'),
          actionLabel: I18n.t('clear_search'),
          compact: true,
          fill: true,
          onAction: () => {
            this.clearSearchInput();
          }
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
    }

    this.ActionBar()
  }

  build() {
    SheetScaffold({
      headerTitle: $r('app.string.cloud_audio_title'),
      headerSubtitle: I18n.t('cloud_audio_usage', this.vm.cloudAudioCount,
        formatBytes(this.vm.cloudAudioBytes)),
      titleMarquee: true,
      headerBottomGap: SHEET_HEADER_BOTTOM_GAP_LARGE,
      showBack: this.showBack,
      showClose: !this.showBack,
      padPreset: SheetPadPreset.COMPACT,
      fillHeight: true,
      bottomInset: this.bottomInset,
      onBack: () => {
        this.onClose();
      },
      onClose: () => {
        this.onClose();
      },
      customHeaderActive: this.showSearchBar,
      customHeader: (): void => {
        this.SearchHeader()
      },
      trailing: (): void => {
        this.HeaderTrailing()
      },
      content: (): void => {
        this.CloudAudioContent()
      }
    })
  }
}
