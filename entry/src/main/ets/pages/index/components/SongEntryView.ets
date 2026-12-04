import { I18n } from '../../../common/I18n';
import { SongRow } from '../../../components/SongRow';
import { SongCard } from '../../../components/SongCard';
import { CloudSyncBadgeState } from '../../../model/CloudSyncBadgeState';
import { appUiState } from '../../../viewmodel/AppUiState';

/** 曲库行/卡片统一入口：列表布局复用 SongRow，网格布局复用 SongCard。 */
@ComponentV2
export struct SongEntryView {
  @Param songId: string = '';
  @Param title: string = '';
  @Param artist: string = '';
  @Param album: string = '';
  @Param coverPath: string = '';
  @Param coverVersion: number = 0;
  @Param coverSize: number = 160;
  @Param grid: boolean = false;
  @Param selectable: boolean = false;
  @Param selected: boolean = false;
  @Param isCurrent: boolean = false;
  @Param playing: boolean = false;
  @Param highlighted: boolean = false;
  @Param isFavorite: boolean = false;
  @Param showActions: boolean = true;
  @Param moreAlignRight: boolean = false;
  @Param cloudState: number = 0;
  @Param downloading: boolean = false;

  private isDownloading(): boolean {
    return this.downloading || appUiState.cloudAudioDownloadingIds.indexOf(this.songId) >= 0;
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

  @Event onTap: () => void = () => {
  };
  @Event onLongPress: () => void = () => {
  };
  @Event onFavorite: () => void = () => {
  };
  @Event onMore: () => void = () => {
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
        longPressActionLabel: I18n.t('more_actions_a11y'),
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
