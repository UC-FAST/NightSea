import { LengthMetrics } from '@kit.ArkUI';
import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Icon } from '../../../common/Icons';
import { Song } from '../../../model/Song';
import { SheetHeader } from '../../../components/SheetHeader';
import { SongActionRow } from '../../../components/SongActionRow';
import { TapButton } from '../../../components/TapButton';
import { SURFACE_FADE_LENGTH } from '../../../common/LayoutConstants';
import {
  QUEUE_ITEM_GAP, SHEET_HEADER_BOTTOM_GAP_LARGE, SHEET_SIDE_PADDING, SHEET_TOP_PADDING
} from '../LibraryConstants';

@Component
export struct QueueSheet {
  @Prop songs: Song[] = [];
  @Prop currentSongId: string = '';
  @Prop coverVersion: number = 0;
  @Prop listHeight: number = 200;
  @Prop languageVersion: number = 0;
  onClose: () => void = () => {};
  onClear: () => void = () => {};
  onSaveToPlaylist: () => void = () => {};
  onPlay: (songId: string) => void = () => {};
  onRemove: (song: Song) => void = () => {};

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
      if (this.songs.length > 0) {
        this.SaveAction()
      }
      this.ClearAction()
    }
  }

  build() {
    Column() {
      SheetHeader({
        title: $r('app.string.play_queue_title'),
        subtitle: I18n.plural('queue_count', this.songs.length),
        bottomGap: SHEET_HEADER_BOTTOM_GAP_LARGE,
        onClose: () => {
          this.onClose();
        },
        trailing: (): void => {
          this.HeaderActions()
        }
      })

      if (this.songs.length === 0) {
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
        List({ space: QUEUE_ITEM_GAP }) {
          ForEach(this.songs, (song: Song) => {
            ListItem() {
              SongActionRow({
                title: song.title,
                artist: song.artist,
                album: song.album,
                coverPath: song.coverPath,
                coverVersion: this.coverVersion,
                isCurrent: song.id === this.currentSongId,
                actionIcon: 'close',
                actionAccessibility: I18n.t('remove_from_queue'),
                onTap: () => {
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
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(SURFACE_FADE_LENGTH) })
      }
    }
    .width('100%')
    .padding({ left: SHEET_SIDE_PADDING, right: SHEET_SIDE_PADDING, top: SHEET_TOP_PADDING, bottom: 0 })
  }
}
