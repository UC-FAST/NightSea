import { Theme } from '../../../../common/Theme';
import { WebDavConnection } from '../../../../model/WebDavConnection';
import {
  WebDavImportController,
  WebDavImportView
} from '../../../../service/webdav/WebDavImportController';
import { WebDavFolderSyncController } from '../../../../service/webdav/WebDavFolderSyncController';
import { WebDavBrowserView } from './WebDavBrowserView';
import { WebDavConnectionFormView } from './WebDavConnectionFormView';
import { WebDavConnectionListView } from './WebDavConnectionListView';

const WEBDAV_VIEW_SLIDE_MS: number = 300;

/** WebDAV 三视图切换：表单横向推入/退出，列表无切换动画，浏览页轻淡入。 */
@ComponentV2
export struct WebDavContentView {
  @Require @Param controller: WebDavImportController;
  @Require @Param sync: WebDavFolderSyncController;
  @Param languageVersion: number = 0;
  @Param embedded: boolean = false;
  @Param readOnly: boolean = false;
  private fallbackConnection: WebDavConnection = new WebDavConnection();

  private formConnection(): WebDavConnection {
    const connection: WebDavConnection | undefined = this.controller.editingConnection;
    return connection !== undefined ? connection : this.fallbackConnection;
  }

  @Builder
  Content() {
    if (this.controller.view === WebDavImportView.LIST) {
      Column() {
        WebDavConnectionListView({
          controller: this.controller,
          sync: this.sync,
          languageVersion: this.languageVersion,
          readOnly: this.readOnly
        })
      }
      .width('100%')
      .layoutWeight(1)
    } else if (this.controller.view === WebDavImportView.FORM) {
      Column() {
        WebDavConnectionFormView({
          controller: this.controller,
          connection: this.formConnection(),
          embedded: this.embedded
        })
      }
      .width('100%')
      .layoutWeight(1)
      .transition(TransitionEffect.move(TransitionEdge.END).animation({
        duration: WEBDAV_VIEW_SLIDE_MS,
        curve: Theme.EASE
      }))
    } else {
      Column() {
        WebDavBrowserView({
          controller: this.controller,
          sync: this.sync,
          languageVersion: this.languageVersion,
          readOnly: this.readOnly
        })
      }
      .width('100%')
      .layoutWeight(1)
      .transition(TransitionEffect.OPACITY.animation({
        duration: WEBDAV_VIEW_SLIDE_MS,
        curve: Theme.EASE
      }))
    }
  }

  build() {
    this.Content()
  }
}
