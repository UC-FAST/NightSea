import { Theme } from '../../../../common/Theme';
import { Icon } from '../../../../common/Icons';
import { WebDavImportController } from '../../../../service/webdav/WebDavImportController';

interface ProtocolOptionParams {
  iconName: string;
  title: Resource;
  description: Resource;
  onTap: () => void;
}

/** 添加连接前的协议选择视图：WebDAV 或只读 DLNA 媒体服务器。 */
@ComponentV2
export struct NasProtocolChooserView {
  @Require @Param controller: WebDavImportController;

  @Builder
  ProtocolCard(params: ProtocolOptionParams) {
    Row({ space: 14 }) {
      Column() {
        Icon({ name: params.iconName, iconSize: 24, color: Theme.TEXT_2 })
      }
      .width(44)
      .height(44)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.WHITE_05)

      Column({ space: 4 }) {
        Text(params.title)
          .fontSize(Theme.F_LIST_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.TEXT_1)
          .width('100%')
        Text(params.description)
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Icon({ name: 'chevron-right', iconSize: 18, color: Theme.TEXT_3 })
    }
    .width('100%')
    .padding(16)
    .borderRadius(Theme.R_CARD)
    .backgroundColor(Theme.WHITE_045)
    .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
    .accessibilityGroup(true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .accessibilityText(params.title)
    .accessibilityDescription(params.description)
    .onClick(() => {
      params.onTap();
    })
  }

  build() {
    Column({ space: 12 }) {
      Text($r('app.string.nas_protocol_choose_hint'))
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)
        .width('100%')

      this.ProtocolCard({
        iconName: 'externaldrive-3',
        title: $r('app.string.nas_protocol_webdav_title'),
        description: $r('app.string.nas_protocol_webdav_desc'),
        onTap: (): void => {
          this.controller.chooseProtocolWebDav();
        }
      })

      this.ProtocolCard({
        iconName: 'externaldrive-3',
        title: $r('app.string.nas_protocol_dlna_title'),
        description: $r('app.string.nas_protocol_dlna_desc'),
        onTap: (): void => {
          this.controller.chooseProtocolDlna();
        }
      })
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: 12, bottom: 12 })
  }
}
