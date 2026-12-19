import { LengthMetrics } from '@kit.ArkUI';
import { Theme } from '../../common/Theme';
import { I18n } from '../../common/I18n';
import { Icon } from '../../common/Icons';
import { MediaRow } from '../MediaRow';

const COVER_TRAILING_GAP: number = 12;
const ARROW_ICON_SIZE: number = 16;
const PLUS_ICON_RATIO: number = 0.25;
const GRID_TITLE_GAP: number = 8;

/** 歌单/NAS 列表/网格末尾的「新增」入口。 */
@ComponentV2
export struct AddPlaylistTile {
  @Param grid: boolean = false;
  @Param coverSize: number = 150;
  /** 列表模式箭头右侧内缩；与同一列表中 CollectionRow 的 trailingInset 保持一致。 */
  @Param trailingInset: number = 0;
  /** 入口文案由调用方传入，确保语言切换时随父组件重建。 */
  @Param label: string = '';
  @Event onTap: () => void = () => {
  };

  private displayLabel(): string {
    return this.label.length > 0 ? this.label : I18n.t('new_playlist');
  }

  private plusIconSize(dimension: number): number {
    return dimension * PLUS_ICON_RATIO;
  }

  @Builder
  PlusCover(dimension: number, radius: number) {
    Stack() {
      Icon({
        name: 'plus',
        iconSize: this.plusIconSize(dimension),
        color: Theme.ACCENT,
        strokeWidth: 1.8
      })
    }
    .width(dimension)
    .height(dimension)
    .borderRadius(radius)
    .backgroundColor(Theme.WHITE_08)
    .border({
      width: 1.5,
      color: Theme.TEXT_3,
      style: BorderStyle.Dashed,
      dashWidth: LengthMetrics.vp(6),
      dashGap: LengthMetrics.vp(8)
    })
    .accessibilityLevel('no')
  }

  @Builder
  ListLeading() {
    Row() {
      this.PlusCover(Theme.ROW_COVER, Theme.ROW_COVER / 2)
    }
    .margin({ right: COVER_TRAILING_GAP })
  }

  @Builder
  ListTrailing() {
    Row() {
      Icon({
        name: 'chevron-right',
        iconSize: ARROW_ICON_SIZE,
        color: Theme.TEXT_3,
        strokeWidth: 1.8
      })
        .accessibilityLevel('no')
    }
    .padding({ right: this.trailingInset })
  }

  build() {
    if (this.grid) {
      Column() {
        this.PlusCover(this.coverSize, Theme.R_CARD)
        Text(this.displayLabel())
          .width('100%')
          .fontSize(Theme.F_LIST_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: GRID_TITLE_GAP })
      }
      .width(this.coverSize)
      .alignItems(HorizontalAlign.Start)
      .accessibilityText(this.displayLabel())
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityLevel('yes')
      .accessibilityGroup(true)
      .onClick(() => {
        this.onTap();
      })
    } else {
      MediaRow({
        title: this.displayLabel(),
        maxTitleLines: 1,
        accessibilityGroupContent: true,
        onTap: () => {
          this.onTap();
        },
        leading: (): void => {
          this.ListLeading()
        },
        trailing: (): void => {
          this.ListTrailing()
        }
      })
    }
  }
}
