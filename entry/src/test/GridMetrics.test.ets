import { describe, expect, it } from '@ohos/hypium';
import { Theme } from '../main/ets/common/Theme';
import {
  INDEX_BAR_RESERVED_WIDTH,
  SONG_ROW_INDEX_GAP
} from '../main/ets/common/library/LibraryConstants';
import { GridMetrics } from '../main/ets/pages/index/GridMetrics';

export default function gridMetricsTest() {
  describe('grid_metrics', () => {
    it('reserves_index_padding_only_when_letters_exist', 0, () => {
      const metrics: GridMetrics = new GridMetrics();
      metrics.bind({
        contentWidthVp: (): number => 400,
        isWide: (): boolean => false
      });
      expect(metrics.rightPadding(false)).assertEqual(Theme.PAGE_PADDING);
      expect(metrics.cardIndexGap(false)).assertEqual(0);
      expect(metrics.availableWidth(false)).assertEqual(400 - Theme.PAGE_PADDING * 2);
      expect(metrics.rightPadding(true)).assertEqual(INDEX_BAR_RESERVED_WIDTH);
      expect(metrics.cardIndexGap(true)).assertEqual(SONG_ROW_INDEX_GAP);
      expect(metrics.availableWidth(true)).assertEqual(
        400 - Theme.PAGE_PADDING - INDEX_BAR_RESERVED_WIDTH - SONG_ROW_INDEX_GAP);
      expect(metrics.availableWidth(false) > metrics.availableWidth(true)).assertTrue();
    });
  });
}
