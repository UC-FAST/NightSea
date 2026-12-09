import { Theme } from '../common/Theme';

/** 下载中的封面覆盖层：半透明遮罩 + 居中进度圈。 */
@ComponentV2
export struct DownloadingOverlay {
  @Param coverDimension: number = Theme.ROW_COVER;
  @Param coverRadius: number = Theme.ROW_COVER / 2;
  @Param spinnerSize: number = 28;
  @Param spinnerColor: string = Theme.ACCENT;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width(this.coverDimension)
        .height(this.coverDimension)
        .borderRadius(this.coverRadius)
        .backgroundColor(Theme.MASK_52)
        .hitTestBehavior(HitTestMode.None)
        .accessibilityLevel('no')

      LoadingProgress()
        .width(this.spinnerSize)
        .height(this.spinnerSize)
        .color(this.spinnerColor)
    }
    .width(this.coverDimension)
    .height(this.coverDimension)
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no')
  }
}
