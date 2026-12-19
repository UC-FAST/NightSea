import { BusinessError } from '@kit.BasicServicesKit';
import { Theme } from '../../../../common/Theme';
import { I18n } from '../../../../common/I18n';
import { Icon } from '../../../../common/Icons';
import { noteFailure } from '../../../../common/SafeTask';
import { webDavConnectionSubtitle } from '../../../../common/WebDavPath';
import { INPUT_FOCUS_DELAY_MS } from '../../../../common/Timing';
import { resolveWindowHeightVp } from '../../../../common/WindowMetrics';
import {
  SHEET_BUTTON_GAP, SHEET_BUTTON_HEIGHT, SHEET_FIELD_SIDE_PADDING,
  SHEET_HEADER_BOTTOM_GAP_LARGE, SHEET_INPUT_HEIGHT, SHEET_ROW_HEIGHT
} from '../../../../common/LayoutConstants';
import { SheetPadPreset, SheetScaffold } from '../../../../components/SheetScaffold';
import { EmptyStateView } from '../../../../components/EmptyStateView';
import { NasUploadBar } from './NasUploadBar';
import { WebDavConnection } from '../../../../model/WebDavConnection';
import { WebDavBrowserItem } from '../../../../model/WebDavBrowserItem';
import {
  WebDavUploadController,
  WebDavUploadPhase,
  WebDavUploadView
} from '../../../../service/webdav/WebDavUploadController';
import {
  canNasUploadBackToTargets,
  resolveNasUploadConnectionId
} from '../../../../service/webdav/WebDavUploadRules';

const HEADER_ACTION_GAP: number = 12;
const ROW_SIDE_PADDING: number = 8;
const CHEVRON_SIZE: number = 18;
const LIST_ROW_GAP: number = 4;
const LIST_MAX_HEIGHT: number = 420;
/** 顶部/底部内边距、标题栏、浏览头部、底部上传按钮与间距预留，避免自适应高度超出窗口。 */
const SHEET_CHROME_RESERVE: number = 320;
const BODY_PLACEHOLDER_HEIGHT: number = 160;

@ComponentV2
export struct NasUploadSheet {
  @Require @Param controller: WebDavUploadController;
  @Param songIds: string[] = [];
  @Param targetConnectionId: string = '';
  @Param returnToUploadTargets: boolean = false;
  @Param keyboardHeight: number = 0;
  @Param windowHeightVp: number = 0;
  @Event onBackToUploadTargets: () => void = () => {};
  @Event onClose: () => void = () => {};

  @Local private directories: WebDavBrowserItem[] = [];

  aboutToAppear(): void {
    this.controller.open(this.songIds);
    this.refreshDirectories();
    this.connectTargetIfNeeded();
  }

  private connectTargetIfNeeded(): void {
    const connections: WebDavConnection[] = this.controller.connections;
    const ids: string[] = [];
    for (let i = 0; i < connections.length; i++) {
      ids.push(connections[i].id);
    }
    const targetId: string = resolveNasUploadConnectionId(this.targetConnectionId, ids);
    if (targetId.length === 0) {
      return;
    }
    for (let i = 0; i < connections.length; i++) {
      if (connections[i].id === targetId) {
        this.controller.selectConnection(connections[i]).catch((err: BusinessError) => {
          noteFailure('WebDavUpload', 'selectConnection', err);
        });
        return;
      }
    }
  }

  @Monitor('controller.entries', 'controller.view', 'controller.phase', 'controller.currentPath')
  onControllerChanged(): void {
    this.refreshDirectories();
  }

  private refreshDirectories(): void {
    this.directories = this.controller.directories();
  }

  private listHeight(rowCount: number): number {
    if (rowCount <= 0) {
      return 0;
    }
    const contentHeight: number = rowCount * SHEET_ROW_HEIGHT + Math.max(0, rowCount - 1) * LIST_ROW_GAP;
    const windowHeight: number = resolveWindowHeightVp(this.windowHeightVp, this.getUIContext());
    const keyboardReserve: number = this.controller.folderInputVisible ? this.keyboardHeight : 0;
    const available: number = windowHeight - SHEET_CHROME_RESERVE - keyboardReserve;
    const maxHeight: number = Math.max(0, Math.min(LIST_MAX_HEIGHT, available));
    return Math.min(contentHeight, maxHeight);
  }

  aboutToDisappear(): void {
    this.controller.releasePanel();
  }

  private isConnections(): boolean {
    return this.controller.view === WebDavUploadView.CONNECTIONS;
  }

  private headerShowBack(): boolean {
    return this.controller.view === WebDavUploadView.BROWSE && !this.controller.isUploading();
  }

  private shouldReturnToUploadTargets(): boolean {
    return canNasUploadBackToTargets(this.returnToUploadTargets, this.controller.isUploading(),
      this.controller.view === WebDavUploadView.BROWSE, this.controller.currentPath);
  }

  private connectionKey(connection: WebDavConnection): string {
    return `${connection.id}-${connection.name}-${connection.host}-${connection.port}-${connection.rootPath}`;
  }

  private folderKey(item: WebDavBrowserItem): string {
    return item.entry.path;
  }

  @Builder
  LoadingView() {
    Column() {
      LoadingProgress()
        .width(32)
        .height(32)
        .color(Theme.ACCENT)
    }
    .width('100%')
    .height(BODY_PLACEHOLDER_HEIGHT)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  ConnectionRow(connection: WebDavConnection) {
    Row({ space: HEADER_ACTION_GAP }) {
      Icon({ name: 'externaldrive-3', iconSize: 22, color: Theme.TEXT_2 })
      Column({ space: 3 }) {
        Text(connection.name)
          .fontSize(Theme.F_LIST_TITLE)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(webDavConnectionSubtitle(connection))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Icon({ name: 'chevron-right', iconSize: CHEVRON_SIZE, color: Theme.TEXT_3 })
    }
    .width('100%')
    .height(SHEET_ROW_HEIGHT)
    .padding({ left: ROW_SIDE_PADDING, right: ROW_SIDE_PADDING })
    .borderRadius(Theme.R_ROW)
    .accessibilityGroup(true)
    .accessibilityText(connection.name)
    .accessibilityDescription(webDavConnectionSubtitle(connection))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .onClick(() => {
      if (this.controller.phase !== WebDavUploadPhase.IDLE) {
        return;
      }
      this.controller.selectConnection(connection).catch((err: BusinessError) => {
        noteFailure('WebDavUpload', 'selectConnection', err);
      });
    })
  }

  @Builder
  ConnectionsView() {
    if (this.controller.connections.length === 0) {
      Column() {
        EmptyStateView({
          iconName: 'externaldrive-3',
          title: I18n.t('nas_upload_no_connections'),
          compact: true,
          fill: false,
          titleColor: Theme.TEXT_3
        })
      }
      .width('100%')
      .height(BODY_PLACEHOLDER_HEIGHT)
      .justifyContent(FlexAlign.Center)
    } else {
      List({ space: LIST_ROW_GAP }) {
        ForEach(this.controller.connections, (connection: WebDavConnection) => {
          ListItem() {
            this.ConnectionRow(connection)
          }
        }, (connection: WebDavConnection) => this.connectionKey(connection))
      }
      .width('100%')
      .height(this.listHeight(this.controller.connections.length))
      .scrollBar(BarState.Off)
    }
  }

  @Builder
  BrowseHeader() {
    Row({ space: HEADER_ACTION_GAP }) {
      Column({ space: 2 }) {
        Text(this.controller.activeConnectionName)
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_1)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.controller.currentPath)
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Button({ type: ButtonType.Normal, stateEffect: true }) {
        Icon({ name: 'folder-badge-plus', iconSize: 16, color: Theme.ACCENT, strokeWidth: Theme.ICON_STROKE_BOLD })
      }
      .width(36)
      .height(36)
      .padding(0)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.WHITE_06)
      .accessibilityText(I18n.t('nas_upload_new_folder'))
      .accessibilityLevel('yes')
      .onClick(() => {
        this.controller.openNewFolderInput();
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  NewFolderForm() {
    Column({ space: 8 }) {
      TextInput({
        text: this.controller.folderInputName,
        placeholder: $r('app.string.nas_upload_new_folder_hint')
      })
        .height(SHEET_INPUT_HEIGHT)
        .padding({ left: SHEET_FIELD_SIDE_PADDING, right: SHEET_FIELD_SIDE_PADDING })
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_1)
        .placeholderColor(Theme.TEXT_3)
        .backgroundColor(Theme.WHITE_06)
        .borderRadius(Theme.R_FULL)
        .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
        .caretColor(Theme.ACCENT)
        .id('nasUploadFolderInput')
        .defaultFocus(true)
        .accessibilityText(I18n.t('nas_upload_new_folder_hint'))
        .enterKeyType(EnterKeyType.Done)
        .onChange((value: string) => {
          this.controller.setFolderInputName(value);
        })
        .onSubmit(() => {
          this.controller.confirmNewFolder().catch((err: BusinessError) => {
            noteFailure('WebDavUpload', 'confirmNewFolder', err);
          });
        })
        .onAppear(() => {
          setTimeout(() => {
            focusControl.requestFocus('nasUploadFolderInput');
          }, INPUT_FOCUS_DELAY_MS);
        })

      if (this.controller.folderInputError.length > 0) {
        Text(this.controller.folderInputError)
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.DANGER)
          .width('100%')
      }

      Row({ space: SHEET_BUTTON_GAP }) {
        Button({ type: ButtonType.Capsule, stateEffect: true }) {
          Text($r('app.string.cancel'))
            .fontSize(Theme.F_SECONDARY)
            .fontColor(Theme.TEXT_2)
            .width('100%')
            .textAlign(TextAlign.Center)
        }
        .layoutWeight(1)
        .height(SHEET_BUTTON_HEIGHT)
        .padding(0)
        .backgroundColor(Theme.WHITE_05)
        .accessibilityText($r('app.string.cancel'))
        .accessibilityLevel('yes')
        .onClick(() => {
          this.controller.cancelNewFolderInput();
        })
        Button({ type: ButtonType.Capsule, stateEffect: true }) {
          Text($r('app.string.nas_upload_confirm'))
            .fontSize(Theme.F_SECONDARY)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.ON_ACCENT)
            .width('100%')
            .textAlign(TextAlign.Center)
        }
        .layoutWeight(1)
        .height(SHEET_BUTTON_HEIGHT)
        .padding(0)
        .backgroundColor(Theme.ACCENT)
        .accessibilityText($r('app.string.nas_upload_confirm'))
        .accessibilityLevel('yes')
        .onClick(() => {
          this.controller.confirmNewFolder().catch((err: BusinessError) => {
            noteFailure('WebDavUpload', 'confirmNewFolder', err);
          });
        })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ top: 4 })
  }

  @Builder
  FolderRow(item: WebDavBrowserItem) {
    Row({ space: HEADER_ACTION_GAP }) {
      Icon({ name: 'folder', iconSize: 20, color: Theme.TEXT_2 })
      Text(item.entry.name)
        .fontSize(Theme.F_LIST_TITLE)
        .fontColor(Theme.TEXT_1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Icon({ name: 'chevron-right', iconSize: CHEVRON_SIZE, color: Theme.TEXT_3 })
    }
    .width('100%')
    .height(SHEET_ROW_HEIGHT)
    .padding({ left: ROW_SIDE_PADDING, right: ROW_SIDE_PADDING })
    .borderRadius(Theme.R_ROW)
    .accessibilityGroup(true)
    .accessibilityText(item.entry.name)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .onClick(() => {
      this.controller.enterFolder(item.entry);
    })
  }

  @Builder
  BrowseView() {
    Column({ space: 10 }) {
      this.BrowseHeader()
      if (this.controller.folderInputVisible) {
        this.NewFolderForm()
      }
      if (this.controller.phase === WebDavUploadPhase.LISTING) {
        this.LoadingView()
      } else if (this.directories.length === 0) {
        Column() {
          EmptyStateView({
            iconName: 'folder',
            title: I18n.t('nas_upload_empty_dir'),
            compact: true,
            fill: false,
            gap: 10,
            titleColor: Theme.TEXT_3
          })
        }
        .width('100%')
        .height(BODY_PLACEHOLDER_HEIGHT)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: LIST_ROW_GAP }) {
          ForEach(this.directories, (item: WebDavBrowserItem) => {
            ListItem() {
              this.FolderRow(item)
            }
          }, (item: WebDavBrowserItem) => this.folderKey(item))
        }
        .width('100%')
        .height(this.listHeight(this.directories.length))
        .scrollBar(BarState.Off)
      }
      NasUploadBar({
        controller: this.controller,
        onStarted: () => {
          this.onClose();
        }
      })
    }
    .width('100%')
  }

  @Builder
  Content() {
    if (this.isConnections()) {
      if (this.controller.phase === WebDavUploadPhase.CONNECTING) {
        this.LoadingView()
      } else {
        this.ConnectionsView()
      }
    } else {
      this.BrowseView()
    }
  }

  build() {
    SheetScaffold({
      headerTitle: $r('app.string.nas_upload_title'),
      showBack: this.headerShowBack(),
      showClose: true,
      headerBottomGap: SHEET_HEADER_BOTTOM_GAP_LARGE,
      padPreset: SheetPadPreset.STANDARD,
      bottomPadding: -1,
      bottomInset: this.controller.folderInputVisible ? this.keyboardHeight : 0,
      onBack: () => {
        if (this.shouldReturnToUploadTargets()) {
          this.onBackToUploadTargets();
          return;
        }
        if (!this.controller.handleBack()) {
          this.onClose();
        }
      },
      onClose: () => {
        this.onClose();
      },
      content: (): void => {
        this.Content()
      }
    })
  }
}
