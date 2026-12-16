import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Icon } from '../../../common/Icons';
import { copyPlainText } from '../../../common/Clipboard';
import { SheetHeader } from '../../../components/SheetHeader';
import { CacheService, LyricsSource } from '../../../service/CacheService';
import { Song } from '../../../model/Song';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { LyricsSubmenu } from '../../../common/library/LibraryTypes';
import { clampLrcOffset, formatLrcOffset, hasTimedLyrics, LRC_OFFSET_BUTTON_STEP_MS,
  LRC_OFFSET_MAX_MS, LRC_OFFSET_MIN_MS, LRC_OFFSET_SLIDER_STEP_MS, readLrcOffset }
  from '../../../model/Lyrics';
import { ACTION_ROW_SIDE_PADDING } from '../../../common/library/LibraryConstants';
import {
  UploadTargetKind,
  resolveUploadTargetKind,
  uploadTargetIconName
} from '../../../common/library/UploadTargetRules';
import {
  SHEET_ACTION_TILE_ICON, SHEET_ACTION_TILE_SIZE, SHEET_CONTENT_PADDING, SHEET_HEADER_BOTTOM_GAP,
  SHEET_SECTION_GAP
} from '../../../common/LayoutConstants';

const ACTION_TILE_LABEL_GAP: number = 6;

@ComponentV2
export struct SongActionSheet {
  @Require @Param vm: PlayerViewModel;
  @Param songId: string = '';
  @Param title: string = '';
  @Param artist: string = '';
  @Param lyricsMenu: boolean = false;
  @Param lyricsMenuStandalone: boolean = false;
  @Param lyricsSubmenu: LyricsSubmenu = LyricsSubmenu.NONE;
  @Param cloudOnly: boolean = false;
  /** NAS 在线歌曲：只提供下载导入与歌曲信息。 */
  @Param onlineOnly: boolean = false;
  /** 已登录且云同步开启时才允许上传到云端。 */
  @Param cloudUploadAvailable: boolean = false;
  /** 当前歌曲是否可上传到云端（仅本地可上传）。 */
  @Param cloudUploadLocalOnly: boolean = false;
  /** 存在已保存 NAS 连接时才允许上传到 NAS。 */
  @Param nasUploadAvailable: boolean = false;
  /** 当前歌曲是否可上传到 NAS。 */
  @Param nasUploadLocalOnly: boolean = false;
  /** 来自歌单二级页且歌曲属于当前歌单时，主操作显示「移除」。 */
  @Param removeFromPlaylist: boolean = false;
  @Param lyricsSourceLoading: string = '';
  @Param desktopLyricSupported: boolean = false;
  /** 歌词来源签名：父组件变化时刷新来源勾选/高亮。 */
  @Param lyricsSourceSignature: string = '';
  @Event onClose: () => void = () => {};
  @Event onBackLyrics: () => void = () => {};
  @Event onNext: () => void = () => {};
  @Event onAddToQueue: () => void = () => {};
  @Event onAddToPlaylist: () => void = () => {};
  @Event onRemoveFromPlaylist: () => void = () => {};
  @Event onShare: () => void = () => {};
  @Event onSaveAs: () => void = () => {};
  @Event onUploadCloud: () => void = () => {};
  @Event onUploadNas: () => void = () => {};
  @Event onUploadMenu: () => void = () => {};
  @Event onDownloadCloud: () => void = () => {};
  @Event onDownloadImport: () => void = () => {};
  @Event onOpenInfo: () => void = () => {};
  @Event onBlock: () => void = () => {};
  @Event onDelete: () => void = () => {};
  @Event onPickLocalLyrics: () => void = () => {};
  @Event onPickLyricsSource: (source: string) => void = () => {};
  @Event onClearLyrics: () => void = () => {};
  @Event onLyricsSubmenuChange: (submenu: LyricsSubmenu) => void = () => {};
  @Event onSetDesktopLyricEnabled: (enabled: boolean) => void = (enabled: boolean): void => {};
  @Event onSetLyricsOffset: (offsetMs: number) => boolean = (offsetMs: number): boolean => false;
  @Event onToast: (message: string) => void = () => {};
  /** 当前歌曲已命中的在线歌词源；必须是可观测状态，任一行的高亮才会随来源切换刷新。 */
  @Local private activeLyricsSource: string = '';
  @Local private lyricsOffsetMs: number = 0;
  @Local private lyricsOffsetAvailable: boolean = false;
  /** 菜单内开关镜像；回前台或系统状态变化时与 VM 同步。 */
  @Local private desktopLyricOn: boolean = false;

  aboutToAppear(): void {
    this.syncActiveLyricsSource();
    this.syncLyricsOffsetState();
    this.desktopLyricOn = this.vm.desktopLyricEnabled;
    this.vm.setDesktopLyricUiListener((): void => {
      this.desktopLyricOn = this.vm.desktopLyricEnabled;
    });
  }

  aboutToDisappear(): void {
    this.vm.setDesktopLyricUiListener(undefined);
  }

  @Monitor('songId')
  onSongIdChanged(mon?: IMonitor): void {
    this.syncActiveLyricsSource();
    this.syncLyricsOffsetState();
  }

  @Monitor('lyricsSourceSignature')
  onLyricsSourceSignatureChanged(mon?: IMonitor): void {
    this.syncActiveLyricsSource();
    this.syncLyricsOffsetState();
  }

  /** 进入偏移页时始终按缓存文件重算，确保无 offset 时滑杆回到 0。 */
  @Monitor('lyricsSubmenu')
  onLyricsSubmenuChanged(mon?: IMonitor): void {
    if (this.lyricsSubmenu === LyricsSubmenu.OFFSET) {
      this.syncLyricsOffsetState();
    }
  }

  private isOnlineSong(): boolean {
    const current: Song | undefined = this.vm.currentSong();
    return this.vm.isOnlinePlayback() && current !== undefined && current.id === this.songId;
  }

  private uploadTargetKind(): UploadTargetKind {
    if (this.cloudOnly || this.onlineOnly) {
      return UploadTargetKind.NONE;
    }
    return resolveUploadTargetKind(this.cloudUploadAvailable && this.cloudUploadLocalOnly,
      this.nasUploadAvailable && this.nasUploadLocalOnly);
  }

  private uploadTargetLabel(kind: UploadTargetKind): ResourceStr {
    if (kind === UploadTargetKind.CLOUD) {
      return $r('app.string.cloud_audio_upload_to_cloud');
    }
    if (kind === UploadTargetKind.NAS) {
      return $r('app.string.nas_upload_song');
    }
    return $r('app.string.manage_upload_short');
  }

  private handleUploadTap(): void {
    const kind: UploadTargetKind = this.uploadTargetKind();
    if (kind === UploadTargetKind.CLOUD) {
      this.onUploadCloud();
      return;
    }
    if (kind === UploadTargetKind.NAS) {
      this.onUploadNas();
      return;
    }
    if (kind === UploadTargetKind.BOTH) {
      this.onUploadMenu();
    }
  }

  private syncActiveLyricsSource(): void {
    if (this.songId.length === 0) {
      this.activeLyricsSource = '';
      return;
    }
    if (this.isOnlineSong()) {
      this.activeLyricsSource = this.vm.lyrics.onlineLyricsSource(this.songId);
      return;
    }
    const origin: LyricsSource = CacheService.getInstance().data.lyrics.getLyricsSource(this.songId);
    this.activeLyricsSource = origin.type === 'api' ? origin.detail : '';
  }

  /** 从当前歌曲歌词内容读取偏移，并判断是否具备时间轴；在线歌词来自会话内存。 */
  private syncLyricsOffsetState(): void {
    if (this.songId.length === 0) {
      this.lyricsOffsetMs = 0;
      this.lyricsOffsetAvailable = false;
      return;
    }
    const content: string = this.vm.lyrics.lyricsContent(this.songId);
    this.lyricsOffsetMs = content.length > 0 ? clampLrcOffset(readLrcOffset(content)) : 0;
    this.lyricsOffsetAvailable = content.length > 0 && hasTimedLyrics(content);
  }

  private openLyricsOffset(): void {
    this.syncLyricsOffsetState();
    if (!this.lyricsOffsetAvailable) {
      this.onToast(I18n.t('lyrics_offset_unavailable'));
      return;
    }
    this.onLyricsSubmenuChange(LyricsSubmenu.OFFSET);
  }

  private offsetText(): string {
    return formatLrcOffset(this.lyricsOffsetMs);
  }

  private commitLyricsOffset(value: number): void {
    const next: number = clampLrcOffset(value);
    if (this.onSetLyricsOffset(next)) {
      this.lyricsOffsetMs = next;
      return;
    }
    this.syncLyricsOffsetState();
  }

  private stepLyricsOffset(deltaMs: number): void {
    this.commitLyricsOffset(this.lyricsOffsetMs + deltaMs);
  }

  private isSourceActive(source: string): boolean {
    if (this.vm.cloudLyricsAppliedSongId.length > 0 &&
      this.vm.cloudLyricsAppliedSongId === this.songId) {
      return source === 'cloud';
    }
    return source.length > 0 && this.activeLyricsSource === source;
  }

  /** 长按标题：把歌名写入系统剪贴板。 */
  private copyTitle(): void {
    copyPlainText(this.getUIContext(), this.title,
      I18n.t('song_title_copied'), I18n.t('song_title_copy_failed'));
  }

  @Builder
  ActionTile(iconName: string, label: string, onTap: () => void) {
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Column({ space: ACTION_TILE_LABEL_GAP }) {
        Column() {
          Icon({
            name: iconName,
            iconSize: SHEET_ACTION_TILE_ICON,
            color: Theme.TEXT_1,
            strokeWidth: Theme.ICON_STROKE_THIN
          })
        }
        .width(SHEET_ACTION_TILE_SIZE)
        .height(SHEET_ACTION_TILE_SIZE)
        .borderRadius(Theme.R_CARD)
        .backgroundColor(Theme.WHITE_06)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        Text(label)
          .width('100%')
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_2)
          .textAlign(TextAlign.Center)
          .lineHeight(16)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
    .layoutWeight(1)
    .padding(0)
    .borderRadius(0)
    .backgroundColor(Color.Transparent)
    .accessibilityText(label)
    .onClick(() => {
      onTap();
    })
  }

  @Builder
  PrimaryActions() {
    Row() {
      this.ActionTile('next', I18n.t('play_next'), () => {
        this.onNext();
      })
      this.ActionTile('play-queue', I18n.t('add_to_queue'), () => {
        this.onAddToQueue();
      })
      if (this.removeFromPlaylist) {
        this.ActionTile('remove', I18n.t('remove_from_playlist'), () => {
          this.onRemoveFromPlaylist();
        })
      } else {
        this.ActionTile('add-songlist', I18n.t('add_to_playlist'), () => {
          this.onAddToPlaylist();
        })
      }
      if (!this.cloudOnly) {
        this.ActionTile('share', I18n.t('share_song'), () => {
          this.onShare();
        })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .margin({ bottom: SHEET_SECTION_GAP })
  }

  @Builder
  ActionRow(iconName: string, label: ResourceStr, danger: boolean, chevron: boolean, onTap: () => void) {
    Row({ space: 12 }) {
      Icon({
        name: iconName,
        iconSize: Theme.ACTION_ICON,
        color: danger ? Theme.DANGER : Theme.TEXT_2,
        strokeWidth: Theme.ICON_STROKE_THIN
      })
      Text(label)
        .fontSize(Theme.F_LIST_TITLE)
        .fontColor(danger ? Theme.DANGER : Theme.TEXT_1)
      Blank()
      if (chevron) {
        Icon({ name: 'chevron-right', iconSize: 16, color: Theme.TEXT_3,         strokeWidth: Theme.ICON_STROKE_DEFAULT })
      }
    }
    .width('100%')
    .height(Theme.ACTION_ROW)
    .padding({ left: ACTION_ROW_SIDE_PADDING, right: ACTION_ROW_SIDE_PADDING })
    .borderRadius(Theme.R_THUMB)
    .onClick(() => {
      onTap();
    })
  }

  @Builder
  LyricsSourceItem(iconName: string, label: ResourceStr, source: string, danger: boolean) {
    Row({ space: 12 }) {
      Icon({
        name: iconName,
        iconSize: Theme.ACTION_ICON,
        color: danger ? Theme.DANGER : Theme.TEXT_2,
        strokeWidth: Theme.ICON_STROKE_THIN
      })
      Text(label)
        .fontSize(Theme.F_LIST_TITLE)
        .fontColor(danger ? Theme.DANGER : (this.isSourceActive(source) ? Theme.ACCENT : Theme.TEXT_1))
      Blank()
      if (!danger && source.length > 0 && this.lyricsSourceLoading === source) {
        LoadingProgress()
          .width(Theme.SPINNER_SIZE_SMALL)
          .height(Theme.SPINNER_SIZE_SMALL)
          .color(Theme.ACCENT)
      } else if (!danger && source.length > 0 && this.isSourceActive(source)) {
        Icon({ name: 'check', iconSize: Theme.ICON_SIZE_SMALL, color: Theme.ACCENT, strokeWidth: Theme.ICON_STROKE_BOLD })
      }
    }
    .width('100%')
    .height(Theme.ACTION_ROW)
    .padding({ left: ACTION_ROW_SIDE_PADDING, right: ACTION_ROW_SIDE_PADDING })
    .borderRadius(Theme.R_THUMB)
    .backgroundColor(!danger && source.length > 0 && this.isSourceActive(source)
      ? Theme.ACCENT_LT_GLOW : Color.Transparent)
    .onClick(() => {
      if (this.lyricsSourceLoading.length > 0) {
        return;
      }
      if (source.length === 0) {
        this.onPickLocalLyrics();
      } else if (source === 'clear') {
        this.onClearLyrics();
      } else {
        this.onPickLyricsSource(source);
      }
    })
  }

  @Builder
  OffsetStepButton(iconName: string, label: string, deltaMs: number) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Icon({ name: iconName, iconSize: 20, color: Theme.TEXT_1,         strokeWidth: Theme.ICON_STROKE_DEFAULT })
    }
    .width(Theme.HIT_SIZE_LARGE)
    .height(Theme.HIT_SIZE_LARGE)
    .padding(0)
    .borderRadius(Theme.R_FULL)
    .backgroundColor(Theme.WHITE_06)
    .accessibilityText(label)
    .onClick(() => {
      this.stepLyricsOffset(deltaMs);
    })
  }

  @Builder
  LyricsOffsetPanel() {
    Column({ space: 10 }) {
      Text($r('app.string.lyrics_offset_current'))
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)
      Text(this.offsetText())
        .fontSize(Theme.F_PAGE_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.TEXT_1)
      Slider({
        value: this.lyricsOffsetMs,
        min: LRC_OFFSET_MIN_MS,
        max: LRC_OFFSET_MAX_MS,
        step: LRC_OFFSET_SLIDER_STEP_MS
      })
        .width('100%')
        .selectedColor(Theme.ACCENT)
        .trackColor(Theme.TRACK_UNPLAYED)
        .blockColor(Theme.ACCENT)
        .accessibilityText(I18n.t('lyrics_offset_slider'))
        .accessibilityDescription(this.offsetText())
        .onChange((value: number, mode: SliderChangeMode) => {
          this.lyricsOffsetMs = Math.round(value);
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            this.commitLyricsOffset(this.lyricsOffsetMs);
          }
        })
      Row({ space: 12 }) {
        this.OffsetStepButton('remove', I18n.t('lyrics_offset_earlier'), -LRC_OFFSET_BUTTON_STEP_MS)
        Button({ type: ButtonType.Normal, stateEffect: true }) {
          Text($r('app.string.lyrics_offset_reset'))
            .fontSize(Theme.F_SECONDARY)
            .fontColor(Theme.TEXT_1)
        }
        .height(Theme.HIT_SIZE)
        .padding({ left: 18, right: 18 })
        .borderRadius(Theme.R_FULL)
        .backgroundColor(Theme.WHITE_06)
        .accessibilityText(I18n.t('lyrics_offset_reset'))
        .onClick(() => {
          this.commitLyricsOffset(0);
        })
        this.OffsetStepButton('plus-circle', I18n.t('lyrics_offset_later'), LRC_OFFSET_BUTTON_STEP_MS)
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .margin({ top: 4 })
    }
    .width('100%')
    .padding({ top: 4, bottom: 8 })
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    Column() {
      if (this.lyricsMenu) {
        if (this.lyricsSubmenu === LyricsSubmenu.SOURCES) {
          SheetHeader({
            title: $r('app.string.lyrics_change'),
            showBack: true,
            bottomGap: SHEET_HEADER_BOTTOM_GAP,
            onBack: () => {
              this.onLyricsSubmenuChange(LyricsSubmenu.NONE);
            },
            onClose: () => {
              this.onClose();
            }
          })

          if (!this.isOnlineSong()) {
            this.LyricsSourceItem('folder', $r('app.string.choose_local_lyrics'), '', false)
          }
          if (!this.isOnlineSong() && this.vm.cloudSourceFilterAvailable) {
            this.LyricsSourceItem('cloud-sync', $r('app.string.source_cloud_sync'), 'cloud', false)
          }
          this.LyricsSourceItem('lyrics', $r('app.string.source_netease'), 'netease', false)
          this.LyricsSourceItem('lyrics', $r('app.string.source_qq'), 'qq', false)
          this.LyricsSourceItem('lyrics', $r('app.string.source_lrclib'), 'lrclib', false)
          this.LyricsSourceItem('trash', $r('app.string.clear'), 'clear', true)
        } else if (this.lyricsSubmenu === LyricsSubmenu.OFFSET) {
          SheetHeader({
            title: $r('app.string.lyrics_offset'),
            showBack: true,
            bottomGap: SHEET_HEADER_BOTTOM_GAP,
            onBack: () => {
              this.onLyricsSubmenuChange(LyricsSubmenu.NONE);
            },
            onClose: () => {
              this.onClose();
            }
          })

          this.LyricsOffsetPanel()
        } else {
          SheetHeader({
            title: $r('app.string.lyrics_menu'),
            showBack: !this.lyricsMenuStandalone,
            bottomGap: SHEET_HEADER_BOTTOM_GAP,
            onBack: () => {
              this.onBackLyrics();
            },
            onClose: () => {
              this.onClose();
            }
          })

          this.ActionRow('lyrics', $r('app.string.lyrics_change'), false, true, () => {
            this.onLyricsSubmenuChange(LyricsSubmenu.SOURCES);
          })
          this.ActionRow('lyrics-offset', $r('app.string.lyrics_offset'), false, true, () => {
            this.openLyricsOffset();
          })
          if (this.desktopLyricSupported || this.vm.desktopLyricEnabled) {
            Row({ space: 12 }) {
              Icon({
                name: 'lyrics',
                iconSize: Theme.ACTION_ICON,
                color: Theme.TEXT_2,
                strokeWidth: Theme.ICON_STROKE_THIN
              })
              Text($r('app.string.desktop_lyrics'))
                .fontSize(Theme.F_LIST_TITLE)
                .fontColor(Theme.TEXT_1)
              Blank()
              Toggle({ type: ToggleType.Switch, isOn: this.desktopLyricOn })
                .selectedColor(Theme.ACCENT)
                .onChange((enabled: boolean): void => {
                  if (enabled === this.desktopLyricOn) {
                    return;
                  }
                  this.desktopLyricOn = enabled;
                  this.onSetDesktopLyricEnabled(enabled);
                })
            }
            .width('100%')
            .height(Theme.ACTION_ROW)
            .padding({ left: ACTION_ROW_SIDE_PADDING, right: ACTION_ROW_SIDE_PADDING })
          }
        }
      } else if (this.onlineOnly) {
        SheetHeader({
          title: this.title,
          subtitle: this.artist,
          onClose: () => {
            this.onClose();
          }
        })

        this.ActionRow('download', $r('app.string.webdav_download_import'), false, false, () => {
          this.onDownloadImport();
        })
        this.ActionRow('info', $r('app.string.song_info'), false, true, () => {
          this.onOpenInfo();
        })
      } else {
        SheetHeader({
          title: this.title,
          subtitle: this.artist,
          titleMarquee: true,
          titleLongPressA11y: I18n.t('copy_song_title_a11y'),
          onTitleLongPress: () => {
            this.copyTitle();
          },
          onClose: () => {
            this.onClose();
          }
        })

        this.PrimaryActions()
        if (this.cloudOnly) {
          this.ActionRow('download', $r('app.string.cloud_audio_download_song'), false, false, () => {
            this.onDownloadCloud();
          })
        }
        if (!this.cloudOnly) {
          this.ActionRow('save', $r('app.string.save_as'), false, false, () => {
            this.onSaveAs();
          })
        }
        if (this.uploadTargetKind() !== UploadTargetKind.NONE) {
          this.ActionRow(uploadTargetIconName(this.uploadTargetKind()),
            this.uploadTargetLabel(this.uploadTargetKind()), false, false, () => {
              this.handleUploadTap();
            })
        }
        this.ActionRow('info', $r('app.string.song_info'), false, true, () => {
          this.onOpenInfo();
        })
        this.ActionRow('block', $r('app.string.block_song_title'), true, false, () => {
          this.onBlock();
        })
        this.ActionRow('trash', $r('app.string.delete_song'), true, false, () => {
          this.onDelete();
        })
      }
    }
    .width('100%')
    .padding({
      left: SHEET_CONTENT_PADDING,
      right: SHEET_CONTENT_PADDING,
      top: SHEET_CONTENT_PADDING,
      bottom: SHEET_CONTENT_PADDING
    })
  }
}
