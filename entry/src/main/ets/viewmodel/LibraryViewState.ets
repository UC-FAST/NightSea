import { DEFAULT_TAB_ORDER, LibraryView, SongSourceFilter } from '../common/library/LibraryTypes';

/**
 * 曲库浏览器的视图状态（V2）。
 *
 * 从 Index 的 19 个 @Local 收敛为一个 @ObservedV2 实例：布局/搜索/排序/Tab/详情选择等
 * 只影响“看哪一份数据、怎么排”的状态集中在这里，组件通过 @Param state 共享，
 * 不再逐个 @Param 传递。
 */
@ObservedV2
export class LibraryViewState {
  @Trace viewMode: number = LibraryView.SONGS;
  /** 全局来源筛选；持久化，非法值启动时归一为 ALL。 */
  @Trace sourceFilter: number = SongSourceFilter.ALL;
  /** 一级分组页各自的名称排序方向；下标与 LibraryView 枚举一致。 */
  @Trace groupSortAscending: boolean[] = [true, true, true, true, true, true];
  /** 歌单根列表排序：0 名称，1 创建时间。 */
  @Trace playlistSortMode: number = 0;
  @Trace playlistSortAscending: boolean = true;
  /** 六个分类页各自的字母索引选中项。 */
  @Trace pageActiveLetters: string[] = ['', '', '', '', '', ''];
  /** 二级页各自的局部排序方式（-1 = 沿用曲库排序）与方向。 */
  @Trace detailSortModes: number[] = [-1, -1, -1, -1, -1, -1];
  @Trace detailSortAscending: boolean[] = [true, true, true, true, true, true];
  /** 下拉刷新指示器状态：NAS 刷新或云表重载期间为 true，同时阻止重复下拉刷新。 */
  @Trace listRefreshing: boolean = false;
  /** 搜索输入框即时文本：只负责显示，不直接驱动全库筛选。 */
  @Trace searchText: string = '';
  /** 防抖后的搜索词：筛选、分组与字母索引统一使用它。 */
  @Trace appliedSearchText: string = '';
  @Trace showSearchBar: boolean = false;
  /** 列表卡片重建版本：窗口宽度变化时自增，让 LazyForEach 用新尺寸重建可见项。 */
  @Trace layoutEpoch: number = 0;
  /** NAS 在线元数据回写版本：Song 字段原地更新后自增，驱动 NAS 详情行参数重新求值。 */
  @Trace nasMetadataRevision: number = 0;
  /** 歌词页顶部歌曲信息底部（vp）：播放页/歌词页共用它的渐隐高度。 */
  @Trace lyricHeaderBottomVp: number = 0;
  /** 全局列表布局：false=大封面网格，true=细长列表。 */
  @Trace listRowsLayout: boolean = true;
  /** 顶栏标签显示顺序；元素仍是 LibraryView 枚举值。 */
  @Trace tabOrder: number[] = DEFAULT_TAB_ORDER.slice();
  @Trace selectedPlaylistId: string = '';
  /** 歌手/专辑/文件夹各页各自打开的二级分组 key；空表示根列表。 */
  @Trace selectedGroupKeys: string[] = ['', '', '', '', '', ''];
}
