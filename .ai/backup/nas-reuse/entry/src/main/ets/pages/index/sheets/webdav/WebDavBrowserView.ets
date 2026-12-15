import { BusinessError } from '@kit.BasicServicesKit';
import { noteFailure } from '../../../../common/SafeTask';
import { Theme } from '../../../../common/Theme';
import { I18n } from '../../../../common/I18n';
import { Icon } from '../../../../common/Icons';
import { formatBytes } from '../../../../model/Song';
import { WebDavEntry } from '../../../../model/WebDavConnection';
import { WebDavBrowserItem } from '../../../../model/WebDavBrowserItem';
import {
  WebDavImportController,
  WebDavImportPhase
} from '../../../../service/webdav/WebDavImportController';
import { WebDavFolderSyncController } from '../../../../service/webdav/WebDavFolderSyncController';
import { EmptyStateView } from '../../../../components/EmptyStateView';
import { CoverArt } from '../../../../components/CoverArt';
import { ListSurface } from '../../../../components/ListSurface';
import { webDavErrorText } from './WebDavUi';

const ROW_HEIGHT: number = 64;
const ROW_SIDE_PADDING: number = 8;
const CHECK_SIZE: number = 22;
const COVER_SIZE: number = 44;
const COVER_RADIUS: number = 8;
const BOTTOM_BAR_GAP: number = 10;

@ComponentV2
export struct WebDavBrowserView {
  @Require @Param controller: WebDavImportController;
  @Require @Param sync: WebDavFolderSyncController;
  @Param languageVersion: number = 0;
  @Param readOnly: boolean = false;
  @Local private refreshing: boolean = false;

  private async refresh(): Promise<void> {
    if (this.refreshing) {
      return;
    }
    this.refreshing = true;
    try {
      await this.controller.refreshCurrentPath();
    } finally {
      this.refreshing = false;
    }
  }

  private fileCount(): number {
    let count: number = 0;
    for (let i = 0; i < this.controller.entries.length; i++) {
      if (!this.controller.entries[i].entry.isDirectory) {
        count++;
      }
    }
    return count;
  }

  private percent(): number {
    if (this.controller.progressBytesTotal <= 0) {
      return 0;
    }
    return Math.min(100, Math.floor(this.controller.progressBytes * 100 / this.controller.progressBytesTotal));
  }

  @Builder
  PathRow() {
    Row({ space: 8 }) {
      Icon({
        name: 'folder',
        iconSize: 18,
        color: Theme.TEXT_3,
        strokeWidth: Theme.ICON_STROKE_THIN
      })
      Text(this.controller.currentPath)
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_2)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.controller.phase === WebDavImportPhase.LISTING) {
        LoadingProgress()
          .width(Theme.SPINNER_SIZE_SMALL)
          .height(Theme.SPINNER_SIZE_SMALL)
          .color(Theme.ACCENT)
      }
      if (!this.readOnly) {
        if (this.controller.selectedCount() === 0 && !this.sync.syncing) {
          Text($r('app.string.webdav_sync_this_folder'))
            .fontSize(Theme.F_AUX)
            .fontColor(Theme.ACCENT)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityLevel('yes')
            .onClick(() => {
              this.sync.addFolder(this.controller.activeConnectionId, this.controller.currentPath)
                .catch((err: BusinessError) => {
                  noteFailure('WebDavBrowserView', 'add sync folder', err);
                });
            })
        }
        if (this.controller.selectedCount() > 0) {
          Text($r('app.string.webdav_clear_selection'))
            .fontSize(Theme.F_AUX)
            .fontColor(Theme.ACCENT)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityLevel('yes')
            .onClick(() => {
              this.controller.clearSelection();
            })
        } else if (this.fileCount() > 0) {
          Text($r('app.string.webdav_select_all'))
            .fontSize(Theme.F_AUX)
            .fontColor(Theme.ACCENT)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityLevel('yes')
            .onClick(() => {
              this.controller.selectAll();
            })
        }
      }
    }
    .width('100%')
    .height(40)
  }

  @Builder
  ErrorBanner() {
    if (this.controller.errorKind !== undefined) {
      Column({ space: 4 }) {
        Text(webDavErrorText(this.controller.errorKind))
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.DANGER)
          .width('100%')
        if (this.controller.errorDetail.length > 0) {
          Text(I18n.t('webdav_error_detail', this.controller.errorDetail))
            .fontSize(Theme.F_AUX)
            .fontColor(Theme.TEXT_3)
            .maxLines(2)
            .width('100%')
        }
      }
      .width('100%')
      .padding(12)
      .backgroundColor(Theme.WHITE_05)
      .borderRadius(Theme.R_ROW)
    }
  }

  @Builder
  ActionBar() {
    Row({ space: 12 }) {
      Text(I18n.t('webdav_selected', this.controller.selectedCount()))
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_2)
        .layoutWeight(1)
      Row() {
        Text($r('app.string.webdav_download_import'))
          .fontSize(Theme.F_SECONDARY)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.ON_ACCENT)
      }
      .height(42)
      .padding({ left: 20, right: 20 })
      .borderRadius(Theme.R_FULL)
      .backgroundColor(this.controller.selectedCount() > 0 ? Theme.ACCENT : Theme.WHITE_08)
      .opacity(this.controller.selectedCount() > 0 ? 1 : 0.5)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityLevel('yes')
      .enabled(this.controller.selectedCount() > 0)
      .onClick(() => {
        this.controller.downloadAndImport().catch(() => { // silent-ok: 下载失败已在面板内展示错误
        });
      })
    }
    .width('100%')
    .height(56)
  }

  @Builder
  DownloadingBar() {
    Column({ space: BOTTOM_BAR_GAP }) {
      Row({ space: 8 }) {
        Text(I18n.t('webdav_downloading', this.controller.currentName))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(`${this.controller.progressDone}/${this.controller.progressTotal}`)
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
      }
      .width('100%')

      Progress({
        value: this.controller.progressBytes,
        total: this.controller.progressBytesTotal > 0 ? this.controller.progressBytesTotal : 1,
        type: ProgressType.Linear
      })
        .width('100%')
        .height(4)
        .color(Theme.ACCENT)
        .backgroundColor(Theme.WHITE_08)

      Row({ space: 12 }) {
        Text(`${this.percent()}%`)
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .layoutWeight(1)
        Text($r('app.string.webdav_cancel_download'))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.DANGER)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityLevel('yes')
          .onClick(() => {
            this.controller.cancelDownload();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
  }

  @Builder
  ImportingBar() {
    Row({ space: 10 }) {
      LoadingProgress()
        .width(Theme.SPINNER_SIZE_SMALL)
        .height(Theme.SPINNER_SIZE_SMALL)
        .color(Theme.ACCENT)
      Text($r('app.string.webdav_importing'))
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_2)
    }
    .width('100%')
    .height(56)
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Column({ space: 8 }) {
      this.PathRow()
      this.ErrorBanner()
      if (this.controller.entries.length === 0) {
        if (this.controller.phase !== WebDavImportPhase.LISTING) {
          EmptyStateView({
            iconName: 'music',
            title: I18n.t('webdav_empty_folder'),
            compact: true,
            fill: false,
            topPadding: 48
          })
        }
      } else {
        Column() {
          ListSurface({
            pullToRefresh: true,
            refreshing: this.refreshing,
            paddingLeft: 0,
            paddingRight: 0,
            contentEndOffset: 0,
            space: 4,
            onRefresh: () => {
              this.refresh().catch(() => { // silent-ok: 目录刷新失败已在面板内展示错误
              });
            }
          }) {
            ForEach(this.controller.entries, (item: WebDavBrowserItem) => {
              ListItem() {
                WebDavEntryRow({
                  item: item,
                  readOnly: this.readOnly,
                  onOpenDirectory: (entry: WebDavEntry): void => {
                    this.controller.enter(entry).catch(() => { // silent-ok: 目录读取失败已在面板内展示错误
                    });
                  },
                  onToggle: (target: WebDavBrowserItem): void => {
                    this.controller.toggleSelect(target);
                  }
                })
              }
            }, (item: WebDavBrowserItem) => `${item.entry.path}-${this.languageVersion}`)
          }
        }
        .width('100%')
        .layoutWeight(1)
      }

      if (!this.readOnly) {
        if (this.controller.phase === WebDavImportPhase.DOWNLOADING) {
          this.DownloadingBar()
        } else if (this.controller.phase === WebDavImportPhase.IMPORTING) {
          this.ImportingBar()
        } else {
          this.ActionBar()
        }
      }
    }
    .width('100%')
    .layoutWeight(1)
  }
}

@ComponentV2
struct WebDavEntryRow {
  @Require @Param item: WebDavBrowserItem;
  @Param readOnly: boolean = false;
  @Event onOpenDirectory: (entry: WebDavEntry) => void = () => {};
  @Event onToggle: (item: WebDavBrowserItem) => void = () => {};

  @Builder
  Cover() {
    if (this.item.entry.isDirectory) {
      Stack() {
        Icon({
          name: 'folder',
          iconSize: Theme.ACTION_ICON,
          color: Theme.TEXT_2,
          strokeWidth: Theme.ICON_STROKE_THIN
        })
      }
      .width(COVER_SIZE)
      .height(COVER_SIZE)
      .borderRadius(COVER_RADIUS)
      .backgroundColor(Color.Transparent)
    } else {
      CoverArt({
        path: '',
        dimension: COVER_SIZE,
        radius: COVER_RADIUS,
        showBorder: false,
        revealAnimation: false
      })
    }
  }

  @Builder
  CheckMark() {
    Stack() {
      if (this.item.selected) {
        Icon({
          name: 'check',
          iconSize: 14,
          color: Theme.ON_ACCENT,
          strokeWidth: Theme.ICON_STROKE_DEFAULT
        })
      }
    }
    .width(CHECK_SIZE)
    .height(CHECK_SIZE)
    .borderRadius(CHECK_SIZE / 2)
    .backgroundColor(this.item.selected ? Theme.ACCENT : Color.Transparent)
    .border({
      width: this.item.selected ? 0 : Theme.HAIRLINE_WIDTH,
      color: Theme.STROKE,
      radius: CHECK_SIZE / 2
    })
    .accessibilityLevel('no')
  }

  build() {
    Row({ space: 12 }) {
      this.Cover()

      Column({ space: 3 }) {
        Text(this.item.entry.name)
          .fontSize(Theme.F_LIST_TITLE)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (!this.item.entry.isDirectory && this.item.entry.size > 0) {
          Text(formatBytes(this.item.entry.size))
            .fontSize(Theme.F_AUX)
            .fontColor(Theme.TEXT_3)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.item.entry.isDirectory) {
        Icon({
          name: 'chevron-right',
          iconSize: 18,
          color: Theme.TEXT_3,
          strokeWidth: Theme.ICON_STROKE_THIN
        })
      } else if (!this.readOnly) {
        this.CheckMark()
      }
    }
    .width('100%')
    .height(ROW_HEIGHT)
    .padding({ left: ROW_SIDE_PADDING, right: ROW_SIDE_PADDING })
    .borderRadius(Theme.R_ROW)
    .backgroundColor(!this.readOnly && this.item.selected ? Theme.ACCENT_LT_GLOW : Color.Transparent)
    .accessibilityGroup(true)
    .accessibilityText(this.item.entry.name)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel(this.item.entry.isDirectory || !this.readOnly ? 'yes' : 'no')
    .onClick(() => {
      if (this.item.entry.isDirectory) {
        this.onOpenDirectory(this.item.entry);
      } else if (!this.readOnly) {
        this.onToggle(this.item);
      }
    })
  }
}
