/** 播放页/歌词页共享封面 morph 状态：高频写入只驱动共享封面层与 Dock。 */
@ObservedV2
export class MorphState {
  @Trace coverMorph: number = 0;
  @Trace morphActive: boolean = false;
}
