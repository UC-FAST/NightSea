import { curves } from '@kit.ArkUI';

/**
 * 全部视觉令牌集中在此。
 *
 * 颜色对齐 HarmonyOS Design：
 * - 深色：页面纯黑 #000000，卡片 10% 白，主文字 90% 白，次文字 60% 白，三级文字 40% 白；
 * - 浅色：页面 #F6F7F9，卡片纯白，实色黑/灰文字，控件白色细边框；
 * - 唯一主色 #256A3C，按下态 #1B4C2B，警示色 #D22630。
 *
 * 颜色是可变静态字段：切换主题时调用 applyMode()，调用方负责重建视图树。
 */
export class Theme {
  static isDark: boolean = true;

  // ---- 颜色（由 applyMode 赋值） ----
  static BG_BASE: string = '#000000';
  static BG_ELEV: string = '#1A1A1A';
  static CARD_BG: string = 'rgba(255,255,255,0.10)';
  /** 实心卡片底：比 BG_ELEV 略亮，避免与无材质 Sheet 融为一体。 */
  static CARD_SOLID: string = '#222222';
  static CONTROL_BG: string = 'rgba(255,255,255,0.05)';
  static CONTROL_BORDER: string = 'rgba(0,0,0,0)';
  static ACCENT: string = '#256A3C';
  static ON_ACCENT: string = '#FFFFFF';
  static ACCENT_LT_GLOW: string = 'rgba(37,106,60,0.12)';
  /** 搜索命中片段文字：与正文/当前播放主色区分，深色用亮绿、浅色用深绿。 */
  static SEARCH_HIT: string = '#5FD08A';

  static GLASS_L1: string = 'rgba(255,255,255,0.10)';
  static GLASS_L2: string = 'rgba(255,255,255,0.10)';
  static STROKE: string = 'rgba(255,255,255,0.14)';
  static STROKE_ACCENT: string = 'rgba(37,106,60,0.30)';

  static TEXT_1: string = 'rgba(255,255,255,0.90)';
  static TEXT_2: string = 'rgba(255,255,255,0.60)';
  static TEXT_3: string = 'rgba(255,255,255,0.40)';
  static TEXT_SHADOW: string = 'rgba(0,0,0,0.45)';
  static SHADOW_CARD: string = 'rgba(0,0,0,0.45)';

  static WHITE_06: string = 'rgba(255,255,255,0.06)';
  static WHITE_05: string = 'rgba(255,255,255,0.05)';
  static WHITE_045: string = 'rgba(255,255,255,0.045)';
  static WHITE_08: string = 'rgba(255,255,255,0.08)';
  /** 半模态关闭按钮圆底：不透明深灰，明暗模式共用，配纯白图标。 */
  static SHEET_CLOSE_BG: string = '#2B2F32';
  static TRACK_UNPLAYED: string = 'rgba(255,255,255,0.20)';

  static TRANSPARENT: string = 'rgba(0,0,0,0)';
  static MASK_52: string = 'rgba(0,0,0,0.52)';
  static DANGER: string = '#D22630';
  /** 半模态统一固定底色：关闭系统材质透底，跨设备与显示方向保持一致。 */
  static readonly SHEET_BG: string = '#232323';

  // ---- 背景专用：封面模糊层与压暗/雾化 ----
  static BG_COVER_OPACITY: number = 0.34;
  static BG_GLOW: string = 'rgba(37,106,60,0)';
  static BG_TOP_STRONG: string = 'rgba(0,0,0,0.56)';
  static BG_TOP_SOFT: string = 'rgba(0,0,0,0.22)';
  static BG_HIGHLIGHT: string = 'rgba(255,255,255,0.04)';
  static BG_VEIL_1: string = 'rgba(0,0,0,0.04)';
  static BG_VEIL_2: string = 'rgba(0,0,0,0.16)';
  static BG_VEIL_3: string = 'rgba(0,0,0,0.42)';

  /** 切换明暗：所有颜色令牌一次性改写，调用方负责重建视图树。 */
  static applyMode(isDark: boolean): void {
    Theme.isDark = isDark;
    if (isDark) {
      Theme.BG_BASE = '#000000';
      Theme.BG_ELEV = '#1A1A1A';
      Theme.CARD_BG = 'rgba(255,255,255,0.10)';
      Theme.CARD_SOLID = '#222222';
      Theme.CONTROL_BG = 'rgba(255,255,255,0.05)';
      Theme.CONTROL_BORDER = 'rgba(0,0,0,0)';
      Theme.ACCENT_LT_GLOW = 'rgba(37,106,60,0.12)';
      Theme.SEARCH_HIT = '#5FD08A';

      Theme.GLASS_L1 = 'rgba(255,255,255,0.10)';
      Theme.GLASS_L2 = 'rgba(255,255,255,0.10)';
      Theme.STROKE = 'rgba(255,255,255,0.14)';
      Theme.STROKE_ACCENT = 'rgba(37,106,60,0.30)';

      Theme.TEXT_1 = 'rgba(255,255,255,0.90)';
      Theme.TEXT_2 = 'rgba(255,255,255,0.60)';
      Theme.TEXT_3 = 'rgba(255,255,255,0.40)';
      Theme.TEXT_SHADOW = 'rgba(0,0,0,0.45)';
      Theme.SHADOW_CARD = 'rgba(0,0,0,0.45)';

      Theme.WHITE_06 = 'rgba(255,255,255,0.06)';
      Theme.WHITE_05 = 'rgba(255,255,255,0.05)';
      Theme.WHITE_045 = 'rgba(255,255,255,0.045)';
      Theme.WHITE_08 = 'rgba(255,255,255,0.08)';
      Theme.TRACK_UNPLAYED = 'rgba(255,255,255,0.20)';

      Theme.MASK_52 = 'rgba(0,0,0,0.52)';
      Theme.DANGER = '#D22630';

      Theme.BG_COVER_OPACITY = 0.34;
      Theme.BG_GLOW = 'rgba(37,106,60,0)';
      Theme.BG_TOP_STRONG = 'rgba(0,0,0,0.56)';
      Theme.BG_TOP_SOFT = 'rgba(0,0,0,0.22)';
      Theme.BG_HIGHLIGHT = 'rgba(255,255,255,0.04)';
      Theme.BG_VEIL_1 = 'rgba(0,0,0,0.04)';
      Theme.BG_VEIL_2 = 'rgba(0,0,0,0.16)';
      Theme.BG_VEIL_3 = 'rgba(0,0,0,0.42)';
    } else {
      Theme.BG_BASE = '#F6F7F9';
      Theme.BG_ELEV = '#FFFFFF';
      Theme.CARD_BG = '#FFFFFF';
      Theme.CARD_SOLID = '#FFFFFF';
      Theme.CONTROL_BG = '#FFFFFF';
      Theme.CONTROL_BORDER = 'rgba(15,23,42,0.08)';
      Theme.ACCENT_LT_GLOW = 'rgba(37,106,60,0.10)';
      Theme.SEARCH_HIT = '#1E7A46';

      Theme.GLASS_L1 = '#FFFFFF';
      Theme.GLASS_L2 = '#FFFFFF';
      Theme.STROKE = 'rgba(15,23,42,0.08)';
      Theme.STROKE_ACCENT = 'rgba(37,106,60,0.30)';

      Theme.TEXT_1 = '#171A1C';
      Theme.TEXT_2 = '#5F656B';
      Theme.TEXT_3 = '#8F969C';
      Theme.TEXT_SHADOW = 'rgba(255,255,255,0)';
      Theme.SHADOW_CARD = 'rgba(15,23,42,0.06)';

      Theme.WHITE_06 = 'rgba(0,0,0,0.06)';
      Theme.WHITE_05 = 'rgba(0,0,0,0.05)';
      Theme.WHITE_045 = 'rgba(0,0,0,0.045)';
      Theme.WHITE_08 = 'rgba(0,0,0,0.08)';
      Theme.TRACK_UNPLAYED = 'rgba(15,23,42,0.16)';

      Theme.MASK_52 = 'rgba(255,255,255,0.55)';
      Theme.DANGER = '#D22630';

      Theme.BG_COVER_OPACITY = 0;
      Theme.BG_GLOW = 'rgba(37,106,60,0.06)';
      Theme.BG_TOP_STRONG = 'rgba(246,247,249,0.94)';
      Theme.BG_TOP_SOFT = 'rgba(246,247,249,0.60)';
      Theme.BG_HIGHLIGHT = 'rgba(255,255,255,0.70)';
      Theme.BG_VEIL_1 = 'rgba(255,255,255,0.08)';
      Theme.BG_VEIL_2 = 'rgba(255,255,255,0.22)';
      Theme.BG_VEIL_3 = 'rgba(255,255,255,0.48)';
    }
  }

  // ---- 圆角 ----
  static readonly R_COVER: number = 16;
  static readonly R_CARD: number = 16;
  static readonly R_ROW: number = 12;
  static readonly R_THUMB: number = 8;
  static readonly R_FULL: number = 999;

  // ---- 页面/布局间距 ----
  static readonly PAGE_PADDING: number = 16;
  /** 横屏半模态的最大宽度（vp）与左右留白。 */
  static readonly SHEET_MAX_WIDTH: number = 560;
  static readonly SHEET_SIDE_GAP: number = 24;

  // ---- 尺寸 ----
  static readonly ROW_TWO_LINE: number = 72;
  static readonly ROW_SINGLE: number = 56;
  static readonly ROW_COVER: number = 48;
  static readonly HIT_SIZE: number = 40;
  static readonly HIT_SIZE_LARGE: number = 44;
  static readonly MINI_COVER: number = 44;
  static readonly MINI_COVER_RADIUS: number = 22;
  static readonly MINI_PLAYER_HEIGHT: number = 64;
  static readonly MINI_PLAYER_RADIUS: number = 32;
  static readonly ACTION_ROW: number = 52;
  static readonly ACTION_ICON: number = 20;
  static readonly CHECK_SIZE: number = 24;
  static readonly LIST_END_MINI: number = 104;
  static readonly LIST_END_MANAGE: number = 104;
  /** 列表滚到末尾时，在底部安全区之上额外保留的净空（vp）。 */
  static readonly LIST_END_SAFE_GAP: number = 16;
  static readonly GROUP_HEADER: number = 32;
  static readonly BADGE_SIZE_SMALL: number = 18;
  static readonly BADGE_ICON_SMALL: number = 11;
  static readonly BADGE_SIZE_CARD: number = 27;
  static readonly BADGE_ICON_CARD: number = 15;
  static readonly CONTROL_VISUAL_SIZE: number = 36;
  /** 透明圆形图标按钮的自绘背景模糊半径（与歌词等圆形按钮保持一致）。 */
  static readonly CONTROL_BACKDROP_BLUR: number = 14;
  static readonly TOP_BAR_HEIGHT: number = 48;

  // ---- 字号 ----
  static readonly F_PAGE_TITLE: number = 20;
  static readonly F_PAGE_TITLE_COMPACT: number = 18;
  static readonly F_SONG: number = 20;
  static readonly F_PLAYER_TITLE: number = 22;
  static readonly F_PLAYER_ARTIST: number = 16;
  static readonly F_LYRIC_CURRENT: number = 22;
  static readonly F_LYRIC: number = 18;
  static readonly F_LYRIC_TRANSLATION_CURRENT: number = 16;
  static readonly F_LYRIC_TRANSLATION: number = 14;
  static readonly F_LIST_TITLE: number = 16;
  static readonly F_SECONDARY: number = 14;
  static readonly F_AUX: number = 12;
  static readonly F_GROUP_TITLE: number = 14;
  static readonly F_TAB: number = 16;
  static readonly F_SHEET_TITLE: number = 20;

  // ---- 播放页 / 歌词页比例 ----
  static readonly PLAYER_COVER_RATIO: number = 0.40;
  static readonly PLAYER_COVER_WIDE_WIDTH_RATIO: number = 0.62;
  static readonly PLAYER_COVER_WIDE_HEIGHT_RATIO: number = 0.52;
  static readonly DOCK_WIDTH_RATIO: number = 0.38;
  static readonly LYRIC_BLANK_RATIO: number = 0.4;
  static readonly LYRIC_SIDE_PADDING: number = 40;
  static readonly LYRIC_LINE_GAP: number = 10;
  static readonly LYRIC_HEADER_SPACE: number = 48;
  static readonly LYRIC_HEADER_COVER_SIZE: number = 48;

  // ---- 顶部操作按钮 ----
  static readonly HEADER_HIT: number = 40;
  static readonly HEADER_ICON_PRIMARY: number = 24;
  static readonly HEADER_ICON_SECONDARY: number = 24;
  static readonly HEADER_GAP: number = 16;

  // ---- 动效 ----
  static readonly D_PRESS: number = 120;
  static readonly D_TRANSITION: number = 450;
  static readonly D_COVER_FADE: number = 220;
  /** 禁用/恢复的淡入淡出时长。 */
  static readonly D_DISABLED: number = 200;
  static readonly LONG_PRESS_MS: number = 500;
  static readonly PRESS_ROW: number = 0.985;
  static readonly PRESS_CONTROL: number = 0.96;
  /** 封面首次出现时的起始缩放，营造轻微「呼吸」收束感。 */
  static readonly REVEAL_SCALE: number = 1.04;
  static readonly BADGE_APPEAR_MS: number = 150;
  static readonly BADGE_DISAPPEAR_MS: number = 140;
  static readonly BADGE_DISAPPEAR_CURVE: curves.ICurve = curves.cubicBezierCurve(0.4, 0, 1, 1);
  static readonly MINI_COVER_CONTENT_SCALE: number = 1.08;

  // ---- 图标/文字阴影/禁用态 ----
  static readonly ICON_SIZE_SMALL: number = 18;
  static readonly ICON_SIZE_DEFAULT: number = 24;
  static readonly ICON_STROKE_THIN: number = 1.5;
  static readonly ICON_STROKE_DEFAULT: number = 1.8;
  static readonly ICON_STROKE_BOLD: number = 2;
  /** 高于 Icon 的 Bold 阈值（2.1），用于需要明显加粗的完成勾选。 */
  static readonly ICON_STROKE_HEAVY: number = 2.2;
  static readonly HAIRLINE_WIDTH: number = 1;
  static readonly TEXT_SHADOW_RADIUS: number = 6;
  static readonly TEXT_SHADOW_OFFSET_Y: number = 1;

  // ---- 进度指示器 ----
  static readonly SPINNER_SIZE_SMALL: number = 18;
  static readonly SPINNER_SIZE_MEDIUM: number = 20;
  static readonly SPINNER_SIZE_LARGE: number = 32;

  // ---- 阴影几何 ----
  static readonly SHADOW_CARD_RADIUS: number = 10;
  static readonly SHADOW_MINI_RADIUS: number = 12;
  static readonly SHADOW_OFFSET_Y: number = 4;

  static readonly EASE: curves.ICurve = curves.cubicBezierCurve(0.2, 0, 0, 1);
}
