import { common } from '@kit.AbilityKit';
import { Theme } from '../../../../common/Theme';
import { Icon } from '../../../../common/Icons';
import { NasImportController } from '../../../../service/nas/NasImportController';
import { WebDavDiscoveryCandidate } from '../../../../service/nas/WebDavDiscoveryRules';
import {
  WebDavDiscoveryListener,
  WebDavDiscoveryService
} from '../../../../service/nas/WebDavDiscoveryService';
import { DlnaDiscoveryCandidate } from '../../../../service/dlna/DlnaDiscoveryRules';
import {
  DlnaDiscoveryListener,
  DlnaDiscoveryService
} from '../../../../service/dlna/DlnaDiscoveryService';
import { SmbDiscoveryCandidate } from '../../../../service/smb/SmbDiscoveryRules';
import {
  SmbDiscoveryListener,
  SmbDiscoveryService
} from '../../../../service/smb/SmbDiscoveryService';
import { isSmbRuntimeSupported } from '../../../../service/smb/SmbNativeLoader';
import {
  appendDiscoveryOrder,
  dlnaDiscoveryOrderKey,
  smbDiscoveryOrderKey,
  webdavDiscoveryOrderKey
} from '../../../../service/nas/DiscoveryOrderRules';
import { NasDiscoveryMenu } from './NasDiscoveryMenu';

interface ProtocolOptionParams {
  iconName: string;
  title: Resource;
  description: Resource;
  onTap: () => void;
}

/** 添加连接半模态页的选择协议视图：WebDAV、只读 DLNA 媒体服务器、SMB 与扫描局域网。 */
@ComponentV2
export struct NasProtocolChooserView {
  @Require @Param controller: NasImportController;
  /** 悬浮页头高度：滚动内容顶部避让，0 表示普通页头布局。 */
  @Param topInset: number = 0;
  @Local private webdavDiscoveryScanning: boolean = false;
  @Local private webdavDiscoveryCandidates: WebDavDiscoveryCandidate[] = [];
  @Local private dlnaDiscoveryScanning: boolean = false;
  @Local private dlnaDiscoveryCandidates: DlnaDiscoveryCandidate[] = [];
  @Local private smbDiscoveryScanning: boolean = false;
  @Local private smbDiscoveryCandidates: SmbDiscoveryCandidate[] = [];
  @Local private smbRuntimeSupported: boolean = true;
  @Local private discoveryOrder: string[] = [];
  private webdavDiscoveryService: WebDavDiscoveryService | undefined = undefined;
  private dlnaDiscoveryService: DlnaDiscoveryService | undefined = undefined;
  private smbDiscoveryService: SmbDiscoveryService | undefined = undefined;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.smbRuntimeSupported = isSmbRuntimeSupported();
    const webdavListener: WebDavDiscoveryListener = {
      onWebDavCandidates: (candidates: WebDavDiscoveryCandidate[]): void => {
        if (this.disposed) {
          return;
        }
        this.applyWebDavDiscoveryCandidates(candidates);
      },
      onWebDavScanning: (scanning: boolean): void => {
        if (this.disposed) {
          return;
        }
        this.webdavDiscoveryScanning = scanning;
      },
      // 扫描不可用状态当前没有 UI 承接；保留监听签名，避免改变服务层接口。
      onWebDavUnavailable: (): void => {
      }
    };
    this.webdavDiscoveryService = new WebDavDiscoveryService(webdavListener);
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
      }
    };
    this.dlnaDiscoveryService = new DlnaDiscoveryService(dlnaListener);
    const smbListener: SmbDiscoveryListener = {
      onSmbCandidates: (candidates: SmbDiscoveryCandidate[]): void => {
        if (this.disposed) {
          return;
        }
        this.applySmbDiscoveryCandidates(candidates);
      },
      onSmbScanning: (scanning: boolean): void => {
        if (this.disposed) {
          return;
        }
        this.smbDiscoveryScanning = scanning;
      }
    };
    this.smbDiscoveryService = new SmbDiscoveryService(smbListener);
    this.beginDiscoveryScan();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.haltDiscoveryScan();
    this.resetDiscoveryResults();
  }

  private applyWebDavDiscoveryCandidates(candidates: WebDavDiscoveryCandidate[]): void {
    this.webdavDiscoveryCandidates = candidates;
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

  private applySmbDiscoveryCandidates(candidates: SmbDiscoveryCandidate[]): void {
    this.smbDiscoveryCandidates = candidates;
    const arrived: string[] = [];
    for (let i = 0; i < candidates.length; i++) {
      arrived.push(smbDiscoveryOrderKey(candidates[i].instanceKey));
    }
    this.discoveryOrder = appendDiscoveryOrder(this.discoveryOrder, arrived);
  }

  private resetDiscoveryResults(): void {
    this.webdavDiscoveryCandidates = [];
    this.webdavDiscoveryScanning = false;
    this.dlnaDiscoveryCandidates = [];
    this.dlnaDiscoveryScanning = false;
    this.smbDiscoveryCandidates = [];
    this.smbDiscoveryScanning = false;
    this.discoveryOrder = [];
  }

  private beginDiscoveryScan(): void {
    const context: common.UIAbilityContext | undefined =
      this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    const service: WebDavDiscoveryService | undefined = this.webdavDiscoveryService;
    if (service === undefined || context === undefined) {
      this.webdavDiscoveryScanning = false;
    } else {
      service.start(context);
    }
    const dlnaService: DlnaDiscoveryService | undefined = this.dlnaDiscoveryService;
    if (dlnaService === undefined) {
      this.dlnaDiscoveryScanning = false;
    } else {
      dlnaService.start();
    }
    const smbService: SmbDiscoveryService | undefined = this.smbDiscoveryService;
    if (!this.smbRuntimeSupported || smbService === undefined || context === undefined) {
      this.smbDiscoveryScanning = false;
    } else {
      smbService.start(context);
    }
  }

  private rescanDiscovery(): void {
    this.resetDiscoveryResults();
    this.beginDiscoveryScan();
  }

  private haltDiscoveryScan(): void {
    if (this.webdavDiscoveryService !== undefined) {
      this.webdavDiscoveryService.stop();
    } else {
      this.webdavDiscoveryScanning = false;
    }
    if (this.dlnaDiscoveryService !== undefined) {
      this.dlnaDiscoveryService.stop();
    } else {
      this.dlnaDiscoveryScanning = false;
    }
    if (this.smbDiscoveryService !== undefined) {
      this.smbDiscoveryService.stop();
    } else {
      this.smbDiscoveryScanning = false;
    }
  }

  private pickWebDavCandidate(candidate: WebDavDiscoveryCandidate): void {
    this.haltDiscoveryScan();
    this.resetDiscoveryResults();
    this.controller.startAddWebDavFromDiscovery(candidate);
  }

  private pickDlnaCandidate(candidate: DlnaDiscoveryCandidate): void {
    this.haltDiscoveryScan();
    this.resetDiscoveryResults();
    this.controller.startAddFromDlnaCandidate(candidate);
  }

  private pickSmbCandidate(candidate: SmbDiscoveryCandidate): void {
    this.haltDiscoveryScan();
    this.resetDiscoveryResults();
    this.controller.startAddFromSmbCandidate(candidate);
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
    NasDiscoveryMenu({
      webdavScanning: this.webdavDiscoveryScanning,
      webdavCandidates: this.webdavDiscoveryCandidates,
      onPickWebDav: (candidate: WebDavDiscoveryCandidate): void => {
        this.pickWebDavCandidate(candidate);
      },
      dlnaScanning: this.dlnaDiscoveryScanning,
      dlnaCandidates: this.dlnaDiscoveryCandidates,
      onPickDlna: (candidate: DlnaDiscoveryCandidate): void => {
        this.pickDlnaCandidate(candidate);
      },
      smbScanning: this.smbDiscoveryScanning,
      smbCandidates: this.smbDiscoveryCandidates,
      onPickSmb: (candidate: SmbDiscoveryCandidate): void => {
        this.pickSmbCandidate(candidate);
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

        if (this.smbRuntimeSupported) {
          this.ProtocolCard({
            iconName: 'externaldrive-3',
            title: $r('app.string.nas_protocol_smb_title'),
            description: $r('app.string.nas_protocol_smb_desc'),
            onTap: (): void => {
              this.controller.chooseProtocolSmb();
            }
          })
        }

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
      .padding({ left: 4, right: 4, top: 12 + this.topInset, bottom: 12 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}
