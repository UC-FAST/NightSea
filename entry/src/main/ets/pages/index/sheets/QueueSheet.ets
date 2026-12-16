import { LengthMetrics } from '@kit.ArkUI';
import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Song } from '../../../model/Song';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { SheetPadPreset, SheetScaffold } from '../../../components/SheetScaffold';
import { SongActionRow } from '../../../components/SongActionRow';
import { TapButton } from '../../../components/TapButton';
import { EmptyStateView } from '../../../components/EmptyStateView';
import {
  SHEET_HEADER_BOTTOM_GAP_LARGE, SURFACE_FADE_LENGTH
} from '../../../common/LayoutConstants';
import { SHEET_INITIAL_SCROLL_DELAY_MS } from '../../../common/Timing';
import { QUEUE_ITEM_GAP, QUEUE_LIST_MIN_HEIGHT } from '../../../common/library/LibraryConstants';

@ComponentV2
export struct QueueSheet {
  @Require @Param vm: PlayerViewModel;
  @Param currentSongId: string = '';
  @Param listHeight: number = QUEUE_LIST_MIN_HEIGHT;
  @Param languageVersion: number = 0;
  @Event onClose: () => void = () => {};
  @Event onClear: () => void = () => {};
  @Event onSaveToPlaylist: () => void = () => {};
  @Event onPlay: (songId: string) => void = () => {};
  @Event onRemove: (song: Song) => void = () => {};
  @Local private queueCountValue: number = 0;
  private source: ArrayDataSource<Song> = new ArrayDataSource<Song>();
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

  @Monitor('vm.queueIds', 'vm.onlineQueueVersion', 'vm.libraryVersion', 'vm.blockedIds', 'vm.cloudBadge',
    'vm.cloudAudioDownloadingIds', 'vm.cloudSourceFilterAvailable')
  onQueueVersionChanged(mon?: IMonitor): void {
    const songs: Song[] = this.vm.currentQueueSongs();
    this.queueCountValue = songs.length;
    this.source.setItemsIfChanged(songs);
  }

  /** 空态与计数读取镜像值，同时建立队列版本依赖。 */
  private queueCount(): number {
    this.vm.queueIds;
    this.vm.onlineQueueVersion;
    return this.queueCountValue;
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
      } catch (err) { // silent-ok: 首帧定位失败时保持列表默认位置
      }
    }, SHEET_INITIAL_SCROLL_DELAY_MS);
  }

  @Builder
  SaveAction() {
    TapButton({
      iconName: 'add-songlist',
      hitSize: Theme.HIT_SIZE,
      bg: Theme.WHITE_05,
      iconSize: Theme.ICON_SIZE_SMALL,
      color: Theme.TEXT_1,
      accessibilityLabel: I18n.t('save_to_playlist'),
      onTap: () => {
        this.onSaveToPlaylist();
      }
    })
  }

  /** 清空队列前二次确认，避免垃圾桶单击直接清空。 */
  private confirmClearQueue(): void {
    this.getUIContext().showAlertDialog({
      title: I18n.t('clear_queue'),
      message: I18n.t('clear_queue_confirm_message'),
      autoCancel: true,
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('clear_queue_confirm_action'),
        fontColor: Theme.DANGER,
        action: () => {
          this.onClear();
        }
      }
    });
  }

  @Builder
  ClearAction() {
    TapButton({
      iconName: 'trash',
      hitSize: Theme.HIT_SIZE,
      bg: Theme.WHITE_05,
      iconSize: Theme.ICON_SIZE_SMALL,
      color: Theme.DANGER,
      accessibilityLabel: I18n.t('clear_queue'),
      onTap: () => {
        this.confirmClearQueue();
      }
    })
  }

  @Builder
  HeaderActions() {
    Row({ space: 8 }) {
      if (!this.vm.isOnlinePlayback() && this.queueCount() > 0) {
        this.SaveAction()
      }
      this.ClearAction()
    }
  }

  @Builder
  QueueContent() {
    if (this.queueCount() === 0) {
      Column() {
        EmptyStateView({
          iconName: 'music',
          title: I18n.t('queue_empty'),
          compact: true,
          fill: true
        })
      }
      .width('100%')
      .height(this.listHeight)
    } else {
      List({ space: QUEUE_ITEM_GAP, scroller: this.listScroller }) {
        LazyForEach(this.source, (song: Song) => {
          ListItem() {
            SongActionRow({
              title: song.title,
              artist: song.artist,
              album: song.album,
              coverPath: song.coverPath,
              coverVersion: this.vm.coverVersion,
              isCurrent: song.id === this.currentSongId,
              playing: this.vm.isPlaying,
              actionIcon: 'close',
              actionAccessibility: I18n.t('remove_from_queue'),
              showAction: true,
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

  build() {
    SheetScaffold({
      headerTitle: $r('app.string.play_queue_title'),
      headerSubtitle: I18n.plural('queue_count', this.queueCount()),
      headerBottomGap: SHEET_HEADER_BOTTOM_GAP_LARGE,
      padPreset: SheetPadPreset.COMPACT,
      headerActionColor: Theme.TEXT_1,
      onClose: () => {
        this.onClose();
      },
      trailing: (): void => {
        this.HeaderActions()
      },
      content: (): void => {
        this.QueueContent()
      }
    })
  }
}
