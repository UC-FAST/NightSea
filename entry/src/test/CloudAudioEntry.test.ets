import { describe, expect, it } from '@ohos/hypium';
import { CloudAudioEntry, filterUploadedCloudAudioEntries } from '../main/ets/model/CloudAudioEntry';

function makeEntry(songId: string, uploaded: boolean): CloudAudioEntry {
  const entry: CloudAudioEntry = new CloudAudioEntry();
  entry.songId = songId;
  entry.songKey = songId;
  entry.uploaded = uploaded;
  return entry;
}

export default function cloudAudioEntryTest() {
  describe('cloud_audio_entry', () => {
    it('keeps_only_uploaded_entries_in_order', 0, () => {
      const filtered: CloudAudioEntry[] = filterUploadedCloudAudioEntries([
        makeEntry('a', true),
        makeEntry('b', false),
        makeEntry('c', true)
      ]);
      expect(filtered.length).assertEqual(2);
      expect(filtered[0].songId).assertEqual('a');
      expect(filtered[1].songId).assertEqual('c');

      expect(filterUploadedCloudAudioEntries([
        makeEntry('a', false),
        makeEntry('b', false)
      ]).length).assertEqual(0);
      const empty: CloudAudioEntry[] = [];
      expect(filterUploadedCloudAudioEntries(empty).length).assertEqual(0);
    });
  });
}
