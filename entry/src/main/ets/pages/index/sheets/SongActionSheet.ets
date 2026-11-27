import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Icon } from '../../../common/Icons';
import { copyPlainText } from '../../../common/Clipboard';
import { SheetHeader } from '../../../components/SheetHeader';
import { CacheService, LyricsSource } from '../../../service/CacheService';
import {
  ACTION_ROW_SIDE_PADDING, SHEET_CONTENT_PADDING, SHEET_HEADER_BOTTOM_GAP
} from '../LibraryConstants';

@Component
export struct SongActionSheet {
  @Prop @Watch('onLyricsSourceInputChanged') songId: string = '';
  @Prop title: string = '';
  @Prop artist: string = '';
  @Prop lyricsMenu: boolean = false;
  @Prop lyricsMenuStandalone: boolean = false;
  @Prop cloudOnly: boolean = false;
  @Prop lyricsSourceLoading: string = '';
  /** 歌词来源版本：父组件变化时刷新来源勾选/高亮。 */
  @Prop @Watch('onLyricsSourceInputChanged') lyricsSourceVersion: number = 0;
  onClose: () => void = () => {};
  onBackLyrics: () => void = () => {};
  onNext: () => void = () => {};
  onAddToQueue: () => void = () => {};
  onAddToPlaylist: () => void = () => {};
  onShare: () => void = () => {};
  onSaveAs: () => void = () => {};
  onOpenLyricsMenu: () => void = () => {};
  onOpenInfo: () => void = () => {};
  onBlock: () => void = () => {};
  onDelete: () => void = () => {};
  onPickLocalLyrics: () => void = () => {};
  onPickLyricsSource: (source: string) => void = () => {};
  onClearLyrics: () => void = () => {};
  /** 当前歌曲已命中的在线歌词源；必须是可观测状态，任一行的高亮才会随来源切换刷新。 */
  @State private activeLyricsSource: string = '';

  aboutToAppear(): void {
    this.syncActiveLyricsSource();
  }

  onLyricsSourceInputChanged(): void {
    this.syncActiveLyricsSource();
  }

  private syncActiveLyricsSource(): void {
    if (this.songId.length === 0) {
      this.activeLyricsSource = '';
      return;
    }
    const origin: LyricsSource = CacheService.getInstance().getLyricsSource(this.songId);
    this.activeLyricsSource = origin.type === 'api' ? origin.detail : '';
  }

  private isSourceActive(source: string): boolean {
    return source.length > 0 && this.activeLyricsSource === source;
  }

  /** 长按标题：把歌名写入系统剪贴板。 */
  private copyTitle(): void {
    copyPlainText(this.getUIContext(), this.title,
      I18n.t('song_title_copied'), I18n.t('song_title_copy_failed'));
  }

  @Builder
  ActionRow(iconName: string, label: ResourceStr, danger: boolean, chevron: boolean, onTap: () => void) {
    Row({ space: 12 }) {
      Icon({
        name: iconName,
        iconSize: Theme.ACTION_ICON,
        color: danger ? Theme.DANGER : Theme.TEXT_2,
        strokeWidth: 1.5
      })
      Text(label)
        .fontSize(Theme.F_LIST_TITLE)
        .fontColor(danger ? Theme.DANGER : Theme.TEXT_1)
      Blank()
      if (chevron) {
        Icon({ name: 'chevron-right', iconSize: 16, color: Theme.TEXT_3, strokeWidth: 1.8 })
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
        strokeWidth: 1.5
      })
      Text(label)
        .fontSize(Theme.F_LIST_TITLE)
        .fontColor(danger ? Theme.DANGER : (this.isSourceActive(source) ? Theme.ACCENT : Theme.TEXT_1))
      Blank()
      if (!danger && source.length > 0 && this.lyricsSourceLoading === source) {
        LoadingProgress()
          .width(18)
          .height(18)
          .color(Theme.ACCENT)
      } else if (!danger && source.length > 0 && this.isSourceActive(source)) {
        Icon({ name: 'check', iconSize: 18, color: Theme.ACCENT, strokeWidth: 2 })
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

  build() {
    Column() {
      if (this.lyricsMenu) {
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

        this.LyricsSourceItem('folder', $r('app.string.choose_local_lyrics'), '', false)
        this.LyricsSourceItem('lyrics', $r('app.string.source_netease'), 'netease', false)
        this.LyricsSourceItem('lyrics', $r('app.string.source_qq'), 'qq', false)
        this.LyricsSourceItem('lyrics', $r('app.string.source_lrclib'), 'lrclib', false)
        this.LyricsSourceItem('trash', $r('app.string.clear'), 'clear', true)
      } else {
        SheetHeader({
          title: this.title,
          subtitle: this.artist,
          titleMarquee: true,
          onTitleLongPress: () => {
            this.copyTitle();
          },
          onClose: () => {
            this.onClose();
          }
        })

        this.ActionRow('next', $r('app.string.play_next'), false, false, () => {
          this.onNext();
        })
        this.ActionRow('list', $r('app.string.add_to_queue'), false, false, () => {
          this.onAddToQueue();
        })
        this.ActionRow('add-songlist', $r('app.string.add_to_playlist'), false, true, () => {
          this.onAddToPlaylist();
        })
        if (!this.cloudOnly) {
          this.ActionRow('lyrics', $r('app.string.lyrics_menu'), false, true, () => {
            this.onOpenLyricsMenu();
          })
          this.ActionRow('share', $r('app.string.share_song'), false, false, () => {
            this.onShare();
          })
          this.ActionRow('save', $r('app.string.save_as'), false, false, () => {
            this.onSaveAs();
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
