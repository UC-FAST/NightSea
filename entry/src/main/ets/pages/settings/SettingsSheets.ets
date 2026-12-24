import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../../common/I18n';
import { Theme } from '../../common/Theme';
import { noteFailure } from '../../common/BackgroundFailure';
import { Icon } from '../../common/Icons';
import { showAppToast } from '../../common/Toast';
import { TOAST_DEFAULT_MS } from '../../common/UiTiming';
import { Song } from '../../model/Song';
import { AppUiState } from '../../viewmodel/AppUiState';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { SheetScaffold, SheetPadPreset } from '../../components/SheetScaffold';
import { SheetHeader } from '../../components/SheetHeader';
import { VisualLevel } from '../../common/VisualLevel';
import { SongActionRow } from '../../components/SongActionRow';
import { EmptyStateView } from '../../components/EmptyStateView';
import { CloudAudioSheet } from '../index/sheets/CloudAudioSheet';
import { MusicFolderService } from '../../service/MusicFolderService';
import { NasImportController } from '../../service/nas/NasImportController';
import { NasImportView } from '../../service/nas/NasImportSession';
import { NasConnectionManagerView } from '../index/sheets/nas/NasConnectionManagerView';
import {
  SHEET_HEADER_BOTTOM_GAP_LARGE, SHEET_SIDE_PADDING, SHEET_TOP_PADDING
} from '../../common/LayoutConstants';
import { DISABLED_ACTION_OPACITY } from '../../common/library/LibraryConstants';
import { countSongsByFolderKey } from '../../common/FolderSongCounts';
import { showConfirmDialog } from '../../common/Dialog';

const BLOCK_LIST_GAP: number = 4;
const ROW_SIDE_PADDING: number = 12;
const SETTINGS_SHEET_BOTTOM_PADDING: number = 12;
const AUTO_SYNC_ROW_HEIGHT: number = 36;
const FOLDER_LIST_GAP: number = 12;
const FOLDER_CARD_PADDING: number = 16;
const FOLDER_ICON_BOX: number = 40;
const FOLDER_ICON_SIZE: number = 22;
const FOLDER_ICON_GAP: number = 12;
const FOLDER_META_GAP: number = 2;
const FOLDER_ACTION_GAP: number = 4;
const FOLDER_OVERVIEW_HEIGHT: number = 40;
const FOLDER_ACTION_TEXT_PADDING: number = 8;
const FOLDER_CONTENT_GAP: number = 12;
const FOLDER_DIVIDER_GAP: number = 12;
const META_SEPARATOR: string = ' · ';
/** NAS 面板悬浮页头渐变模糊参数，与设置主页一致。 */
const NAS_HEADER_BLUR_FALLBACK_FRACTION: number = 0.12;
const NAS_HEADER_BLUR_MIN_FRACTION: number = 0.02;
const NAS_HEADER_BLUR_MAX_FRACTION: number = 0.9;
const NAS_HEADER_BLUR_MID_RATIO: number = 0.55;
const NAS_HEADER_BLUR_MID_DEGREE: number = 0.55;
const NAS_FORM_BOTTOM_PADDING: number = 16;

/** 云端音频管理面板。 */
@ComponentV2
export struct SettingsCloudAudioSheet {
  @Require @Param vm: PlayerViewModel;
  @Require @Param appState: AppUiState;
  @Param contentWidth: number = 0;
  @Param safeBottom: number = 0;
  @Param keyboardHeight: number = 0;
  @Param languageVersion: number = 0;
  @Param showBack: boolean = false;
  @Event onClose: () => void = () => {
  };
  @Event onChanged: () => void = () => {
  };

  private bottomInset(): number {
    if (this.keyboardHeight > 0) {
      return this.keyboardHeight;
    }
    return this.safeBottom + SETTINGS_SHEET_BOTTOM_PADDING;
  }

  build() {
    CloudAudioSheet({
      vm: this.vm,
      appState: this.appState,
      contentWidth: this.contentWidth,
      bottomInset: this.bottomInset(),
      languageVersion: this.languageVersion,
      showBack: this.showBack,
      onClose: () => {
        this.onClose();
      },
      onChanged: () => {
        this.onChanged();
      }
    })
  }
}

/** 屏蔽名单面板。 */
@ComponentV2
export struct SettingsBlockSheet {
  @Require @Param vm: PlayerViewModel;
  @Param languageVersion: number = 0;
  @Param showBack: boolean = false;
  @Event onClose: () => void = () => {
  };

  @Local private blocklist: Song[] = [];

  aboutToAppear(): void {
    this.refreshBlocklist();
  }

  @Monitor('vm.blocklistIds', 'vm.libraryVersion')
  onBlocklistChanged(): void {
    this.refreshBlocklist();
  }

  private refreshBlocklist(): void {
    this.blocklist = this.vm.blocklist.blocklistSongs();
  }

  private blocklistSongs(): Song[] {
    return this.blocklist;
  }

  private confirmUnblockAll(): void {
    const count: number = this.blocklistSongs().length;
    if (count === 0) {
      return;
    }
    showConfirmDialog(this.getUIContext(), {
      title: I18n.t('restore_all'),
      message: I18n.t('restore_all_confirm_message', count),
      confirmLabel: I18n.t('restore_all'),
      cancelLabel: I18n.t('cancel'),
      onConfirm: () => {
        this.vm.blocklist.unblockAll();
      }
    });
  }

  @Builder
  RestoreAllAction() {
    if (this.blocklistSongs().length > 0) {
      Button({ type: ButtonType.Capsule, stateEffect: true }) {
        Text($r('app.string.restore_all'))
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.ACCENT)
      }
      .padding({
        left: ROW_SIDE_PADDING,
        right: ROW_SIDE_PADDING,
        top: 6,
        bottom: 6
      })
      .backgroundColor(Theme.WHITE_05)
      .accessibilityText($r('app.string.restore_all'))
      .accessibilityLevel('yes')
      .onClick(() => {
        this.confirmUnblockAll();
      })
    }
  }

  @Builder
  BlocklistContent() {
    if (this.blocklistSongs().length === 0) {
      EmptyStateView({
        iconName: 'music',
        title: I18n.t('blocked_empty'),
        compact: true,
        fill: true,
        gap: 10,
        titleColor: Theme.TEXT_2
      })
    } else {
      List({ space: BLOCK_LIST_GAP }) {
        ForEach(this.blocklistSongs(), (song: Song) => {
          ListItem() {
            SongActionRow({
              title: song.title,
              artist: song.artist,
              album: song.album,
              coverPath: song.coverPath,
              coverVersion: this.vm.coverVersion,
              actionAccessibility: I18n.t('restore_playback'),
              onAction: () => {
                this.vm.blocklist.unblockSong(song.id);
              }
            })
          }
        }, (song: Song) => `${song.id}-${this.languageVersion}`)
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
  }

  build() {
    SheetScaffold({
      headerTitle: $r('app.string.blocked_songs'),
      titleMarquee: true,
      headerBottomGap: SHEET_HEADER_BOTTOM_GAP_LARGE,
      showBack: this.showBack,
      showClose: !this.showBack,
      padPreset: SheetPadPreset.COMPACT,
      fillHeight: true,
      onBack: () => {
        this.onClose();
      },
      onClose: () => {
        this.onClose();
      },
      trailing: (): void => {
        this.RestoreAllAction()
      },
      content: (): void => {
        this.BlocklistContent()
      }
    })
  }
}

/** 音乐文件夹面板：列表、逐项同步/移除、全部同步。 */
@ComponentV2
export struct SettingsFolderSheet {
  @Require @Param vm: PlayerViewModel;
  @Param safeBottom: number = 0;
  @Param languageVersion: number = 0;
  @Param showBack: boolean = false;
  @Event onClose: () => void = () => {
  };
  @Local private folderCounts: Map<string, number> = new Map<string, number>();

  aboutToAppear(): void {
    this.refreshFolderCounts();
  }

  @Monitor('vm.libraryVersion', 'vm.musicFolderUris')
  onFolderDataChanged(): void {
    this.refreshFolderCounts();
  }

  private refreshFolderCounts(): void {
    this.folderCounts = countSongsByFolderKey(this.vm.songs, this.vm.musicFolderUris);
  }

  private folderCount(uri: string): number {
    const count: number | undefined = this.folderCounts.get(MusicFolderService.dedupKey(uri));
    return count !== undefined ? count : 0;
  }

  private liveFolderCount(uri: string): number {
    if (this.isMusicFolderSyncing(uri) && this.vm.musicFolderSyncScanned > 0) {
      return this.vm.musicFolderSyncBaseCount + this.vm.musicFolderSyncAddedCount;
    }
    return this.folderCount(uri);
  }

  private totalSongCount(): number {
    const uris: string[] = this.musicFolderUris();
    let total: number = 0;
    for (let i = 0; i < uris.length; i++) {
      total += this.liveFolderCount(uris[i]);
    }
    return total;
  }

  private folderSummary(): string {
    const count: number = this.musicFolderUris().length;
    return `${I18n.plural('folder_count', count)}${META_SEPARATOR}` +
      `${I18n.plural('song_count_short', this.totalSongCount())}`;
  }

  private musicFolderUris(): string[] {
    return this.vm.musicFolderUris;
  }

  private isMusicFolderSyncing(uri: string): boolean {
    return this.vm.musicFolderSyncing && this.vm.musicFolderSyncUri === uri;
  }

  private folderActionsEnabled(): boolean {
    return !this.vm.musicFolderSyncing && !this.vm.isImporting;
  }

  private canSyncAll(): boolean {
    return this.vm.musicFolderUris.length > 0 && this.folderActionsEnabled();
  }

  private syncProgressLabel(): string {
    let label: string = this.vm.musicFolderSyncTotal > 1
      ? I18n.t('syncing_progress', this.vm.musicFolderSyncIndex, this.vm.musicFolderSyncTotal)
      : I18n.t('syncing');
    if (this.vm.musicFolderSyncScanned > 0) {
      label += `${I18n.t('sync_progress_separator')}` +
        `${I18n.t('sync_song_progress', this.vm.musicFolderSyncProcessed, this.vm.musicFolderSyncScanned)}`;
    }
    return label;
  }

  private confirmRemoveFolder(uri: string): void {
    const name: string = MusicFolderService.folderName(uri);
    const count: number = this.vm.musicFolderRegistry.folderSongCount(uri);
    if (count === 0) {
      showConfirmDialog(this.getUIContext(), {
        title: I18n.t('remove_music_folder'),
        message: I18n.t('remove_folder_message', name),
        confirmLabel: I18n.t('remove'),
        cancelLabel: I18n.t('cancel'),
        onConfirm: () => {
          this.removeFolder(uri, name, false);
        }
      });
      return;
    }
    const buttons: AlertDialogButtonOptions[] = [
      {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      {
        value: I18n.t('remove_from_sync_only'),
        action: () => {
          this.removeFolder(uri, name, false);
        }
      },
      {
        value: I18n.t('remove_folder_and_songs', count),
        fontColor: Theme.DANGER,
        action: () => {
          this.removeFolder(uri, name, true);
        }
      }
    ];
    this.getUIContext().showAlertDialog({
      title: I18n.t('remove_music_folder'),
      message: I18n.t('remove_folder_message_with_songs', name, count),
      autoCancel: true,
      buttons: buttons
    });
  }

  private removeFolder(uri: string, name: string, deleteSongs: boolean): void {
    this.vm.musicFolderRegistry.removeMusicFolder(uri, deleteSongs).then(() => {
      this.vm.pruneMusicFolderAutoSyncKey(uri);
      showAppToast(this.getUIContext(), I18n.t('folder_removed', name), TOAST_DEFAULT_MS);
    }).catch((err: BusinessError) => {
      noteFailure('SettingsSheets', 'removeMusicFolder', err);
    });
  }

  @Builder
  OverviewRow() {
    Row() {
      Text(this.vm.musicFolderSyncing ? this.syncProgressLabel() : this.folderSummary())
        .fontSize(this.vm.musicFolderSyncing ? Theme.F_SECONDARY : Theme.F_AUX)
        .fontColor(this.vm.musicFolderSyncing ? Theme.ACCENT : Theme.TEXT_3)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .margin({ right: 8 })

      Button({ type: ButtonType.Capsule, stateEffect: true }) {
        Text($r('app.string.sync_all_folders'))
          .fontSize(Theme.F_SECONDARY)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.ACCENT)
      }
      .height(Theme.HIT_SIZE)
      .padding({ left: FOLDER_ACTION_TEXT_PADDING, right: FOLDER_ACTION_TEXT_PADDING })
      .backgroundColor(Theme.TRANSPARENT)
      .opacity(this.canSyncAll() ? 1 : DISABLED_ACTION_OPACITY)
      .enabled(this.canSyncAll())
      .accessibilityText($r('app.string.sync_all_folders'))
      .accessibilityStateDescription(this.canSyncAll() ? '' : I18n.t('disabled_a11y'))
      .accessibilityLevel('yes')
      .onClick(() => {
        if (this.canSyncAll()) {
          this.vm.musicFolderSyncController.syncAllMusicFolders(true);
        }
      })
    }
    .width('100%')
    .height(FOLDER_OVERVIEW_HEIGHT)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  FolderRow(uri: string) {
    Column() {
      Row() {
        Stack() {
          Icon({ name: 'folder', iconSize: FOLDER_ICON_SIZE, color: Theme.TEXT_2, strokeWidth: Theme.ICON_STROKE_THIN })
        }
        .width(FOLDER_ICON_BOX)
        .height(FOLDER_ICON_BOX)
        .borderRadius(Theme.R_THUMB)
        .backgroundColor(Theme.WHITE_06)
        .margin({ right: FOLDER_ICON_GAP })

        Column({ space: FOLDER_META_GAP }) {
          Row() {
            Text(MusicFolderService.folderName(uri))
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Text(META_SEPARATOR)
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.TEXT_3)
              .maxLines(1)
            Text(I18n.plural('song_count_short', this.liveFolderCount(uri)))
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.TEXT_2)
              .maxLines(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.isMusicFolderSyncing(uri) && this.vm.musicFolderSyncScanned > 0) {
            Text(I18n.t('sync_song_progress', this.vm.musicFolderSyncProcessed, this.vm.musicFolderSyncScanned))
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.ACCENT)
              .width('100%')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          } else {
            Text(MusicFolderService.folderPathLabel(uri))
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.TEXT_3)
              .width('100%')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Row({ space: FOLDER_ACTION_GAP }) {
          if (this.isMusicFolderSyncing(uri)) {
            Stack() {
              LoadingProgress()
                .width(Theme.SPINNER_SIZE_SMALL)
                .height(Theme.SPINNER_SIZE_SMALL)
                .color(Theme.ACCENT)
            }
            .width(Theme.HIT_SIZE)
            .height(Theme.HIT_SIZE)
            .accessibilityText(I18n.t('syncing'))
            .accessibilityGroup(true)
            .accessibilityLevel('yes')
          } else {
            Button({ type: ButtonType.Capsule, stateEffect: true }) {
              Text($r('app.string.sync_action_short'))
                .fontSize(Theme.F_SECONDARY)
                .fontWeight(FontWeight.Medium)
                .fontColor(Theme.ACCENT)
            }
            .height(Theme.HIT_SIZE)
            .constraintSize({ minWidth: Theme.HIT_SIZE })
            .padding({ left: FOLDER_ACTION_TEXT_PADDING, right: FOLDER_ACTION_TEXT_PADDING })
            .backgroundColor(Theme.TRANSPARENT)
            .opacity(this.folderActionsEnabled() ? 1 : DISABLED_ACTION_OPACITY)
            .enabled(this.folderActionsEnabled())
            .accessibilityText(I18n.t('sync_this_folder'))
            .accessibilityStateDescription(this.folderActionsEnabled() ? '' : I18n.t('disabled_a11y'))
            .accessibilityLevel('yes')
            .onClick(() => {
              if (this.folderActionsEnabled()) {
                this.vm.musicFolderSyncController.syncMusicFolder(uri, true);
              }
            })
          }

          Button({ type: ButtonType.Capsule, stateEffect: true }) {
            Icon({
              name: 'trash',
              iconSize: Theme.ICON_SIZE_SMALL,
              color: Theme.TEXT_3,
              strokeWidth: Theme.ICON_STROKE_THIN
            })
          }
          .width(Theme.HIT_SIZE)
          .height(Theme.HIT_SIZE)
          .padding(0)
          .borderRadius(Theme.R_FULL)
          .backgroundColor(Theme.TRANSPARENT)
          .opacity(this.folderActionsEnabled() ? 1 : DISABLED_ACTION_OPACITY)
          .enabled(this.folderActionsEnabled())
          .accessibilityText(I18n.t('remove_music_folder'))
          .accessibilityStateDescription(this.folderActionsEnabled() ? '' : I18n.t('disabled_a11y'))
          .accessibilityLevel('yes')
          .onClick(() => {
            if (this.folderActionsEnabled()) {
              this.confirmRemoveFolder(uri);
            }
          })
        }
        .margin({ left: 8 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row()
        .width('100%')
        .height(Theme.HAIRLINE_WIDTH)
        .backgroundColor(Theme.WHITE_06)
        .margin({ top: FOLDER_DIVIDER_GAP, bottom: FOLDER_DIVIDER_GAP })

      Row() {
        Text($r('app.string.music_folder_auto_sync'))
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_2)
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.vm.isMusicFolderAutoSyncEnabled(uri) })
          .selectedColor(Theme.ACCENT)
          .accessibilityText(`${I18n.t('music_folder_auto_sync')}` +
            `${I18n.t('clause_separator')}${MusicFolderService.folderName(uri)}`)
          .onChange((isOn: boolean) => {
            this.vm.setMusicFolderAutoSyncEnabled(uri, isOn);
          })
      }
      .width('100%')
      .height(AUTO_SYNC_ROW_HEIGHT)
    }
    .width('100%')
    .padding(FOLDER_CARD_PADDING)
    // 实心卡：略亮的 #222 与 Sheet 拉开层级，软 hairline 保留边界。
    .backgroundColor(Theme.CARD_SOLID)
    .borderRadius(Theme.R_CARD)
    .border({
      width: Theme.HAIRLINE_WIDTH,
      color: this.isMusicFolderSyncing(uri) ? Theme.STROKE_ACCENT : Theme.WHITE_06
    })
    .shadow({
      radius: Theme.SHADOW_CARD_RADIUS,
      color: Theme.SHADOW_CARD,
      offsetX: 0,
      offsetY: Theme.SHADOW_OFFSET_Y
    })
  }

  @Builder
  FolderContent() {
    if (this.musicFolderUris().length === 0) {
      EmptyStateView({
        iconName: 'folder',
        title: I18n.t('no_music_folders'),
        actionLabel: I18n.t('add_music_folder'),
        compact: true,
        fill: true,
        gap: 10,
        titleColor: Theme.TEXT_2,
        onAction: () => {
          if (this.folderActionsEnabled()) {
            this.vm.musicFolderRegistry.addMusicFolder();
          }
        }
      })
    } else {
      Column() {
        this.OverviewRow()

        List({ space: FOLDER_LIST_GAP }) {
          ForEach(this.musicFolderUris(), (uri: string) => {
            ListItem() {
              this.FolderRow(uri)
            }
          }, (uri: string) => MusicFolderService.dedupKey(uri))
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        Text($r('app.string.folder_auto_sync_hint'))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .width('100%')
          .margin({ top: FOLDER_CONTENT_GAP, bottom: FOLDER_CONTENT_GAP })

        Button({ type: ButtonType.Capsule, stateEffect: true }) {
          Text($r('app.string.add_music_folder'))
            .fontSize(Theme.F_SECONDARY)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.ON_ACCENT)
        }
        .width('100%')
        .height(Theme.HIT_SIZE)
        .backgroundColor(Theme.ACCENT)
        .opacity(this.folderActionsEnabled() ? 1 : DISABLED_ACTION_OPACITY)
        .enabled(this.folderActionsEnabled())
        .accessibilityText($r('app.string.add_music_folder'))
        .accessibilityStateDescription(this.folderActionsEnabled() ? '' : I18n.t('disabled_a11y'))
        .accessibilityLevel('yes')
        .onClick(() => {
          if (this.folderActionsEnabled()) {
            this.vm.musicFolderRegistry.addMusicFolder();
          }
        })
      }
      .width('100%')
      .layoutWeight(1)
    }
  }

  build() {
    SheetScaffold({
      headerTitle: $r('app.string.music_folders'),
      headerBottomGap: SHEET_HEADER_BOTTOM_GAP_LARGE,
      showBack: this.showBack,
      showClose: !this.showBack,
      padPreset: SheetPadPreset.COMPACT,
      fillHeight: true,
      bottomInset: SETTINGS_SHEET_BOTTOM_PADDING + this.safeBottom,
      onBack: () => {
        this.onClose();
      },
      onClose: () => {
        this.onClose();
      },
      content: (): void => {
        this.FolderContent()
      }
    })
  }
}

  /** NAS（WebDAV/SMB/DLNA）连接管理面板：悬浮半透明页头下切换连接列表、协议选择与新增/编辑表单。 */
@ComponentV2
export struct SettingsNasSheet {
  @Require @Param controller: NasImportController;
  @Param safeBottom: number = 0;
  @Param keyboardHeight: number = 0;
  @Param languageVersion: number = 0;
  @Event onClose: () => void = () => {
  };
  @Local private headerHeightVp: number = 0;
  @Local private viewportHeightVp: number = 0;

  aboutToAppear(): void {
    this.controller.open();
  }

  aboutToDisappear(): void {
    this.controller.cancel();
  }

  @Monitor('controller.view')
  onViewChanged(): void {
    this.headerHeightVp = 0;
  }

  private title(): ResourceStr {
    if (this.controller.view === NasImportView.FORM) {
      return this.controller.editingConnection !== undefined &&
        this.controller.editingConnection.id.length > 0
        ? $r('app.string.nas_edit_connection')
        : $r('app.string.nas_add_connection');
    }
    if (this.controller.view === NasImportView.CHOOSE_PROTOCOL) {
      return $r('app.string.nas_add_connection');
    }
    return $r('app.string.nas_management');
  }

  private isFormView(): boolean {
    return this.controller.view === NasImportView.FORM;
  }

  private headerBottomGap(): number {
    return this.isFormView() ? 0 : SHEET_HEADER_BOTTOM_GAP_LARGE;
  }

  private headerOverlayHeight(): number {
    if (this.headerHeightVp > 0) {
      return this.headerHeightVp;
    }
    return SHEET_TOP_PADDING + Theme.HIT_SIZE + this.headerBottomGap();
  }

  private headerBlurFraction(): number {
    const viewport: number = this.viewportHeightVp;
    if (viewport <= 0) {
      return NAS_HEADER_BLUR_FALLBACK_FRACTION;
    }
    const raw: number = this.headerOverlayHeight() / viewport;
    return Math.min(NAS_HEADER_BLUR_MAX_FRACTION, Math.max(NAS_HEADER_BLUR_MIN_FRACTION, raw));
  }

  private headerBlurOptions(): LinearGradientBlurOptions {
    const end: number = this.headerBlurFraction();
    const top: FractionStop = [1, 0];
    const mid: FractionStop = [NAS_HEADER_BLUR_MID_DEGREE, end * NAS_HEADER_BLUR_MID_RATIO];
    const stop: FractionStop = [0, end];
    const tail: FractionStop = [0, 1];
    return {
      fractionStops: [top, mid, stop, tail],
      direction: GradientDirection.Bottom
    };
  }

  private bottomInset(): number {
    if (this.isFormView() && this.keyboardHeight > 0) {
      return this.keyboardHeight;
    }
    return this.safeBottom + SETTINGS_SHEET_BOTTOM_PADDING;
  }

  private floatingActionBottomInset(): number {
    return this.safeBottom + SETTINGS_SHEET_BOTTOM_PADDING;
  }

  private contentBottomPadding(): number {
    if (!this.isFormView()) {
      return 0;
    }
    return NAS_FORM_BOTTOM_PADDING + this.bottomInset();
  }

  @Builder
  ContentLayer() {
    Column() {
      NasConnectionManagerView({
        controller: this.controller,
        languageVersion: this.languageVersion,
        topInset: this.headerOverlayHeight(),
        floatingActionBottomInset: this.floatingActionBottomInset()
      })
    }
    .width('100%')
    .height('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      bottom: this.contentBottomPadding()
    })
    .linearGradientBlur(VisualLevel.glassBlur(), this.headerBlurOptions())
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const measured: number = Number(newValue.height);
      if (measured > 0 && Math.abs(measured - this.viewportHeightVp) > 0.5) {
        this.viewportHeightVp = measured;
      }
    })
    .zIndex(0)
  }

  @Builder
  OverlayHeader() {
    Column() {
      SheetHeader({
        title: this.title(),
        titleMarquee: true,
        bottomGap: 0,
        showBack: true,
        showClose: false,
        onBack: () => {
          if (!this.controller.handleBack()) {
            this.onClose();
          }
        },
        onClose: () => {
          this.onClose();
        }
      })
    }
    .width('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_TOP_PADDING,
      bottom: this.headerBottomGap()
    })
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const measured: number = Number(newValue.height);
      if (measured > 0 && Math.abs(measured - this.headerHeightVp) > 0.5) {
        this.headerHeightVp = measured;
      }
    })
    .zIndex(2)
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      this.ContentLayer()
      this.OverlayHeader()
    }
    .width('100%')
    .height('100%')
  }
}
