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
      const entries: CloudAudioEntry[] = [
        makeEntry('a', true),
        makeEntry('b', false),
        makeEntry('c', true)
      ];

      const filtered: CloudAudioEntry[] = filterUploadedCloudAudioEntries(entries);

      expect(filtered.length).assertEqual(2);
      expect(filtered[0].songId).assertEqual('a');
      expect(filtered[1].songId).assertEqual('c');
    });

    it('returns_empty_when_no_entry_uploaded', 0, () => {
      const entries: CloudAudioEntry[] = [makeEntry('a', false), makeEntry('b', false)];

      expect(filterUploadedCloudAudioEntries(entries).length).assertEqual(0);
    });

    it('handles_empty_input', 0, () => {
      const entries: CloudAudioEntry[] = [];
      expect(filterUploadedCloudAudioEntries(entries).length).assertEqual(0);
    });
  });
}
