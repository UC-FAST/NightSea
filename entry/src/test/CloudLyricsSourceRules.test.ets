import { describe, expect, it } from '@ohos/hypium';
import { SongLyricRow } from '../main/ets/model/SongLyricRow';
import {
  CloudLyricsRecordSource,
  cloudLyricsRecordSource,
  cloudLyricsSourceAnnotationKey
} from '../main/ets/common/CloudLyricsSourceRules';

function makeRow(sourceType: string, sourceDetail: string, cleared: boolean = false): SongLyricRow {
  const row: SongLyricRow = new SongLyricRow();
  row.songKey = 'key';
  row.content = 'lyric';
  row.sourceType = sourceType;
  row.sourceDetail = sourceDetail;
  row.cleared = cleared;
  row.updatedAt = 1;
  return row;
}

export default function cloudLyricsSourceRulesTest() {
  describe('cloud_lyrics_source_rules', () => {
    it('missing_or_cleared_row_maps_to_none', 0, () => {
      expect(cloudLyricsRecordSource(undefined)).assertEqual(CloudLyricsRecordSource.NONE);
      expect(cloudLyricsRecordSource(makeRow('api', 'netease', true)))
        .assertEqual(CloudLyricsRecordSource.NONE);
    });

    it('known_online_sources_map_to_enums', 0, () => {
      expect(cloudLyricsRecordSource(makeRow('api', 'netease')))
        .assertEqual(CloudLyricsRecordSource.NETEASE);
      expect(cloudLyricsRecordSource(makeRow('api', 'qq')))
        .assertEqual(CloudLyricsRecordSource.QQ);
      expect(cloudLyricsRecordSource(makeRow('api', 'lrclib')))
        .assertEqual(CloudLyricsRecordSource.LRCLIB);
    });

    it('imported_and_unrecognized_sources_map', 0, () => {
      expect(cloudLyricsRecordSource(makeRow('local', '/storage/x.lrc')))
        .assertEqual(CloudLyricsRecordSource.IMPORTED);
      expect(cloudLyricsRecordSource(makeRow('api', 'kugou')))
        .assertEqual(CloudLyricsRecordSource.UNKNOWN);
      expect(cloudLyricsRecordSource(makeRow('', '')))
        .assertEqual(CloudLyricsRecordSource.UNKNOWN);
      expect(cloudLyricsRecordSource(makeRow('cloud', '')))
        .assertEqual(CloudLyricsRecordSource.UNKNOWN);
    });

    it('annotation_keys_cover_all_sources', 0, () => {
      expect(cloudLyricsSourceAnnotationKey(CloudLyricsRecordSource.NONE))
        .assertEqual('lyrics_cloud_source_none');
      expect(cloudLyricsSourceAnnotationKey(CloudLyricsRecordSource.NETEASE))
        .assertEqual('lyrics_cloud_source_netease');
      expect(cloudLyricsSourceAnnotationKey(CloudLyricsRecordSource.QQ))
        .assertEqual('lyrics_cloud_source_qq');
      expect(cloudLyricsSourceAnnotationKey(CloudLyricsRecordSource.LRCLIB))
        .assertEqual('lyrics_cloud_source_lrclib');
      expect(cloudLyricsSourceAnnotationKey(CloudLyricsRecordSource.IMPORTED))
        .assertEqual('lyrics_cloud_source_imported');
      expect(cloudLyricsSourceAnnotationKey(CloudLyricsRecordSource.UNKNOWN))
        .assertEqual('lyrics_cloud_source_unknown');
    });
  });
}
