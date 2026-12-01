import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { CollectionRow } from './CollectionRow';
import { CloudSyncBadgeState } from '../model/CloudSyncBadgeState';

/** 歌单行：直接复用专辑/文件夹共用的集合行布局。 */
@Component
export struct PlaylistRow {
  @Prop name: string = '';
  @Prop songCount: number = 0;
  @Prop coverPath: string = '';
  @Prop coverVersion: number = 0;
  @Prop favorite: boolean = false;
  @Prop selectable: boolean = false;
  @Prop selected: boolean = false;
  @Prop cloudState: number = CloudSyncBadgeState.HIDDEN;
  @Prop revealAnimation: boolean = true;

  onTap: () => void = () => {
  };
  onLongPress: () => void = () => {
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
