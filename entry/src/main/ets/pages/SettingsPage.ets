import { Theme } from '../common/Theme';
import { Immersive } from '../common/Immersive';
import { VisualLevel } from '../common/VisualLevel';
import { formatBytes, Song } from '../model/Song';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { GlassCard } from '../components/GlassCard';
import { Icon } from '../common/Icons';
import { TapButton } from '../components/TapButton';
import { HeaderActionButton } from '../components/HeaderActionButton';
import { SheetHeader } from '../components/SheetHeader';
import { SongActionRow } from '../components/SongActionRow';
import { showAppToast } from '../common/Toast';
import { TOAST_DEFAULT_MS } from '../common/Timing';
import { I18n } from '../common/I18n';
import { MusicFolderService } from '../service/MusicFolderService';
import { displayWidthPx, displayHeightPx } from '../common/DisplaySize';

const BLOCK_SHEET_HEIGHT: number = 460;
const BLOCK_SHEET_MIN_HEIGHT: number = 240;
const FOLDER_SHEET_HEIGHT: number = 520;
const FOLDER_SHEET_MIN_HEIGHT: number = 360;
const BLOCK_SHEET_TOP_RESERVE: number = 48;
const SHEET_SIDE_PADDING: number = 20;
/** 底部面板按钮的基础下边距；实际值再叠加系统底部安全区。 */
const SHEET_BOTTOM_PADDING: number = 12;
const SHEET_TOP_PADDING: number = 18;
const SETTINGS_HEADER_HEIGHT: number = 40;
const SETTINGS_BG_SATURATION: number = 1.2;
const SETTINGS_BG_BRIGHTNESS: number = 1.0;
const SETTINGS_MAX_WIDTH: number = 720;
const SETTINGS_HEADER_GAP: number = 16;
const SETTINGS_SECTION_GAP: number = 24;
const SETTINGS_SECTION_BOTTOM_GAP: number = 8;
const SETTINGS_ICON_GAP: number = 6;
const SETTINGS_ACTION_GAP: number = 12;
const SETTINGS_ROW_SIDE_PADDING: number = 12;
const SETTINGS_ROW_VERTICAL_PADDING: number = 6;
const SETTINGS_SHEET_HEADER_GAP: number = 12;
const SETTINGS_SECTION_STACK_GAP: number = 10;
const SETTINGS_BLOCK_LIST_GAP: number = 4;

@Component
struct FolderSongCount {
  @ObjectLink vm: PlayerViewModel;
  @Prop uri: string = '';

  private liveCount(): number {
    if (this.vm.folderSyncing && this.vm.folderSyncUri === this.uri && this.vm.folderSyncScanned > 0) {
      return this.vm.folderSyncBaseCount + this.vm.folderSyncAddedCount;
    }
    return this.vm.folderSongCount(this.uri);
  }

  build() {
    Text(I18n.plural('song_count_short', this.liveCount()))
      .fontSize(Theme.F_AUX)
      .fontColor(Theme.TEXT_3)
      .margin({ left: 8, right: 4 })
  }
}

/**
 * 设置页：屏蔽名单、音乐文件夹与存储（清除缓存）。
 * 不提供歌词相关设置项，歌词字号全应用统一为大字号。
 * 所有改动立即写入 Preferences，重启后保持。
 */
@Component
export struct SettingsPage {
  @ObjectLink vm: PlayerViewModel;
  @Prop safeTop: number = 44;
  /** 底部系统手势/导航条高度：底部面板据此抬高操作按钮。 */
  @Prop safeBottom: number = 0;
  @Prop landscape: boolean = false;
  /** 从导入菜单跳转时，首次进入设置页直接展开音乐文件夹面板。 */
  @Prop @Watch('onInitialFolderSheetChanged') initialFolderSheet: boolean = false;
  @StorageProp('languageVersion') private languageVersion: number = 0;
  onBack: () => void = () => {
  };
  @State private cacheSize: number = 0;
  @State private showBlockSheet: boolean = false;
  @State private showFolderSheet: boolean = false;
  aboutToAppear(): void {
    this.cacheSize = this.vm.getCacheSize();
    if (this.initialFolderSheet) {
      this.showFolderSheet = true;
    }
  }

  private onInitialFolderSheetChanged(): void {
    if (this.initialFolderSheet) {
      this.showFolderSheet = true;
    }
  }

  private blockSheetHeight(): number {
    const height: number = this.getUIContext().px2vp(displayHeightPx());
    return Math.min(BLOCK_SHEET_HEIGHT,
      Math.max(BLOCK_SHEET_MIN_HEIGHT, height - this.safeTop - BLOCK_SHEET_TOP_RESERVE));
  }

  private folderSheetHeight(): number {
    const height: number = this.getUIContext().px2vp(displayHeightPx());
    return Math.min(FOLDER_SHEET_HEIGHT,
      Math.max(FOLDER_SHEET_MIN_HEIGHT, height - this.safeTop - BLOCK_SHEET_TOP_RESERVE));
  }

  private sheetWidth(): Dimension {
    if (!this.landscape) {
      return '100%';
    }
    const width: number = this.getUIContext().px2vp(displayWidthPx());
    return Math.min(Theme.SHEET_MAX_WIDTH, Math.max(0, width - Theme.SHEET_SIDE_GAP * 2));
  }

  private folderSummary(): string {
    if (this.vm.folderSyncing) {
      if (this.vm.folderSyncScanned > 0) {
        return I18n.t('sync_song_progress', this.vm.folderSyncProcessed, this.vm.folderSyncScanned);
      }
      return I18n.t('syncing');
    }
    if (this.vm.folderUris.length === 0) {
      return I18n.t('folder_not_selected');
    }
    return I18n.plural('folder_count', this.vm.folderUris.length);
  }

  private confirmClearCache(): void {
    this.getUIContext().showAlertDialog({
      title: I18n.t('clear_cache'),
      message: I18n.t('clear_cache_message', formatBytes(this.cacheSize)),
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('clear'),
        fontColor: Theme.DANGER,
        action: () => {
          const freed: number = this.vm.clearCache();
          this.cacheSize = this.vm.getCacheSize();
          showAppToast(this.getUIContext(), I18n.t('cleared_cache', formatBytes(freed)), TOAST_DEFAULT_MS);
        }
      }
    });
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
        label += ` · ${I18n.t('sync_song_progress', this.vm.folderSyncProcessed, this.vm.folderSyncScanned)}`;
      }
      return label;
    }
    return I18n.t('sync_all_folders');
  }

  private confirmRemoveFolder(uri: string): void {
    const name: string = MusicFolderService.folderName(uri);
    const count: number = this.vm.folderSongCount(uri);
    if (count === 0) {
      this.getUIContext().showAlertDialog({
        title: I18n.t('remove_music_folder'),
        message: I18n.t('remove_folder_message', name),
        autoCancel: true,
        primaryButton: {
          value: I18n.t('cancel'),
          action: () => {
          }
        },
        secondaryButton: {
          value: I18n.t('remove'),
          fontColor: Theme.DANGER,
          action: () => {
            this.removeFolder(uri, name, false);
          }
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
    this.vm.removeMusicFolder(uri, deleteSongs).then(() => {
      showAppToast(this.getUIContext(), I18n.t('folder_removed', name), TOAST_DEFAULT_MS);
    }).catch(() => {
    });
  }

  build() {
    Column() {
      this.SettingsHeader()
      this.SettingsList()
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.safeTop })
    // 整页毛玻璃：模糊并提亮底下的封面背景，与播放页/迷你播放器保持同一材质
    .backgroundEffect({
      radius: VisualLevel.backgroundBlur(),
      saturation: SETTINGS_BG_SATURATION,
      brightness: SETTINGS_BG_BRIGHTNESS,
      color: Theme.WHITE_08
    })
  }

  @Builder
  SettingsHeader() {
    Row({ space: SETTINGS_HEADER_GAP }) {
      HeaderActionButton({
        iconName: 'back',
        onTap: () => {
          this.onBack();
        }
      })
      Text($r('app.string.settings'))
        .fontSize(Theme.F_PAGE_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.TEXT_1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .height(SETTINGS_HEADER_HEIGHT)
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
  }

  @Builder
  SettingsList() {
    Scroll() {
      Column() {
        Row().height(SETTINGS_SECTION_GAP)

        Text($r('app.string.playback_section'))
          .fontSize(Theme.F_GROUP_TITLE)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.TEXT_3)
          .width('100%')
          .margin({ top: SETTINGS_SECTION_GAP, bottom: SETTINGS_SECTION_BOTTOM_GAP })

        GlassCard() {
          Row() {
            this.SettingGlyph('music')
            Text($r('app.string.volume_balance'))
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            Toggle({ type: ToggleType.Switch, isOn: this.vm.volumeBalance })
              .selectedColor(Theme.ACCENT)
              .onChange((isOn: boolean) => {
                this.vm.setVolumeBalance(isOn);
              })
          }
          .width('100%')
          .height(Theme.ROW_SINGLE)
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        }

        Text($r('app.string.blocked_section'))
          .fontSize(Theme.F_GROUP_TITLE)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.TEXT_3)
          .width('100%')
          .margin({ top: SETTINGS_SECTION_GAP, bottom: SETTINGS_SECTION_BOTTOM_GAP })

        GlassCard() {
          Row() {
            this.SettingGlyph('block')
            Text($r('app.string.blocked_songs'))
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
            Blank()
            Text(this.vm.blockedSongs().length > 0
              ? I18n.plural('song_count_short', this.vm.blockedSongs().length)
              : I18n.t('none_blocked'))
              .fontSize(Theme.F_SECONDARY)
              .fontColor(Theme.TEXT_2)
              .margin({ right: SETTINGS_ICON_GAP })
            Icon({ name: 'chevron-right', iconSize: 20, color: Theme.TEXT_3 })
          }
          .width('100%')
          .height(Theme.ROW_SINGLE)
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
          .onClick(() => {
            this.showBlockSheet = true;
          })
          .bindSheet($$this.showBlockSheet, this.BlockSheet(), {
            preferType: SheetType.BOTTOM,
            enableOutsideInteractive: false,
            width: this.sheetWidth(),
            height: this.blockSheetHeight(),
            dragBar: false,
            showClose: false,
            backgroundColor: Immersive.isAvailable() ? Color.Transparent : Theme.BG_ELEV,
            systemMaterial: Immersive.sheet(),
            onDisappear: () => {
              this.showBlockSheet = false;
            }
          })
        }

        Text($r('app.string.storage'))
          .fontSize(Theme.F_GROUP_TITLE)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.TEXT_3)
          .width('100%')
          .margin({ top: SETTINGS_SECTION_GAP, bottom: SETTINGS_SECTION_BOTTOM_GAP })

        GlassCard() {
          Row() {
            this.SettingGlyph('folder')
            Text($r('app.string.music_folder'))
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
            Blank()
            if (this.vm.folderSyncing) {
              LoadingProgress()
                .width(16)
                .height(16)
                .color(Theme.ACCENT)
                .margin({ right: 6 })
            }
            Text(this.folderSummary())
              .fontSize(Theme.F_SECONDARY)
              .fontColor(Theme.TEXT_2)
              .margin({ right: SETTINGS_ICON_GAP })
            Icon({ name: 'chevron-right', iconSize: 20, color: Theme.TEXT_3 })
          }
          .width('100%')
          .height(Theme.ROW_SINGLE)
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
          .onClick(() => {
            this.showFolderSheet = true;
          })
          .bindSheet($$this.showFolderSheet, this.FolderSheet(), {
            preferType: SheetType.BOTTOM,
            enableOutsideInteractive: false,
            width: this.sheetWidth(),
            height: this.folderSheetHeight(),
            dragBar: false,
            showClose: false,
            backgroundColor: Immersive.isAvailable() ? Color.Transparent : Theme.BG_ELEV,
            systemMaterial: Immersive.sheet(),
            onDisappear: () => {
              this.showFolderSheet = false;
            }
          })

          Row() {
            this.SettingGlyph('trash')
            Text($r('app.string.clear_cache'))
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
            Blank()
            Text(formatBytes(this.cacheSize))
              .fontSize(Theme.F_SECONDARY)
              .fontColor(Theme.TEXT_3)
              .margin({ right: 6 })
            Icon({ name: 'chevron-right', iconSize: 20, color: Theme.TEXT_3 })
          }
          .width('100%')
          .height(Theme.ROW_SINGLE)
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
          .onClick(() => {
            this.confirmClearCache();
          })
        }

        Row().height(SETTINGS_HEADER_HEIGHT)
      }
      .width('100%')
      .constraintSize({ maxWidth: SETTINGS_MAX_WIDTH })
      .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
    }
    .layoutWeight(1)
    .width('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }

  @Builder
  SettingGlyph(name: string) {
    Icon({ name: name, iconSize: 24, color: Theme.TEXT_2, strokeWidth: 1.5 })
      .margin({ right: SETTINGS_ACTION_GAP })
  }

  @Builder
  BlockRestoreAction() {
    if (this.vm.blockedSongs().length > 0) {
      Text($r('app.string.restore_all'))
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.ACCENT)
        .padding({
          left: SETTINGS_ROW_SIDE_PADDING,
          right: SETTINGS_ROW_SIDE_PADDING,
          top: SETTINGS_ROW_VERTICAL_PADDING,
          bottom: SETTINGS_ROW_VERTICAL_PADDING
        })
        .borderRadius(Theme.R_FULL)
        .backgroundColor(Theme.WHITE_05)
        .onClick(() => {
          this.vm.unblockAll();
        })
    }
  }

  @Builder
  BlockSheet() {
    Column() {
      SheetHeader({
        title: $r('app.string.blocked_songs'),
        bottomGap: SETTINGS_SHEET_HEADER_GAP,
        onClose: () => {
          this.showBlockSheet = false;
        },
        trailing: (): void => {
          this.BlockRestoreAction()
        }
      })

      if (this.vm.blockedSongs().length === 0) {
        Column({ space: SETTINGS_SECTION_STACK_GAP }) {
          Icon({ name: 'music', iconSize: 40, color: Theme.TEXT_3, strokeWidth: 1.5 })
          Text($r('app.string.blocked_empty'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_2)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: SETTINGS_BLOCK_LIST_GAP }) {
          ForEach(this.vm.blockedSongs(), (song: Song) => {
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
                  this.vm.unblockSong(song.id);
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
    .width('100%')
    .height('100%')
    .padding({ left: SHEET_SIDE_PADDING, right: SHEET_SIDE_PADDING, top: SHEET_TOP_PADDING, bottom: 0 })
    .backgroundColor(Immersive.isAvailable() ? Color.Transparent : Theme.BG_ELEV)
  }

  @Builder
  FolderSheet() {
    Column() {
      SheetHeader({
        title: $r('app.string.music_folders'),
        bottomGap: SETTINGS_SHEET_HEADER_GAP,
        onClose: () => {
          this.showFolderSheet = false;
        }
      })

      if (this.vm.folderUris.length === 0) {
        Column({ space: SETTINGS_SECTION_STACK_GAP }) {
          Icon({ name: 'folder', iconSize: 40, color: Theme.TEXT_3, strokeWidth: 1.5 })
          Text($r('app.string.no_music_folders'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_2)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: SETTINGS_BLOCK_LIST_GAP }) {
          ForEach(this.vm.folderUris, (uri: string) => {
            ListItem() {
              Row() {
                this.SettingGlyph('folder')
                Column({ space: 2 }) {
                  Text(MusicFolderService.folderName(uri))
                    .fontSize(Theme.F_LIST_TITLE)
                    .fontColor(Theme.TEXT_1)
                    .width('100%')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (this.vm.folderSyncing && this.vm.folderSyncUri === uri &&
                    this.vm.folderSyncScanned > 0) {
                    Text(I18n.t('sync_song_progress',
                      this.vm.folderSyncProcessed, this.vm.folderSyncScanned))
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

                FolderSongCount({ vm: this.vm, uri: uri })

                if (this.vm.folderSyncing && this.vm.folderSyncUri === uri) {
                  Stack() {
                    LoadingProgress()
                      .width(20)
                      .height(20)
                      .color(Theme.ACCENT)
                  }
                  .width(Theme.HIT_SIZE)
                  .height(Theme.HIT_SIZE)
                } else {
                  TapButton({
                    iconName: 'refresh',
                    hitSize: Theme.HIT_SIZE,
                    visualSize: 28,
                    bg: Theme.TRANSPARENT,
                    useMaterial: false,
                    blurBackdrop: false,
                    iconSize: 20,
                    color: Theme.TEXT_2,
                    accessibilityLabel: I18n.t('sync_this_folder'),
                    onTap: () => {
                      if (this.folderActionsEnabled()) {
                        this.vm.syncMusicFolder(uri, true);
                      }
                    }
                  })
                    .opacity(this.folderActionsEnabled() ? 1 : 0.4)
                }

                TapButton({
                  iconName: 'close',
                  hitSize: Theme.HIT_SIZE,
                  visualSize: 28,
                  bg: Theme.TRANSPARENT,
                  useMaterial: false,
                  blurBackdrop: false,
                  iconSize: 18,
                  color: Theme.TEXT_3,
                  accessibilityLabel: I18n.t('remove_music_folder'),
                  onTap: () => {
                    if (this.folderActionsEnabled()) {
                      this.confirmRemoveFolder(uri);
                    }
                  }
                })
                  .opacity(this.folderActionsEnabled() ? 1 : 0.4)
              }
              .width('100%')
              .height(Theme.ROW_TWO_LINE)
              .padding({ left: SETTINGS_ROW_SIDE_PADDING, right: SETTINGS_ROW_SIDE_PADDING })
            }
          }, (uri: string) => MusicFolderService.dedupKey(uri))
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }

      Row() {
        Icon({ name: 'plus', iconSize: 20, color: Theme.ACCENT, strokeWidth: 2 })
          .margin({ right: SETTINGS_ACTION_GAP })
        Text($r('app.string.add_music_folder'))
          .fontSize(Theme.F_LIST_TITLE)
          .fontColor(Theme.ACCENT)
        Blank()
      }
      .width('100%')
      .height(Theme.ROW_SINGLE)
      .padding({ left: SETTINGS_ROW_SIDE_PADDING, right: SETTINGS_ROW_SIDE_PADDING })
      .borderRadius(Theme.R_THUMB)
      .opacity(this.folderActionsEnabled() ? 1 : 0.4)
      .onClick(() => {
        if (this.folderActionsEnabled()) {
          this.vm.addMusicFolder();
        }
      })

      Button({ type: ButtonType.Capsule, stateEffect: true }) {
        Row({ space: 8 }) {
          if (this.vm.folderSyncing) {
            LoadingProgress()
              .width(18)
              .height(18)
              .color(Theme.ACCENT)
          } else {
            Icon({ name: 'refresh', iconSize: 18, color: Theme.ACCENT, strokeWidth: 2 })
          }
          Text(this.syncAllLabel())
            .fontSize(Theme.F_SECONDARY)
            .fontColor(Theme.ACCENT)
        }
      }
      .width('100%')
      .height(40)
      .backgroundColor(Theme.ACCENT_LT_GLOW)
      .border({ width: 1, color: Theme.STROKE_ACCENT })
      .opacity(this.vm.folderUris.length > 0 ? 1 : 0.4)
      .onClick(() => {
        if (this.canSyncAll()) {
          this.vm.syncAllMusicFolders(true);
        }
      })
      .margin({ top: 2 })
    }
    .width('100%')
    .height('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_TOP_PADDING,
      bottom: SHEET_BOTTOM_PADDING + this.safeBottom
    })
    .backgroundColor(Immersive.isAvailable() ? Color.Transparent : Theme.BG_ELEV)
  }
}
