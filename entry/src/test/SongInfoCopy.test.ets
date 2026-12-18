import { describe, expect, it } from '@ohos/hypium';
import { songInfoCopyText } from '../main/ets/common/SongInfoCopy';
import { UNKNOWN_ARTIST } from '../main/ets/common/Constants';

export default function songInfoCopyTest() {
  describe('song_info_copy', () => {
    it('joins_title_and_artist_with_hyphen', 0, () => {
      expect(songInfoCopyText('晴天', '周杰伦')).assertEqual('晴天 - 周杰伦');
    });

    it('omits_empty_blank_or_unknown_artist', 0, () => {
      expect(songInfoCopyText('晴天', '')).assertEqual('晴天');
      expect(songInfoCopyText('晴天', '   ')).assertEqual('晴天');
      expect(songInfoCopyText('晴天', UNKNOWN_ARTIST)).assertEqual('晴天');
    });

    it('trims_title_and_artist_whitespace', 0, () => {
      expect(songInfoCopyText('  晴天  ', '  周杰伦 ')).assertEqual('晴天 - 周杰伦');
      expect(songInfoCopyText('  晴天 ', '')).assertEqual('晴天');
    });

    it('keeps_artist_when_title_empty', 0, () => {
      expect(songInfoCopyText('', '周杰伦')).assertEqual('周杰伦');
      expect(songInfoCopyText('   ', '周杰伦')).assertEqual('周杰伦');
      expect(songInfoCopyText('', '')).assertEqual('');
      expect(songInfoCopyText('   ', UNKNOWN_ARTIST)).assertEqual('');
    });

    it('keeps_localized_unknown_title_without_unknown_artist', 0, () => {
      expect(songInfoCopyText('未知歌曲', UNKNOWN_ARTIST)).assertEqual('未知歌曲');
      expect(songInfoCopyText('未知歌曲', '周杰伦')).assertEqual('未知歌曲 - 周杰伦');
    });
  });
}
