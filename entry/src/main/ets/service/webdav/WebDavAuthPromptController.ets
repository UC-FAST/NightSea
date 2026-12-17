/** 认证失败登录框的共享最小状态接口：NAS 标签页与上传流程复用同一提示组件。 */
export interface WebDavAuthPromptController {
  authPromptVisible: boolean;
  authPromptConnectionName: string;
  authPromptHost: string;
  authPromptUsername: string;
  authPromptError: string;
  authPromptBusy: boolean;
  authPromptEditing: boolean;
  submitAuthPrompt(username: string, password: string): Promise<boolean>;
  cancelAuthPrompt(): void;
}
