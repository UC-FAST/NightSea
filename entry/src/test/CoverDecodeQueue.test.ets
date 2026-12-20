import { describe, expect, it } from '@ohos/hypium';
import {
  CoverDecodeCandidate, CoverDecodeQueue, CoverOwnerLedger, CoverRequestOwners
} from '../main/ets/service/storage/CoverDecodeQueue';

function makeCandidate(key: string, priority: number, seq: number): CoverDecodeCandidate {
  const candidate: CoverDecodeCandidate = new CoverDecodeCandidate();
  candidate.key = key;
  candidate.priority = priority;
  candidate.seq = seq;
  return candidate;
}

export default function coverDecodeQueueTest() {
  describe('cover_decode_queue', () => {
    it('takes_higher_priority_first', 0, () => {
      const queue: CoverDecodeQueue<CoverDecodeCandidate> =
        new CoverDecodeQueue<CoverDecodeCandidate>();
      queue.enqueue(makeCandidate('background', 0, 1));
      queue.enqueue(makeCandidate('visible', 2, 2));
      queue.enqueue(makeCandidate('upgrade', 1, 3));

      const first: CoverDecodeCandidate | undefined = queue.takeNext();
      expect(first !== undefined).assertTrue();
      if (first === undefined) {
        return;
      }
      expect(first.key).assertEqual('visible');

      const second: CoverDecodeCandidate | undefined = queue.takeNext();
      expect(second !== undefined).assertTrue();
      if (second === undefined) {
        return;
      }
      expect(second.key).assertEqual('upgrade');

      const third: CoverDecodeCandidate | undefined = queue.takeNext();
      expect(third !== undefined).assertTrue();
      if (third === undefined) {
        return;
      }
      expect(third.key).assertEqual('background');
    });

    it('keeps_fifo_within_same_priority', 0, () => {
      const queue: CoverDecodeQueue<CoverDecodeCandidate> =
        new CoverDecodeQueue<CoverDecodeCandidate>();
      queue.enqueue(makeCandidate('a', 2, 1));
      queue.enqueue(makeCandidate('b', 2, 2));
      queue.enqueue(makeCandidate('c', 2, 3));

      const first: CoverDecodeCandidate | undefined = queue.takeNext();
      const second: CoverDecodeCandidate | undefined = queue.takeNext();
      const third: CoverDecodeCandidate | undefined = queue.takeNext();
      expect(first !== undefined).assertTrue();
      expect(second !== undefined).assertTrue();
      expect(third !== undefined).assertTrue();
      if (first === undefined || second === undefined || third === undefined) {
        return;
      }
      expect(first.key).assertEqual('a');
      expect(second.key).assertEqual('b');
      expect(third.key).assertEqual('c');
    });

    it('skips_cancelled_items', 0, () => {
      const queue: CoverDecodeQueue<CoverDecodeCandidate> =
        new CoverDecodeQueue<CoverDecodeCandidate>();
      const cancelled: CoverDecodeCandidate = makeCandidate('cancelled', 2, 1);
      cancelled.cancelled = true;
      queue.enqueue(cancelled);
      queue.enqueue(makeCandidate('alive', 2, 2));

      const first: CoverDecodeCandidate | undefined = queue.takeNext();
      expect(first !== undefined).assertTrue();
      if (first === undefined) {
        return;
      }
      expect(first.key).assertEqual('alive');
      expect(queue.takeNext() === undefined).assertTrue();
      expect(queue.size()).assertEqual(0);
    });

    it('removes_by_key', 0, () => {
      const queue: CoverDecodeQueue<CoverDecodeCandidate> =
        new CoverDecodeQueue<CoverDecodeCandidate>();
      queue.enqueue(makeCandidate('a', 2, 1));
      queue.enqueue(makeCandidate('b', 2, 2));

      const removed: CoverDecodeCandidate | undefined = queue.remove('a');
      expect(removed !== undefined).assertTrue();
      if (removed === undefined) {
        return;
      }
      expect(removed.key).assertEqual('a');
      expect(queue.size()).assertEqual(1);
      const next: CoverDecodeCandidate | undefined = queue.takeNext();
      expect(next !== undefined).assertTrue();
      if (next === undefined) {
        return;
      }
      expect(next.key).assertEqual('b');
    });

    it('keeps_request_until_last_owner_releases', 0, () => {
      const owners: CoverRequestOwners = new CoverRequestOwners();
      expect(owners.add(1)).assertTrue();
      expect(owners.add(2)).assertTrue();
      expect(owners.add(1)).assertFalse();
      expect(owners.count()).assertEqual(2);

      expect(owners.remove(1)).assertTrue();
      expect(owners.count()).assertEqual(1);
      expect(owners.remove(2)).assertTrue();
      expect(owners.count()).assertEqual(0);
    });

    it('ledger_returns_all_keys_per_owner', 0, () => {
      const ledger: CoverOwnerLedger = new CoverOwnerLedger();
      ledger.add(7, 'a');
      ledger.add(7, 'b');
      ledger.add(8, 'c');

      const keys: string[] = ledger.take(7);
      expect(keys.length).assertEqual(2);
      expect(keys.indexOf('a') >= 0).assertTrue();
      expect(keys.indexOf('b') >= 0).assertTrue();
      expect(ledger.take(7).length).assertEqual(0);
      expect(ledger.take(8).length).assertEqual(1);
    });
  });
}
