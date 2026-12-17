import { Theme } from '../../../../common/Theme';
import { WebDavConnection } from '../../../../model/WebDavConnection';
import {
  WebDavImportController,
  WebDavImportView
} from '../../../../service/webdav/WebDavImportController';
import { WebDavConnectionFormView } from './WebDavConnectionFormView';
import { WebDavConnectionListView } from './WebDavConnectionListView';
import { NasProtocolChooserView } from './NasProtocolChooserView';

const WEBDAV_VIEW_SLIDE_MS: number = 300;

/** WebDAV 连接管理双视图：表单横向推入/退出，列表无切换动画。 */
@ComponentV2
export struct WebDavContentView {
  @Require @Param controller: WebDavImportController;
  @Param languageVersion: number = 0;
  @Event onRootFormSaved: () => void = () => {};
  private fallbackConnection: WebDavConnection = new WebDavConnection();

  private formConnection(): WebDavConnection {
    const connection: WebDavConnection | undefined = this.controller.editingConnection;
    return connection !== undefined ? connection : this.fallbackConnection;
  }

  @Builder
  Content() {
    if (this.controller.view === WebDavImportView.CHOOSE_PROTOCOL) {
      Column() {
        NasProtocolChooserView({ controller: this.controller })
      }
      .width('100%')
      .layoutWeight(1)
      .transition(this.controller.isFormRoot()
        ? TransitionEffect.IDENTITY
        : TransitionEffect.move(TransitionEdge.END).animation({
          duration: WEBDAV_VIEW_SLIDE_MS,
          curve: Theme.EASE
        }))
    } else if (this.controller.view === WebDavImportView.FORM) {
      Column() {
        WebDavConnectionFormView({
          controller: this.controller,
          connection: this.formConnection(),
          onRootFormSaved: (): void => {
            this.onRootFormSaved();
          }
        })
      }
      .width('100%')
      .layoutWeight(1)
      .transition(this.controller.isFormRoot()
        ? TransitionEffect.IDENTITY
        : TransitionEffect.move(TransitionEdge.END).animation({
          duration: WEBDAV_VIEW_SLIDE_MS,
          curve: Theme.EASE
        }))
    } else {
      Column() {
        WebDavConnectionListView({
          controller: this.controller,
          languageVersion: this.languageVersion
        })
      }
      .width('100%')
      .layoutWeight(1)
    }
  }

  build() {
    this.Content()
  }
}
