import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Song } from '../../../model/Song';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { SheetHeader } from '../../../components/SheetHeader';
import { SongRow } from '../../../components/SongRow';
import { EmptyStateView } from '../../../components/EmptyStateView';
import {
  SHEET_SIDE_PADDING, SHEET_TOP_PADDING
} from '../../../common/LayoutConstants';

/** 专辑/歌手二级菜单：同一半模态内的歌曲列表。 */
@ComponentV2
export struct GroupSongsSheet {
  @Param title: string = '';
  @Param songs: Song[] = [];
  @Param currentSongId: string = '';
  @Param playing: boolean = false;
  @Param coverVersion: number = 0;
  @Param languageVersion: number = 0;
  @Event onBack: () => void = () => {
  };
  @Event onClose: () => void = () => {
  };
  @Event onPlaySong: (song: Song) => void = () => {
  };

  private source: ArrayDataSource<Song> = new ArrayDataSource<Song>();

  aboutToAppear(): void {
    this.source.setItems(this.songs);
  }

  @Monitor('songs')
  onSongsChanged(mon?: IMonitor): void {
    this.source.setItemsIfChanged(this.songs);
  }

  build() {
    Column() {
      SheetHeader({
        title: this.title,
        subtitle: I18n.plural('song_count_short', this.songs.length),
        showBack: true,
        onBack: () => {
          this.onBack();
        },
        onClose: () => {
          this.onClose();
        }
      })

      if (this.songs.length === 0) {
        EmptyStateView({
          iconName: 'music',
          title: I18n.t('no_songs_title'),
          fill: false,
          compact: true
        })
          .layoutWeight(1)
      } else {
        List() {
          LazyForEach(this.source, (song: Song) => {
            ListItem() {
              SongRow({
                title: song.title,
                artist: song.artist,
                album: song.album,
                coverPath: song.coverPath,
                coverVersion: this.coverVersion,
                isCurrent: song.id === this.currentSongId,
                playing: this.playing,
                showActions: false,
                onTap: () => {
                  this.onPlaySong(song);
                }
              })
            }
          }, (song: Song) =>
            `${song.id}-${this.coverVersion}-${this.languageVersion}`)
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_TOP_PADDING
    })
  }
}
