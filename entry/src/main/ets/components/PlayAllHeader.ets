import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PlayCircle } from './PlayCircle';
import { TapButton } from './TapButton';
import { sourceFilterIconName } from '../pages/index/LibraryTypes';
import {
  HEADER_TEXT_SHADOW_OFFSET_Y, HEADER_TEXT_SHADOW_RADIUS
} from '../pages/index/LibraryConstants';

const PLAY_ALL_TITLE_SIZE: number = 18;
const ACTION_VISUAL_SIZE: number = 36;
const ACTION_ICON_SIZE: number = 22;
const HEADER_ACTION_GAP: number = 12;
const HEADER_VERTICAL_MARGIN: number = 12;

/** 歌曲列表和歌单详情共用的「播放全部 + 多选」标题栏。 */
@Component
export struct PlayAllHeader {
  @Prop count: number = 0;
  @Prop showSort: boolean = false;
  @Prop showSource: boolean = true;
  @Prop showPlayAll: boolean = true;
  @Prop showManage: boolean = true;
  @Prop title: string = '';
  @Prop countLabel: string = '';
  @Prop sortIconName: string = 'sort';
  @Prop sourceFilter: number = 0;
  @Prop textShadow: boolean = false;
  onPlayAll: () => void = () => {
  };
  onSource: () => void = () => {
  };
  onSort: () => void = () => {
  };
  onManage: () => void = () => {
  };

  build() {
    Row({ space: HEADER_ACTION_GAP }) {
      if (this.showPlayAll) {
        PlayCircle({
          diameter: Theme.HIT_SIZE_LARGE,
          accessibilityLabel: I18n.t('play_all'),
          onTap: () => {
            this.onPlayAll();
          }
        })

        Row() {
          Text(this.title.length > 0 ? this.title : $r('app.string.play_all_count', this.count))
            .fontSize(PLAY_ALL_TITLE_SIZE)
            .fontWeight(FontWeight.Bold)
            .fontColor(Theme.TEXT_1)
            .textShadow({
              radius: this.textShadow ? HEADER_TEXT_SHADOW_RADIUS : 0,
              color: this.textShadow ? Theme.TEXT_SHADOW : Theme.TRANSPARENT,
              offsetX: 0,
              offsetY: this.textShadow ? HEADER_TEXT_SHADOW_OFFSET_Y : 0
            })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .height(Theme.HIT_SIZE_LARGE)
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.onPlayAll();
        })
      } else {
        Column({ space: 2 }) {
          Text(this.title)
            .fontSize(PLAY_ALL_TITLE_SIZE)
            .fontWeight(FontWeight.Bold)
            .fontColor(Theme.TEXT_1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.countLabel.length > 0) {
            Text(this.countLabel)
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.TEXT_2)
              .textShadow({
                radius: this.textShadow ? HEADER_TEXT_SHADOW_RADIUS : 0,
                color: this.textShadow ? Theme.TEXT_SHADOW : Theme.TRANSPARENT,
                offsetX: 0,
                offsetY: this.textShadow ? HEADER_TEXT_SHADOW_OFFSET_Y : 0
              })
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .height(Theme.HIT_SIZE_LARGE)
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Start)
      }

      if (this.showSource) {
        TapButton({
          iconName: sourceFilterIconName(this.sourceFilter),
          hitSize: Theme.HIT_SIZE,
          visualSize: ACTION_VISUAL_SIZE,
          bg: Theme.TRANSPARENT,
          iconSize: ACTION_ICON_SIZE,
          color: Theme.TEXT_2,
          accessibilityLabel: I18n.t('source_filter'),
          onTap: () => {
            this.onSource();
          }
        })
      }

      if (this.showSort) {
        TapButton({
          iconName: this.sortIconName,
          hitSize: Theme.HIT_SIZE,
          visualSize: ACTION_VISUAL_SIZE,
          bg: Theme.TRANSPARENT,
          iconSize: ACTION_ICON_SIZE,
          color: Theme.TEXT_2,
          accessibilityLabel: I18n.t('sort'),
          onTap: () => {
            this.onSort();
          }
        })
      }

      if (this.showManage) {
        TapButton({
          iconName: 'checklist',
          hitSize: Theme.HIT_SIZE,
          visualSize: ACTION_VISUAL_SIZE,
          bg: Theme.TRANSPARENT,
          iconSize: ACTION_ICON_SIZE,
          color: Theme.TEXT_2,
          accessibilityLabel: I18n.t('manage'),
          onTap: () => {
            this.onManage();
          }
        })
      }
    }
    .width('100%')
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
    .margin({ top: HEADER_VERTICAL_MARGIN, bottom: HEADER_VERTICAL_MARGIN })
  }
}
