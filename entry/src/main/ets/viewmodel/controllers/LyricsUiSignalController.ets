import { systemTimerScheduler, TimerScheduler } from '../../common/TimerScheduler';

/** 回前台后补发歌词页刷新/居中：视图挂载可能晚于生命周期回调。 */
const LYRIC_RECENTER_RETRY_DELAY_MS: number = 300;
const LYRIC_RECENTER_RETRY_LONG_MS: number = 1200;

export interface LyricsUiSignalHost {
  setExternalLyricsUri: (uri: string) => void;
  setExternalLyricsFileName: (fileName: string) => void;
  bumpExternalLyricsSeq: () => void;
  bumpLyricsRecenterSeq: () => void;
  bumpLyricsRebuildSeq: () => void;
}

/**
 * 歌词页 UI 信号：外部 .lrc 待应用队列、回前台重新居中/重建序号与后台歌词脏标记。
 * 序号与外部歌词字段仍是 PlayerViewModel 的 @Trace，经 host 写入。
 */
export class LyricsUiSignalController {
  private host: LyricsUiSignalHost;
  private timers: TimerScheduler;
  /** App 是否在前台：后台期间歌词内容变化时置脏，回前台补一次列表重建。 */
  private appForeground: boolean = true;
  private lyricsDirtyWhileBackground: boolean = false;
  private recenterRetryTimer: number = -1;
  private recenterRetryLongTimer: number = -1;

  constructor(host: LyricsUiSignalHost, timers: TimerScheduler = systemTimerScheduler) {
    this.host = host;
    this.timers = timers;
  }

  /** 登记外部打开的 .lrc；不直接操作 UI，交由 Index 在页面就绪后弹层。 */
  queueExternalLyrics(uri: string, fileName: string): void {
    if (uri.length === 0) {
      return;
    }
    this.host.setExternalLyricsUri(uri);
    this.host.setExternalLyricsFileName(fileName);
    this.host.bumpExternalLyricsSeq();
  }

  /** 选择面板接管请求后清空，避免重复弹出。 */
  clearExternalLyrics(): void {
    this.host.setExternalLyricsUri('');
    this.host.setExternalLyricsFileName('');
  }

  /** 请求歌词页刷新本地歌词镜像并重新居中当前行。 */
  requestRecenter(): void {
    this.host.bumpLyricsRecenterSeq();
  }

  /** 后台期间歌词发生变化时请求重建列表；普通回前台与页面切换不会触发。 */
  requestRebuild(): void {
    this.host.bumpLyricsRebuildSeq();
  }

  /** 后台期间歌词内容变化时置脏：回前台只需补一次列表重建。 */
  markDirtyIfBackgrounded(): void {
    if (!this.appForeground) {
      this.lyricsDirtyWhileBackground = true;
    }
  }

  enterBackground(): void {
    this.appForeground = false;
  }

  /** 先取走后台期间的歌词脏标记，再恢复前台状态；返回是否需要重建歌词列表。 */
  enterForeground(): boolean {
    const rebuildNeeded: boolean = this.lyricsDirtyWhileBackground;
    this.lyricsDirtyWhileBackground = false;
    this.appForeground = true;
    return rebuildNeeded;
  }

  /**
   * 回前台：立即重新居中，歌词脏时请求重建；之后按两档延迟补发居中。
   * 锁屏/后台自动切歌时，视图暂停期间收到的 lyricsLines 通知不会被消费。
   */
  refreshAfterForeground(rebuildNeeded: boolean): void {
    this.requestRecenter();
    if (rebuildNeeded) {
      this.requestRebuild();
    }
    this.clearRetryTimers();
    this.recenterRetryTimer = this.timers.setTimeout(() => {
      this.recenterRetryTimer = -1;
      this.requestRecenter();
    }, LYRIC_RECENTER_RETRY_DELAY_MS);
    this.recenterRetryLongTimer = this.timers.setTimeout(() => {
      this.recenterRetryLongTimer = -1;
      this.requestRecenter();
    }, LYRIC_RECENTER_RETRY_LONG_MS);
  }

  /** release：取消待补发的刷新/居中定时器并复位前后台标记。 */
  dispose(): void {
    this.clearRetryTimers();
    this.appForeground = true;
    this.lyricsDirtyWhileBackground = false;
  }

  private clearRetryTimers(): void {
    if (this.recenterRetryTimer >= 0) {
      this.timers.clearTimeout(this.recenterRetryTimer);
      this.recenterRetryTimer = -1;
    }
    if (this.recenterRetryLongTimer >= 0) {
      this.timers.clearTimeout(this.recenterRetryLongTimer);
      this.recenterRetryLongTimer = -1;
    }
  }
}
