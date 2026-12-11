import { SheetPadPreset, SheetScaffold } from '../../../../components/SheetScaffold';
import { SHEET_HEADER_BOTTOM_GAP_LARGE } from '../../../../common/LayoutConstants';
import {
  WebDavImportController,
  WebDavImportView
} from '../../../../service/webdav/WebDavImportController';
import { WebDavFolderSyncController } from '../../../../service/webdav/WebDavFolderSyncController';
import { WebDavContentView } from './WebDavContentView';

@ComponentV2
export struct WebDavImportSheet {
  @Require @Param controller: WebDavImportController;
  @Require @Param sync: WebDavFolderSyncController;
  @Param languageVersion: number = 0;
  @Param keyboardHeight: number = 0;
  @Event onClose: () => void = () => {};

  aboutToAppear(): void {
    this.controller.open();
  }

  aboutToDisappear(): void {
    this.controller.cancel();
  }

  private title(): ResourceStr {
    if (this.controller.view === WebDavImportView.BROWSE) {
      return this.controller.activeConnectionName.length > 0
        ? this.controller.activeConnectionName
        : $r('app.string.webdav_title');
    }
    if (this.controller.view === WebDavImportView.FORM) {
      return this.controller.editingConnection !== undefined &&
        this.controller.editingConnection.id.length > 0
        ? $r('app.string.webdav_edit_connection')
        : $r('app.string.webdav_add_connection');
    }
    return $r('app.string.webdav_title');
  }

  @Builder
  Content() {
    WebDavContentView({
      controller: this.controller,
      sync: this.sync,
      languageVersion: this.languageVersion
    })
  }

  build() {
    SheetScaffold({
      headerTitle: this.title(),
      showBack: this.controller.view !== WebDavImportView.LIST,
      headerBottomGap: this.controller.view === WebDavImportView.FORM ? 0 : SHEET_HEADER_BOTTOM_GAP_LARGE,
      padPreset: SheetPadPreset.STANDARD,
      fillHeight: true,
      bottomPadding: this.controller.view === WebDavImportView.FORM ? 16 : -1,
      bottomInset: this.controller.view === WebDavImportView.FORM ? this.keyboardHeight : 0,
      onBack: () => {
        this.controller.handleBack();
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
