import { Song } from '../../../model/Song';
import { LyricsSubmenu, SheetKind } from '../../../common/library/LibraryTypes';

/** 底部弹层生命周期：打开、已打开、关闭动画中。 */
enum SheetPhase {
  CLOSED = 0,
  OPEN = 1,
  DISMISSING = 2
}

/** 关闭动画结束后的结果；reopenAction 是关闭动画期间排队的新打开动作。 */
export class SheetDismissResult {
  closedKind: SheetKind = SheetKind.NONE;
  reopenAction: (() => void) | undefined = undefined;
}

/**
 * 底部弹层的统一会话状态。
 *
 * 取代 Index 里分散的 6 个 @Local 与 Song 引用；@ObservedV2 深度观测让
 * 弹层内部与宿主共享同一份真值，不再靠 @Param 逐个扁平化传递。
 *
 * 所有打开/关闭必须走本类方法：关闭动画期间的打开请求先排队，
 * onDisappear 完成清理后再执行，避免旧回调关闭新面板。
 */
@ObservedV2
export class SheetSession {
  @Trace active: SheetKind = SheetKind.NONE;
  @Trace parent: SheetKind = SheetKind.NONE;
  @Trace lyricsMenu: boolean = false;
  @Trace lyricsMenuStandalone: boolean = false;
  @Trace lyricsSubmenu: LyricsSubmenu = LyricsSubmenu.NONE;
  @Trace lyricsSourceLoading: string = '';
  @Trace actionSong: Song | undefined = undefined;
  /** 打开歌曲操作面板时来自歌单二级页的歌单 ID；空串表示无歌单上下文。 */
  @Trace actionPlaylistId: string = '';
  @Trace infoSong: Song = new Song();
  /** 播放页“歌手与专辑”菜单：冻结打开时的歌曲与分组统计。 */
  @Trace metaSong: Song | undefined = undefined;
  @Trace metaAlbumKey: string = '';
  @Trace metaArtistKey: string = '';
  @Trace metaAlbumCount: number = 0;
  @Trace metaArtistCount: number = 0;
  @Trace metaGroupMode: number = -1;
  @Trace metaGroupKey: string = '';
  /** 外部打开 .lrc 后待应用的歌词文件。 */
  @Trace lyricsApplyUri: string = '';
  @Trace lyricsApplyFileName: string = '';
  /** 上传到 NAS 面板待上传的本地歌曲 ID。 */
  @Trace uploadSongIds: string[] = [];
  /** 上传到 NAS 面板打开后自动连接的目标连接 ID；空串表示先显示连接列表。 */
  @Trace uploadTargetConnectionId: string = '';
  /** 上传目标页打开时快照的云端/NAS 选中项可用状态。 */
  @Trace uploadTargetCloudEnabled: boolean = false;
  @Trace uploadTargetNasEnabled: boolean = false;
  /** 上传目标页来源歌曲 ID；非空表示来自歌曲更多菜单，空串表示管理栏多选。 */
  @Trace uploadTargetSongId: string = '';

  private phase: SheetPhase = SheetPhase.CLOSED;
  private dismissingKind: SheetKind = SheetKind.NONE;
  private pendingOpenAction: (() => void) | undefined = undefined;

  isDismissing(): boolean {
    return this.phase === SheetPhase.DISMISSING;
  }

  /** 立即切换/打开面板；关闭动画期间调用会被忽略，顶层入口应使用 requestOpen。 */
  show(kind: SheetKind, parent: SheetKind = SheetKind.NONE): void {
    if (this.phase === SheetPhase.DISMISSING) {
      return;
    }
    this.parent = parent;
    this.active = kind;
    this.phase = SheetPhase.OPEN;
  }

  /** 关闭请求；立即进入 DISMISSING，后续打开请求会排队。 */
  close(): void {
    if (this.phase === SheetPhase.CLOSED && this.active === SheetKind.NONE) {
      return;
    }
    if (this.phase !== SheetPhase.DISMISSING) {
      this.dismissingKind = this.active;
    }
    this.phase = SheetPhase.DISMISSING;
    this.active = SheetKind.NONE;
  }

  /** 手势/下拉开始关闭；active 在 onDisappear 前保持旧值。 */
  beginDismiss(): void {
    if (this.phase === SheetPhase.DISMISSING) {
      return;
    }
    if (this.phase === SheetPhase.CLOSED && this.active === SheetKind.NONE) {
      return;
    }
    this.dismissingKind = this.active;
    this.phase = SheetPhase.DISMISSING;
  }

  /** 当前关闭完成后执行新的打开动作；用于“先关旧面板再打开新面板”。 */
  closeThenOpen(action: () => void): void {
    if (this.phase === SheetPhase.CLOSED && this.active === SheetKind.NONE) {
      action();
      return;
    }
    this.pendingOpenAction = action;
    this.close();
  }

  /**
   * 顶层打开请求：正常时立即执行；关闭动画期间排队，等待 onDisappear 后执行。
   * action 必须自行设置上下文并调用 show()。
   */
  requestOpen(action: () => void): void {
    if (this.phase === SheetPhase.DISMISSING) {
      this.pendingOpenAction = action;
      return;
    }
    action();
  }

  /** onDisappear 调用：结束关闭并取出需要延迟执行的新打开动作。 */
  finishDismiss(): SheetDismissResult {
    const result: SheetDismissResult = new SheetDismissResult();
    if (this.phase === SheetPhase.DISMISSING) {
      result.closedKind = this.dismissingKind;
      result.reopenAction = this.pendingOpenAction;
    }
    this.pendingOpenAction = undefined;
    this.dismissingKind = SheetKind.NONE;
    this.active = SheetKind.NONE;
    this.phase = SheetPhase.CLOSED;
    return result;
  }

  /** onDisappear 清理：清空旧面板的瞬态字段，不触碰已排队的新打开动作。 */
  clearAfterDismiss(): void {
    this.active = SheetKind.NONE;
    this.phase = SheetPhase.CLOSED;
    this.parent = SheetKind.NONE;
    this.lyricsMenu = false;
    this.lyricsMenuStandalone = false;
    this.lyricsSubmenu = LyricsSubmenu.NONE;
    this.lyricsSourceLoading = '';
    this.actionPlaylistId = '';
    this.lyricsApplyUri = '';
    this.lyricsApplyFileName = '';
    this.uploadTargetCloudEnabled = false;
    this.uploadTargetNasEnabled = false;
    this.dismissingKind = SheetKind.NONE;
    this.resetMeta();
  }

  /** 清理播放页专辑/歌手菜单的瞬态数据。 */
  resetMeta(): void {
    this.metaSong = undefined;
    this.metaAlbumKey = '';
    this.metaArtistKey = '';
    this.metaAlbumCount = 0;
    this.metaArtistCount = 0;
    this.metaGroupMode = -1;
    this.metaGroupKey = '';
  }

  /** 返回上一级：没有父级时关闭。 */
  back(): void {
    const target: SheetKind = this.parent;
    if (target === SheetKind.NONE) {
      this.close();
      return;
    }
    this.lyricsMenu = false;
    this.lyricsMenuStandalone = false;
    this.lyricsSubmenu = LyricsSubmenu.NONE;
    this.lyricsSourceLoading = '';
    this.actionPlaylistId = '';
    this.show(target, SheetKind.NONE);
  }

  /** 上传到 NAS 根目录返回“上传”目标页：清理 NAS 面板上下文并恢复父面板，保留目标页歌曲/选项。 */
  backToUploadTargets(): void {
    if (this.parent !== SheetKind.UPLOAD_TARGET) {
      return;
    }
    this.uploadSongIds = [];
    this.uploadTargetConnectionId = '';
    this.back();
  }
}
