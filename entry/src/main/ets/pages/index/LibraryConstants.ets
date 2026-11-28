/** 迷你播放器整体上移量（vp），与 MiniPlayerBlock 的 translate 保持一致。 */
export const MINI_PLAYER_LIFT: number = 88;
/** 宽屏（横屏/平板）下迷你播放器最大宽度（vp），超出后居中显示。 */
export const MINI_PLAYER_MAX_WIDTH: number = 600;
/** 歌单管理模式的紧凑胶囊宽度（vp）。 */
export const MANAGE_PLAYLIST_PILL_WIDTH: number = 112;
/** 迷你播放器/管理栏共用玻璃材质的饱和度与亮度。 */
export const PLAYER_GLASS_SATURATION: number = 1.2;
export const PLAYER_GLASS_BRIGHTNESS: number = 1.0;
/** 英文“加入歌单”操作需要的额外布局权重。 */
export const ENGLISH_ADD_PLAYLIST_WEIGHT: number = 2;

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

/** 字母索引出现的最小分组/条目数：歌曲按首字母分组，其余按名称分组或歌单数量。 */
export const INDEX_MIN_GROUPS: number = 8;
/** 字母索引拖动时，列表跳转的最小间隔（ms）；松手时立即补齐最终目标。 */
export const INDEX_JUMP_THROTTLE_MS: number = 40;

/** 顶栏标签横向滚动时的左右渐隐宽度（vp）。 */
export const VIEW_TAB_FADE_WIDTH: number = 24;

/** 顶部/面板控件与输入框的统一高度。 */
export const HEADER_CONTROL_SIZE: number = 40;
/** 顶部毛玻璃区域文字阴影：保证彩色封面透过时仍清晰。 */
export const HEADER_TEXT_SHADOW_RADIUS: number = 6;
export const HEADER_TEXT_SHADOW_OFFSET_Y: number = 1;
export const LIST_BOTTOM_PADDING: number = 24;
export const TRANSITION_OFFSET_Y: number = 24;
export const DOCK_REVEAL_LIFT: number = 20;
export const DOCK_REVEAL_SHIFT_X: number = 16;
/** 定位按钮默认距左/距右/距底（vp）：左右对称，底部让出迷你播放器。 */
export const LOCATE_LEFT_INSET: number = 32;
export const LOCATE_RIGHT_INSET: number = 32;
export const LOCATE_BOTTOM_INSET: number = 120;
/** 长按后开始拖动前的位移容差（vp）。 */
export const LOCATE_DRAG_SLOP: number = 8;
/** 定位按钮位置与最后握姿侧持久化 key。 */
export const LOCATE_POS_KEY_X: string = 'locateButtonX';
export const LOCATE_POS_KEY_Y: string = 'locateButtonY';
export const LOCATE_POS_SIDE_KEY: string = 'locateButtonSide';
export const MANAGE_TITLE_SIZE: number = 24;
export const SHEET_SIDE_PADDING: number = 20;
export const SHEET_TOP_PADDING: number = 18;
export const SHEET_BOTTOM_PADDING: number = 28;
export const SHEET_ROW_HEIGHT: number = 64;
export const SHEET_SORT_ROW_HEIGHT: number = 44;
export const SHEET_ACTION_ROW_HEIGHT: number = 54;
/** 字母索引条占用宽度（索引条宽度 + 右侧边距），列表内容与索引条之间不留空隙。 */
export const INDEX_BAR_RESERVED_WIDTH: number = 28;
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
export const SHEET_CONTENT_PADDING: number = 24;
export const SHEET_CONTENT_BOTTOM_PADDING: number = 20;
export const SHEET_HEADER_BOTTOM_GAP: number = 8;
export const SHEET_HEADER_BOTTOM_GAP_LARGE: number = 12;
export const SHEET_SECTION_GAP: number = 12;
export const QUEUE_ITEM_GAP: number = 4;
export const IMPORT_ROW_GAP: number = 14;
export const IMPORT_LABEL_GAP: number = 2;
export const IMPORT_ROW_SIDE_PADDING: number = 12;
export const SHEET_SORT_TOP_PADDING: number = 14;
export const SHEET_FORM_TOP_GAP: number = 16;
export const SHEET_FIELD_SIDE_PADDING: number = 14;
export const SHEET_BUTTON_GAP: number = 12;
export const PICKER_CONTENT_END_OFFSET: number = 24;
/** 管理栏操作间距与内边距。 */
export const MANAGE_ACTION_GAP: number = 4;
export const MANAGE_ACTION_PADDING: number = 6;
/** 紧凑宽屏下歌曲菜单/信息面板的最小高度与顶部预留。 */
export const COMPACT_SHEET_MIN_HEIGHT: number = 260;
export const COMPACT_SHEET_TOP_RESERVE: number = 48;
/** 队列面板底部预留与列表最小高度。 */
export const QUEUE_SHEET_BOTTOM_RESERVE: number = 130;
export const QUEUE_LIST_MIN_HEIGHT: number = 200;
export const SHEET_BUTTON_HEIGHT: number = 42;
export const CHIP_WIDTH: number = 56;
export const CHIP_HEIGHT: number = 32;
export const ALPHABET_ITEM_SIZE: number = 17;
export const ALPHABET_BAR_WIDTH: number = 24;
export const ALPHABET_BAR_RADIUS: number = 16;
export const ALPHABET_BAR_TOP: number = 12;
export const ALPHABET_BAR_RIGHT: number = 4;
export const CHEVRON_ICON_SIZE: number = 18;
export const SHEET_INPUT_HEIGHT: number = 44;
export const SEARCH_ICON_SIZE: number = 17;
export const SEARCH_CLEAR_ICON_SIZE: number = 12;
export const SEARCH_CARET_WIDTH: number = 2;
export const DISABLED_ACTION_OPACITY: number = 0.4;
export const DISABLED_IMPORT_OPACITY: number = 0.45;
