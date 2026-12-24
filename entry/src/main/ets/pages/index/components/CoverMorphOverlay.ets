import { Theme } from '../../../common/Theme';
import { CoverFrame } from '../../../model/CoverFrame';
import { CoverSwipeTarget } from '../../../model/CoverSwipeTarget';
import { MorphState } from '../MorphState';
import { RootOverlayView } from './RootOverlayView';

/** 根层共享封面：英雄转场使用 Index 下发的原始数值，滑动 morph 在自身读取 MorphState 计算。 */
@ComponentV2
export struct CoverMorphOverlay {
  @Require @Param morph: MorphState;
  @Param pageIndex: number = 0;
  /** 宽屏分栏：播放页与歌词页同屏显示。 */
  @Param sideBySide: boolean = false;
  /** 播放页稳定态允许长按封面拖给小艺（由 Index 单点判定）。 */
  @Param coverDragEnabled: boolean = false;
  @Param openProgress: number = -1;
  @Param returnProgress: number = -1;
  @Param heroActive: boolean = false;
  @Param heroX: number = 0;
  @Param heroY: number = 0;
  @Param heroSize: number = 0;
  @Param heroRadius: number = 0;
  @Param heroScale: number = 1;
  @Param playerCoverFrame: CoverFrame = { x: 0, y: 0, size: 0 };
  @Param safeTop: number = 44;
  @Param compactScreen: boolean = false;
  @Param hasCurrent: boolean = false;
  @Param currentSongId: string = '';
  @Param coverPath: string = '';
  @Param coverDecodeDimension: number = 0;
  @Param coverVersion: number = 0;
  /** 播放页稳定态启用共享封面切歌推拉；其它转场/歌词页关闭。 */
  @Param slideOnPathChange: boolean = false;
  @Param slideDirection: number = 1;
  @Param foregroundSyncSeq: number = 0;
  @Event onCoverClick: () => void = () => {
  };
  @Event onCoverSwipeTarget: (offset: number) => CoverSwipeTarget = () => new CoverSwipeTarget();
  @Event onCoverSwipeCommit: (offset: number, targetSongId: string) => void = () => {
  };
  @Event onCoverSwipeDown: () => void = () => {
  };

  /** 外屏短屏歌词页隐藏头部：停稳后不再绘制左上角小封面，避免悬浮残影。*/
  private coverHiddenOnCompactLyrics(): boolean {
    return this.compactScreen && this.pageIndex === 2 && !this.morph.morphActive &&
      this.openProgress < 0 && this.returnProgress < 0;
  }

  private morphX(): number {
    if (this.heroActive) {
      return this.heroX;
    }
    const start: number = this.playerCoverFrame.x;
    return start + (Theme.PAGE_PADDING - start) * this.morph.coverMorph;
  }

  private morphY(): number {
    if (this.heroActive) {
      return this.heroY;
    }
    const start: number = this.playerCoverFrame.y;
    const end: number = this.safeTop + Theme.LYRIC_HEADER_SPACE;
    return start + (end - start) * this.morph.coverMorph;
  }

  private morphSize(): number {
    if (this.heroActive) {
      return this.heroSize;
    }
    return this.playerCoverFrame.size +
      (Theme.LYRIC_HEADER_COVER_SIZE - this.playerCoverFrame.size) * this.morph.coverMorph;
  }

  private morphRadius(): number {
    if (this.heroActive) {
      return this.heroRadius;
    }
    // 按圆角与尺寸的比例插值，让圆角矩形在收缩/放大过程中逐步变成圆形
    const playerRatio: number = Theme.R_COVER / Math.max(1, this.playerCoverFrame.size);
    const lyricRatio: number = Theme.R_THUMB / Theme.LYRIC_HEADER_COVER_SIZE;
    const ratio: number = playerRatio + (lyricRatio - playerRatio) * this.morph.coverMorph;
    return ratio * this.morphSize();
  }

  /** 迷你播放器封面图片有 1.08 的内容放大，飞行时由 Index 同步插值，滑动 morph 保持 1。*/
  private morphContentScale(): number {
    return this.heroActive ? this.heroScale : 1;
  }

  build() {
    RootOverlayView({
      pageIndex: this.pageIndex,
      sideBySide: this.sideBySide,
      coverDragEnabled: this.coverDragEnabled,
      morphActive: this.morph.morphActive,
      openProgress: this.openProgress,
      returnProgress: this.returnProgress,
      hasCurrent: this.hasCurrent,
      currentSongId: this.currentSongId,
      playerCoverSize: this.playerCoverFrame.size,
      miniCoverSize: this.heroActive ? Theme.MINI_COVER : 0,
      coverPath: this.coverPath,
      coverDimension: this.morphSize(),
      coverDecodeDimension: this.coverDecodeDimension,
      coverRadius: this.morphRadius(),
      coverScale: this.morphContentScale(),
      coverX: this.morphX(),
      coverY: this.morphY(),
      coverHiddenOnCompactLyrics: this.coverHiddenOnCompactLyrics(),
      coverVersion: this.coverVersion,
      slideOnPathChange: this.slideOnPathChange,
      slideDirection: this.slideDirection,
      foregroundSyncSeq: this.foregroundSyncSeq,
      onCoverClick: () => {
        this.onCoverClick();
      },
      onCoverSwipeTarget: (offset: number): CoverSwipeTarget => this.onCoverSwipeTarget(offset),
      onCoverSwipeCommit: (offset: number, targetSongId: string): void => {
        this.onCoverSwipeCommit(offset, targetSongId);
      },
      onCoverSwipeDown: () => {
        this.onCoverSwipeDown();
      }
    })
  }
}
