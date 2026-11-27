import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';
import { SongRow } from './SongRow';

const ACTION_ICON_SIZE: number = 16;

/** 歌曲 + 右侧单个操作按钮，供播放列表与屏蔽名单共用。 */
@Component
export struct SongActionRow {
  @Prop title: string = '';
  @Prop artist: string = '';
  @Prop album: string = '';
  @Prop coverPath: string = '';
  @Prop coverVersion: number = 0;
  @Prop isCurrent: boolean = false;
  @Prop playing: boolean = false;
  @Prop actionIcon: string = 'close';
  @Prop actionAccessibility: string = '';

  onTap: () => void = () => {
  };
  onAction: () => void = () => {
  };

  build() {
    Row() {
      SongRow({
        title: this.title,
        artist: this.artist,
        album: this.album,
        coverPath: this.coverPath,
        coverVersion: this.coverVersion,
        isCurrent: this.isCurrent,
        playing: this.playing,
        onTap: () => {
          this.onTap();
        }
      })
        .layoutWeight(1)

      Stack() {
        Icon({ name: this.actionIcon, iconSize: ACTION_ICON_SIZE, color: Theme.TEXT_3, strokeWidth: 1.8 })
      }
      .width(Theme.HIT_SIZE)
      .height(Theme.HIT_SIZE)
      .borderRadius(Theme.HIT_SIZE / 2)
      .accessibilityText(this.actionAccessibility)
      .onClick(() => {
        this.onAction();
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }
}
