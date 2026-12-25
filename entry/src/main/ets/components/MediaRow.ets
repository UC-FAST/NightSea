import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { SearchHighlightSegment, searchHighlightSegments } from '../common/SearchHighlight';

const TEXT_STACK_GAP: number = 4;
const TITLE_ROW_GAP: number = 6;

/** 歌曲行/歌单行共用的列表行骨架：统一行高、标题层级、按压反馈和长按行为。 */
@ComponentV2
export struct MediaRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param highlight: boolean = false;
  /** 已归一化的搜索词：非空时高亮标题/副标题中的命中片段。 */
  @Param highlightQuery: string = '';
  /** 标题最大行数：歌曲行默认 2 行，集合行传 1 保持单行省略。 */
  @Param maxTitleLines: number = 2;
  /** 无障碍自定义操作，由调用方注入；默认不添加。 */
  @Param customActions: AccessibilityCustomAction[] = [];
  /** 覆盖默认的「标题 + 副标题」朗读文本。 */
  @Param accessibilityLabelOverride: string = '';
  /** 是否把整行合并成一个无障碍节点；行内含按钮时保持 false。 */
  @Param accessibilityGroupContent: boolean = false;
  /** 无障碍状态描述，例如「已选择」「不可用」。 */
  @Param accessibilityStateText: string = '';

  @Event onTap: () => void = () => {
  };
  @Event onLongPress: () => void = () => {
  };

  @BuilderParam leading: () => void = this.Empty;
  @BuilderParam trailing: () => void = this.Empty;

  @Local private pressed: boolean = false;
  @Local private longPressed: boolean = false;
  /** 与标题/副标题文字列同步的实际高度，用于右侧操作区等高。 */
  @Local private trailingHeight: number = Theme.HIT_SIZE;

  @Builder
  Empty() {
  }

  private accessibilityLabel(): string {
    if (this.accessibilityLabelOverride.length > 0) {
      return this.accessibilityLabelOverride;
    }
    if (this.subtitle.length === 0) {
      return this.title;
    }
    return `${this.title}${I18n.t('clause_separator')}${this.subtitle}`;
  }

  private titleSegments(): SearchHighlightSegment[] {
    return searchHighlightSegments(this.title, this.highlightQuery);
  }

  private subtitleSegments(): SearchHighlightSegment[] {
    return searchHighlightSegments(this.subtitle, this.highlightQuery);
  }

  build() {
    Row() {
      this.leading()

      Column({ space: TEXT_STACK_GAP }) {
        Row({ space: TITLE_ROW_GAP }) {
          if (this.titleSegments().length > 0) {
            Text() {
              ForEach(this.titleSegments(), (segment: SearchHighlightSegment, index: number) => {
                if (segment.highlighted) {
                  Span(segment.text)
                    .fontColor(Theme.SEARCH_HIT)
                    .fontWeight(FontWeight.Medium)
                } else {
                  Span(segment.text)
                }
              }, (segment: SearchHighlightSegment, index: number) =>
                `${index}-${segment.highlighted ? 1 : 0}-${segment.text}`)
            }
            .fontSize(Theme.F_LIST_TITLE)
            .fontWeight(this.highlight ? FontWeight.Medium : FontWeight.Regular)
            .fontColor(this.highlight ? Theme.ACCENT : Theme.TEXT_1)
            .maxLines(this.maxTitleLines)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
            .accessibilityLevel('no')
          } else {
            Text(this.title)
              .fontSize(Theme.F_LIST_TITLE)
              .fontWeight(this.highlight ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.highlight ? Theme.ACCENT : Theme.TEXT_1)
              .maxLines(this.maxTitleLines)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
              .accessibilityLevel('no')
          }
        }
        .width('100%')

        if (this.subtitle.length > 0) {
          Row({ space: TITLE_ROW_GAP }) {
            if (this.subtitleSegments().length > 0) {
              Text() {
                ForEach(this.subtitleSegments(), (segment: SearchHighlightSegment, index: number) => {
                  if (segment.highlighted) {
                    Span(segment.text)
                      .fontColor(Theme.SEARCH_HIT)
                      .fontWeight(FontWeight.Medium)
                  } else {
                    Span(segment.text)
                  }
                }, (segment: SearchHighlightSegment, index: number) =>
                  `${index}-${segment.highlighted ? 1 : 0}-${segment.text}`)
              }
              .layoutWeight(1)
              .fontSize(Theme.F_SECONDARY)
              .fontColor(this.highlight ? Theme.ACCENT : Theme.TEXT_3)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .accessibilityLevel('no')
            } else {
              Text(this.subtitle)
                .layoutWeight(1)
                .fontSize(Theme.F_SECONDARY)
                .fontColor(this.highlight ? Theme.ACCENT : Theme.TEXT_3)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .accessibilityLevel('no')
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .onAreaChange((oldValue: Area, newValue: Area) => {
        const measured: number = Number(newValue.height);
        if (!Number.isNaN(measured) && Math.abs(measured - this.trailingHeight) > 0.5) {
          this.trailingHeight = measured;
        }
      })

      Row() {
        this.trailing()
      }
      .height(this.trailingHeight)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.ROW_TWO_LINE })
    .alignItems(VerticalAlign.Center)
    .borderRadius(Theme.R_ROW)
    .scale({ x: this.pressed ? Theme.PRESS_ROW : 1, y: this.pressed ? Theme.PRESS_ROW : 1 })
    .animation({ duration: Theme.D_PRESS, curve: Theme.EASE })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.longPressed = false;
        this.pressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      if (this.longPressed) {
        this.longPressed = false;
        return;
      }
      this.onTap();
    })
    .gesture(LongPressGesture({ repeat: false, duration: Theme.LONG_PRESS_MS })
      .onAction(() => {
        this.longPressed = true;
        this.pressed = false;
        this.onLongPress();
      }))
    .accessibilityText(this.accessibilityLabel())
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .accessibilityGroup(this.accessibilityGroupContent)
    .accessibilityStateDescription(this.accessibilityStateText)
    .accessibilityCustomActions(this.customActions.length > 0 ? this.customActions : undefined)
  }
}
