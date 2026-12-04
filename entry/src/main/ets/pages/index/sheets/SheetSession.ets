import { Song } from '../../../model/Song';
import { LyricsSubmenu, SheetKind } from '../../../common/library/LibraryTypes';

/**
 * 底部弹层的统一会话状态。
 *
 * 取代 Index 里分散的 6 个 @Local 与 Song 引用；@ObservedV2 深度观测让
 * 弹层内部与宿主共享同一份真值，不再靠 @Param 逐个扁平化传递。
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
  /** 播放页“专辑与歌手”菜单：冻结打开时的歌曲与分组统计。 */
  @Trace metaSong: Song | undefined = undefined;
  @Trace metaAlbumKey: string = '';
  @Trace metaArtistKey: string = '';
  @Trace metaAlbumCount: number = 0;
  @Trace metaArtistCount: number = 0;
  @Trace metaGroupMode: number = -1;
  @Trace metaGroupKey: string = '';

  open(kind: SheetKind, parent: SheetKind = SheetKind.NONE): void {
    this.parent = parent;
    this.lyricsSubmenu = LyricsSubmenu.NONE;
    this.actionPlaylistId = '';
    this.active = kind;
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

  /** 关闭并清理二级菜单等瞬态字段。 */
  close(): void {
    this.active = SheetKind.NONE;
    this.parent = SheetKind.NONE;
    this.lyricsMenu = false;
    this.lyricsMenuStandalone = false;
    this.lyricsSubmenu = LyricsSubmenu.NONE;
    this.lyricsSourceLoading = '';
    this.actionPlaylistId = '';
    this.resetMeta();
  }

  /** 返回上一级：没有父级时直接关闭。 */
  back(): void {
    const target: SheetKind = this.parent;
    this.parent = SheetKind.NONE;
    this.lyricsMenu = false;
    this.lyricsMenuStandalone = false;
    this.lyricsSubmenu = LyricsSubmenu.NONE;
    this.lyricsSourceLoading = '';
    this.actionPlaylistId = '';
    this.active = target;
  }
}
