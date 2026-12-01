import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PlayCircle } from './PlayCircle';
import { TapButton } from './TapButton';
import { sourceFilterIconName } from '../common/library/LibraryTypes';
import {
  HEADER_ACTION_GAP, HEADER_ACTION_ICON_SIZE, HEADER_VERTICAL_MARGIN, PLAY_ALL_TITLE_SIZE
} from '../common/LayoutConstants';

/** 歌曲列表和歌单详情共用的「播放全部 + 多选」标题栏。 */
@Component
export struct PlayAllHeader {
  /** 已本地化的「播放全部 N」文案：由调用方用 I18n.t 解析，Text 才能随计数变化刷新。 */
  @Prop playAllText: string = '';
  @Prop showSort: boolean = false;
  @Prop showSource: boolean = true;
  @Prop showManage: boolean = true;
  @Prop title: string = '';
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
      PlayCircle({
        diameter: Theme.HIT_SIZE_LARGE,
        accessibilityLabel: I18n.t('play_all'),
        onTap: () => {
          this.onPlayAll();
        }
      })

      Row() {
        // 不能用带格式参数的 $r：Text 复用同一资源 id 时不会按新参数重解析，导入后数字会停留在旧值。
        Text(this.title.length > 0 ? this.title : this.playAllText)
          .fontSize(PLAY_ALL_TITLE_SIZE)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.TEXT_1)
          .textShadow({
            radius: this.textShadow ? Theme.TEXT_SHADOW_RADIUS : 0,
            color: this.textShadow ? Theme.TEXT_SHADOW : Theme.TRANSPARENT,
            offsetX: 0,
            offsetY: this.textShadow ? Theme.TEXT_SHADOW_OFFSET_Y : 0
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

      if (this.showSource) {
        TapButton({
          iconName: sourceFilterIconName(this.sourceFilter),
          hitSize: Theme.HIT_SIZE,
          visualSize: Theme.CONTROL_VISUAL_SIZE,
          bg: Theme.TRANSPARENT,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: Theme.TEXT_1,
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
          visualSize: Theme.CONTROL_VISUAL_SIZE,
          bg: Theme.TRANSPARENT,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: Theme.TEXT_1,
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
          visualSize: Theme.CONTROL_VISUAL_SIZE,
          bg: Theme.TRANSPARENT,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: Theme.TEXT_1,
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
