import { BusinessError } from '@kit.BasicServicesKit';
import { Theme } from '../../../../common/Theme';
import { I18n } from '../../../../common/I18n';
import { Icon } from '../../../../common/Icons';
import { noteFailure } from '../../../../common/SafeTask';
import { webDavConnectionSubtitle } from '../../../../common/WebDavPath';
import { INPUT_FOCUS_DELAY_MS } from '../../../../common/Timing';
import {
  SHEET_BUTTON_GAP, SHEET_BUTTON_HEIGHT, SHEET_FIELD_SIDE_PADDING, SHEET_FORM_TOP_GAP,
  SHEET_HEADER_BOTTOM_GAP_LARGE, SHEET_INPUT_HEIGHT, SHEET_ROW_HEIGHT
} from '../../../../common/LayoutConstants';
import { SheetPadPreset, SheetScaffold } from '../../../../components/SheetScaffold';
import { WebDavConnection } from '../../../../model/WebDavConnection';
import { WebDavBrowserItem } from '../../../../model/WebDavBrowserItem';
import {
  WebDavUploadController,
  WebDavUploadPhase,
  WebDavUploadView
} from '../../../../service/webdav/WebDavUploadController';

const HEADER_ACTION_GAP: number = 12;
const ROW_SIDE_PADDING: number = 8;
const CHEVRON_SIZE: number = 18;

@ComponentV2
export struct NasUploadSheet {
  @Require @Param controller: WebDavUploadController;
  @Param songIds: string[] = [];
  @Param keyboardHeight: number = 0;
  @Event onClose: () => void = () => {};

  @Local private directories: WebDavBrowserItem[] = [];

  aboutToAppear(): void {
    this.controller.open(this.songIds);
    this.refreshDirectories();
  }

  @Monitor('controller.entries', 'controller.view', 'controller.phase', 'controller.currentPath')
  onControllerChanged(): void {
    this.refreshDirectories();
  }

  private refreshDirectories(): void {
    this.directories = this.controller.directories();
  }

  aboutToDisappear(): void {
    this.controller.dispose();
  }

  private isUploading(): boolean {
    return this.controller.phase === WebDavUploadPhase.UPLOADING;
  }

  private isConnections(): boolean {
    return this.controller.view === WebDavUploadView.CONNECTIONS;
  }

  private headerSubtitleText(): string {
    if (this.isUploading()) {
      return this.destinationText();
    }
    if (this.isConnections()) {
      return I18n.t('nas_upload_select_connection');
    }
    return this.destinationText();
  }

  private destinationText(): string {
    const name: string = this.controller.activeConnectionName;
    const path: string = this.controller.currentPath;
    return name.length > 0 ? `${name} ${path}` : path;
  }

  private headerShowBack(): boolean {
    return this.controller.view === WebDavUploadView.BROWSE && !this.isUploading();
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
    .layoutWeight(1)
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
      Column({ space: 12 }) {
        Icon({ name: 'externaldrive-3', iconSize: 36, color: Theme.TEXT_3 })
        Text(I18n.t('nas_upload_no_connections'))
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_3)
          .textAlign(TextAlign.Center)
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 24, right: 24 })
      .justifyContent(FlexAlign.Center)
    } else {
      List({ space: 4 }) {
        ForEach(this.controller.connections, (connection: WebDavConnection) => {
          ListItem() {
            this.ConnectionRow(connection)
          }
        }, (connection: WebDavConnection) => this.connectionKey(connection))
      }
      .width('100%')
      .layoutWeight(1)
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

      Row({ space: 4 }) {
        Icon({ name: 'plus', iconSize: 16, color: Theme.ACCENT, strokeWidth: Theme.ICON_STROKE_BOLD })
        Text(I18n.t('nas_upload_new_folder'))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.ACCENT)
          .maxLines(1)
      }
      .height(36)
      .padding({ left: 12, right: 12 })
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.WHITE_06)
      .accessibilityText(I18n.t('nas_upload_new_folder'))
      .accessibilityRole(AccessibilityRoleType.BUTTON)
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
        Text($r('app.string.cancel'))
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_2)
          .layoutWeight(1)
          .height(SHEET_BUTTON_HEIGHT)
          .textAlign(TextAlign.Center)
          .borderRadius(Theme.R_FULL)
          .backgroundColor(Theme.WHITE_05)
          .accessibilityText($r('app.string.cancel'))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityLevel('yes')
          .onClick(() => {
            this.controller.cancelNewFolderInput();
          })
        Text($r('app.string.nas_upload_confirm'))
          .fontSize(Theme.F_SECONDARY)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.ON_ACCENT)
          .layoutWeight(1)
          .height(SHEET_BUTTON_HEIGHT)
          .textAlign(TextAlign.Center)
          .borderRadius(Theme.R_FULL)
          .backgroundColor(Theme.ACCENT)
          .accessibilityText($r('app.string.nas_upload_confirm'))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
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
  UploadBar() {
    Column({ space: 8 }) {
      Text(I18n.t('nas_upload_destination', this.destinationText()))
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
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
        })
    }
    .width('100%')
    .padding({ top: 4 })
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
        Column({ space: 10 }) {
          Icon({ name: 'folder', iconSize: 32, color: Theme.TEXT_3 })
          Text(I18n.t('nas_upload_empty_dir'))
            .fontSize(Theme.F_SECONDARY)
            .fontColor(Theme.TEXT_3)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 24, right: 24 })
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 4 }) {
          ForEach(this.directories, (item: WebDavBrowserItem) => {
            ListItem() {
              this.FolderRow(item)
            }
          }, (item: WebDavBrowserItem) => this.folderKey(item))
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
      this.UploadBar()
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  ProgressBar() {
    Stack({ alignContent: Alignment.Start }) {
      Row()
        .width('100%')
        .height(6)
        .borderRadius(3)
        .backgroundColor(Theme.WHITE_08)
      Row()
        .width(`${this.controller.progressPercent()}%`)
        .height(6)
        .borderRadius(3)
        .backgroundColor(Theme.ACCENT)
    }
    .width('100%')
    .height(6)
  }

  @Builder
  UploadingView() {
    Column({ space: 14 }) {
      LoadingProgress()
        .width(34)
        .height(34)
        .color(Theme.ACCENT)
      Text(I18n.t('nas_upload_uploading', this.controller.currentIndex, this.controller.totalCount))
        .fontSize(Theme.F_LIST_TITLE)
        .fontColor(Theme.TEXT_1)
      Text(this.controller.currentFileName)
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .textAlign(TextAlign.Center)
      this.ProgressBar()
      Text(`${this.controller.progressPercent()}%`)
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)
      Text(I18n.t('nas_upload_cancel'))
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.DANGER)
        .width('100%')
        .height(SHEET_BUTTON_HEIGHT)
        .textAlign(TextAlign.Center)
        .borderRadius(Theme.R_FULL)
        .backgroundColor(Theme.WHITE_06)
        .accessibilityText(I18n.t('nas_upload_cancel'))
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityLevel('yes')
        .margin({ top: 6 })
        .onClick(() => {
          this.controller.cancelUpload();
        })
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 16, right: 16 })
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  Content() {
    if (this.isUploading()) {
      this.UploadingView()
    } else if (this.isConnections()) {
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
      headerSubtitle: this.headerSubtitleText(),
      showBack: this.headerShowBack(),
      showClose: true,
      headerBottomGap: SHEET_HEADER_BOTTOM_GAP_LARGE,
      padPreset: SheetPadPreset.STANDARD,
      fillHeight: true,
      bottomPadding: this.isUploading() ? SHEET_FORM_TOP_GAP : -1,
      bottomInset: this.controller.folderInputVisible ? this.keyboardHeight : 0,
      onBack: () => {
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
