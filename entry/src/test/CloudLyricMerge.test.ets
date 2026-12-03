import { describe, expect, it } from '@ohos/hypium';
import {
  CloudLyricAction, cloudLyricAction, shouldAdoptCloudContent
} from '../main/ets/common/CloudLyricMerge';
import { SongLyricRow } from '../main/ets/model/SongLyricRow';

function lyricRow(content: string, cleared: boolean, updatedAt: number): SongLyricRow {
  const row: SongLyricRow = new SongLyricRow();
  row.songKey = 'v1:test';
  row.content = content;
  row.cleared = cleared;
  row.updatedAt = updatedAt;
  return row;
}

export default function cloudLyricMergeTest() {
  describe('cloudLyricMerge', () => {
    it('applies_newer_content_to_existing_local', 0, () => {
      expect(cloudLyricAction(lyricRow('[00:01.00]new', false, 200), true, 100, 0, false))
        .assertEqual(CloudLyricAction.APPLY_CONTENT);
    });

    it('keeps_newer_local_content', 0, () => {
      expect(cloudLyricAction(lyricRow('[00:01.00]old', false, 100), true, 200, 0, false))
        .assertEqual(CloudLyricAction.NONE);
    });

    it('applies_newer_tombstone_to_existing_local', 0, () => {
      expect(cloudLyricAction(lyricRow('', true, 200), true, 100, 0, false))
        .assertEqual(CloudLyricAction.APPLY_CLEARED);
    });

    it('keeps_local_when_tombstone_older', 0, () => {
      expect(cloudLyricAction(lyricRow('', true, 100), true, 200, 0, false))
        .assertEqual(CloudLyricAction.NONE);
    });

    it('defers_content_when_no_local_on_merge', 0, () => {
      expect(cloudLyricAction(lyricRow('[00:01.00]text', false, 200), false, 0, 100, false))
        .assertEqual(CloudLyricAction.RELEASE_CLEARED);
    });

    it('creates_content_on_demand_pull', 0, () => {
      expect(cloudLyricAction(lyricRow('[00:01.00]text', false, 200), false, 0, 100, true))
        .assertEqual(CloudLyricAction.APPLY_CONTENT);
    });

    it('respects_newer_local_clear', 0, () => {
      expect(cloudLyricAction(lyricRow('[00:01.00]text', false, 100), false, 0, 200, true))
        .assertEqual(CloudLyricAction.NONE);
    });

    it('applies_tombstone_without_local', 0, () => {
      expect(cloudLyricAction(lyricRow('', true, 200), false, 0, 0, false))
        .assertEqual(CloudLyricAction.APPLY_CLEARED);
    });

    it('ignores_empty_content_row', 0, () => {
      expect(cloudLyricAction(lyricRow('', false, 200), true, 100, 0, false))
        .assertEqual(CloudLyricAction.NONE);
    });

    it('adopts_different_cloud_content_regardless_of_timestamp', 0, () => {
      expect(shouldAdoptCloudContent(lyricRow('[00:01.00]new', false, 100),
        '[00:01.00]old')).assertTrue();
    });

    it('skips_same_cloud_content', 0, () => {
      expect(shouldAdoptCloudContent(lyricRow('[00:01.00]same', false, 100),
        '[00:01.00]same')).assertFalse();
    });

    it('skips_cleared_or_empty_cloud_content', 0, () => {
      expect(shouldAdoptCloudContent(lyricRow('', true, 100), 'local')).assertFalse();
      expect(shouldAdoptCloudContent(lyricRow('', false, 100), 'local')).assertFalse();
    });

    it('skips_missing_cloud_row', 0, () => {
      expect(shouldAdoptCloudContent(undefined, 'local')).assertFalse();
    });
  });
}
