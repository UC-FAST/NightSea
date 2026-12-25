import { Theme } from '../../common/Theme';
import { Icon } from '../../common/Icons';
import { DISABLED_ACTION_OPACITY } from '../../common/library/LibraryConstants';
import { SettingGlyph } from './SettingGlyph';

const CHEVRON_ICON_SIZE: number = 20;
const TRAILING_TEXT_GAP: number = 6;
const TRAILING_TEXT_LEFT_GAP: number = 8;
const TRAILING_TEXT_MAX_WIDTH: number = 132;
const TRAILING_LOADING_SIZE: number = 16;
const TOGGLE_TOUCH_GUARD_MS: number = 1500;
const TITLE_STACK_GAP: number = 2;
const ROW_VERTICAL_PADDING: number = 8;
const ROW_TITLE_MAX_LINES: number = 3;
const ROW_SUBTITLE_MAX_LINES: number = 2;

export enum SettingsRowHeight {
  ROW_SINGLE = 0,
  ROW_TWO_LINE = 1
}

export enum SettingsRowTrailing {
  NONE = 0,
  TOGGLE = 1,
  CHEVRON = 2,
  TEXT_CHEVRON = 3,
  ACTION = 4
}

/** 设置页统一行：图标、标题/副标题、开关/文本/箭头/自定义操作；副标题可设为可点击文本。 */
@ComponentV2
export struct SettingsRow {
  @Param glyphName: string = '';
  @Param glyphSymbol: Resource | undefined = undefined;
  /** true 时行首 Symbol 横向镜像（如右手图标）。 */
  @Param glyphFlipX: boolean = false;
  /** 状态切换触发器：数值变化时即使图标不变也重放一次过渡动画。 */
  @Param glyphTransitionKey: number = 0;
  @Param title: ResourceStr = '';
  @Param subtitle: string = '';
  /** true 时副标题以强调色显示并可点击，点击触发 onSubtitleTap。 */
  @Param subtitleClickable: boolean = false;
  @Param rowHeight: SettingsRowHeight = SettingsRowHeight.ROW_SINGLE;
  @Param trailing: SettingsRowTrailing = SettingsRowTrailing.NONE;
  @Param rowEnabled: boolean = true;
  /** 行级朗读文本（标题 + 副标题/当前值）；仅箭头行使用。 */
  @Param accessibilityLabel: string = '';
  @Param toggleValue: boolean = false;
  @Param toggleBusy: boolean = false;
  @Param toggleEnabled: boolean = true;
  @Param toggleAccessibilityLabel: string = '';
  /** 仅接受真实触摸后的 onChange，忽略状态回写/重建产生的程序化变更。 */
  @Param guardToggleChanges: boolean = false;
  @Param trailingText: string = '';
  @Param trailingLoading: boolean = false;
  @BuilderParam trailingAction: () => void = this.Empty;

  @Event onTap: () => void = () => {
  };
  @Event onToggle: (isOn: boolean) => void = () => {
  };
  @Event onSubtitleTap: () => void = () => {
  };

  @Local private toggleTouchedAt: number = 0;
  @Local private rowOpacity: number = 1;

  aboutToAppear(): void {
    this.rowOpacity = this.rowEnabled ? 1 : DISABLED_ACTION_OPACITY;
  }

  @Monitor('rowEnabled')
  private onRowEnabledChanged(): void {
    this.getUIContext().animateTo({
      duration: Theme.D_DISABLED,
      curve: Theme.EASE
    }, () => {
      this.rowOpacity = this.rowEnabled ? 1 : DISABLED_ACTION_OPACITY;
    });
  }

  @Builder
  Empty() {
  }

  private isClickable(): boolean {
    return this.trailing === SettingsRowTrailing.CHEVRON ||
      this.trailing === SettingsRowTrailing.TEXT_CHEVRON;
  }

  private rowHeightValue(): number {
    return this.rowHeight === SettingsRowHeight.ROW_TWO_LINE ? Theme.ROW_TWO_LINE : Theme.ROW_SINGLE;
  }

  private rowAccessibilityText(): string {
    return this.isClickable() ? this.accessibilityLabel : '';
  }

  @Builder
  ToggleTrailing() {
    if (this.toggleBusy) {
      LoadingProgress()
        .width(Theme.SPINNER_SIZE_MEDIUM)
        .height(Theme.SPINNER_SIZE_MEDIUM)
        .color(Theme.ACCENT)
        .accessibilityText(this.toggleAccessibilityLabel)
    } else {
      Toggle({ type: ToggleType.Switch, isOn: this.toggleValue })
        .selectedColor(Theme.ACCENT)
        .accessibilityText(this.toggleAccessibilityLabel)
        .enabled(this.rowEnabled && this.toggleEnabled && !this.toggleBusy)
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) {
            this.toggleTouchedAt = Date.now();
          }
        })
        .onChange((isOn: boolean) => {
          if (this.guardToggleChanges && Date.now() - this.toggleTouchedAt > TOGGLE_TOUCH_GUARD_MS) {
            return;
          }
          this.onToggle(isOn);
        })
    }
  }

  @Builder
  TextChevronTrailing() {
    if (this.trailingLoading) {
      LoadingProgress()
        .width(TRAILING_LOADING_SIZE)
        .height(TRAILING_LOADING_SIZE)
        .color(Theme.ACCENT)
        .margin({ right: TRAILING_TEXT_GAP })
    }
    Text(this.trailingText)
      .fontSize(Theme.F_SECONDARY)
      .fontColor(Theme.TEXT_2)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .textAlign(TextAlign.End)
      .constraintSize({ maxWidth: TRAILING_TEXT_MAX_WIDTH })
      .margin({ left: TRAILING_TEXT_LEFT_GAP, right: TRAILING_TEXT_GAP })
    Icon({
      name: 'chevron-right',
      iconSize: CHEVRON_ICON_SIZE,
      color: Theme.TEXT_3,
      strokeWidth: Theme.ICON_STROKE_DEFAULT
    })
      .accessibilityLevel('no')
  }

  @Builder
  ChevronTrailing() {
    Icon({
      name: 'chevron-right',
      iconSize: CHEVRON_ICON_SIZE,
      color: Theme.TEXT_3,
      strokeWidth: Theme.ICON_STROKE_DEFAULT
    })
      .accessibilityLevel('no')
  }

  build() {
    Row() {
      SettingGlyph({
        name: this.glyphName,
        symbol: this.glyphSymbol,
        symbolFlipX: this.glyphFlipX,
        transitionKey: this.glyphTransitionKey
      })

      Column({ space: TITLE_STACK_GAP }) {
        Text(this.title)
          .fontSize(Theme.F_LIST_TITLE)
          .fontColor(Theme.TEXT_1)
          .width('100%')
          .maxLines(ROW_TITLE_MAX_LINES)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(Theme.F_AUX)
            .fontColor(this.subtitleClickable ? Theme.ACCENT : Theme.TEXT_3)
            .width('100%')
            .maxLines(ROW_SUBTITLE_MAX_LINES)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .accessibilityRole(this.subtitleClickable ? AccessibilityRoleType.BUTTON : AccessibilityRoleType.ROLE_NONE)
            .accessibilityLevel(this.subtitleClickable ? 'yes' : 'auto')
            .onClick(() => {
              if (this.subtitleClickable) {
                this.onSubtitleTap();
              }
            })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.trailing === SettingsRowTrailing.TOGGLE) {
        this.ToggleTrailing()
      } else if (this.trailing === SettingsRowTrailing.CHEVRON) {
        this.ChevronTrailing()
      } else if (this.trailing === SettingsRowTrailing.TEXT_CHEVRON) {
        this.TextChevronTrailing()
      } else if (this.trailing === SettingsRowTrailing.ACTION) {
        this.trailingAction()
      }
    }
    .width('100%')
    .constraintSize({ minHeight: this.rowHeightValue() })
    .padding({
      left: Theme.PAGE_PADDING,
      right: Theme.PAGE_PADDING,
      top: ROW_VERTICAL_PADDING,
      bottom: ROW_VERTICAL_PADDING
    })
    .alignItems(VerticalAlign.Center)
    .enabled(this.rowEnabled)
    .opacity(this.rowOpacity)
    .accessibilityText(this.rowAccessibilityText())
    .accessibilityRole(this.isClickable() ? AccessibilityRoleType.BUTTON : AccessibilityRoleType.ROLE_NONE)
    .accessibilityLevel(this.isClickable() ? 'yes' : 'auto')
    .accessibilityGroup(this.isClickable())
    .onClick(() => {
      if (this.isClickable() && this.rowEnabled) {
        this.onTap();
      }
    })
  }
}
