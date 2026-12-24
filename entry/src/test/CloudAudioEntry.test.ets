import { describe, expect, it } from '@ohos/hypium';
import {
  CloudAudioEntry, filterCloudAudioEntriesByQuery, filterUploadedCloudAudioEntries
} from '../main/ets/model/CloudAudioEntry';

function makeEntry(songId: string, uploaded: boolean): CloudAudioEntry {
  const entry: CloudAudioEntry = new CloudAudioEntry();
  entry.songId = songId;
  entry.songKey = songId;
  entry.uploaded = uploaded;
  return entry;
}

function makeSearchEntry(songId: string, title: string, artist: string): CloudAudioEntry {
  const entry: CloudAudioEntry = new CloudAudioEntry();
  entry.songId = songId;
  entry.songKey = songId;
  entry.title = title;
  entry.artist = artist;
  entry.uploaded = true;
  return entry;
}

function idsOf(entries: CloudAudioEntry[]): string {
  const ids: string[] = [];
  for (let i = 0; i < entries.length; i++) {
    ids.push(entries[i].songId);
  }
  return ids.join(',');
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

    it('filters_entries_by_title_and_artist_case_and_spaces', 0, () => {
      const entries: CloudAudioEntry[] = [
        makeSearchEntry('s1', 'Alpha Song', 'Singer One'),
        makeSearchEntry('s2', 'Beta', 'Alpha Band'),
        makeSearchEntry('s3', 'Gamma', 'Artist Three'),
        makeSearchEntry('s4', 'alpha live', 'Singer Four')
      ];

      expect(idsOf(filterCloudAudioEntriesByQuery(entries, ''))).assertEqual('s1,s2,s3,s4');
      expect(idsOf(filterCloudAudioEntriesByQuery(entries, '   '))).assertEqual('s1,s2,s3,s4');
      expect(idsOf(filterCloudAudioEntriesByQuery(entries, ' ALPHA '))).assertEqual('s1,s2,s4');
      expect(idsOf(filterCloudAudioEntriesByQuery(entries, 'band'))).assertEqual('s2');
      expect(idsOf(filterCloudAudioEntriesByQuery(entries, 'three'))).assertEqual('s3');
      expect(idsOf(filterCloudAudioEntriesByQuery(entries, 'missing'))).assertEqual('');
    });

    it('matches_latin_full_and_initials_without_touching_empty_fields', 0, () => {
      const entries: CloudAudioEntry[] = [
        makeSearchEntry('s1', 'Moon River', 'Andy Williams'),
        makeSearchEntry('s2', '', ''),
        makeSearchEntry('s3', 'Moonlight', 'Other Artist')
      ];

      expect(idsOf(filterCloudAudioEntriesByQuery(entries, 'moonr'))).assertEqual('s1');
      expect(idsOf(filterCloudAudioEntriesByQuery(entries, 'mr'))).assertEqual('s1');
      expect(idsOf(filterCloudAudioEntriesByQuery(entries, 'andyw'))).assertEqual('s1');
      expect(idsOf(filterCloudAudioEntriesByQuery(entries, ''))).assertEqual('s1,s2,s3');
      expect(filterCloudAudioEntriesByQuery(entries, 'zzz').length).assertEqual(0);
      const empty: CloudAudioEntry[] = [];
      expect(filterCloudAudioEntriesByQuery(empty, 'moon').length).assertEqual(0);
    });
  });
}
