import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { CollectionRow } from './CollectionRow';
import { CloudSyncBadgeState } from '../model/CloudSyncBadgeState';

/** 歌单行：直接复用专辑/文件夹共用的集合行布局。 */
@ComponentV2
export struct PlaylistRow {
  @Param name: string = '';
  @Param songCount: number = 0;
  @Param coverPath: string = '';
  @Param coverVersion: number = 0;
  @Param favorite: boolean = false;
  @Param selectable: boolean = false;
  @Param selected: boolean = false;
  @Param cloudState: number = CloudSyncBadgeState.HIDDEN;
  @Param revealAnimation: boolean = true;
  /** 非空时暴露读屏自定义动作（如进入多选管理）。 */
  @Param longPressActionLabel: string = '';

  @Event onTap: () => void = () => {
  };
  @Event onLongPress: () => void = () => {
  };

  build() {
    CollectionRow({
      title: this.name,
      countText: I18n.plural('song_count_short', this.songCount),
      coverPath: this.coverPath,
      coverVersion: this.coverVersion,
      favorite: this.favorite,
      selectable: this.selectable,
      selected: this.selected,
      cloudState: this.cloudState,
      revealAnimation: this.revealAnimation,
      longPressActionLabel: this.longPressActionLabel,
      trailingInset: Theme.PAGE_PADDING,
      onTap: () => {
        this.onTap();
      },
      onLongPress: () => {
        this.onLongPress();
      }
    })
  }
}
