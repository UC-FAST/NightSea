import { common } from '@kit.AbilityKit';
import { Theme } from '../../../../common/Theme';
import { Icon } from '../../../../common/Icons';
import { WebDavImportController } from '../../../../service/webdav/WebDavImportController';
import { WebDavDiscoveryCandidate } from '../../../../service/webdav/WebDavDiscoveryRules';
import {
  WebDavDiscoveryListener,
  WebDavDiscoveryService
} from '../../../../service/webdav/WebDavDiscoveryService';
import { DlnaDiscoveryCandidate } from '../../../../service/dlna/DlnaDiscoveryRules';
import {
  DlnaDiscoveryListener,
  DlnaDiscoveryService
} from '../../../../service/dlna/DlnaDiscoveryService';
import {
  appendDiscoveryOrder,
  dlnaDiscoveryOrderKey,
  webdavDiscoveryOrderKey
} from '../../../../service/webdav/DiscoveryOrderRules';
import { WebDavDiscoveryMenu } from './WebDavDiscoveryMenu';

interface ProtocolOptionParams {
  iconName: string;
  title: Resource;
  description: Resource;
  onTap: () => void;
}

/** 添加连接半模态页的选择协议视图：WebDAV、只读 DLNA 媒体服务器与扫描局域网。 */
@ComponentV2
export struct NasProtocolChooserView {
  @Require @Param controller: WebDavImportController;
  @Local private discoveryScanning: boolean = false;
  @Local private discoveryUnavailable: boolean = false;
  @Local private discoveryCandidates: WebDavDiscoveryCandidate[] = [];
  @Local private dlnaDiscoveryScanning: boolean = false;
  @Local private dlnaDiscoveryUnavailable: boolean = false;
  @Local private dlnaDiscoveryCandidates: DlnaDiscoveryCandidate[] = [];
  @Local private discoveryOrder: string[] = [];
  private discoveryService: WebDavDiscoveryService | undefined = undefined;
  private dlnaDiscoveryService: DlnaDiscoveryService | undefined = undefined;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    const listener: WebDavDiscoveryListener = {
      onDiscoveryCandidates: (candidates: WebDavDiscoveryCandidate[]): void => {
        if (this.disposed) {
          return;
        }
        this.applyWebDavDiscoveryCandidates(candidates);
      },
      onDiscoveryScanning: (scanning: boolean): void => {
        if (this.disposed) {
          return;
        }
        this.discoveryScanning = scanning;
      },
      onDiscoveryUnavailable: (): void => {
        if (this.disposed) {
          return;
        }
        this.discoveryUnavailable = true;
      }
    };
    this.discoveryService = new WebDavDiscoveryService(listener);
    const dlnaListener: DlnaDiscoveryListener = {
      onDlnaCandidates: (candidates: DlnaDiscoveryCandidate[]): void => {
        if (this.disposed) {
          return;
        }
        this.applyDlnaDiscoveryCandidates(candidates);
      },
      onDlnaScanning: (scanning: boolean): void => {
        if (this.disposed) {
          return;
        }
        this.dlnaDiscoveryScanning = scanning;
      },
      onDlnaUnavailable: (): void => {
        if (this.disposed) {
          return;
        }
        this.dlnaDiscoveryUnavailable = true;
      }
    };
    this.dlnaDiscoveryService = new DlnaDiscoveryService(dlnaListener);
    this.beginDiscoveryScan();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.haltDiscoveryScan();
    this.resetDiscoveryResults();
  }

  private applyWebDavDiscoveryCandidates(candidates: WebDavDiscoveryCandidate[]): void {
    this.discoveryCandidates = candidates;
    const arrived: string[] = [];
    for (let i = 0; i < candidates.length; i++) {
      arrived.push(webdavDiscoveryOrderKey(candidates[i].instanceKey));
    }
    this.discoveryOrder = appendDiscoveryOrder(this.discoveryOrder, arrived);
  }

  private applyDlnaDiscoveryCandidates(candidates: DlnaDiscoveryCandidate[]): void {
    this.dlnaDiscoveryCandidates = candidates;
    const arrived: string[] = [];
    for (let i = 0; i < candidates.length; i++) {
      arrived.push(dlnaDiscoveryOrderKey(candidates[i].instanceKey));
    }
    this.discoveryOrder = appendDiscoveryOrder(this.discoveryOrder, arrived);
  }

  private resetDiscoveryResults(): void {
    this.discoveryCandidates = [];
    this.discoveryUnavailable = false;
    this.discoveryScanning = false;
    this.dlnaDiscoveryCandidates = [];
    this.dlnaDiscoveryUnavailable = false;
    this.dlnaDiscoveryScanning = false;
    this.discoveryOrder = [];
  }

  private beginDiscoveryScan(): void {
    const service: WebDavDiscoveryService | undefined = this.discoveryService;
    if (service === undefined) {
      this.discoveryScanning = false;
      this.discoveryUnavailable = true;
    } else {
      const context: common.UIAbilityContext | undefined =
        this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
      if (context === undefined) {
        this.discoveryScanning = false;
        this.discoveryUnavailable = true;
      } else {
        service.start(context);
      }
    }
    const dlnaService: DlnaDiscoveryService | undefined = this.dlnaDiscoveryService;
    if (dlnaService === undefined) {
      this.dlnaDiscoveryScanning = false;
      this.dlnaDiscoveryUnavailable = true;
    } else {
      dlnaService.start();
    }
  }

  private rescanDiscovery(): void {
    this.resetDiscoveryResults();
    this.beginDiscoveryScan();
  }

  private haltDiscoveryScan(): void {
    if (this.discoveryService !== undefined) {
      this.discoveryService.stop();
    } else {
      this.discoveryScanning = false;
    }
    if (this.dlnaDiscoveryService !== undefined) {
      this.dlnaDiscoveryService.stop();
    } else {
      this.dlnaDiscoveryScanning = false;
    }
  }

  private pickDiscoveredCandidate(candidate: WebDavDiscoveryCandidate): void {
    this.haltDiscoveryScan();
    this.resetDiscoveryResults();
    this.controller.startAddFromDiscovery(candidate);
  }

  private pickDlnaCandidate(candidate: DlnaDiscoveryCandidate): void {
    this.haltDiscoveryScan();
    this.resetDiscoveryResults();
    this.controller.startAddFromDlnaCandidate(candidate);
  }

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

  @Builder
  DiscoveryMenuBuilder() {
    WebDavDiscoveryMenu({
      scanning: this.discoveryScanning,
      unavailable: this.discoveryUnavailable,
      candidates: this.discoveryCandidates,
      onPick: (candidate: WebDavDiscoveryCandidate): void => {
        this.pickDiscoveredCandidate(candidate);
      },
      dlnaScanning: this.dlnaDiscoveryScanning,
      dlnaUnavailable: this.dlnaDiscoveryUnavailable,
      dlnaCandidates: this.dlnaDiscoveryCandidates,
      onPickDlna: (candidate: DlnaDiscoveryCandidate): void => {
        this.pickDlnaCandidate(candidate);
      },
      discoveryOrder: this.discoveryOrder,
      onStop: (): void => {
        this.haltDiscoveryScan();
      },
      onRescan: (): void => {
        this.rescanDiscovery();
      }
    })
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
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

        this.DiscoveryMenuBuilder()
      }
      .width('100%')
      .padding({ left: 4, right: 4, top: 12, bottom: 12 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}
