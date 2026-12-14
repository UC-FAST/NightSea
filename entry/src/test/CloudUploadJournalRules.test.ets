import { describe, expect, it } from '@ohos/hypium';
import { SongFileRow } from '../main/ets/model/SongFileRow';
import { SongMetaRow } from '../main/ets/model/SongMetaRow';
import { CoverFileRow } from '../main/ets/model/CoverFileRow';
import { buildDeletedSongMeta } from '../main/ets/service/cloud/CloudSongTombstone';
import {
  collectOrphanArtifactKeys,
  dropPendingUploadKeys,
  mergePendingUploadLines,
  parsePendingUploads,
  PendingUploadList,
  pendingKeysWithoutSongFiles
} from '../main/ets/viewmodel/controllers/CloudUploadJournalRules';

function fileRow(key: string, path: string): SongFileRow {
  const row: SongFileRow = new SongFileRow();
  row.songKey = key;
  row.cloudPath = path;
  return row;
}

function metaRow(key: string): SongMetaRow {
  const row: SongMetaRow = new SongMetaRow();
  row.songKey = key;
  return row;
}

function coverRow(key: string): CoverFileRow {
  const row: CoverFileRow = new CoverFileRow();
  row.songKey = key;
  return row;
}

export default function cloudUploadJournalRulesTest() {
  describe('cloud_upload_journal_rules', () => {
    it('merge_appends_dedupes_and_skips_empty_keys', 0, () => {
      const lines: string[] = mergePendingUploadLines('a\tp/a',
        [fileRow('a', 'p/a'), fileRow('', 'p/x'), fileRow('b', 'p/b')]);
      expect(lines.join('|')).assertEqual('a\tp/a|b\tp/b');
    });

    it('merge_from_empty_without_rows_is_empty', 0, () => {
      expect(mergePendingUploadLines('', [fileRow('', 'p')]).length).assertEqual(0);
    });

    it('drop_removes_only_given_keys', 0, () => {
      expect(dropPendingUploadKeys('a\tp/a\nb\tp/b\nc', ['b', 'c'])).assertEqual('a\tp/a');
      expect(dropPendingUploadKeys('a\tp/a', ['a'])).assertEqual('');
    });

    it('parse_collects_keys_and_non_empty_paths', 0, () => {
      const parsed: PendingUploadList = parsePendingUploads('a\tp/a\n\nb\n\tp/x\nc\t');
      expect(parsed.keys.join('|')).assertEqual('a|b|c');
      expect(parsed.paths.join('|')).assertEqual('p/a');
    });

    it('pending_keys_without_song_files', 0, () => {
      const missing: string[] = pendingKeysWithoutSongFiles(['a', 'b', 'c'],
        [fileRow('b', ''), fileRow('', '')]);
      expect(missing.join('|')).assertEqual('a|c');
    });

    it('orphan_keys_covers_then_meta_skipping_tombstones', 0, () => {
      const files: SongFileRow[] = [fileRow('live', '')];
      const metas: SongMetaRow[] = [metaRow('m1'), metaRow('live'), buildDeletedSongMeta('dead', 1),
        metaRow('c1'), metaRow('')];
      const covers: CoverFileRow[] = [coverRow('c1'), coverRow('dead'), coverRow('live'),
        coverRow('c2'), coverRow('c1')];
      expect(collectOrphanArtifactKeys(files, metas, covers).join('|')).assertEqual('c1|c2|m1');
    });
  });
}
