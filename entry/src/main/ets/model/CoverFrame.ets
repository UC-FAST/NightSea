/**
 * 共享封面转场使用的封面矩形（vp）。
 * 迷你播放器上报窗口坐标；播放页已换算为根层坐标，Index 可直接使用。
 */
export interface CoverFrame {
  x: number;
  y: number;
  size: number;
}
