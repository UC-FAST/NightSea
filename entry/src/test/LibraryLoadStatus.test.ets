import { describe, expect, it } from '@ohos/hypium';
import { LibraryLoadStatus } from '../main/ets/service/storage/LibraryLoadStatus';

export default function libraryLoadStatusTest() {
  describe('LibraryLoadStatus', () => {
    it('reports_no_failure_by_default', 0, () => {
      const status: LibraryLoadStatus = new LibraryLoadStatus();
      expect(status.hasCoreFailure()).assertFalse();
      expect(status.hasAnyFailure()).assertFalse();
    });

    it('treats_core_failure_as_any_failure', 0, () => {
      const status: LibraryLoadStatus = new LibraryLoadStatus();
      status.songsFailed = true;
      expect(status.hasCoreFailure()).assertTrue();
      expect(status.hasAnyFailure()).assertTrue();
    });

    it('separates_membership_failure_from_core', 0, () => {
      const status: LibraryLoadStatus = new LibraryLoadStatus();
      status.membershipsFailed = true;
      expect(status.hasCoreFailure()).assertFalse();
      expect(status.hasAnyFailure()).assertTrue();
    });

    it('counts_blocked_failures_as_core', 0, () => {
      const status: LibraryLoadStatus = new LibraryLoadStatus();
      status.blocklistIdsFailed = true;
      expect(status.hasCoreFailure()).assertTrue();
    });
  });
}
