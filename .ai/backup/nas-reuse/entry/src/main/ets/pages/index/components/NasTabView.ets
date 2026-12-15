import { Theme } from '../../../common/Theme';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { WebDavImportView } from '../../../service/webdav/WebDavImportController';
import { WebDavContentView } from '../sheets/webdav/WebDavContentView';

/** 曲库 NAS 标签页：完整复用连接列表、表单和远端目录浏览。 */
@ComponentV2
export struct NasTabView {
  @Require @Param vm: PlayerViewModel;
  @Param safeBottom: number = 0;
  @Param bottomInset: number = 0;
  @Param languageVersion: number = 0;

  aboutToAppear(): void {
    this.vm.nasImporter.ensureOpen();
  }

  private contentBottom(): number {
    const transferInset: number =
      this.vm.nasImporter.view === WebDavImportView.FORM ? 0 : this.bottomInset;
    return this.safeBottom + transferInset + 8;
  }

  build() {
    Column() {
      WebDavContentView({
        controller: this.vm.nasImporter,
        sync: this.vm.webdavSync,
        languageVersion: this.languageVersion,
        embedded: true,
        readOnly: true
      })
    }
    .width('100%')
    .height('100%')
    .padding({
      left: Theme.PAGE_PADDING,
      right: Theme.PAGE_PADDING,
      top: 8,
      bottom: this.contentBottom()
    })
  }
}
