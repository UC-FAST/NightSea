import { appUiState } from '../viewmodel/AppUiState';
import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want, wantConstant } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { display, window } from '@kit.ArkUI';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { rpc } from '@kit.IPCKit';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { applySystemBars } from '../common/WindowChrome';
import { isFoldFullyExpanded } from '../common/FoldExpansion';
import { shouldAutoRotateOrientation } from '../common/OrientationPolicy';
import { I18n } from '../common/I18n';
import { isLrcOpenUri, lrcFileName } from '../common/LrcImport';
import { i18n } from '@kit.LocalizationKit';
import {
  ContinuationSnapshot, CONTINUE_SCHEMA_VERSION, CONTINUE_SNAPSHOT_KEY,
  ensureContinuationSnapshotDefaults, normalizeContinuationPlaybackSpeed
} from '../model/ContinuationSnapshot';
import { DEFAULT_PLAYBACK_SPEED } from '../model/PlaybackSpeed';

const DOMAIN = 0x0000;
const SHARE_ACTION_SEND_DATA = 'ohos.want.action.sendData';
const SHARE_ACTION_SEND_MULTIPLE_DATA = 'ohos.want.action.sendMultipleData';
/** 折叠状态先于显示模式切换：延迟复读屏幕尺寸，避免按旧屏尺寸误判 Pura X。 */
const ORIENTATION_REAPPLY_DELAY_MS: number = 150;

/** call 事件需要返回一个 Parcelable，卡片侧不关心具体内容。 */
class CardReply implements rpc.Parcelable {
  ok: boolean = true;

  marshalling(sequence: rpc.MessageSequence): boolean {
    try {
      sequence.writeBoolean(this.ok);
    } catch (err) {
      return false;
    }
    return true;
  }

  unmarshalling(sequence: rpc.MessageSequence): boolean {
    try {
      this.ok = sequence.readBoolean();
    } catch (err) {
      return false;
    }
    return true;
  }
}

export default class EntryAbility extends UIAbility {
  private lastLanguage: string = '';
  private lastFontScale: number = 1;
  private mainWindow: window.Window | undefined = undefined;
  /** 页面已加载标记：onWindowStageCreate/onWindowStageRestore 二选一触发，避免重复 loadContent。 */
  private contentLoaded: boolean = false;
  /** 折叠状态监听：展开时自动旋转，折叠/半折叠时回到竖屏；Pura X 不允许旋转。 */
  private foldStatusListener: ((status: display.FoldStatus) => void) | undefined = undefined;
  /** 折叠显示模式监听：内屏/外屏切换后按最新屏幕尺寸重新应用方向策略。 */
  private foldDisplayModeListener: ((mode: display.FoldDisplayMode) => void) | undefined = undefined;
  /** 折叠状态变化后的延迟复算定时器：-1 表示未调度。 */
  private orientationReapplyTimer: number = -1;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'NightSea', '%{public}s', 'Ability onCreate');
    I18n.init(this.context);
    this.lastLanguage = i18n.System.getSystemLanguage();
    this.lastFontScale = this.context.config.fontSizeScale !== undefined
      ? this.context.config.fontSizeScale : 1;
    this.applyForcedDarkMode();
    this.registerCardCommands();
    this.handleImportWant(want);
    this.handleContinueWant(want, launchParam);
    // 正常启动仍由 Index 在 @State 代理上 init；
    // 卡片冷启动由 runCardCommand 先 init，Index 出现后再 attachUI 重新绑定回调。
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'NightSea', '%{public}s', 'Ability onNewWant');
    this.handleImportWant(want);
    this.handleContinueWant(want, launchParam);
  }

  /**
   * 源端跨设备迁移：把当前歌曲、进度与播放状态写入 Want 参数。
   * 迁移前先暂停本机播放，避免目标设备接续后双端同时出声。
   */
  onContinue(wantParam: Record<string, Object>): AbilityConstant.OnContinueResult {
    try {
      const vm: PlayerViewModel = PlayerViewModel.getInstance();
      const snapshot: ContinuationSnapshot | undefined = vm.createContinuationSnapshot();
      if (snapshot === undefined) {
        hilog.info(DOMAIN, 'NightSea', 'continue rejected: no current song');
        return AbilityConstant.OnContinueResult.REJECT;
      }
      wantParam[CONTINUE_SNAPSHOT_KEY] = JSON.stringify(snapshot);
      // 源端保持存活但暂停：迁移失败时用户可回来继续，也避免双端同时播放
      wantParam[wantConstant.Params.SUPPORT_CONTINUE_SOURCE_EXIT_KEY] = false;
      vm.pauseForContinuation();
      hilog.info(DOMAIN, 'NightSea',
        'continue agreed: song=%{public}s position=%{public}d speed=%{public}s',
        snapshot.songId, snapshot.positionMs, `${snapshot.playbackSpeed}`);
      return AbilityConstant.OnContinueResult.AGREE;
    } catch (err) {
      hilog.warn(DOMAIN, 'NightSea', 'continue failed: %{public}s', (err as BusinessError).message);
      return AbilityConstant.OnContinueResult.REJECT;
    }
  }

  /** 目标端恢复接续数据；只处理跨设备迁移启动，普通启动/分享/打开文件不受影响。 */
  private handleContinueWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    if (launchParam.launchReason !== AbilityConstant.LaunchReason.CONTINUATION) {
      return;
    }
    const params: Record<string, Object> | undefined = want.parameters;
    if (params === undefined) {
      hilog.warn(DOMAIN, 'NightSea', 'continue want has no parameters');
      return;
    }
    const raw: Object | undefined = params[CONTINUE_SNAPSHOT_KEY];
    if (typeof raw !== 'string' || raw.length === 0) {
      hilog.warn(DOMAIN, 'NightSea', 'continue snapshot missing');
      return;
    }
    try {
      const snapshot: ContinuationSnapshot = JSON.parse(raw) as ContinuationSnapshot;
      if (snapshot.schemaVersion !== CONTINUE_SCHEMA_VERSION ||
        typeof snapshot.songId !== 'string' || typeof snapshot.sourcePath !== 'string' ||
        typeof snapshot.title !== 'string' || typeof snapshot.artist !== 'string' ||
        typeof snapshot.durationMs !== 'number' || typeof snapshot.positionMs !== 'number' ||
        typeof snapshot.playing !== 'boolean') {
        hilog.warn(DOMAIN, 'NightSea', 'continue snapshot invalid, schema=%{public}s',
          `${snapshot.schemaVersion}`);
        return;
      }
      // 兼容旧快照：缺少 size 时按 0 处理，仅使用 id/路径/标题匹配
      if (typeof snapshot.size !== 'number') {
        snapshot.size = 0;
      }
      // 兼容旧快照：缺少 contentHash 时按空串处理
      if (typeof snapshot.contentHash !== 'string') {
        snapshot.contentHash = '';
      }
      // 兼容旧快照：缺少倍速或值非法时按默认 1.0x 处理
      if (typeof snapshot.playbackSpeed !== 'number') {
        snapshot.playbackSpeed = DEFAULT_PLAYBACK_SPEED;
      } else {
        snapshot.playbackSpeed = normalizeContinuationPlaybackSpeed(snapshot.playbackSpeed);
      }
      ensureContinuationSnapshotDefaults(snapshot);
      const vm: PlayerViewModel = PlayerViewModel.getInstance();
      vm.init(this.context);
      vm.applyContinuation(snapshot);
      hilog.info(DOMAIN, 'NightSea',
        'continue snapshot applied: song=%{public}s remote=%{public}s position=%{public}d speed=%{public}s',
        snapshot.songId, snapshot.remoteOnly ? 'true' : 'false', snapshot.positionMs,
        `${snapshot.playbackSpeed}`);
    } catch (err) {
      hilog.warn(DOMAIN, 'NightSea', 'continue snapshot parse failed: %{public}s',
        (err as BusinessError).message);
    }
  }

  /** 文件管理器「打开方式」/ 系统分享进入时，解析音频 URI 并交给 ViewModel 导入。 */
  private handleImportWant(want: Want): void {
    const uris: string[] = this.collectImportUris(want);
    const action: string = want.action !== undefined ? want.action : '';
    const type: string = want.type !== undefined ? want.type : '';
    const isShareAction: boolean =
      action === SHARE_ACTION_SEND_DATA || action === SHARE_ACTION_SEND_MULTIPLE_DATA;
    hilog.info(DOMAIN, 'NightSea', 'import want action=%{public}s type=%{public}s count=%{public}d',
      action, type, uris.length);
    for (let i = 0; i < uris.length; i++) {
      hilog.info(DOMAIN, 'NightSea', 'import uri[%{public}d] scheme=%{public}s',
        i, this.uriScheme(uris[i]));
    }
    if (uris.length === 0) {
      if (isShareAction) {
        this.reportImportFailure();
      }
      return;
    }
    const lrcUris: string[] = [];
    const audioUris: string[] = [];
    for (let i = 0; i < uris.length; i++) {
      if (isLrcOpenUri(uris[i], type)) {
        lrcUris.push(uris[i]);
      } else {
        audioUris.push(uris[i]);
      }
    }
    hilog.info(DOMAIN, 'NightSea', 'import split lrc=%{public}d audio=%{public}d',
      lrcUris.length, audioUris.length);
    if (lrcUris.length > 0) {
      this.handleExternalLyrics(lrcUris[0]);
    }
    if (audioUris.length === 0) {
      return;
    }
    try {
      const vm: PlayerViewModel = PlayerViewModel.getInstance();
      vm.init(this.context);
      vm.importer.enqueueAndStartExternalImport(audioUris);
      hilog.info(DOMAIN, 'NightSea', 'external audio import queued: %{public}d', audioUris.length);
    } catch (err) {
      hilog.warn(DOMAIN, 'NightSea', 'external audio import failed: %{public}s',
        (err as BusinessError).message);
      this.reportImportFailure();
    }
  }

  /** 外部打开 .lrc：登记到 ViewModel，由 Index 在页面就绪后弹出歌曲选择面板。 */
  private handleExternalLyrics(uri: string): void {
    try {
      const vm: PlayerViewModel = PlayerViewModel.getInstance();
      vm.init(this.context);
      const fileName: string = lrcFileName(uri);
      vm.queueExternalLyrics(uri, fileName.length > 0 ? fileName : I18n.t('lyrics_file_filter'));
      hilog.info(DOMAIN, 'NightSea', 'external lyrics queued: scheme=%{public}s name=%{public}s',
        this.uriScheme(uri), fileName);
    } catch (err) {
      hilog.warn(DOMAIN, 'NightSea', 'external lyrics queue failed: %{public}s',
        (err as BusinessError).message);
      this.reportImportFailure();
    }
  }

  private reportImportFailure(): void {
    try {
      const vm: PlayerViewModel = PlayerViewModel.getInstance();
      vm.init(this.context);
      vm.importer.reportExternalImportFailure();
    } catch (err) {
      hilog.warn(DOMAIN, 'NightSea', 'report import failure failed: %{public}s',
        (err as BusinessError).message);
    }
  }

  private uriScheme(uri: string): string {
    const index: number = uri.indexOf(':');
    return index > 0 ? uri.substring(0, index) : '';
  }

  /** Want 可能通过 uri 或 ability.params.stream（字符串/字符串数组）传文件。 */
  private collectImportUris(want: Want): string[] {
    const uris: string[] = [];
    if (want.uri !== undefined && want.uri.length > 0) {
      uris.push(want.uri);
    }
    const params: Record<string, Object> | undefined = want.parameters;
    if (params !== undefined) {
      const stream: Object | undefined = params[wantConstant.Params.PARAMS_STREAM];
      if (Array.isArray(stream)) {
        const list: string[] = stream as string[];
        for (let i = 0; i < list.length; i++) {
          if (typeof list[i] === 'string' && list[i].length > 0) {
            uris.push(list[i]);
          }
        }
      } else if (typeof stream === 'string' && stream.length > 0) {
        uris.push(stream);
      }
    }
    // uri 与 PARAMS_STREAM 可能重复携带同一文件，去重后再导入。
    const unique: string[] = [];
    for (let i = 0; i < uris.length; i++) {
      if (unique.indexOf(uris[i]) < 0) {
        unique.push(uris[i]);
      }
    }
    return unique;
  }

  onConfigurationUpdate(config: Configuration): void {
    // 应用固定深色：系统切换浅色时不跟随，只保持 UI 的深色令牌。
    appUiState.appColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    const language: string = config.language !== undefined
      ? config.language : i18n.System.getSystemLanguage();
    if (language.length > 0 && language !== this.lastLanguage) {
      this.lastLanguage = language;
      I18n.clearCache();
      appUiState.bumpLanguage();
      PlayerViewModel.getInstance().onLocaleChanged();
    }
    const fontScale: number = config.fontSizeScale !== undefined
      ? config.fontSizeScale : this.lastFontScale;
    if (fontScale !== this.lastFontScale) {
      this.lastFontScale = fontScale;
      appUiState.bumpFontScale();
    }
  }

  /** 屏蔽浅色模式：应用级颜色模式固定为深色，系统设置不再影响应用外观。 */
  private applyForcedDarkMode(): void {
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      appUiState.appColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    } catch (err) {
      hilog.warn(DOMAIN, 'NightSea', 'force dark mode failed: %{public}s',
        (err as BusinessError).message);
    }
  }

  /** 桌面卡片的上一首/播放暂停/下一首/收藏通过 call 事件在后台调用。 */
  private registerCardCommands(): void {
    try {
      this.callee.on('cardPrevious', (data: rpc.MessageSequence) => {
        this.runCardCommand('previous');
        return new CardReply();
      });
      this.callee.on('cardToggle', (data: rpc.MessageSequence) => {
        this.runCardCommand('toggle');
        return new CardReply();
      });
      this.callee.on('cardNext', (data: rpc.MessageSequence) => {
        this.runCardCommand('next');
        return new CardReply();
      });
      this.callee.on('cardFavorite', (data: rpc.MessageSequence) => {
        this.runCardCommand('favorite');
        return new CardReply();
      });
      this.callee.on('cardToggleDesktopLyric', (data: rpc.MessageSequence) => {
        this.runCardCommand('desktopLyric');
        return new CardReply();
      });
      this.callee.on('cardCycleLoop', (data: rpc.MessageSequence) => {
        this.runCardCommand('cycleLoop');
        return new CardReply();
      });
    } catch (err) {
      hilog.error(DOMAIN, 'NightSea', 'register card commands failed: %{public}s',
        (err as BusinessError).message);
    }
  }

  private runCardCommand(command: string): void {
    try {
      const vm: PlayerViewModel = PlayerViewModel.getInstance();
      // App 未运行时 Index 不会创建，先完成无界面初始化，卡片命令才能立即生效
      vm.init(this.context);
      vm.handleCardCommand(command);
      hilog.info(DOMAIN, 'NightSea', 'card command applied: %{public}s', command);
    } catch (err) {
      hilog.error(DOMAIN, 'NightSea', 'card command %{public}s failed: %{public}s', command,
        (err as BusinessError).message);
    }
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'NightSea', '%{public}s', 'Ability onDestroy');
    // 释放 AVPlayer / avSession / 长时任务 / 未完成 http 请求
    PlayerViewModel.getInstance().release();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    this.setupWindowStage(windowStage);
  }

  /** 跨设备迁移启动时替代 onWindowStageCreate 回调，必须同样加载页面，否则目标端白屏。 */
  onWindowStageRestore(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'NightSea', '%{public}s', 'Ability onWindowStageRestore');
    this.setupWindowStage(windowStage);
  }

  private setupWindowStage(windowStage: window.WindowStage): void {
    if (this.contentLoaded) {
      return;
    }
    this.contentLoaded = true;
    hilog.info(DOMAIN, 'NightSea', '%{public}s', 'setup window stage');

    // 先确定窗口方向再加载页面，避免按静态 auto_rotation 首帧短暂旋转。
    windowStage.getMainWindow().then((mainWindow: window.Window) => {
      this.mainWindow = mainWindow;
      // 平板始终允许旋转；折叠设备仅在展开时允许旋转，折叠/半折叠保持竖屏。
      this.initFoldOrientationWatcher();
      this.applyPreferredOrientation(this.isFoldExpanded());
      this.loadRootContent(windowStage);
      mainWindow.setWindowLayoutFullScreen(true).catch((err: BusinessError) => {
        hilog.warn(DOMAIN, 'NightSea', 'fullscreen failed: %{public}s', err.message);
      });
      applySystemBars(mainWindow, true);
    }).catch((err: BusinessError) => {
      hilog.warn(DOMAIN, 'NightSea', 'getMainWindow failed: %{public}s', err.message);
      this.loadRootContent(windowStage);
    });
  }

  private loadRootContent(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'NightSea', 'Failed to load content: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'NightSea', 'Succeeded in loading content');
    });
  }

  /** 可折叠设备（含 widefold/foldable）；异常时按普通手机处理。 */
  private isFoldableDevice(): boolean {
    try {
      return display.isFoldable();
    } catch (err) {
      return false;
    }
  }

  /** 当前是否处于完全展开状态。 */
  private isFoldExpanded(): boolean {
    try {
      return display.isFoldable() && isFoldFullyExpanded(display.getFoldStatus());
    } catch (err) {
      return false;
    }
  }

  /**
   * 平板始终自动旋转；可折叠设备仅在展开时自动旋转；
   * Pura X 不允许旋转（按屏幕尺寸识别，展开内屏也固定竖屏）；
   * 普通手机、折叠外屏与半折叠状态保持竖屏。
   */
  private applyPreferredOrientation(expanded: boolean): void {
    const foldable: boolean = this.isFoldableDevice();
    appUiState.foldableDevice = foldable;
    const foldExpanded: boolean = foldable && expanded;
    appUiState.foldExpanded = foldExpanded;
    const win: window.Window | undefined = this.mainWindow;
    if (win === undefined) {
      return;
    }
    let widthPx: number = 0;
    let heightPx: number = 0;
    let densityDpi: number = 0;
    try {
      const screen: display.Display = display.getDefaultDisplaySync();
      widthPx = screen.width;
      heightPx = screen.height;
      densityDpi = screen.densityDPI;
    } catch (err) {
      hilog.warn(DOMAIN, 'NightSea', 'read display metrics failed: %{public}s',
        (err as BusinessError).message);
    }
    // Pura X 不允许旋转：尺寸命中时优先返回 false，覆盖 tablet 与 foldExpanded 分支。
    const auto: boolean = shouldAutoRotateOrientation(deviceInfo.deviceType, foldExpanded,
      widthPx, heightPx, densityDpi);
    win.setPreferredOrientation(auto ? window.Orientation.AUTO_ROTATION : window.Orientation.PORTRAIT)
      .catch((err: BusinessError) => {
        hilog.warn(DOMAIN, 'NightSea', 'set orientation failed: %{public}s', err.message);
      });
    const metrics: string = `${widthPx}x${heightPx}@${densityDpi}`;
    hilog.info(DOMAIN, 'NightSea', 'orientation auto=%{public}s size=%{public}s',
      auto ? 'true' : 'false', metrics);
  }

  /** 折叠状态与屏幕尺寸切换存在先后：延迟复算一次方向策略。 */
  private scheduleOrientationReapply(): void {
    if (this.orientationReapplyTimer >= 0) {
      clearTimeout(this.orientationReapplyTimer);
    }
    this.orientationReapplyTimer = setTimeout(() => {
      this.orientationReapplyTimer = -1;
      this.applyPreferredOrientation(this.isFoldExpanded());
    }, ORIENTATION_REAPPLY_DELAY_MS);
  }

  /** 监听折叠状态与显示模式变化，实时切换可旋转方向；Pura X 不允许旋转。 */
  private initFoldOrientationWatcher(): void {
    if (!this.isFoldableDevice()) {
      return;
    }
    if (this.foldStatusListener === undefined) {
      const listener: (status: display.FoldStatus) => void = (status: display.FoldStatus): void => {
        hilog.info(DOMAIN, 'NightSea', 'fold status=%{public}d', status);
        this.applyPreferredOrientation(isFoldFullyExpanded(status));
        this.scheduleOrientationReapply();
      };
      this.foldStatusListener = listener;
      try {
        display.on('foldStatusChange', listener);
      } catch (err) {
        hilog.warn(DOMAIN, 'NightSea', 'register fold listener failed: %{public}s',
          (err as BusinessError).message);
      }
    }
    if (this.foldDisplayModeListener === undefined) {
      const modeListener: (mode: display.FoldDisplayMode) => void =
        (mode: display.FoldDisplayMode): void => {
          hilog.info(DOMAIN, 'NightSea', 'fold display mode=%{public}d', mode);
          this.applyPreferredOrientation(this.isFoldExpanded());
        };
      this.foldDisplayModeListener = modeListener;
      try {
        display.on('foldDisplayModeChange', modeListener);
      } catch (err) {
        hilog.warn(DOMAIN, 'NightSea', 'register fold mode listener failed: %{public}s',
          (err as BusinessError).message);
      }
    }
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, 'NightSea', '%{public}s', 'Ability onWindowStageDestroy');
    if (this.orientationReapplyTimer >= 0) {
      clearTimeout(this.orientationReapplyTimer);
      this.orientationReapplyTimer = -1;
    }
    const listener: ((status: display.FoldStatus) => void) | undefined = this.foldStatusListener;
    if (listener !== undefined) {
      try {
        display.off('foldStatusChange', listener);
      } catch (err) { // silent-ok: Ability 销毁阶段取消监听失败无需处理
      }
      this.foldStatusListener = undefined;
    }
    const modeListener: ((mode: display.FoldDisplayMode) => void) | undefined =
      this.foldDisplayModeListener;
    if (modeListener !== undefined) {
      try {
        display.off('foldDisplayModeChange', modeListener);
      } catch (err) { // silent-ok: Ability 销毁阶段取消监听失败无需处理
      }
      this.foldDisplayModeListener = undefined;
    }
    this.mainWindow = undefined;
    this.contentLoaded = false;
  }

  onForeground(): void {
    // 折叠状态可能在后台变化，回到前台时重新校正旋转策略。
    this.applyPreferredOrientation(this.isFoldExpanded());
    // 从后台回来时先修复可能卡住的导入状态，再补齐播控中心与实况窗状态。
    const vm: PlayerViewModel = PlayerViewModel.getInstance();
    vm.importer.recoverStaleImportState();
    vm.importer.drainExternalImports();
    vm.onForeground();
  }

  onBackground(): void {
    // 保存进度，交给长时任务继续播放
    PlayerViewModel.getInstance().onBackground();
  }
}
