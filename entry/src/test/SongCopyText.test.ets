import { describe, expect, it } from '@ohos/hypium';
import { songCopyText } from '../main/ets/common/SongCopyText';
import { UNKNOWN_ARTIST } from '../main/ets/common/Constants';

export default function songCopyTextTest() {
  describe('song_copy_text', () => {
    it('joins_title_and_artist_with_hyphen', 0, () => {
      expect(songCopyText('晴天', '周杰伦')).assertEqual('晴天 - 周杰伦');
    });

    it('omits_empty_blank_or_unknown_artist', 0, () => {
      expect(songCopyText('晴天', '')).assertEqual('晴天');
      expect(songCopyText('晴天', '   ')).assertEqual('晴天');
      expect(songCopyText('晴天', UNKNOWN_ARTIST)).assertEqual('晴天');
    });

    it('trims_title_and_artist_whitespace', 0, () => {
      expect(songCopyText('  晴天  ', '  周杰伦 ')).assertEqual('晴天 - 周杰伦');
      expect(songCopyText('  晴天 ', '')).assertEqual('晴天');
    });

    it('keeps_artist_when_title_empty', 0, () => {
      expect(songCopyText('', '周杰伦')).assertEqual('周杰伦');
      expect(songCopyText('   ', '周杰伦')).assertEqual('周杰伦');
      expect(songCopyText('', '')).assertEqual('');
      expect(songCopyText('   ', UNKNOWN_ARTIST)).assertEqual('');
    });

    it('keeps_localized_unknown_title_without_unknown_artist', 0, () => {
      expect(songCopyText('未知歌曲', UNKNOWN_ARTIST)).assertEqual('未知歌曲');
      expect(songCopyText('未知歌曲', '周杰伦')).assertEqual('未知歌曲 - 周杰伦');
    });
  });
}
