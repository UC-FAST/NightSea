import { Theme } from '../../../../common/Theme';
import { Icon } from '../../../../common/Icons';
import {
  discoveryCandidateEndpoint,
  WebDavDiscoveryCandidate
} from '../../../../service/webdav/WebDavDiscoveryRules';

const MENU_WIDTH: number = 288;
const LIST_MAX_HEIGHT: number = 280;

/** 局域网发现结果的悬浮菜单内容：纯展示组件，扫描状态与生命周期由连接列表页持有。 */
@ComponentV2
export struct WebDavDiscoveryMenu {
  @Param scanning: boolean = false;
  @Param unavailable: boolean = false;
  @Param candidates: WebDavDiscoveryCandidate[] = [];
  @Event onPick: (candidate: WebDavDiscoveryCandidate) => void = () => {};

  private schemeLabel(useTls: boolean): Resource {
    return useTls ? $r('app.string.webdav_discover_scheme_https') : $r('app.string.webdav_discover_scheme_http');
  }

  private schemeColor(useTls: boolean): string {
    return useTls ? Theme.ACCENT : Theme.TEXT_3;
  }

  @Builder
  Header() {
    Row({ space: 8 }) {
      Text($r('app.string.webdav_discover_action'))
        .layoutWeight(1)
        .fontSize(Theme.F_LIST_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.TEXT_1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.scanning) {
        LoadingProgress()
          .width(Theme.SPINNER_SIZE_SMALL)
          .height(Theme.SPINNER_SIZE_SMALL)
          .color(Theme.ACCENT)
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  StatusHint() {
    if (this.unavailable) {
      Text($r('app.string.webdav_discover_unavailable'))
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)
        .width('100%')
    } else if (this.candidates.length === 0) {
      if (this.scanning) {
        Text($r('app.string.webdav_discover_scanning'))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .width('100%')
      } else {
        Text($r('app.string.webdav_discover_empty'))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .width('100%')
      }
    }
  }

  @Builder
  CandidateRow(candidate: WebDavDiscoveryCandidate) {
    Row({ space: 10 }) {
      Icon({ name: 'externaldrive-3', iconSize: 20, color: Theme.TEXT_2 })
      Column({ space: 3 }) {
        Text(candidate.name)
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(discoveryCandidateEndpoint(candidate))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text(this.schemeLabel(candidate.useTls))
        .fontSize(Theme.F_AUX)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.schemeColor(candidate.useTls))
        .padding({ left: 8, right: 8, top: 3, bottom: 3 })
        .borderRadius(Theme.R_FULL)
        .backgroundColor(Theme.WHITE_05)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .accessibilityGroup(true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(candidate.name)
    .accessibilityDescription(discoveryCandidateEndpoint(candidate))
    .onClick(() => {
      this.onPick(candidate);
    })
  }

  @Builder
  CandidateList() {
    if (this.candidates.length > 0) {
      Scroll() {
        Column() {
          ForEach(this.candidates, (candidate: WebDavDiscoveryCandidate) => {
            this.CandidateRow(candidate)
          }, (candidate: WebDavDiscoveryCandidate) => candidate.instanceKey)
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: LIST_MAX_HEIGHT })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .backgroundColor(Theme.WHITE_045)
      .borderRadius(Theme.R_CARD)
      .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
      .clip(true)
    }
  }

  build() {
    Column({ space: 8 }) {
      this.Header()
      this.StatusHint()
      this.CandidateList()
    }
    .width(MENU_WIDTH)
    .padding(12)
    .alignItems(HorizontalAlign.Start)
  }
}
