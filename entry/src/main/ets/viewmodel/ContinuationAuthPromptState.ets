import { NasConnection } from '../model/NasConnection';
import { NasAuthPromptController } from '../service/nas/NasAuthPromptController';

/** 应用接续目标端认证失败登录框状态；复用 NasLoginPrompt 组件，由接续恢复器注入提交/取消动作。 */
@ObservedV2
export class ContinuationAuthPromptState implements NasAuthPromptController {
  @Trace authPromptVisible: boolean = false;
  @Trace authPromptConnectionName: string = '';
  @Trace authPromptHost: string = '';
  @Trace authPromptUsername: string = '';
  @Trace authPromptError: string = '';
  @Trace authPromptBusy: boolean = false;
  @Trace authPromptEditing: boolean = false;
  private submitHandler: ((username: string, password: string) => Promise<boolean>) | undefined = undefined;
  private cancelHandler: (() => void) | undefined = undefined;

  setHandlers(submitHandler: (username: string, password: string) => Promise<boolean>,
    cancelHandler: () => void): void {
    this.submitHandler = submitHandler;
    this.cancelHandler = cancelHandler;
  }

  show(connection: NasConnection): void {
    this.authPromptConnectionName = connection.name;
    this.authPromptHost = connection.host;
    this.authPromptUsername = connection.username;
    this.authPromptError = '';
    this.authPromptBusy = false;
    this.authPromptEditing = false;
    this.authPromptVisible = true;
  }

  hide(): void {
    this.authPromptVisible = false;
    this.authPromptConnectionName = '';
    this.authPromptHost = '';
    this.authPromptUsername = '';
    this.authPromptError = '';
    this.authPromptBusy = false;
    this.authPromptEditing = false;
  }

  submitAuthPrompt(username: string, password: string): Promise<boolean> {
    const handler: ((username: string, password: string) => Promise<boolean>) | undefined = this.submitHandler;
    if (handler === undefined) {
      return Promise.resolve(false);
    }
    return handler(username, password);
  }

  cancelAuthPrompt(): void {
    const handler: (() => void) | undefined = this.cancelHandler;
    if (handler !== undefined) {
      handler();
    }
  }
}
