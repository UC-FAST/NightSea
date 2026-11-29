import { LengthMetrics } from '@kit.ArkUI';
import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Icon } from '../../../common/Icons';
import { Song } from '../../../model/Song';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { SheetHeader } from '../../../components/SheetHeader';
import { SongActionRow } from '../../../components/SongActionRow';
import { TapButton } from '../../../components/TapButton';
import {
  SHEET_HEADER_BOTTOM_GAP_LARGE, SHEET_SIDE_PADDING, SHEET_TOP_PADDING, SURFACE_FADE_LENGTH
} from '../../../common/LayoutConstants';
import { SHEET_INITIAL_SCROLL_DELAY_MS } from '../../../common/Timing';
import { QUEUE_ITEM_GAP } from '../../../common/library/LibraryConstants';

@Component
export struct QueueSheet {
  @ObjectLink vm: PlayerViewModel;
  /** 队列版本：变化时从 VM 重新同步数据源，避免 @Prop 拷贝整个歌曲数组。 */
  @Prop @Watch('onQueueVersionChanged') queueVersion: number = 0;
  @Prop @Watch('onQueueVersionChanged') libraryVersion: number = 0;
  @Prop @Watch('onQueueVersionChanged') blockedVersion: number = 0;
  @Prop currentSongId: string = '';
  @Prop coverVersion: number = 0;
  @Prop listHeight: number = 200;
  @Prop languageVersion: number = 0;
  onClose: () => void = () => {};
  onClear: () => void = () => {};
  onSaveToPlaylist: () => void = () => {};
  onPlay: (songId: string) => void = () => {};
  onRemove: (song: Song) => void = () => {};
  private source: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  @State private totalCount: number = 0;
  private listScroller: Scroller = new Scroller();
  private didInitialScroll: boolean = false;
  private initialScrollTimer: number = -1;

  aboutToAppear(): void {
    this.onQueueVersionChanged();
  }

  aboutToDisappear(): void {
    if (this.initialScrollTimer >= 0) {
      clearTimeout(this.initialScrollTimer);
      this.initialScrollTimer = -1;
    }
  }

  onQueueVersionChanged(): void {
    this.source.setItems(this.vm.currentQueueSongs());
    this.totalCount = this.source.totalCount();
  }

  private scrollToCurrentOnOpen(): void {
    if (this.didInitialScroll || this.currentSongId.length === 0) {
      return;
    }
    const songs: Song[] = this.vm.currentQueueSongs();
    let index: number = -1;
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].id === this.currentSongId) {
        index = i;
        break;
      }
    }
    if (index < 0) {
      return;
    }
    this.didInitialScroll = true;
    this.initialScrollTimer = setTimeout(() => {
      this.initialScrollTimer = -1;
      try {
        this.listScroller.scrollToIndex(index, false, ScrollAlign.CENTER);
      } catch (err) {
      }
    }, SHEET_INITIAL_SCROLL_DELAY_MS);
  }

  @Builder
  SaveAction() {
    TapButton({
      iconName: 'save',
      hitSize: Theme.HIT_SIZE,
      bg: Theme.WHITE_05,
      iconSize: 18,
      color: Theme.TEXT_2,
      accessibilityLabel: I18n.t('save_to_playlist'),
      onTap: () => {
        this.onSaveToPlaylist();
      }
    })
  }

  @Builder
  ClearAction() {
    TapButton({
      iconName: 'trash',
      hitSize: Theme.HIT_SIZE,
      bg: Theme.WHITE_05,
      iconSize: 18,
      color: Theme.TEXT_2,
      accessibilityLabel: I18n.t('clear_queue'),
      onTap: () => {
        this.onClear();
      }
    })
  }

  @Builder
  HeaderActions() {
    Row({ space: 8 }) {
      if (this.totalCount > 0) {
        this.SaveAction()
      }
      this.ClearAction()
    }
  }

  build() {
    Column() {
      SheetHeader({
        title: $r('app.string.play_queue_title'),
        subtitle: I18n.plural('queue_count', this.totalCount),
        bottomGap: SHEET_HEADER_BOTTOM_GAP_LARGE,
        onClose: () => {
          this.onClose();
        },
        trailing: (): void => {
          this.HeaderActions()
        }
      })

      if (this.totalCount === 0) {
        Column({ space: 10 }) {
          Icon({ name: 'music', iconSize: 40, color: Theme.TEXT_3, strokeWidth: 1.5 })
          Text($r('app.string.queue_empty'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_2)
        }
        .width('100%')
        .height(this.listHeight)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: QUEUE_ITEM_GAP, scroller: this.listScroller }) {
          LazyForEach(this.source, (song: Song) => {
            ListItem() {
              SongActionRow({
                title: song.title,
                artist: song.artist,
                album: song.album,
                coverPath: song.coverPath,
                coverVersion: this.coverVersion,
                isCurrent: song.id === this.currentSongId,
                playing: this.vm.isPlaying,
                actionIcon: 'close',
                actionAccessibility: I18n.t('remove_from_queue'),
                onTap: () => {
                  if (song.id === this.currentSongId) {
                    this.vm.toggle();
                    return;
                  }
                  this.onPlay(song.id);
                },
                onAction: () => {
                  this.onRemove(song);
                }
              })
            }
          }, (song: Song) => `${song.id}-${this.languageVersion}`)
        }
        .width('100%')
        .height(this.listHeight)
        .onAppear(() => {
          this.scrollToCurrentOnOpen();
        })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(SURFACE_FADE_LENGTH) })
      }
    }
    .width('100%')
    .backgroundColor(Theme.BG_ELEV)
    .padding({ left: SHEET_SIDE_PADDING, right: SHEET_SIDE_PADDING, top: SHEET_TOP_PADDING, bottom: 0 })
  }
}
