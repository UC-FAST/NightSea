import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { DISABLED_ACTION_OPACITY } from '../../../common/library/LibraryConstants';
import { SongRow } from '../../../components/SongRow';
import { SongCard } from '../../../components/SongCard';
import { CloudSyncBadgeState } from '../../../model/CloudSyncBadgeState';
import { appUiState } from '../../../viewmodel/AppUiState';
import { nasUploadProgressState } from '../../../viewmodel/NasUploadProgressState';

/** 曲库行/卡片统一入口：列表布局复用 SongRow，网格布局复用 SongCard。 */
@ComponentV2
export struct SongEntryView {
  @Param songId: string = '';
  @Param title: string = '';
  @Param artist: string = '';
  @Param album: string = '';
  /** 仅文件名命中时的副标题兜底（文件名）；空串沿用歌手 - 专辑。 */
  @Param subtitleOverride: string = '';
  /** 已归一化的搜索词：非空时高亮标题/副标题中的命中片段。 */
  @Param highlightQuery: string = '';
  @Param coverPath: string = '';
  @Param coverVersion: number = 0;
  /** 内容刷新版本：仅用于让参数更新闭包在原地修改 Song 后重新求值。 */
  @Param contentRevision: number = 0;
  @Param coverSize: number = 160;
  /** 非空时用图标替代封面，用于远端文件夹等无封面行。 */
  @Param leadingIcon: string = '';
  @Param grid: boolean = false;
  @Param selectable: boolean = false;
  @Param selected: boolean = false;
  @Param isCurrent: boolean = false;
  @Param playing: boolean = false;
  @Param highlighted: boolean = false;
  @Param isFavorite: boolean = false;
  @Param showActions: boolean = true;
  @Param showFavorite: boolean = true;
  @Param cloudState: number = CloudSyncBadgeState.HIDDEN;
  /** NAS 在线歌曲：封面右下角显示外接盘来源徽标。 */
  @Param remoteOnly: boolean = false;
  @Param downloading: boolean = false;
  /** NAS 当前歌曲下载进度 0..1；-1 表示非当前下载项。 */
  @Param nasDownloadProgress: number = -1;
  /** NAS 下载队列中的等待状态。 */
  @Param nasDownloadQueued: boolean = false;
  /** NAS 下载完成、正在导入本地曲库。 */
  @Param nasDownloadImporting: boolean = false;
  /** NAS 下载与导入刚完成，短暂显示满环 + check。 */
  @Param nasDownloadCompleted: boolean = false;
  /** 管理模式下的不可操作行（如 NAS 文件夹）：整体置灰并禁用交互。 */
  @Param disabledRow: boolean = false;

  private isDownloading(): boolean {
    return this.downloading || appUiState.isCloudAudioDownloading(this.songId);
  }

  private isUploading(): boolean {
    return this.effectiveCloudState() === CloudSyncBadgeState.UPLOADING;
  }

  private uploadProgress(): number {
    return nasUploadProgressState.uploadProgressForSong(this.songId);
  }

  private uploadQueued(): boolean {
    return nasUploadProgressState.isSongQueued(this.songId);
  }

  private uploadCompleted(): boolean {
    return nasUploadProgressState.isSongCompleted(this.songId);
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
        subtitleOverride: this.subtitleOverride,
        highlightQuery: this.highlightQuery,
        coverPath: this.coverPath,
        coverVersion: this.coverVersion,
        coverSize: this.coverSize,
        leadingIcon: this.leadingIcon,
        isCurrent: this.isCurrent,
        playing: this.playing,
        highlighted: this.highlighted,
        selectable: this.selectable,
        selected: this.selected,
        isFavorite: this.isFavorite,
        showActions: this.showActions,
        showFavorite: this.showFavorite,
        cloudState: this.effectiveCloudState(),
        remoteOnly: this.remoteOnly,
        downloading: this.isDownloading(),
        uploading: this.isUploading(),
        nasDownloadProgress: this.nasDownloadProgress,
        nasDownloadQueued: this.nasDownloadQueued,
        nasDownloadImporting: this.nasDownloadImporting,
        nasDownloadCompleted: this.nasDownloadCompleted,
        nasUploadProgress: this.uploadProgress(),
        nasUploadQueued: this.uploadQueued(),
        nasUploadCompleted: this.uploadCompleted(),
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
        .enabled(!this.disabledRow)
        .opacity(this.disabledRow ? DISABLED_ACTION_OPACITY : 1)
        .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })
    } else {
      SongRow({
        title: this.title,
        artist: this.artist,
        album: this.album,
        subtitleOverride: this.subtitleOverride,
        highlightQuery: this.highlightQuery,
        coverPath: this.coverPath,
        coverVersion: this.coverVersion,
        leadingIcon: this.leadingIcon,
        isCurrent: this.isCurrent,
        playing: this.playing,
        highlighted: this.highlighted,
        selectable: this.selectable,
        selected: this.selected,
        isFavorite: this.isFavorite,
        showActions: this.showActions,
        showFavorite: this.showFavorite,
        cloudState: this.effectiveCloudState(),
        remoteOnly: this.remoteOnly,
        downloading: this.isDownloading(),
        uploading: this.isUploading(),
        nasDownloadProgress: this.nasDownloadProgress,
        nasDownloadQueued: this.nasDownloadQueued,
        nasDownloadImporting: this.nasDownloadImporting,
        nasDownloadCompleted: this.nasDownloadCompleted,
        nasUploadProgress: this.uploadProgress(),
        nasUploadQueued: this.uploadQueued(),
        nasUploadCompleted: this.uploadCompleted(),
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
        .enabled(!this.disabledRow)
        .opacity(this.disabledRow ? DISABLED_ACTION_OPACITY : 1)
        .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })
    }
  }
}
