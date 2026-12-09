import { Theme } from '../common/Theme';
import { SheetHeader } from './SheetHeader';
import {
  SHEET_BOTTOM_PADDING, SHEET_SIDE_PADDING, SHEET_SORT_TOP_PADDING, SHEET_TOP_PADDING
} from '../common/LayoutConstants';

export enum SheetPadPreset {
  COMPACT = 0,
  TIGHT = 1,
  STANDARD = 2,
  FLUSH = 3,
  CONTENT = 4
}

/** 半模态统一骨架：标题、内边距、底部 inset、可选全高和背景。 */
@ComponentV2
export struct SheetScaffold {
  @Param headerTitle: ResourceStr = '';
  @Param headerSubtitle: string = '';
  @Param showBack: boolean = false;
  @Param showClose: boolean = true;
  @Param titleMarquee: boolean = false;
  @Param titleLongPressA11y: string = '';
  @Param headerBottomGap: number = 8;
  @Param padPreset: SheetPadPreset = SheetPadPreset.STANDARD;
  /** 负值使用 preset 的顶部/底部间距。 */
  @Param topPadding: number = -1;
  @Param bottomPadding: number = -1;
  /** 键盘或安全区附加在底部。 */
  @Param bottomInset: number = 0;
  @Param bodySpacing: number = 0;
  @Param fillHeight: boolean = false;
  @Param surfaceColor: string = Theme.TRANSPARENT;

  @Event onBack: () => void = () => {
  };
  @Event onClose: () => void = () => {
  };
  @Event onTitleLongPress: () => void = () => {
  };
  @BuilderParam trailing: () => void = this.Empty;
  @BuilderParam content: () => void = this.EmptyBody;

  @Builder
  Empty() {
  }

  @Builder
  EmptyBody() {
  }

  private presetTop(): number {
    if (this.padPreset === SheetPadPreset.TIGHT) {
      return SHEET_SORT_TOP_PADDING;
    }
    if (this.padPreset === SheetPadPreset.FLUSH) {
      return 0;
    }
    return SHEET_TOP_PADDING;
  }

  private presetBottom(): number {
    if (this.padPreset === SheetPadPreset.TIGHT) {
      return SHEET_BOTTOM_PADDING - 4;
    }
    if (this.padPreset === SheetPadPreset.STANDARD) {
      return SHEET_BOTTOM_PADDING;
    }
    if (this.padPreset === SheetPadPreset.CONTENT) {
      return SHEET_BOTTOM_PADDING - 4;
    }
    return 0;
  }

  private resolvedTop(): number {
    return this.topPadding >= 0 ? this.topPadding : this.presetTop();
  }

  private resolvedBottom(): number {
    const base: number = this.bottomPadding >= 0 ? this.bottomPadding : this.presetBottom();
    return base + this.bottomInset;
  }

  @Builder
  Header() {
    SheetHeader({
      title: this.headerTitle,
      subtitle: this.headerSubtitle,
      showBack: this.showBack,
      showClose: this.showClose,
      titleMarquee: this.titleMarquee,
      titleLongPressA11y: this.titleLongPressA11y,
      bottomGap: this.headerBottomGap,
      onBack: () => {
        this.onBack();
      },
      onClose: () => {
        this.onClose();
      },
      onTitleLongPress: () => {
        this.onTitleLongPress();
      },
      trailing: (): void => {
        this.trailing()
      }
    })
  }

  build() {
    if (this.fillHeight) {
      Column({ space: this.bodySpacing }) {
        this.Header()
        this.content()
      }
      .width('100%')
      .height('100%')
      .padding({
        left: SHEET_SIDE_PADDING,
        right: SHEET_SIDE_PADDING,
        top: this.resolvedTop(),
        bottom: this.resolvedBottom()
      })
      .backgroundColor(this.surfaceColor)
    } else {
      Column({ space: this.bodySpacing }) {
        this.Header()
        this.content()
      }
      .width('100%')
      .padding({
        left: SHEET_SIDE_PADDING,
        right: SHEET_SIDE_PADDING,
        top: this.resolvedTop(),
        bottom: this.resolvedBottom()
      })
      .backgroundColor(this.surfaceColor)
    }
  }
}
