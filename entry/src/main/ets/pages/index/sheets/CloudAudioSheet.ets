import { LengthMetrics } from '@kit.ArkUI';
import { Theme } from '../../../common/Theme';
import { I18n } from '../../../common/I18n';
import { showAppToast } from '../../../common/Toast';
import { TOAST_DEFAULT_MS, TOAST_ERROR_MS } from '../../../common/Timing';
import { formatBytes } from '../../../model/Song';
import { CloudAudioEntry, CloudAudioUsage } from '../../../model/CloudAudioEntry';
import { CloudAudioActionResult } from '../../../model/CloudAudioActionResult';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { CoverArt } from '../../../components/CoverArt';
import { Icon } from '../../../common/Icons';
import { SheetHeader } from '../../../components/SheetHeader';
import { SURFACE_FADE_LENGTH } from '../../../common/LayoutConstants';
import { SHEET_HEADER_BOTTOM_GAP_LARGE, SHEET_SIDE_PADDING, SHEET_TOP_PADDING } from '../LibraryConstants';

const CLOUD_AUDIO_ROW_GAP: number = 4;
const CLOUD_AUDIO_ACTION_GAP: number = 12;
const CLOUD_AUDIO_GRID_GAP: number = 8;
const CLOUD_AUDIO_TWO_COLUMN_MIN_WIDTH: number = 440;
const CLOUD_AUDIO_THREE_COLUMN_MIN_WIDTH: number = 760;

@Component
export struct CloudAudioSheet {
  @ObjectLink vm: PlayerViewModel;
  @Prop listHeight: number = 300;
  @Prop languageVersion: number = 0;
  @Prop landscape: boolean = false;
  onClose: () => void = () => {};
  onChanged: () => void = () => {};
  @State private entries: CloudAudioEntry[] = [];
  @State private usage: CloudAudioUsage = new CloudAudioUsage();
  @State private selectedIds: string[] = [];
  @State private loading: boolean = true;
  @State private busy: boolean = false;
  @State private listWidth: number = 0;
  @StorageProp('cloudAudioCount') @Watch('onCloudAudioUsageChanged') private cloudAudioCountMirror: number = 0;
  @StorageProp('cloudAudioBytes') @Watch('onCloudAudioUsageChanged') private cloudAudioBytesMirror: number = 0;
  @StorageProp('coverVersion') @Watch('onCloudAudioUsageChanged') private coverVersionMirror: number = 0;
  private entrySource: ArrayDataSource<CloudAudioEntry> = new ArrayDataSource<CloudAudioEntry>();
  private usageRefreshTimer: number = -1;

  aboutToAppear(): void {
    this.refresh(true).catch(() => {
    });
  }

  aboutToDisappear(): void {
    if (this.usageRefreshTimer >= 0) {
      clearTimeout(this.usageRefreshTimer);
      this.usageRefreshTimer = -1;
    }
  }

  private columnCount(): number {
    if (!this.landscape) {
      return 1;
    }
    if (this.listWidth > 0 && this.listWidth < CLOUD_AUDIO_TWO_COLUMN_MIN_WIDTH) {
      return 1;
    }
    if (this.listWidth >= CLOUD_AUDIO_THREE_COLUMN_MIN_WIDTH) {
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

  private async refresh(syncFirst: boolean = false, silent: boolean = false): Promise<void> {
    if (!silent) {
      this.loading = true;
    }
    try {
      if (syncFirst) {
        await this.vm.cloudLibrary.pullCloudAudioFromCloud();
      }
      this.entries = await this.vm.cloudAudio.getCloudAudioEntries();
      this.entrySource.setItems(this.entries);
      this.usage = await this.vm.cloudAudio.getCloudAudioUsage();
      this.pruneSelection();
    } finally {
      if (!silent) {
        this.loading = false;
      }
    }
  }

  /** 云端音频行变化（同步/他端上传清理）时节流静默刷新，避免打断当前操作。 */
  private onCloudAudioUsageChanged(): void {
    if (this.usageRefreshTimer >= 0) {
      return;
    }
    this.usageRefreshTimer = setTimeout(() => {
      this.usageRefreshTimer = -1;
      if (this.loading || this.busy) {
        return;
      }
      this.refresh(false, true).catch(() => {
      });
    }, 300);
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
        version: this.coverVersionMirror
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
      } else {
        showAppToast(this.getUIContext(), I18n.t('cloud_audio_download_failed'), TOAST_ERROR_MS);
      }
    } finally {
      this.busy = false;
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
          this.performRemoveSelected(ids).catch(() => {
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
        this.uploadSelected().catch(() => {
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
        this.downloadSelected().catch(() => {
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
        subtitle: I18n.t('cloud_audio_usage', this.usage.count, formatBytes(this.usage.bytes)),
        bottomGap: SHEET_HEADER_BOTTOM_GAP_LARGE,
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
        .height(this.listHeight)
        .justifyContent(FlexAlign.Center)
      } else if (this.entries.length === 0) {
        Column() {
          Text(I18n.t('cloud_audio_empty'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_2)
        }
        .width('100%')
        .height(this.listHeight)
        .justifyContent(FlexAlign.Center)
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
        .height(this.listHeight)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(SURFACE_FADE_LENGTH) })
        .onAreaChange((oldValue: Area, newValue: Area) => {
          const width: number = Number(newValue.width);
          if (width > 0 && Math.abs(width - this.listWidth) > 0.5) {
            this.listWidth = width;
          }
        })
      }

      this.ActionBar()
    }
    .width('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_TOP_PADDING,
      bottom: 0
    })
  }
}
