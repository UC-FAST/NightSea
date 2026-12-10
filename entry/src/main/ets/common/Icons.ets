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

  private symbol(): Resource {
    if (this.name === 'play') {
      return $r('sys.symbol.play_fill');
    }
    if (this.name === 'pause') {
      return $r('sys.symbol.pause_fill');
    }
    if (this.name === 'prev') {
      return $r('sys.symbol.backward_end_fill');
    }
    if (this.name === 'next') {
      return $r('sys.symbol.forward_end_fill');
    }
    if (this.name === 'back') {
      return $r('sys.symbol.chevron_left');
    }
    if (this.name === 'chevron-backward') {
      return $r('sys.symbol.chevron_backward');
    }
    if (this.name === 'more') {
      return $r('sys.symbol.dot_grid_1x2');
    }
    if (this.name === 'more-grid') {
      return $r('sys.symbol.dot_grid_2x2');
    }
    if (this.name === 'plus') {
      return $r('sys.symbol.plus');
    }
    if (this.name === 'plus-circle') {
      return $r('sys.symbol.plus_circle');
    }
    if (this.name === 'settings') {
      return $r('sys.symbol.gearshape');
    }
    if (this.name === 'list') {
      return $r('sys.symbol.list_bullet');
    }
    if (this.name === 'play-queue') {
      return $r('sys.symbol.list_badge_play');
    }
    if (this.name === 'grid') {
      return $r('sys.symbol.square_grid_2x2');
    }
    if (this.name === 'stack') {
      return $r('sys.symbol.square_stack_3d');
    }
    if (this.name === 'sdcard') {
      return $r('sys.symbol.externaldrive');
    }
    if (this.name === 'mode-sequence') {
      return $r('sys.symbol.order_play');
    }
    if (this.name === 'mode-single') {
      return $r('sys.symbol.repeat_1');
    }
    if (this.name === 'mode-list') {
      return $r('sys.symbol.repeat');
    }
    if (this.name === 'mode-shuffle') {
      return $r('sys.symbol.shuffle');
    }
    if (this.name === 'refresh') {
      return $r('sys.symbol.arrow_clockwise');
    }
    if (this.name === 'sync-force') {
      return $r('sys.symbol.wrench_arrow_counterclockwise');
    }
    if (this.name === 'check') {
      return $r('sys.symbol.checkmark');
    }
    if (this.name === 'chevron-right') {
      return $r('sys.symbol.chevron_right');
    }
    if (this.name === 'chevron-down') {
      return $r('sys.symbol.chevron_down');
    }
    if (this.name === 'chevron-up') {
      return $r('sys.symbol.chevron_up');
    }
    if (this.name === 'cloud') {
      return $r('sys.symbol.icloud');
    }
    if (this.name === 'cloud-sync') {
      return $r('sys.symbol.icloud_badge_arrow_2_circlepath');
    }
    if (this.name === 'cloud-off') {
      return $r('sys.symbol.icloud_slash');
    }
    if (this.name === 'cloud-uploading') {
      return $r('sys.symbol.cloud_and_arrow_up');
    }
    if (this.name === 'cloud-uploaded') {
      return $r('sys.symbol.checkmark_icloud_fill');
    }
    if (this.name === 'cloud-local') {
      return $r('sys.symbol.icloud_badge_doc_plaintext');
    }
    if (this.name === 'cloud-not-uploaded') {
      return $r('sys.symbol.icloud_slash_fill');
    }
    if (this.name === 'cloud-downloading') {
      return $r('sys.symbol.cloud_and_arrow_down');
    }
    if (this.name === 'upload') {
      return $r('sys.symbol.upload');
    }
    if (this.name === 'download') {
      return $r('sys.symbol.download');
    }
    if (this.name === 'wifi-transfer') {
      return $r('sys.symbol.wifi_badge_arrow_down');
    }
    if (this.name === 'cloud-arrow-up') {
      return $r('sys.symbol.cloud_and_arrow_up');
    }
    if (this.name === 'arrow-up') {
      return $r('sys.symbol.arrow_up');
    }
    if (this.name === 'arrow-down') {
      return $r('sys.symbol.arrow_down');
    }
    if (this.name === 'sort-direction-asc') {
      return $r('sys.symbol.text_and_arrow_up');
    }
    if (this.name === 'sort-direction-desc') {
      return $r('sys.symbol.text_and_arrow_down');
    }
    if (this.name === 'folder') {
      return $r('sys.symbol.folder');
    }
    if (this.name === 'close') {
      return $r('sys.symbol.xmark');
    }
    if (this.name === 'music') {
      return $r('sys.symbol.music');
    }
    if (this.name === 'average_pace') {
      return $r('sys.symbol.average_pace');
    }
    if (this.name === 'lyrics-offset') {
      return $r('sys.symbol.arrow_up_and_down_square_portrait');
    }
    if (this.name === 'sort') {
      return $r('sys.symbol.sort');
    }
    if (this.name === 'select-all') {
      return $r('sys.symbol.checkmark_circle_on_circle');
    }
    if (this.name === 'cloud-syncing') {
      return $r('sys.symbol.icloud_badge_arrow_2_circlepath_fill');
    }
    if (this.name === 'checklist') {
      return $r('sys.symbol.list_checkmark');
    }
    if (this.name === 'trash') {
      return $r('sys.symbol.trash');
    }
    if (this.name === 'save') {
      return $r('sys.symbol.save');
    }
    if (this.name === 'search') {
      return $r('sys.symbol.magnifyingglass');
    }
    if (this.name === 'playlist') {
      return $r('sys.symbol.music_note_list');
    }
    if (this.name === 'add-songlist') {
      return $r('sys.symbol.add_songlist');
    }
    if (this.name === 'remove-songlist') {
      return $r('sys.symbol.remove_songlist');
    }
    if (this.name === 'remove') {
      return $r('sys.symbol.minus_circle');
    }
    if (this.name === 'locate') {
      return $r('sys.symbol.position');
    }
    if (this.name === 'locate-failed') {
      return $r('sys.symbol.position_badge_exclamationmark');
    }
    if (this.name === 'heart') {
      return $r('sys.symbol.heart');
    }
    if (this.name === 'heart-fill') {
      return $r('sys.symbol.heart_fill');
    }
    if (this.name === 'block') {
      return $r('sys.symbol.nosign');
    }
    if (this.name === 'edit') {
      return $r('sys.symbol.pencil_line');
    }
    if (this.name === 'info') {
      return $r('sys.symbol.info_circle');
    }
    if (this.name === 'lyrics') {
      return $r('sys.symbol.lyrics_square');
    }
    if (this.name === 'share') {
      return $r('sys.symbol.share');
    }
    if (this.name === 'share-grid') {
      return $r('sys.symbol.dot_grid_1x2');
    }
    if (this.name === 'person') {
      return $r('sys.symbol.person_crop_circle_dashed');
    }
    if (this.name === 'speed-50') {
      return $r('sys.symbol.speed_50percent');
    }
    if (this.name === 'speed-75') {
      return $r('sys.symbol.speed_75percent');
    }
    if (this.name === 'speed-100') {
      return $r('sys.symbol.speed_100percent');
    }
    if (this.name === 'speed-125') {
      return $r('sys.symbol.speed_125percent');
    }
    if (this.name === 'speed-150') {
      return $r('sys.symbol.speed_150percent');
    }
    if (this.name === 'speed-175') {
      return $r('sys.symbol.speed_175percent');
    }
    if (this.name === 'speed-200') {
      return $r('sys.symbol.speed_200percent');
    }
    return $r('sys.symbol.music');
  }

  private weight(): FontWeight {
    if (this.strokeWidth >= BOLD_STROKE_THRESHOLD) {
      return FontWeight.Bold;
    }
    if (this.strokeWidth >= MEDIUM_STROKE_THRESHOLD) {
      return FontWeight.Medium;
    }
    if (this.strokeWidth >= REGULAR_STROKE_THRESHOLD) {
      return FontWeight.Regular;
    }
    return FontWeight.Lighter;
  }

  private translateX(): number {
    if (this.name === 'play') {
      return this.iconSize * PLAY_OPTICAL_SHIFT;
    }
    if (this.name === 'locate-failed') {
      return LOCATE_FAILED_SHIFT_X;
    }
    return 0;
  }

  private translateY(): number {
    return this.name === 'locate-failed' ? LOCATE_FAILED_SHIFT_Y : 0;
  }

  build() {
    SymbolGlyph(this.symbol())
      .fontSize(`${this.iconSize}vp`)
      .fontWeight(this.weight())
      .fontColor([this.color])
      .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      .width(this.iconSize)
      .height(this.iconSize)
      .translate({ x: this.translateX(), y: this.translateY() })
      // 图标只做视觉，语义统一由父级按钮/行提供。
      .accessibilityLevel('no')
  }
}
