import { describe, expect, it } from '@ohos/hypium';
import { isUuidFormat } from '../main/ets/common/IdUtil';

export default function idUtilTest() {
  describe('IdUtil', () => {
    it('accepts_canonical_uuid', 0, () => {
      expect(isUuidFormat('123e4567-e89b-12d3-a456-426614174000')).assertTrue();
    });

    it('rejects_empty_and_short_ids', 0, () => {
      expect(isUuidFormat('')).assertFalse();
      expect(isUuidFormat('123e4567-e89b-12d3-a456-42661417400')).assertFalse();
    });

    it('rejects_legacy_path_hash_without_hyphens', 0, () => {
      expect(isUuidFormat('0123456789abcdef0123456789abcdef0123')).assertFalse();
    });

    it('rejects_misplaced_hyphen', 0, () => {
      expect(isUuidFormat('123e45670-e89b-12d3-a456-42661417400')).assertFalse();
      expect(isUuidFormat('123e4567-e89b012d3-a456-426614174000')).assertFalse();
    });

    it('accepts_any_chars_between_hyphens', 0, () => {
      expect(isUuidFormat('xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx')).assertTrue();
    });
  });
}
