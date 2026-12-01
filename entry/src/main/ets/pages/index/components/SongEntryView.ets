import { SongRow } from '../../../components/SongRow';
import { SongCard } from '../../../components/SongCard';
import { CloudSyncBadgeState } from '../../../model/CloudSyncBadgeState';

/** 曲库行/卡片统一入口：列表布局复用 SongRow，网格布局复用 SongCard。 */
@Component
export struct SongEntryView {
  @Prop songId: string = '';
  @Prop title: string = '';
  @Prop artist: string = '';
  @Prop album: string = '';
  @Prop coverPath: string = '';
  @Prop coverVersion: number = 0;
  @Prop coverSize: number = 160;
  @Prop grid: boolean = false;
  @Prop selectable: boolean = false;
  @Prop selected: boolean = false;
  @Prop isCurrent: boolean = false;
  @Prop playing: boolean = false;
  @Prop highlighted: boolean = false;
  @Prop isFavorite: boolean = false;
  @Prop showActions: boolean = true;
  @Prop moreAlignRight: boolean = false;
  @Prop cloudState: number = 0;
  @Prop downloading: boolean = false;
  @StorageProp('cloudAudioDownloadingIds') private cloudDownloadingIdsMirror: string[] = [];

  private isDownloading(): boolean {
    return this.downloading || this.cloudDownloadingIdsMirror.indexOf(this.songId) >= 0;
  }

  private effectiveCloudState(): number {
    if (!this.isDownloading()) {
      return this.cloudState;
    }
    if (this.cloudState === CloudSyncBadgeState.HIDDEN) {
      return CloudSyncBadgeState.HIDDEN;
    }
    return CloudSyncBadgeState.DOWNLOADING;
  }

  onTap: () => void = () => {
  };
  onLongPress: () => void = () => {
  };
  onFavorite: () => void = () => {
  };
  onMore: () => void = () => {
  };

  build() {
    if (this.grid) {
      SongCard({
        title: this.title,
        artist: this.artist,
        album: this.album,
        coverPath: this.coverPath,
        coverVersion: this.coverVersion,
        coverSize: this.coverSize,
        isCurrent: this.isCurrent,
        playing: this.playing,
        highlighted: this.highlighted,
        selectable: this.selectable,
        selected: this.selected,
        isFavorite: this.isFavorite,
        showActions: this.showActions,
        cloudState: this.effectiveCloudState(),
        downloading: this.isDownloading(),
        onTap: () => {
          this.onTap();
        },
        onLongPress: () => {
          this.onLongPress();
        },
        onFavorite: () => {
          this.onFavorite();
        },
        onMore: () => {
          this.onMore();
        }
      })
    } else {
      SongRow({
        title: this.title,
        artist: this.artist,
        album: this.album,
        coverPath: this.coverPath,
        coverVersion: this.coverVersion,
        isCurrent: this.isCurrent,
        playing: this.playing,
        highlighted: this.highlighted,
        selectable: this.selectable,
        selected: this.selected,
        isFavorite: this.isFavorite,
        showActions: this.showActions,
        moreAlignRight: this.moreAlignRight,
        cloudState: this.effectiveCloudState(),
        downloading: this.isDownloading(),
        onTap: () => {
          this.onTap();
        },
        onLongPress: () => {
          this.onLongPress();
        },
        onFavorite: () => {
          this.onFavorite();
        },
        onMore: () => {
          this.onMore();
        }
      })
    }
  }
}
