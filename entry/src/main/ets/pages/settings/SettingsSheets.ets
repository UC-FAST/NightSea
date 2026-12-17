import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../../common/I18n';
import { Theme } from '../../common/Theme';
import { noteFailure } from '../../common/SafeTask';
import { Icon } from '../../common/Icons';
import { showAppToast } from '../../common/Toast';
import { TOAST_DEFAULT_MS } from '../../common/Timing';
import { Song } from '../../model/Song';
import { AppUiState } from '../../viewmodel/AppUiState';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { SheetScaffold, SheetPadPreset } from '../../components/SheetScaffold';
import { SongActionRow } from '../../components/SongActionRow';
import { TapButton } from '../../components/TapButton';
import { EmptyStateView } from '../../components/EmptyStateView';
import { CloudAudioSheet } from '../index/sheets/CloudAudioSheet';
import { MusicFolderService } from '../../service/MusicFolderService';
import {
  WebDavImportController,
  WebDavImportView
} from '../../service/webdav/WebDavImportController';
import { WebDavContentView } from '../index/sheets/webdav/WebDavContentView';
import { SHEET_HEADER_BOTTOM_GAP_LARGE } from '../../common/LayoutConstants';
import { DISABLED_ACTION_OPACITY } from '../../common/library/LibraryConstants';
import { countSongsByFolderKey } from '../../common/FolderSongCounts';
import { showConfirmDialog } from '../../common/Dialog';

const BLOCK_LIST_GAP: number = 4;
const ROW_SIDE_PADDING: number = 12;
const SETTINGS_SHEET_BOTTOM_PADDING: number = 12;
const AUTO_SYNC_ROW_HEIGHT: number = 36;
const FOLDER_LIST_GAP: number = 12;
const FOLDER_CARD_PADDING: number = 14;
const FOLDER_ICON_BOX: number = 44;
const FOLDER_ICON_SIZE: number = 22;
const FOLDER_ICON_GAP: number = 12;
const FOLDER_META_GAP: number = 2;
const FOLDER_HEADER_MIN_HEIGHT: number = 48;

/** 设置页内某个文件夹当前导入的歌曲数。 */
@ComponentV2
struct SettingsFolderSongCount {
  @Require @Param vm: PlayerViewModel;
  @Param uri: string = '';
  @Param count: number = 0;

  private liveCount(): number {
    if (this.vm.folderSyncing && this.vm.folderSyncUri === this.uri && this.vm.folderSyncScanned > 0) {
      return this.vm.folderSyncBaseCount + this.vm.folderSyncAddedCount;
    }
    return this.count;
  }

  build() {
    Text(I18n.plural('song_count_short', this.liveCount()))
      .fontSize(Theme.F_AUX)
      .fontColor(Theme.TEXT_2)
      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
      .backgroundColor(Theme.WHITE_08)
      .borderRadius(Theme.R_FULL)
      .margin({ left: 8 })
  }
}

/** 云端音频管理面板。 */
@ComponentV2
export struct SettingsCloudAudioSheet {
  @Require @Param vm: PlayerViewModel;
  @Require @Param appState: AppUiState;
  @Param contentWidth: number = 0;
  @Param safeBottom: number = 0;
  @Param languageVersion: number = 0;
  @Param showBack: boolean = false;
  @Event onClose: () => void = () => {
  };
  @Event onChanged: () => void = () => {
  };

  build() {
    CloudAudioSheet({
      vm: this.vm,
      appState: this.appState,
      contentWidth: this.contentWidth,
      bottomInset: this.safeBottom + SETTINGS_SHEET_BOTTOM_PADDING,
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

  @Local private blockedList: Song[] = [];

  aboutToAppear(): void {
    this.refreshBlockedList();
  }

  @Monitor('vm.blockedIds', 'vm.libraryVersion')
  onBlockedChanged(): void {
    this.refreshBlockedList();
  }

  private refreshBlockedList(): void {
    this.blockedList = this.vm.blocklist.blockedSongs();
  }

  private blockedSongs(): Song[] {
    return this.blockedList;
  }

  private confirmUnblockAll(): void {
    const count: number = this.blockedSongs().length;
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
    if (this.blockedSongs().length > 0) {
      Text($r('app.string.restore_all'))
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.ACCENT)
        .padding({
          left: ROW_SIDE_PADDING,
          right: ROW_SIDE_PADDING,
          top: 6,
          bottom: 6
        })
        .borderRadius(Theme.R_FULL)
        .backgroundColor(Theme.WHITE_05)
        .accessibilityText($r('app.string.restore_all'))
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityLevel('yes')
        .onClick(() => {
          this.confirmUnblockAll();
        })
    }
  }

  @Builder
  BlockedContent() {
    if (this.blockedSongs().length === 0) {
      EmptyStateView({
        iconName: 'music',
        title: I18n.t('blocked_empty'),
        compact: true,
        fill: true,
        gap: 10,
        iconColor: Theme.TEXT_3,
        titleColor: Theme.TEXT_2
      })
    } else {
      List({ space: BLOCK_LIST_GAP }) {
        ForEach(this.blockedSongs(), (song: Song) => {
          ListItem() {
            SongActionRow({
              title: song.title,
              artist: song.artist,
              album: song.album,
              coverPath: song.coverPath,
              coverVersion: this.vm.coverVersion,
              actionIcon: 'close',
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
        this.BlockedContent()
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

  @Monitor('vm.libraryVersion', 'vm.folderUris')
  onFolderDataChanged(): void {
    this.refreshFolderCounts();
  }

  private refreshFolderCounts(): void {
    this.folderCounts = countSongsByFolderKey(this.vm.songs, this.vm.folderUris);
  }

  private folderCount(uri: string): number {
    const count: number | undefined = this.folderCounts.get(MusicFolderService.dedupKey(uri));
    return count !== undefined ? count : 0;
  }

  private folderUris(): string[] {
    return this.vm.folderUris;
  }

  private isFolderSyncing(uri: string): boolean {
    return this.vm.folderSyncing && this.vm.folderSyncUri === uri;
  }

  private folderActionsEnabled(): boolean {
    return !this.vm.folderSyncing && !this.vm.isImporting;
  }

  private canSyncAll(): boolean {
    return this.vm.folderUris.length > 0 && this.folderActionsEnabled();
  }

  private syncAllLabel(): string {
    if (this.vm.folderSyncing) {
      let label: string = this.vm.folderSyncTotal > 1
        ? I18n.t('syncing_progress', this.vm.folderSyncIndex, this.vm.folderSyncTotal)
        : I18n.t('syncing');
      if (this.vm.folderSyncScanned > 0) {
        label += `${I18n.t('sync_progress_separator')}` +
          `${I18n.t('sync_song_progress', this.vm.folderSyncProcessed, this.vm.folderSyncScanned)}`;
      }
      return label;
    }
    return I18n.t('sync_all_folders');
  }

  private confirmRemoveFolder(uri: string): void {
    const name: string = MusicFolderService.folderName(uri);
    const count: number = this.vm.musicFolders.folderSongCount(uri);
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
    this.vm.musicFolders.removeMusicFolder(uri, deleteSongs).then(() => {
      this.vm.pruneFolderAutoSyncKey(uri);
      showAppToast(this.getUIContext(), I18n.t('folder_removed', name), TOAST_DEFAULT_MS);
    }).catch((err: BusinessError) => {
      noteFailure('SettingsSheets', 'removeMusicFolder', err);
    });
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
        .borderRadius(Theme.R_ROW)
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
            SettingsFolderSongCount({ vm: this.vm, uri: uri, count: this.folderCount(uri) })
          }
          .width('100%')

          if (this.isFolderSyncing(uri) && this.vm.folderSyncScanned > 0) {
            Text(I18n.t('sync_song_progress', this.vm.folderSyncProcessed, this.vm.folderSyncScanned))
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

        if (this.isFolderSyncing(uri)) {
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
          TapButton({
            iconName: 'refresh',
            hitSize: Theme.HIT_SIZE,
            visualSize: 32,
            bg: Theme.WHITE_05,
            useMaterial: false,
            blurBackdrop: false,
            iconSize: Theme.ICON_SIZE_SMALL,
            color: Theme.TEXT_2,
            accessibilityLabel: I18n.t('sync_this_folder'),
            accessibilityStateText: this.folderActionsEnabled() ? '' : I18n.t('disabled_a11y'),
            onTap: () => {
              if (this.folderActionsEnabled()) {
                this.vm.folderSync.syncMusicFolder(uri, true);
              }
            }
          })
            .opacity(this.folderActionsEnabled() ? 1 : DISABLED_ACTION_OPACITY)
        }

        TapButton({
          iconName: 'close',
          hitSize: Theme.HIT_SIZE,
          visualSize: 28,
          bg: Theme.TRANSPARENT,
          useMaterial: false,
          blurBackdrop: false,
          iconSize: Theme.ICON_SIZE_SMALL,
          color: Theme.TEXT_3,
          accessibilityLabel: I18n.t('remove_music_folder'),
          accessibilityStateText: this.folderActionsEnabled() ? '' : I18n.t('disabled_a11y'),
          onTap: () => {
            if (this.folderActionsEnabled()) {
              this.confirmRemoveFolder(uri);
            }
          }
        })
          .opacity(this.folderActionsEnabled() ? 1 : DISABLED_ACTION_OPACITY)
      }
      .width('100%')
      .constraintSize({ minHeight: FOLDER_HEADER_MIN_HEIGHT })

      Row()
        .width('100%')
        .height(Theme.HAIRLINE_WIDTH)
        .backgroundColor(Theme.WHITE_06)
        .margin({ top: 10 })

      Row() {
        Text($r('app.string.music_folder_auto_sync'))
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_2)
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.vm.isFolderAutoSyncEnabled(uri) })
          .selectedColor(Theme.ACCENT)
          .accessibilityText(`${I18n.t('music_folder_auto_sync')}` +
            `${I18n.t('clause_separator')}${MusicFolderService.folderName(uri)}`)
          .onChange((isOn: boolean) => {
            this.vm.setFolderAutoSyncEnabled(uri, isOn);
          })
      }
      .width('100%')
      .height(AUTO_SYNC_ROW_HEIGHT)
    }
    .width('100%')
    .padding({
      left: FOLDER_CARD_PADDING,
      right: FOLDER_CARD_PADDING,
      top: FOLDER_CARD_PADDING,
      bottom: 8
    })
    // 实心卡：略亮的 #222 与 Sheet 拉开层级，软 hairline 保留边界。
    .backgroundColor(Theme.CARD_SOLID)
    .borderRadius(Theme.R_CARD)
    .border({
      width: Theme.HAIRLINE_WIDTH,
      color: this.isFolderSyncing(uri) ? Theme.STROKE_ACCENT : Theme.WHITE_06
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
    if (this.folderUris().length === 0) {
      EmptyStateView({
        iconName: 'folder',
        title: I18n.t('no_music_folders'),
        compact: true,
        fill: true,
        gap: 10,
        iconColor: Theme.TEXT_3,
        titleColor: Theme.TEXT_2
      })
    } else {
      List({ space: FOLDER_LIST_GAP }) {
        ForEach(this.folderUris(), (uri: string) => {
          ListItem() {
            this.FolderRow(uri)
          }
        }, (uri: string) => MusicFolderService.dedupKey(uri))
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }

    Column({ space: 8 }) {
      Button({ type: ButtonType.Capsule, stateEffect: true }) {
        Row({ space: 8 }) {
          Icon({
            name: 'plus',
            iconSize: Theme.ICON_SIZE_SMALL,
            color: Theme.ACCENT,
            strokeWidth: Theme.ICON_STROKE_BOLD
          })
          Text($r('app.string.add_music_folder'))
            .fontSize(Theme.F_SECONDARY)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.ACCENT)
        }
      }
      .width('100%')
      .height(Theme.HIT_SIZE)
      .backgroundColor(Theme.ACCENT_LT_GLOW)
      .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE_ACCENT })
      .opacity(this.folderActionsEnabled() ? 1 : DISABLED_ACTION_OPACITY)
      .enabled(this.folderActionsEnabled())
      .accessibilityText($r('app.string.add_music_folder'))
      .accessibilityStateDescription(this.folderActionsEnabled() ? '' : I18n.t('disabled_a11y'))
      .accessibilityLevel('yes')
      .onClick(() => {
        if (this.folderActionsEnabled()) {
          this.vm.musicFolders.addMusicFolder();
        }
      })

      Button({ type: ButtonType.Capsule, stateEffect: true }) {
        Row({ space: 8 }) {
          if (this.vm.folderSyncing) {
            LoadingProgress()
              .width(Theme.SPINNER_SIZE_SMALL)
              .height(Theme.SPINNER_SIZE_SMALL)
              .color(Theme.ON_ACCENT)
          } else {
            Icon({
              name: 'refresh',
              iconSize: Theme.ICON_SIZE_SMALL,
              color: Theme.ON_ACCENT,
              strokeWidth: Theme.ICON_STROKE_BOLD
            })
          }
          Text(this.syncAllLabel())
            .fontSize(Theme.F_SECONDARY)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.ON_ACCENT)
        }
      }
      .width('100%')
      .height(Theme.HIT_SIZE)
      .backgroundColor(Theme.ACCENT)
      .opacity(this.folderUris().length > 0 ? 1 : DISABLED_ACTION_OPACITY)
      .enabled(this.canSyncAll())
      .accessibilityStateDescription(this.canSyncAll() ? '' : I18n.t('disabled_a11y'))
      .accessibilityLevel('yes')
      .onClick(() => {
        if (this.canSyncAll()) {
          this.vm.folderSync.syncAllMusicFolders(true);
        }
      })
    }
    .width('100%')
    .padding({ top: 8 })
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

/** NAS（WebDAV）连接管理面板：连接列表与新增/编辑表单。 */
@ComponentV2
export struct SettingsNasSheet {
  @Require @Param controller: WebDavImportController;
  @Param safeBottom: number = 0;
  @Param keyboardHeight: number = 0;
  @Param languageVersion: number = 0;
  @Event onClose: () => void = () => {
  };

  aboutToAppear(): void {
    this.controller.open();
  }

  aboutToDisappear(): void {
    this.controller.cancel();
  }

  private title(): ResourceStr {
    if (this.controller.view === WebDavImportView.FORM) {
      return this.controller.editingConnection !== undefined &&
        this.controller.editingConnection.id.length > 0
        ? $r('app.string.webdav_edit_connection')
        : $r('app.string.webdav_add_connection');
    }
    if (this.controller.view === WebDavImportView.CHOOSE_PROTOCOL) {
      return $r('app.string.webdav_add_connection');
    }
    return $r('app.string.nas_management');
  }

  private bottomInset(): number {
    if (this.controller.view === WebDavImportView.FORM && this.keyboardHeight > 0) {
      return this.keyboardHeight;
    }
    return this.safeBottom + SETTINGS_SHEET_BOTTOM_PADDING;
  }

  @Builder
  Content() {
    WebDavContentView({
      controller: this.controller,
      languageVersion: this.languageVersion
    })
  }

  build() {
    SheetScaffold({
      headerTitle: this.title(),
      headerBottomGap: this.controller.view === WebDavImportView.FORM ? 0 : SHEET_HEADER_BOTTOM_GAP_LARGE,
      showBack: true,
      showClose: false,
      padPreset: SheetPadPreset.COMPACT,
      fillHeight: true,
      bottomPadding: this.controller.view === WebDavImportView.FORM ? 16 : -1,
      bottomInset: this.bottomInset(),
      onBack: () => {
        if (!this.controller.handleBack()) {
          this.onClose();
        }
      },
      onClose: () => {
        this.onClose();
      },
      content: (): void => {
        this.Content()
      }
    })
  }
}
