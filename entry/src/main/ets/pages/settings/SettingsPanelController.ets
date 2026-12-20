/** 设置半模态内部的二级页面。 */
export enum SettingsPanel {
  NONE = 0,
  BLOCKED = 1,
  FOLDERS = 2,
  CLOUD_AUDIO = 3,
  NAS = 4
}

/** 设置页二级面板状态：主设置与面板同处一个半模态，避免嵌套 Sheet。 */
@ObservedV2
export class SettingsPanelController {
  @Trace panel: SettingsPanel = SettingsPanel.NONE;

  reset(panel: SettingsPanel = SettingsPanel.NONE): void {
    this.panel = panel;
  }

  open(panel: SettingsPanel): void {
    this.panel = panel;
  }

  isSubpanelOpen(): boolean {
    return this.panel !== SettingsPanel.NONE;
  }

  /** 二级面板返回主设置；主设置返回 false，交给外层关闭整个 Sheet。 */
  back(): boolean {
    if (this.panel === SettingsPanel.NONE) {
      return false;
    }
    this.panel = SettingsPanel.NONE;
    return true;
  }
}
