import { describe, expect, it } from '@ohos/hypium';
import {
  ROOT_FOLDER_NAME, UNKNOWN_ALBUM, UNKNOWN_ARTIST, UNKNOWN_SONG
} from '../main/ets/common/Constants';
import {
  artistVariants, isUnknownAlbum, isUnknownArtist, titleVariants
} from '../main/ets/common/LyricsQuery';

export default function sentinelContractTest() {
  describe('sentinel_contract', () => {
    it('unknown_values_are_recognized_as_missing', 0, () => {
      expect(isUnknownArtist(UNKNOWN_ARTIST)).assertTrue();
      expect(isUnknownArtist('')).assertTrue();
      expect(isUnknownArtist('Night Artist')).assertFalse();
      expect(isUnknownAlbum(UNKNOWN_ALBUM)).assertTrue();
      expect(isUnknownAlbum('Great Album')).assertFalse();
      expect(ROOT_FOLDER_NAME.length > 0).assertTrue();
    });

    it('sentinel_inputs_do_not_throw_in_variants', 0, () => {
      expect(artistVariants(UNKNOWN_ARTIST).length).assertEqual(0);
      expect(artistVariants('').length).assertEqual(0);
      expect(titleVariants(UNKNOWN_SONG).length).assertEqual(1);
      expect(titleVariants('').length).assertEqual(0);
    });
  });
}
