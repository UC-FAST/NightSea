import { describe, expect, it } from '@ohos/hypium';
import { NasEntry } from '../main/ets/model/NasConnection';
import { NasDownloadQueue } from '../main/ets/service/nas/NasDownloadQueue';

function makeEntry(path: string): NasEntry {
  const entry: NasEntry = new NasEntry();
  entry.path = path;
  entry.name = path.substring(path.lastIndexOf('/') + 1);
  return entry;
}

export default function nasDownloadQueueTest() {
  describe('nas_download_queue', () => {
    it('queues_unique_files_only', 0, () => {
      const queue: NasDownloadQueue = new NasDownloadQueue();
      const added: number = queue.enqueue([
        makeEntry('/a.flac'),
        makeEntry('/b.flac'),
        makeEntry('/a.flac')
      ]);
      expect(added).assertEqual(2);
      expect(queue.paths().length).assertEqual(2);
      expect(queue.has('/a.flac')).assertTrue();
      expect(queue.has('/missing.flac')).assertFalse();
    });

    it('prepends_cancelled_entries_without_duplicates', 0, () => {
      const queue: NasDownloadQueue = new NasDownloadQueue();
      queue.enqueue([makeEntry('/c.flac')]);
      const added: number = queue.prepend([
        makeEntry('/a.flac'),
        makeEntry('/b.flac'),
        makeEntry('/a.flac')
      ]);
      expect(added).assertEqual(2);
      expect(queue.paths().length).assertEqual(3);
      expect(queue.paths()[0]).assertEqual('/a.flac');
      expect(queue.paths()[1]).assertEqual('/b.flac');
      expect(queue.paths()[2]).assertEqual('/c.flac');
    });

    it('take_returns_batch_and_clears_queue', 0, () => {
      const queue: NasDownloadQueue = new NasDownloadQueue();
      queue.enqueue([makeEntry('/a.flac'), makeEntry('/b.flac')]);
      const batch: NasEntry[] = queue.take();
      expect(batch.length).assertEqual(2);
      expect(batch[0].path).assertEqual('/a.flac');
      expect(queue.paths().length).assertEqual(0);
      expect(queue.has('/a.flac')).assertFalse();
    });
  });
}
