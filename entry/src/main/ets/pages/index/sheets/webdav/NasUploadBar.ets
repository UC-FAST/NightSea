import { BusinessError } from '@kit.BasicServicesKit';
import { Theme } from '../../../../common/Theme';
import { I18n } from '../../../../common/I18n';
import { noteFailure } from '../../../../common/SafeTask';
import { SHEET_BUTTON_HEIGHT } from '../../../../common/LayoutConstants';
import { WebDavUploadController } from '../../../../service/webdav/WebDavUploadController';

/** NAS 上传面板底部“上传N首”按钮：独立组件，目录切换时保持节点不被重建。 */
@ComponentV2
export struct NasUploadBar {
  @Require @Param controller: WebDavUploadController;
  @Event onStarted: () => void = () => {
  };

  build() {
    Column() {
      Text(I18n.t('nas_upload_here', this.controller.totalCount))
        .fontSize(Theme.F_SECONDARY)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.controller.canUpload() ? Theme.ON_ACCENT : Theme.TEXT_3)
        .width('100%')
        .height(SHEET_BUTTON_HEIGHT)
        .textAlign(TextAlign.Center)
        .borderRadius(Theme.R_FULL)
        .backgroundColor(this.controller.canUpload() ? Theme.ACCENT : Theme.WHITE_06)
        .accessibilityText(I18n.t('nas_upload_here', this.controller.totalCount))
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityLevel('yes')
        .accessibilityStateDescription(this.controller.canUpload() ? '' : I18n.t('disabled_a11y'))
        .onClick(() => {
          if (!this.controller.canUpload()) {
            return;
          }
          this.controller.startUpload().catch((err: BusinessError) => {
            noteFailure('WebDavUpload', 'startUpload', err);
          });
          this.onStarted();
        })
    }
    .width('100%')
    .padding({ top: 4 })
  }
}
