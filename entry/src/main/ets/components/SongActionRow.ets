import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { SongRow } from './SongRow';

const ACTION_ICON_SIZE: number = 16;

/** 歌曲 + 右侧单个操作按钮，供播放列表与屏蔽名单共用。 */
@ComponentV2
export struct SongActionRow {
  @Param title: string = '';
  @Param artist: string = '';
  @Param album: string = '';
  @Param coverPath: string = '';
  @Param coverVersion: number = 0;
  @Param isCurrent: boolean = false;
  @Param playing: boolean = false;
  @Param actionIcon: string = 'close';
  @Param actionAccessibility: string = '';
  /** 在线只读队列隐藏行尾操作按钮。 */
  @Param showAction: boolean = true;

  @Event onTap: () => void = () => {
  };
  @Event onAction: () => void = () => {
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
        longPressActionLabel: '',
        onTap: () => {
          this.onTap();
        }
      })
        .layoutWeight(1)

      if (this.showAction) {
        Stack() {
          Icon({ name: this.actionIcon, iconSize: ACTION_ICON_SIZE, color: Theme.TEXT_3, strokeWidth: 1.8 })
        }
        .width(Theme.HIT_SIZE)
        .height(Theme.HIT_SIZE)
        .borderRadius(Theme.HIT_SIZE / 2)
        .accessibilityText(this.actionAccessibility.length > 0
          ? this.actionAccessibility
          : I18n.t('action_a11y'))
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityLevel('yes')
        .onClick(() => {
          this.onAction();
        })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }
}
