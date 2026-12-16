import { Theme } from '../../../common/Theme';
import { CoverFrame } from '../../../model/CoverFrame';
import { MorphState } from '../MorphState';
import { RootOverlayView } from './RootOverlayView';

/** 根层共享封面：读取 morph 状态并自行计算几何，避免 Index 每帧重算整棵内容。 */
@ComponentV2
export struct CoverMorphOverlay {
  @Require @Param morph: MorphState;
  @Param pageIndex: number = 0;
  @Param openProgress: number = -1;
  @Param returnProgress: number = -1;
  @Param returnFromLyrics: boolean = false;
  @Param playerCoverFrame: CoverFrame = { x: 0, y: 0, size: 0 };
  @Param miniCoverFrame: CoverFrame = { x: 0, y: 0, size: 0 };
  @Param rootOriginX: number = 0;
  @Param rootOriginY: number = 0;
  @Param safeTop: number = 44;
  @Param compactScreen: boolean = false;
  @Param hasCurrent: boolean = false;
  @Param coverPath: string = '';
  @Param coverDecodeDimension: number = 0;
  @Param coverVersion: number = 0;
  @Event onCoverClick: () => void = () => {
  };

  /** 外屏短屏歌词页隐藏头部：停稳后不再绘制左上角小封面，避免悬浮残影。*/
  private coverHiddenOnCompactLyrics(): boolean {
    return this.compactScreen && this.pageIndex === 2 && !this.morph.morphActive &&
      this.openProgress < 0 && this.returnProgress < 0;
  }

  private morphX(): number {
    if (this.openProgress >= 0) {
      const start: number = this.miniCoverFrame.x - this.rootOriginX;
      const end: number = this.playerCoverFrame.x;
      return start + (end - start) * this.openProgress;
    }
    if (this.returnProgress >= 0) {
      const start: number = this.returnFromLyrics
        ? Theme.PAGE_PADDING
        : this.playerCoverFrame.x;
      const end: number = this.miniCoverFrame.x - this.rootOriginX;
      return start + (end - start) * this.returnProgress;
    }
    const start: number = this.playerCoverFrame.x;
    return start + (Theme.PAGE_PADDING - start) * this.morph.coverMorph;
  }

  private morphY(): number {
    if (this.openProgress >= 0) {
      const start: number = this.miniCoverFrame.y - this.rootOriginY;
      const end: number = this.playerCoverFrame.y;
      return start + (end - start) * this.openProgress;
    }
    if (this.returnProgress >= 0) {
      const start: number = this.returnFromLyrics
        ? this.safeTop + Theme.LYRIC_HEADER_SPACE
        : this.playerCoverFrame.y;
      const end: number = this.miniCoverFrame.y - this.rootOriginY;
      return start + (end - start) * this.returnProgress;
    }
    const start: number = this.playerCoverFrame.y;
    const end: number = this.safeTop + Theme.LYRIC_HEADER_SPACE;
    return start + (end - start) * this.morph.coverMorph;
  }

  private morphSize(): number {
    if (this.openProgress >= 0) {
      return Theme.MINI_COVER + (this.playerCoverFrame.size - Theme.MINI_COVER) * this.openProgress;
    }
    if (this.returnProgress >= 0) {
      const start: number = this.returnFromLyrics
        ? Theme.LYRIC_HEADER_COVER_SIZE : this.playerCoverFrame.size;
      return start + (Theme.MINI_COVER - start) * this.returnProgress;
    }
    return this.playerCoverFrame.size +
      (Theme.LYRIC_HEADER_COVER_SIZE - this.playerCoverFrame.size) * this.morph.coverMorph;
  }

  private morphRadius(): number {
    // 按圆角与尺寸的比例插值，让圆角矩形在收缩/放大过程中逐步变成圆形
    const playerRatio: number = Theme.R_COVER / Math.max(1, this.playerCoverFrame.size);
    const lyricRatio: number = Theme.R_THUMB / Theme.LYRIC_HEADER_COVER_SIZE;
    const miniRatio: number = Theme.MINI_COVER_RADIUS / Theme.MINI_COVER;
    if (this.openProgress >= 0) {
      const ratio: number = miniRatio + (playerRatio - miniRatio) * this.openProgress;
      return ratio * this.morphSize();
    }
    if (this.returnProgress >= 0) {
      const startRatio: number = this.returnFromLyrics ? lyricRatio : playerRatio;
      const ratio: number = startRatio + (miniRatio - startRatio) * this.returnProgress;
      return ratio * this.morphSize();
    }
    const ratio: number = playerRatio + (lyricRatio - playerRatio) * this.morph.coverMorph;
    return ratio * this.morphSize();
  }

  /** 迷你播放器封面图片有 1.08 的内容放大，飞行时同步插值，保证落点与迷你封面一致。*/
  private morphContentScale(): number {
    if (this.openProgress >= 0) {
      return Theme.MINI_COVER_CONTENT_SCALE + (1 - Theme.MINI_COVER_CONTENT_SCALE) * this.openProgress;
    }
    if (this.returnProgress >= 0) {
      return 1 + (Theme.MINI_COVER_CONTENT_SCALE - 1) * this.returnProgress;
    }
    return 1;
  }

  build() {
    RootOverlayView({
      pageIndex: this.pageIndex,
      morphActive: this.morph.morphActive,
      openProgress: this.openProgress,
      returnProgress: this.returnProgress,
      hasCurrent: this.hasCurrent,
      playerCoverSize: this.playerCoverFrame.size,
      miniCoverSize: this.miniCoverFrame.size,
      coverPath: this.coverPath,
      coverDimension: this.morphSize(),
      coverDecodeDimension: this.coverDecodeDimension,
      coverRadius: this.morphRadius(),
      coverScale: this.morphContentScale(),
      coverX: this.morphX(),
      coverY: this.morphY(),
      coverHiddenOnCompactLyrics: this.coverHiddenOnCompactLyrics(),
      coverVersion: this.coverVersion,
      onCoverClick: () => {
        this.onCoverClick();
      }
    })
  }
}
