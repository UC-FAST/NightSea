import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';

/** 统一窗口系统栏配色：透明底 + 跟随明暗的内容色。 */
export function applySystemBars(mainWindow: window.Window | undefined, dark: boolean): void {
  if (mainWindow === undefined) {
    return;
  }
  try {
    mainWindow.setWindowSystemBarProperties({
      statusBarColor: '#00000000',
      navigationBarColor: '#00000000',
      statusBarContentColor: dark ? '#FFFFFF' : '#000000',
      navigationBarContentColor: dark ? '#FFFFFF' : '#000000'
    }).catch((err: BusinessError) => { // silent-ok: 系统栏配色失败不影响内容展示
    });
  } catch (err) { // silent-ok: 系统栏配色失败不影响内容展示
  }
}
