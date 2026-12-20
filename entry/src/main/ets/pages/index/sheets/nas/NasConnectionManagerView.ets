import { Theme } from '../../../../common/Theme';
import { NasConnection } from '../../../../model/NasConnection';
import { NasImportController } from '../../../../service/nas/NasImportController';
import { NasImportView } from '../../../../service/nas/NasImportSession';
import { NasConnectionFormView } from './NasConnectionFormView';
import { NasConnectionListView } from './NasConnectionListView';
import { NasProtocolChooserView } from './NasProtocolChooserView';

const NAS_CONNECTION_VIEW_SLIDE_MS: number = 300;

/** NAS 连接管理双视图：表单横向推入/退出，列表无切换动画。 */
@ComponentV2
export struct NasConnectionManagerView {
  @Require @Param controller: NasImportController;
  @Param languageVersion: number = 0;
  /** 悬浮页头高度：供子视图在滚动内容顶部留出让位，0 表示普通页头布局。 */
  @Param topInset: number = 0;
  /** 列表悬浮「添加连接」按钮距底部的偏移，0 表示按钮在列表下方正常占位。 */
  @Param floatingActionBottomInset: number = 0;
  @Event onRootFormSaved: () => void = () => {};
  private fallbackConnection: NasConnection = new NasConnection();

  private formConnection(): NasConnection {
    const connection: NasConnection | undefined = this.controller.editingConnection;
    return connection !== undefined ? connection : this.fallbackConnection;
  }

  @Builder
  Content() {
    if (this.controller.view === NasImportView.CHOOSE_PROTOCOL) {
      Column() {
        NasProtocolChooserView({ controller: this.controller, topInset: this.topInset })
      }
      .width('100%')
      .layoutWeight(1)
      .transition(this.controller.isFormRoot()
        ? TransitionEffect.IDENTITY
        : TransitionEffect.move(TransitionEdge.END).animation({
          duration: NAS_CONNECTION_VIEW_SLIDE_MS,
          curve: Theme.EASE
        }))
    } else if (this.controller.view === NasImportView.FORM) {
      Column() {
        NasConnectionFormView({
          controller: this.controller,
          connection: this.formConnection(),
          topInset: this.topInset,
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
          duration: NAS_CONNECTION_VIEW_SLIDE_MS,
          curve: Theme.EASE
        }))
    } else {
      Column() {
        NasConnectionListView({
          controller: this.controller,
          languageVersion: this.languageVersion,
          topInset: this.topInset,
          floatingActionBottomInset: this.floatingActionBottomInset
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
