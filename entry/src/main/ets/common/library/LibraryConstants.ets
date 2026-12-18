import { Theme } from '../Theme';

/** 迷你播放器整体上移量（vp），与 MiniPlayerBlock 的 translate 保持一致。 */
export const MINI_PLAYER_LIFT: number = 88;
/** 宽屏（横屏/平板）下迷你播放器最大宽度（vp），超出后居中显示。 */
export const MINI_PLAYER_MAX_WIDTH: number = 600;
/** 歌单管理模式的紧凑胶囊宽度（vp）。 */
export const MANAGE_PLAYLIST_PILL_WIDTH: number = 112;
/** NAS 目录管理态“下载并导入”内容自适应胶囊的最小宽度（vp）。 */
export const MANAGE_DOWNLOAD_PILL_MIN_WIDTH: number = 112;
/** 内容自适应胶囊左右内边距（vp），外层胶囊内边距之外额外保留呼吸空间。 */
export const MANAGE_DOWNLOAD_PILL_SIDE_PADDING: number = 12;
/** 迷你播放器/管理栏共用玻璃材质的饱和度与亮度。 */
export const PLAYER_GLASS_SATURATION: number = 1.2;
export const PLAYER_GLASS_BRIGHTNESS: number = 1.0;
/** 英文“加入歌单”操作需要的额外布局权重。 */
export const ENGLISH_ADD_PLAYLIST_WEIGHT: number = 2;

/** 封面外圈进度环线宽（vp）：迷你播放器与歌曲列表行 NAS 上传环共用。 */
export const COVER_PROGRESS_RING_STROKE: number = 3;

export const GRID_CARD_MIN_WIDTH: number = 150;
export const GRID_CARD_MIN_WIDTH_NARROW: number = 92;
/** 网格可用宽度低于该值时不再继续压缩卡片。 */
export const GRID_MIN_AVAILABLE_WIDTH: number = 200;
export const GRID_GAP: number = 12;
export const GRID_ROW_GAP: number = 16;
export const GRID_MAX_COLUMNS: number = 8;

/** 歌单/文件夹/歌手/专辑的宽屏多列布局。 */
export const COLLECTION_MIN_ITEM_WIDTH: number = 260;
export const COLLECTION_MIN_COLUMNS: number = 2;
export const COLLECTION_MAX_COLUMNS: number = 4;

/** 歌曲列表布局持久化 key：false=大封面网格，true=细长歌曲栏。 */
export const LIST_ROWS_LAYOUT_KEY: string = 'listRowsLayout';
/** 顶栏标签自定义顺序持久化 key。 */
export const LIBRARY_TAB_ORDER_KEY: string = 'libraryTabOrder';
export const SOURCE_FILTER_KEY: string = 'librarySourceFilter';
/** 一级歌单列表排序持久化 key：字段与方向。 */
export const PLAYLIST_SORT_MODE_KEY: string = 'libraryPlaylistSortMode';
export const PLAYLIST_SORT_ASC_KEY: string = 'libraryPlaylistSortAscending';
/** 一级分组页（专辑/歌手/文件夹/NAS 连接）各自方向持久化 key 前缀，后缀为 LibraryView 枚举值。 */
export const GROUP_SORT_ASC_KEY_PREFIX: string = 'libraryGroupSortAsc:';
/** 二级页局部排序持久化 key 前缀（字段/方向），后缀为 LibraryView 枚举值。 */
export const DETAIL_SORT_MODE_KEY_PREFIX: string = 'libraryDetailSortMode:';
export const DETAIL_SORT_ASC_KEY_PREFIX: string = 'libraryDetailSortAsc:';

/** 字母索引出现的最小分组/条目数：歌曲按首字母分组，其余按名称分组或歌单数量。 */
export const INDEX_MIN_GROUPS: number = 8;
/** 字母索引拖动时，列表跳转的最小间隔（ms）；松手时立即补齐最终目标。 */
export const INDEX_JUMP_THROTTLE_MS: number = 40;

/** 顶栏标签横向滚动时的左右渐隐宽度（vp）。 */
export const VIEW_TAB_FADE_WIDTH: number = 24;

/** 顶部/面板控件与输入框的统一高度。 */
export const HEADER_CONTROL_SIZE: number = 40;
export const LIST_BOTTOM_PADDING: number = 24;
export const DOCK_REVEAL_LIFT: number = 20;
export const DOCK_REVEAL_SHIFT_X: number = 16;
/** 定位按钮默认距左/距右/距底（vp）：左右对称，底部让出迷你播放器。 */
export const LOCATE_LEFT_INSET: number = 32;
export const LOCATE_RIGHT_INSET: number = 32;
export const LOCATE_BOTTOM_INSET: number = 120;
/** 定位按钮出现/消失动画：淡入淡出 + 轻微缩放。 */
export const LOCATE_APPEAR_MS: number = 250;
export const LOCATE_DISAPPEAR_MS: number = 250;
export const LOCATE_APPEAR_SCALE: number = 0.8;
export const LOCATE_DISAPPEAR_SCALE: number = 0.86;
/** 长按后开始拖动前的位移容差（vp）。 */
export const LOCATE_DRAG_SLOP: number = 8;
/** 定位按钮位置与最后握姿侧持久化 key。 */
export const LOCATE_POS_KEY_X: string = 'locateButtonX';
export const LOCATE_POS_KEY_Y: string = 'locateButtonY';
export const LOCATE_POS_SIDE_KEY: string = 'locateButtonSide';
/** 字母索引条基础占用宽度（索引条 24 + 贴边 4）；索引可见时内容另加 SONG_ROW_INDEX_GAP。 */
export const INDEX_BAR_RESERVED_WIDTH: number = 28;
/** 索引可见时，列表/网格内容与字母索引条之间的额外间距（vp）；歌曲行、集合行与卡片共用。 */
export const SONG_ROW_INDEX_GAP: number = 13;
/** 搜索按钮/取消按钮的横向间距。 */
export const SEARCH_ROW_GAP: number = 8;
export const SEARCH_CANCEL_LEADING_PADDING: number = 8;
export const SEARCH_CANCEL_TRAILING_PADDING: number = 4;
export const SEARCH_TRANSLATE_OFFSET: number = 10;
/** 顶部分类标签条。 */
export const TAB_ITEM_HORIZONTAL_PADDING: number = 18;
export const TAB_ITEM_VERTICAL_PADDING: number = 10;
export const TAB_ITEM_HORIZONTAL_MARGIN: number = 8;
export const TAB_BAR_TOP_MARGIN: number = 12;
/** 头部完成按钮与迷你播放器内边距。 */
export const HEADER_DONE_HORIZONTAL_GAP: number = 12;
export const HEADER_DONE_TRAILING_GAP: number = 4;
export const HEADER_DONE_VERTICAL_PADDING: number = 8;
export const MINI_PLAYER_HORIZONTAL_GAP: number = 12;
export const MINI_PLAYER_TRAILING_GAP: number = 8;
export const MINI_PLAYER_VERTICAL_PADDING: number = 10;
/** 操作行、队列与面板内容间距。 */
export const ACTION_ROW_SIDE_PADDING: number = 8;
export const QUEUE_ITEM_GAP: number = 4;
export const IMPORT_ROW_GAP: number = 14;
export const IMPORT_LABEL_GAP: number = 2;
export const IMPORT_ROW_SIDE_PADDING: number = 12;
/** 管理栏操作间距与内边距。 */
export const MANAGE_ACTION_GAP: number = 4;
export const MANAGE_ACTION_PADDING: number = 6;
/** 紧凑宽屏下歌曲菜单/信息面板的最小高度与顶部预留。 */
export const COMPACT_SHEET_MIN_HEIGHT: number = 260;
export const COMPACT_SHEET_TOP_RESERVE: number = 48;
/** 队列面板底部预留与列表最小高度。 */
export const QUEUE_SHEET_BOTTOM_RESERVE: number = 130;
export const QUEUE_LIST_MIN_HEIGHT: number = 200;
export const CHIP_HEIGHT: number = 32;
export const ALPHABET_ITEM_SIZE: number = 17;
export const ALPHABET_BAR_WIDTH: number = 24;
export const ALPHABET_BAR_RADIUS: number = 16;
export const ALPHABET_BAR_TOP: number = 12;
export const ALPHABET_BAR_RIGHT: number = 4;
export const ALPHABET_BAR_LEFT: number = 4;
/** 索引条从一侧滑出/滑入的时长（每段）。 */
export const INDEX_SLIDE_MS: number = 250;
export const INDEX_SLIDE_SETTLE_MS: number = 16;
export const INDEX_SLIDE_GAP: number = 8;
export const CHEVRON_ICON_SIZE: number = Theme.ICON_SIZE_SMALL;
export const SEARCH_ICON_SIZE: number = 17;
export const SEARCH_CLEAR_ICON_SIZE: number = 12;
export const SEARCH_CARET_WIDTH: number = 2;
export const DISABLED_ACTION_OPACITY: number = 0.4;
export const DISABLED_IMPORT_OPACITY: number = 0.45;
