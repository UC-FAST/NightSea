import { Theme } from '../../../../common/Theme';
import { I18n } from '../../../../common/I18n';
import { Icon } from '../../../../common/Icons';
import {
  discoveryCandidateEndpoint,
  WebDavDiscoveryCandidate
} from '../../../../service/nas/WebDavDiscoveryRules';
import {
  DlnaDiscoveryCandidate,
  dlnaCandidateEndpoint
} from '../../../../service/dlna/DlnaDiscoveryRules';
import {
  smbDiscoveryCandidateEndpoint,
  SmbDiscoveryCandidate
} from '../../../../service/smb/SmbDiscoveryRules';
import {
  DLNA_DISCOVERY_ORDER_PREFIX,
  dlnaDiscoveryOrderKey,
  resolveDiscoveryOrder,
  SMB_DISCOVERY_ORDER_PREFIX,
  smbDiscoveryOrderKey,
  WEBDAV_DISCOVERY_ORDER_PREFIX,
  webdavDiscoveryOrderKey
} from '../../../../service/nas/DiscoveryOrderRules';

const ACTION_BUTTON_HEIGHT: number = 42;
const HEADER_ICON_SIZE: number = 24;

interface DiscoveryRowParams {
  name: string;
  endpoint: string;
  badge: Resource;
  onTap: () => void;
}

interface FooterActionParams {
  label: Resource;
  symbol: Resource;
  onTap: () => void;
}

/** 添加连接页内嵌的局域网设备结果卡片：WebDAV、DLNA 与 SMB 候选按发现先后混排在单一列表。 */
@ComponentV2
export struct NasDiscoveryMenu {
  @Param webdavScanning: boolean = false;
  @Param webdavCandidates: WebDavDiscoveryCandidate[] = [];
  @Event onPickWebDav: (candidate: WebDavDiscoveryCandidate) => void = () => {};
  @Param dlnaScanning: boolean = false;
  @Param dlnaCandidates: DlnaDiscoveryCandidate[] = [];
  @Event onPickDlna: (candidate: DlnaDiscoveryCandidate) => void = () => {};
  @Param smbScanning: boolean = false;
  @Param smbCandidates: SmbDiscoveryCandidate[] = [];
  @Event onPickSmb: (candidate: SmbDiscoveryCandidate) => void = () => {};
  @Param discoveryOrder: string[] = [];
  @Event onStop: () => void = () => {};
  @Event onRescan: () => void = () => {};

  private orderedKeys(): string[] {
    const webdavKeys: string[] = [];
    for (let i = 0; i < this.webdavCandidates.length; i++) {
      webdavKeys.push(webdavDiscoveryOrderKey(this.webdavCandidates[i].instanceKey));
    }
    const dlnaKeys: string[] = [];
    for (let i = 0; i < this.dlnaCandidates.length; i++) {
      dlnaKeys.push(dlnaDiscoveryOrderKey(this.dlnaCandidates[i].instanceKey));
    }
    const smbKeys: string[] = [];
    for (let i = 0; i < this.smbCandidates.length; i++) {
      smbKeys.push(smbDiscoveryOrderKey(this.smbCandidates[i].instanceKey));
    }
    return resolveDiscoveryOrder(this.discoveryOrder, webdavKeys, dlnaKeys, smbKeys);
  }

  private findWebDavCandidate(key: string): WebDavDiscoveryCandidate | undefined {
    for (let i = 0; i < this.webdavCandidates.length; i++) {
      if (webdavDiscoveryOrderKey(this.webdavCandidates[i].instanceKey) === key) {
        return this.webdavCandidates[i];
      }
    }
    return undefined;
  }

  private findDlnaCandidate(key: string): DlnaDiscoveryCandidate | undefined {
    for (let i = 0; i < this.dlnaCandidates.length; i++) {
      if (dlnaDiscoveryOrderKey(this.dlnaCandidates[i].instanceKey) === key) {
        return this.dlnaCandidates[i];
      }
    }
    return undefined;
  }

  private webDavNameForKey(key: string): string {
    const candidate: WebDavDiscoveryCandidate | undefined = this.findWebDavCandidate(key);
    return candidate !== undefined ? candidate.name : '';
  }

  private webDavEndpointForKey(key: string): string {
    const candidate: WebDavDiscoveryCandidate | undefined = this.findWebDavCandidate(key);
    return candidate !== undefined ? discoveryCandidateEndpoint(candidate) : '';
  }

  private dlnaNameForKey(key: string): string {
    const candidate: DlnaDiscoveryCandidate | undefined = this.findDlnaCandidate(key);
    return candidate !== undefined ? candidate.name : '';
  }

  private dlnaEndpointForKey(key: string): string {
    const candidate: DlnaDiscoveryCandidate | undefined = this.findDlnaCandidate(key);
    return candidate !== undefined ? dlnaCandidateEndpoint(candidate) : '';
  }

  private pickWebDavByKey(key: string): void {
    const candidate: WebDavDiscoveryCandidate | undefined = this.findWebDavCandidate(key);
    if (candidate !== undefined) {
      this.onPickWebDav(candidate);
    }
  }

  private pickDlnaByKey(key: string): void {
    const candidate: DlnaDiscoveryCandidate | undefined = this.findDlnaCandidate(key);
    if (candidate !== undefined) {
      this.onPickDlna(candidate);
    }
  }

  private findSmbCandidate(key: string): SmbDiscoveryCandidate | undefined {
    for (let i = 0; i < this.smbCandidates.length; i++) {
      if (smbDiscoveryOrderKey(this.smbCandidates[i].instanceKey) === key) {
        return this.smbCandidates[i];
      }
    }
    return undefined;
  }

  private smbNameForKey(key: string): string {
    const candidate: SmbDiscoveryCandidate | undefined = this.findSmbCandidate(key);
    return candidate !== undefined ? candidate.name : '';
  }

  private smbEndpointForKey(key: string): string {
    const candidate: SmbDiscoveryCandidate | undefined = this.findSmbCandidate(key);
    return candidate !== undefined ? smbDiscoveryCandidateEndpoint(candidate) : '';
  }

  private pickSmbByKey(key: string): void {
    const candidate: SmbDiscoveryCandidate | undefined = this.findSmbCandidate(key);
    if (candidate !== undefined) {
      this.onPickSmb(candidate);
    }
  }

  private emptyResult(): boolean {
    return this.webdavCandidates.length === 0 && this.dlnaCandidates.length === 0 && this.smbCandidates.length === 0;
  }

  private scanActive(): boolean {
    return this.webdavScanning || this.dlnaScanning || this.smbScanning;
  }

  private totalCount(): number {
    return this.webdavCandidates.length + this.dlnaCandidates.length + this.smbCandidates.length;
  }

  @Builder
  Header() {
    Row({ space: 12 }) {
      Column() {
        SymbolGlyph($r('sys.symbol.AI_search'))
          .fontSize(`${HEADER_ICON_SIZE}vp`)
          .fontWeight(FontWeight.Regular)
          .fontColor([Theme.TEXT_2])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .width(HEADER_ICON_SIZE)
          .height(HEADER_ICON_SIZE)
      }
      .width(44)
      .height(44)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.WHITE_05)

      Column() {
        Text($r('app.string.nas_discover_section_title'))
          .fontSize(Theme.F_LIST_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.TEXT_1)
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  ResultSummary() {
    if (!this.emptyResult()) {
      Row({ space: 8 }) {
        Text(I18n.t('nas_discover_found_count', `${this.totalCount()}`))
          .fontSize(Theme.F_SECONDARY)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.TEXT_1)
          .layoutWeight(1)
        if (this.scanActive()) {
          LoadingProgress()
            .width(Theme.SPINNER_SIZE_SMALL)
            .height(Theme.SPINNER_SIZE_SMALL)
            .color(Theme.ACCENT)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  DiscoveryRow(params: DiscoveryRowParams) {
    Row({ space: 12 }) {
      Column() {
        Icon({ name: 'externaldrive-3', iconSize: 20, color: Theme.TEXT_2 })
      }
      .width(40)
      .height(40)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.WHITE_05)

      Column({ space: 3 }) {
        Text(params.name)
          .fontSize(Theme.F_SECONDARY)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.TEXT_1)
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(params.endpoint)
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.MARQUEE })
          .marqueeOptions({
            start: true,
            step: 2,
            loop: -1,
            fromStart: true
          })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text(params.badge)
        .fontSize(Theme.F_AUX)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.ACCENT)
        .padding({ left: 8, right: 8, top: 3, bottom: 3 })
        .borderRadius(Theme.R_FULL)
        .backgroundColor(Theme.ACCENT_LT_GLOW)
        .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE_ACCENT })

      Icon({ name: 'chevron-right', iconSize: 16, color: Theme.TEXT_3 })
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 12, bottom: 12 })
    .alignItems(VerticalAlign.Center)
    .accessibilityGroup(true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(params.name)
    .accessibilityDescription(params.endpoint)
    .onClick(() => {
      params.onTap();
    })
  }

  @Builder
  WebDavOrderedRow(key: string) {
    if (this.findWebDavCandidate(key) !== undefined) {
      this.DiscoveryRow({
        name: this.webDavNameForKey(key),
        endpoint: this.webDavEndpointForKey(key),
        badge: $r('app.string.webdav_badge'),
        onTap: (): void => {
          this.pickWebDavByKey(key);
        }
      })
    }
  }

  @Builder
  DlnaOrderedRow(key: string) {
    if (this.findDlnaCandidate(key) !== undefined) {
      this.DiscoveryRow({
        name: this.dlnaNameForKey(key),
        endpoint: this.dlnaEndpointForKey(key),
        badge: $r('app.string.dlna_badge'),
        onTap: (): void => {
          this.pickDlnaByKey(key);
        }
      })
    }
  }

  @Builder
  SmbOrderedRow(key: string) {
    if (this.findSmbCandidate(key) !== undefined) {
      this.DiscoveryRow({
        name: this.smbNameForKey(key),
        endpoint: this.smbEndpointForKey(key),
        badge: $r('app.string.smb_badge'),
        onTap: (): void => {
          this.pickSmbByKey(key);
        }
      })
    }
  }

  @Builder
  OrderedRow(key: string) {
    if (key.startsWith(WEBDAV_DISCOVERY_ORDER_PREFIX)) {
      this.WebDavOrderedRow(key)
    } else if (key.startsWith(DLNA_DISCOVERY_ORDER_PREFIX)) {
      this.DlnaOrderedRow(key)
    } else if (key.startsWith(SMB_DISCOVERY_ORDER_PREFIX)) {
      this.SmbOrderedRow(key)
    }
  }

  @Builder
  CandidateList() {
    if (!this.emptyResult()) {
      Column() {
        ForEach(this.orderedKeys(), (key: string) => {
          Column() {
            this.OrderedRow(key)
          }
          .width('100%')
        }, (key: string) => key)
      }
      .width('100%')
      .backgroundColor(Theme.WHITE_045)
      .borderRadius(Theme.R_CARD)
      .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
      .clip(true)
    }
  }

  @Builder
  FooterButton(params: FooterActionParams) {
    Button({ type: ButtonType.Capsule, stateEffect: true }) {
      Row({ space: 8 }) {
        SymbolGlyph(params.symbol)
          .fontSize(`${Theme.ICON_SIZE_SMALL}vp`)
          .fontWeight(FontWeight.Regular)
          .fontColor([Theme.ACCENT])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .width(Theme.ICON_SIZE_SMALL)
          .height(Theme.ICON_SIZE_SMALL)
        Text(params.label)
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.ACCENT)
          .fontWeight(FontWeight.Medium)
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(ACTION_BUTTON_HEIGHT)
    .padding(0)
    .backgroundColor(Theme.ACCENT_LT_GLOW)
    .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE_ACCENT })
    .accessibilityLevel('yes')
    .accessibilityText(params.label)
    .onClick(() => {
      params.onTap();
    })
  }

  build() {
    Column({ space: 12 }) {
      this.Header()

      if (!this.emptyResult()) {
        this.ResultSummary()
        this.CandidateList()
      }

      if (this.scanActive()) {
        this.FooterButton({
          label: $r('app.string.webdav_discover_stop'),
          symbol: $r('sys.symbol.pause'),
          onTap: (): void => {
            this.onStop();
          }
        })
      } else {
        this.FooterButton({
          label: $r('app.string.nas_discover_rescan'),
          symbol: $r('sys.symbol.AI_search'),
          onTap: (): void => {
            this.onRescan();
          }
        })
      }
    }
    .width('100%')
    .padding(16)
    .borderRadius(Theme.R_CARD)
    .backgroundColor(Theme.WHITE_045)
    .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
    .alignItems(HorizontalAlign.Start)
  }
}
