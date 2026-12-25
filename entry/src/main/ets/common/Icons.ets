import { Theme } from './Theme';

/** 右向三角形视觉重心偏左，按图标尺寸的 4% 向右补偿。 */
const PLAY_OPTICAL_SHIFT: number = 0.04;
/** 带感叹号徽标的定位图标视觉重心偏左上，显示时向右下补偿。 */
const LOCATE_FAILED_SHIFT_X: number = 0.5;
const LOCATE_FAILED_SHIFT_Y: number = 0.5;
const BOLD_STROKE_THRESHOLD: number = 2.1;
const MEDIUM_STROKE_THRESHOLD: number = 1.7;
const REGULAR_STROKE_THRESHOLD: number = 1.4;

/** 倍速档位对应的系统速度图标 name。 */
export function playbackSpeedIconName(speed: number): string {
  if (speed === 0.5) {
    return 'speed-50';
  }
  if (speed === 0.75) {
    return 'speed-75';
  }
  if (speed === 1.25) {
    return 'speed-125';
  }
  if (speed === 1.5) {
    return 'speed-150';
  }
  if (speed === 1.75) {
    return 'speed-175';
  }
  if (speed === 2.0) {
    return 'speed-200';
  }
  return 'speed-100';
}

/** 图标名 → 系统 SymbolGlyph 资源；Icon 与列表行内联图标共用，保证视觉一致。 */
export function iconSymbol(name: string): Resource {
  if (name === 'play') {
    return $r('sys.symbol.play_fill');
  }
  if (name === 'pause') {
    return $r('sys.symbol.pause_fill');
  }
  if (name === 'prev') {
    return $r('sys.symbol.backward_end_fill');
  }
  if (name === 'next') {
    return $r('sys.symbol.forward_end_fill');
  }
  if (name === 'back') {
    return $r('sys.symbol.chevron_backward');
  }
  if (name === 'chevron-backward') {
    return $r('sys.symbol.chevron_backward');
  }
  if (name === 'more') {
    return $r('sys.symbol.dot_grid_1x2');
  }
  if (name === 'more-grid') {
    return $r('sys.symbol.dot_grid_2x2');
  }
  if (name === 'plus') {
    return $r('sys.symbol.plus');
  }
  if (name === 'plus-circle') {
    return $r('sys.symbol.plus_circle');
  }
  if (name === 'settings') {
    return $r('sys.symbol.gearshape');
  }
  if (name === 'list') {
    return $r('sys.symbol.list_bullet');
  }
  if (name === 'play-queue') {
    return $r('sys.symbol.list_badge_play');
  }
  if (name === 'grid') {
    return $r('sys.symbol.square_grid_2x2');
  }
  if (name === 'stack') {
    return $r('sys.symbol.square_stack_3d');
  }
  if (name === 'sdcard') {
    return $r('sys.symbol.externaldrive');
  }
  if (name === 'externaldrive-3') {
    return $r('sys.symbol.externaldrive_3');
  }
  if (name === 'mode-sequence') {
    return $r('sys.symbol.order_play');
  }
  if (name === 'mode-single') {
    return $r('sys.symbol.repeat_1');
  }
  if (name === 'mode-list') {
    return $r('sys.symbol.repeat');
  }
  if (name === 'mode-shuffle') {
    return $r('sys.symbol.shuffle');
  }
  if (name === 'refresh') {
    return $r('sys.symbol.arrow_clockwise');
  }
  if (name === 'sync-force') {
    return $r('sys.symbol.wrench_arrow_counterclockwise');
  }
  if (name === 'check') {
    return $r('sys.symbol.checkmark');
  }
  if (name === 'chevron-right') {
    return $r('sys.symbol.chevron_right');
  }
  if (name === 'chevron-down') {
    return $r('sys.symbol.chevron_down');
  }
  if (name === 'cloud') {
    return $r('sys.symbol.icloud');
  }
  if (name === 'cloud-sync') {
    return $r('sys.symbol.icloud_badge_arrow_2_circlepath');
  }
  if (name === 'cloud-off') {
    return $r('sys.symbol.icloud_slash');
  }
  if (name === 'cloud-uploading') {
    return $r('sys.symbol.cloud_and_arrow_up');
  }
  if (name === 'cloud-uploaded') {
    return $r('sys.symbol.checkmark_icloud_fill');
  }
  if (name === 'cloud-local') {
    return $r('sys.symbol.icloud_badge_doc_plaintext');
  }
  if (name === 'cloud-not-uploaded') {
    return $r('sys.symbol.icloud_slash_fill');
  }
  if (name === 'cloud-downloading') {
    return $r('sys.symbol.cloud_and_arrow_down');
  }
  if (name === 'upload') {
    return $r('sys.symbol.upload');
  }
  if (name === 'download') {
    return $r('sys.symbol.download');
  }
  if (name === 'wifi-transfer') {
    return $r('sys.symbol.wifi_badge_arrow_down');
  }
  if (name === 'cloud-arrow-up') {
    return $r('sys.symbol.cloud_and_arrow_up');
  }
  if (name === 'folder') {
    return $r('sys.symbol.folder');
  }
  if (name === 'folder-badge-plus') {
    return $r('sys.symbol.folder_badge_plus');
  }
  if (name === 'close') {
    return $r('sys.symbol.xmark');
  }
  if (name === 'music') {
    return $r('sys.symbol.music');
  }
  if (name === 'average_pace') {
    return $r('sys.symbol.average_pace');
  }
  if (name === 'lyrics-offset') {
    return $r('sys.symbol.arrow_up_and_down_square_portrait');
  }
  if (name === 'sort') {
    return $r('sys.symbol.sort');
  }
  if (name === 'select-all') {
    return $r('sys.symbol.checkmark_circle_on_circle');
  }
  if (name === 'cloud-syncing') {
    return $r('sys.symbol.icloud_badge_arrow_2_circlepath_fill');
  }
  if (name === 'checklist') {
    return $r('sys.symbol.list_checkmark');
  }
  if (name === 'trash') {
    return $r('sys.symbol.trash');
  }
  if (name === 'save') {
    return $r('sys.symbol.save');
  }
  if (name === 'search') {
    return $r('sys.symbol.magnifyingglass');
  }
  if (name === 'playlist') {
    return $r('sys.symbol.music_note_list');
  }
  if (name === 'add-songlist') {
    return $r('sys.symbol.add_songlist');
  }
  if (name === 'remove-songlist') {
    return $r('sys.symbol.remove_songlist');
  }
  if (name === 'remove') {
    return $r('sys.symbol.minus_circle');
  }
  if (name === 'locate') {
    return $r('sys.symbol.position');
  }
  if (name === 'locate-failed') {
    return $r('sys.symbol.position_badge_exclamationmark');
  }
  if (name === 'heart') {
    return $r('sys.symbol.heart');
  }
  if (name === 'heart-fill') {
    return $r('sys.symbol.heart_fill');
  }
  if (name === 'block') {
    return $r('sys.symbol.nosign');
  }
  if (name === 'edit') {
    return $r('sys.symbol.pencil_line');
  }
  if (name === 'info') {
    return $r('sys.symbol.info_circle');
  }
  if (name === 'lyrics') {
    return $r('sys.symbol.lyrics_square');
  }
  if (name === 'character-square') {
    return $r('sys.symbol.character_square');
  }
  if (name === 'word-viewfinder') {
    return $r('sys.symbol.word_viewfinder');
  }
  if (name === 'translate') {
    return $r('sys.symbol.translate_square');
  }
  if (name === 'share') {
    return $r('sys.symbol.share');
  }
  if (name === 'person') {
    return $r('sys.symbol.person_crop_circle_dashed');
  }
  if (name === 'speed-50') {
    return $r('sys.symbol.speed_50percent');
  }
  if (name === 'speed-75') {
    return $r('sys.symbol.speed_75percent');
  }
  if (name === 'speed-100') {
    return $r('sys.symbol.speed_100percent');
  }
  if (name === 'speed-125') {
    return $r('sys.symbol.speed_125percent');
  }
  if (name === 'speed-150') {
    return $r('sys.symbol.speed_150percent');
  }
  if (name === 'speed-175') {
    return $r('sys.symbol.speed_175percent');
  }
  if (name === 'speed-200') {
    return $r('sys.symbol.speed_200percent');
  }
  if (name === 'music-server') {
    return $r('sys.symbol.wifi_router');
  }
  if (name === 'low-power') {
    return $r('sys.symbol.leaf');
  }
  return $r('sys.symbol.music');
}

/** 线宽档位 → SymbolGlyph 字重。 */
export function iconFontWeight(strokeWidth: number): FontWeight {
  if (strokeWidth >= BOLD_STROKE_THRESHOLD) {
    return FontWeight.Bold;
  }
  if (strokeWidth >= MEDIUM_STROKE_THRESHOLD) {
    return FontWeight.Medium;
  }
  if (strokeWidth >= REGULAR_STROKE_THRESHOLD) {
    return FontWeight.Regular;
  }
  return FontWeight.Lighter;
}

/** 图标光学校正位移（vp）。 */
export function iconTranslateX(name: string, iconSize: number): number {
  if (name === 'play') {
    return iconSize * PLAY_OPTICAL_SHIFT;
  }
  if (name === 'locate-failed') {
    return LOCATE_FAILED_SHIFT_X;
  }
  return 0;
}

export function iconTranslateY(name: string): number {
  return name === 'locate-failed' ? LOCATE_FAILED_SHIFT_Y : 0;
}

/**
 * 统一 24 网格图标。
 *
 * 图标全部使用系统 SymbolGlyph 资源，由系统按字体权重渲染；
 * strokeWidth 仅作为视觉粗细档位映射到 SymbolGlyph 的 fontWeight。
 */
@ComponentV2
export struct Icon {
  @Param name: string = '';
  @Param iconSize: number = Theme.ICON_SIZE_DEFAULT;
  @Param color: string = Theme.TEXT_1;
  @Param strokeWidth: number = Theme.ICON_STROKE_DEFAULT;
  /** 颜色变化过渡时长（毫秒）；0 保持瞬时切换。 */
  @Param colorAnimMs: number = 0;

  private symbol(): Resource {
    return iconSymbol(this.name);
  }

  private weight(): FontWeight {
    return iconFontWeight(this.strokeWidth);
  }

  private translateX(): number {
    return iconTranslateX(this.name, this.iconSize);
  }

  private translateY(): number {
    return iconTranslateY(this.name);
  }

  build() {
    SymbolGlyph(this.symbol())
      .fontSize(`${this.iconSize}vp`)
      .fontWeight(this.weight())
      .fontColor([this.color])
      .animation({ duration: this.colorAnimMs, curve: Theme.EASE })
      .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      .width(this.iconSize)
      .height(this.iconSize)
      .translate({ x: this.translateX(), y: this.translateY() })
      // 图标只做视觉，语义统一由父级按钮/行提供。
      .accessibilityLevel('no')
  }
}
