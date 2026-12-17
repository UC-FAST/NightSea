import { common } from '@kit.AbilityKit';
import { Theme } from '../../../../common/Theme';
import { I18n } from '../../../../common/I18n';
import { REFRESH_INDICATOR_MIN_MS } from '../../../../common/Timing';
import { Icon } from '../../../../common/Icons';
import { webDavConnectionSubtitle } from '../../../../common/WebDavPath';
import { TapButton } from '../../../../components/TapButton';
import { EmptyStateView } from '../../../../components/EmptyStateView';
import { ListSurface } from '../../../../components/ListSurface';
import { WebDavConnection } from '../../../../model/WebDavConnection';
import { WebDavImportController } from '../../../../service/webdav/WebDavImportController';
import { WebDavDiscoveryCandidate } from '../../../../service/webdav/WebDavDiscoveryRules';
import {
  WebDavDiscoveryListener,
  WebDavDiscoveryService
} from '../../../../service/webdav/WebDavDiscoveryService';
import { WebDavDiscoveryMenu } from './WebDavDiscoveryMenu';
import { webDavErrorText } from './WebDavUi';
import { DlnaDiscoveryCandidate } from '../../../../service/dlna/DlnaDiscoveryRules';
import {
  DlnaDiscoveryListener,
  DlnaDiscoveryService
} from '../../../../service/dlna/DlnaDiscoveryService';
import { showConfirmDialog } from '../../../../common/Dialog';

const ROW_HEIGHT: number = 72;
const ROW_SIDE_PADDING: number = 8;
const ACTION_BUTTON_HEIGHT: number = 42;

@ComponentV2
export struct WebDavConnectionListView {
  @Require @Param controller: WebDavImportController;
  @Param languageVersion: number = 0;
  @Local private refreshing: boolean = false;
  @Local private discoveryVisible: boolean = false;
  @Local private discoveryScanning: boolean = false;
  @Local private discoveryUnavailable: boolean = false;
  @Local private discoveryCandidates: WebDavDiscoveryCandidate[] = [];
  @Local private dlnaDiscoveryScanning: boolean = false;
  @Local private dlnaDiscoveryUnavailable: boolean = false;
  @Local private dlnaDiscoveryCandidates: DlnaDiscoveryCandidate[] = [];
  private refreshTimer: number = -1;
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
        this.discoveryCandidates = candidates;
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
        this.dlnaDiscoveryCandidates = candidates;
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
  }

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.refreshTimer >= 0) {
      clearTimeout(this.refreshTimer);
      this.refreshTimer = -1;
    }
    if (this.discoveryService !== undefined) {
      this.discoveryService.stop();
    }
    if (this.dlnaDiscoveryService !== undefined) {
      this.dlnaDiscoveryService.stop();
    }
  }

  private async refresh(): Promise<void> {
    if (this.refreshing) {
      return;
    }
    this.refreshing = true;
    try {
      await this.controller.pullFromCloud();
    } finally {
      if (this.refreshTimer >= 0) {
        clearTimeout(this.refreshTimer);
        this.refreshTimer = -1;
      }
      this.refreshTimer = setTimeout(() => {
        this.refreshTimer = -1;
        this.refreshing = false;
      }, REFRESH_INDICATOR_MIN_MS);
    }
  }

  private openDiscovery(): void {
    if (this.discoveryVisible) {
      this.closeDiscovery();
      return;
    }
    this.discoveryCandidates = [];
    this.discoveryUnavailable = false;
    this.dlnaDiscoveryCandidates = [];
    this.dlnaDiscoveryUnavailable = false;
    this.discoveryVisible = true;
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

  private stopDiscovery(): void {
    this.discoveryCandidates = [];
    this.discoveryUnavailable = false;
    this.discoveryScanning = false;
    this.dlnaDiscoveryCandidates = [];
    this.dlnaDiscoveryUnavailable = false;
    this.dlnaDiscoveryScanning = false;
    if (this.discoveryService !== undefined) {
      this.discoveryService.stop();
    }
    if (this.dlnaDiscoveryService !== undefined) {
      this.dlnaDiscoveryService.stop();
    }
  }

  private closeDiscovery(): void {
    this.discoveryVisible = false;
    this.stopDiscovery();
  }

  private pickDiscoveredCandidate(candidate: WebDavDiscoveryCandidate): void {
    this.closeDiscovery();
    this.controller.startAddFromDiscovery(candidate);
  }

  private pickDlnaCandidate(candidate: DlnaDiscoveryCandidate): void {
    this.closeDiscovery();
    this.controller.startAddFromDlnaCandidate(candidate);
  }

  private connectionSubtitle(connection: WebDavConnection): string {
    return webDavConnectionSubtitle(connection);
  }

  private confirmDelete(connection: WebDavConnection): void {
    showConfirmDialog(this.getUIContext(), {
      title: $r('app.string.webdav_delete_title'),
      message: $r('app.string.webdav_delete_message'),
      confirmLabel: I18n.t('webdav_delete'),
      cancelLabel: I18n.t('webdav_cancel'),
      onConfirm: () => {
        this.controller.deleteConnection(connection).catch(() => { // silent-ok: 删除连接失败仅影响本地列表
        });
      }
    });
  }

  @Builder
  ConnectionRow(connection: WebDavConnection) {
    Row({ space: 12 }) {
      Icon({ name: 'externaldrive-3', iconSize: 22, color: Theme.TEXT_2 })

      Column({ space: 3 }) {
        Text(connection.name)
          .fontSize(Theme.F_LIST_TITLE)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.connectionSubtitle(connection))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      TapButton({
        iconName: 'edit',
        hitSize: 36,
        visualSize: 32,
        iconSize: 18,
        color: Theme.TEXT_2,
        useMaterial: false,
        accessibilityLabel: I18n.t('webdav_edit_connection'),
        onTap: () => {
          this.controller.startEdit(connection);
        }
      })
      TapButton({
        iconName: 'trash',
        hitSize: 36,
        visualSize: 32,
        iconSize: 18,
        color: Theme.DANGER,
        useMaterial: false,
        accessibilityLabel: I18n.t('webdav_delete'),
        onTap: () => {
          this.confirmDelete(connection);
        }
      })
    }
    .width('100%')
    .height(ROW_HEIGHT)
    .padding({ left: ROW_SIDE_PADDING, right: ROW_SIDE_PADDING })
    .borderRadius(Theme.R_ROW)
    .accessibilityGroup(true)
    .accessibilityText(connection.name)
    .accessibilityDescription(this.connectionSubtitle(connection))
    .onClick(() => {
      this.controller.startEdit(connection);
    })
  }

  @Builder
  EmptyConnections() {
    EmptyStateView({
      iconName: 'externaldrive-3',
      title: I18n.t('webdav_empty_connections')
    })
  }

  @Builder
  ErrorBanner() {
    if (this.controller.errorKind !== undefined) {
      Column({ space: 4 }) {
        Text(webDavErrorText(this.controller.errorKind))
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.DANGER)
          .width('100%')
        if (this.controller.errorDetail.length > 0) {
          Text(I18n.t('webdav_error_detail', this.controller.errorDetail))
            .fontSize(Theme.F_AUX)
            .fontColor(Theme.TEXT_3)
            .maxLines(2)
            .width('100%')
        }
      }
      .width('100%')
      .padding(12)
      .backgroundColor(Theme.WHITE_05)
      .borderRadius(Theme.R_ROW)
    }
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
      }
    })
  }

  @Builder
  BottomActions() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.AI_search'))
          .fontSize(`${Theme.ICON_SIZE_SMALL}vp`)
          .fontWeight(FontWeight.Regular)
          .fontColor([Theme.ACCENT])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .width(Theme.ICON_SIZE_SMALL)
          .height(Theme.ICON_SIZE_SMALL)
        Text($r('app.string.webdav_discover_action'))
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.ACCENT)
          .fontWeight(FontWeight.Medium)
      }
      .width('100%')
      .height(ACTION_BUTTON_HEIGHT)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.ACCENT_LT_GLOW)
      .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE_ACCENT })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityLevel('yes')
      .accessibilityText(I18n.t('webdav_discover_action'))
      .onClick(() => {
        this.openDiscovery();
      })
      .bindPopup(this.discoveryVisible, {
        builder: this.DiscoveryMenuBuilder,
        placement: Placement.Top,
        enableArrow: false,
        autoCancel: true,
        mask: true,
        popupColor: Theme.CARD_SOLID,
        backgroundBlurStyle: BlurStyle.NONE,
        radius: Theme.R_CARD,
        shadow: ShadowStyle.OUTER_DEFAULT_MD,
        targetSpace: 8,
        focusable: true,
        onStateChange: (event: PopupStateChangeParam) => {
          if (!event.isVisible) {
            this.discoveryVisible = false;
            this.stopDiscovery();
          }
        }
      })

      Row({ space: 8 }) {
        Icon({
          name: 'plus',
          iconSize: Theme.ICON_SIZE_SMALL,
          color: Theme.ON_ACCENT,
          strokeWidth: Theme.ICON_STROKE_BOLD
        })
        Text(I18n.t('webdav_add_connection'))
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.ON_ACCENT)
          .fontWeight(FontWeight.Medium)
      }
      .width('100%')
      .height(ACTION_BUTTON_HEIGHT)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.ACCENT)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityLevel('yes')
      .accessibilityText(I18n.t('webdav_add_connection'))
      .onClick(() => {
        this.controller.startChooseProtocol();
      })
    }
    .width('100%')
    .padding({ top: 8 })
  }

  build() {
    Column() {
      Column() {
        ListSurface({
          pullToRefresh: true,
          refreshing: this.refreshing,
          showRefreshIndicator: true,
          paddingLeft: 0,
          paddingRight: 0,
          contentEndOffset: 0,
          onRefresh: () => {
            this.refresh().catch(() => { // silent-ok: 连接列表刷新只读本地配置
            });
          }
        }) {
          if (this.controller.errorKind !== undefined) {
            ListItem() {
              this.ErrorBanner()
            }
            .padding({ bottom: 12 })
          }
          if (this.controller.connections.length === 0) {
            ListItem() {
              this.EmptyConnections()
            }
            .padding({ bottom: 12 })
          } else {
            ForEach(this.controller.connections, (connection: WebDavConnection) => {
              ListItem() {
                this.ConnectionRow(connection)
              }
              .padding({ bottom: 4 })
            }, (connection: WebDavConnection) =>
              `${connection.id}-${this.languageVersion}`)
          }
        }
      }
      .width('100%')
      .layoutWeight(1)

      this.BottomActions()
    }
    .width('100%')
    .layoutWeight(1)
  }
}
