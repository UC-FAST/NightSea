import { describe, expect, it } from '@ohos/hypium';
import { shouldSearchOnlineCover } from '../main/ets/service/webdav/OnlineCoverSearchPolicy';

export default function onlineCoverSearchPolicyTest() {
  describe('online_cover_search_policy', () => {
    it('allows_search_when_real_metadata_and_no_cover', 0, () => {
      expect(shouldSearchOnlineCover('Neon Nocturne', 'webdav', '', 'track01.mp3', 'NAS'))
        .assertTrue();
    });

    it('skips_when_cover_already_exists', 0, () => {
      expect(shouldSearchOnlineCover('Neon Nocturne', 'webdav', '/covers/a.png',
        'track01.mp3', 'NAS')).assertFalse();
    });

    it('skips_when_title_is_fallback_filename', 0, () => {
      expect(shouldSearchOnlineCover('track01.mp3', 'webdav', '', 'track01.mp3', 'NAS'))
        .assertFalse();
    });

    it('skips_when_artist_is_fallback_path', 0, () => {
      expect(shouldSearchOnlineCover('Neon Nocturne', 'NAS', '', 'track01.mp3', 'NAS'))
        .assertFalse();
    });

    it('skips_when_title_or_artist_empty', 0, () => {
      expect(shouldSearchOnlineCover('', 'webdav', '', 'track01.mp3', 'NAS')).assertFalse();
      expect(shouldSearchOnlineCover('Neon Nocturne', '  ', '', 'track01.mp3', 'NAS'))
        .assertFalse();
    });
  });
}
