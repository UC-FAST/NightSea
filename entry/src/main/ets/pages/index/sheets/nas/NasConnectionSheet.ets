import { SheetPadPreset, SheetScaffold } from '../../../../components/SheetScaffold';
import { SHEET_HEADER_BOTTOM_GAP_LARGE } from '../../../../common/LayoutConstants';
import { NasImportController } from '../../../../service/nas/NasImportController';
import { NasImportView } from '../../../../service/nas/NasImportSession';
import { NasConnectionManagerView } from './NasConnectionManagerView';

@ComponentV2
export struct NasConnectionSheet {
  @Require @Param controller: NasImportController;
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
    if (this.controller.view === NasImportView.FORM) {
      return this.controller.editingConnection !== undefined &&
        this.controller.editingConnection.id.length > 0
        ? $r('app.string.webdav_edit_connection')
        : $r('app.string.webdav_add_connection');
    }
    if (this.controller.view === NasImportView.CHOOSE_PROTOCOL) {
      return $r('app.string.webdav_add_connection');
    }
    return $r('app.string.webdav_title');
  }

  @Builder
  Content() {
    NasConnectionManagerView({
      controller: this.controller,
      languageVersion: this.languageVersion,
      onRootFormSaved: (): void => {
        this.onClose();
      }
    })
  }

  build() {
    SheetScaffold({
      headerTitle: this.title(),
      showBack: this.controller.view !== NasImportView.LIST,
      headerBottomGap: this.controller.view === NasImportView.FORM ? 0 : SHEET_HEADER_BOTTOM_GAP_LARGE,
      padPreset: SheetPadPreset.STANDARD,
      fillHeight: true,
      bottomPadding: this.controller.view === NasImportView.FORM ? 16 : -1,
      bottomInset: this.controller.view === NasImportView.FORM ? this.keyboardHeight : 0,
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
