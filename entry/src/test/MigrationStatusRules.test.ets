import { describe, expect, it } from '@ohos/hypium';
import {
  advanceMigrationTapCount, MIGRATION_STATUS_TAP_COUNT, MIGRATION_STATUS_TAP_INTERVAL_MS,
  MigrationSummary, MigrationSummaryInput, MigrationSummaryState, MigrationTapResult,
  summarizeMigrationStatus
} from '../main/ets/common/MigrationStatusRules';

function makeSummaryInput(): MigrationSummaryInput {
  const input: MigrationSummaryInput = new MigrationSummaryInput();
  input.localSchemaVersion = 10;
  input.storedSchemaVersion = 10;
  input.legacySongRows = 0;
  input.backupRows = 0;
  return input;
}

export default function migrationStatusRulesTest() {
  describe('migration_status_rules', () => {
    it('starts_counting_from_first_tap', 0, () => {
      const first: MigrationTapResult = advanceMigrationTapCount(0, 0, 1000);
      expect(first.count).assertEqual(1);
      expect(first.triggered).assertFalse();
      expect(MIGRATION_STATUS_TAP_COUNT).assertEqual(5);
      expect(MIGRATION_STATUS_TAP_INTERVAL_MS).assertEqual(1500);
    });

    it('triggers_on_fifth_tap_and_resets_count', 0, () => {
      let count: number = 0;
      let lastTapAt: number = 0;
      for (let i = 1; i <= 4; i++) {
        const tapAt: number = 1000 + i * 1000;
        const step: MigrationTapResult = advanceMigrationTapCount(count, lastTapAt, tapAt);
        expect(step.count).assertEqual(i);
        expect(step.triggered).assertFalse();
        count = step.count;
        lastTapAt = tapAt;
      }
      const fifth: MigrationTapResult =
        advanceMigrationTapCount(count, lastTapAt, lastTapAt + 1000);
      expect(fifth.triggered).assertTrue();
      expect(fifth.count).assertEqual(0);
      const afterTrigger: MigrationTapResult =
        advanceMigrationTapCount(fifth.count, lastTapAt + 1000, lastTapAt + 2000);
      expect(afterTrigger.count).assertEqual(1);
      expect(afterTrigger.triggered).assertFalse();
    });

    it('resets_when_interval_exceeded_and_accepts_exact_interval', 0, () => {
      const tooSlow: MigrationTapResult =
        advanceMigrationTapCount(2, 1000, 1000 + MIGRATION_STATUS_TAP_INTERVAL_MS + 1);
      expect(tooSlow.count).assertEqual(1);
      expect(tooSlow.triggered).assertFalse();
      const exact: MigrationTapResult =
        advanceMigrationTapCount(2, 1000, 1000 + MIGRATION_STATUS_TAP_INTERVAL_MS);
      expect(exact.count).assertEqual(3);
      expect(exact.triggered).assertFalse();
      const slowFifth: MigrationTapResult =
        advanceMigrationTapCount(4, 1000, 1000 + MIGRATION_STATUS_TAP_INTERVAL_MS + 1);
      expect(slowFifth.count).assertEqual(1);
      expect(slowFifth.triggered).assertFalse();
    });

    it('resets_on_invalid_state_or_time', 0, () => {
      expect(advanceMigrationTapCount(3, 1000, 0).count).assertEqual(1);
      expect(advanceMigrationTapCount(3, 1000, -5).count).assertEqual(1);
      expect(advanceMigrationTapCount(3, 1000, Number.NaN).count).assertEqual(1);
      expect(advanceMigrationTapCount(3, 0, 2000).count).assertEqual(1);
      expect(advanceMigrationTapCount(3, Number.NaN, 2000).count).assertEqual(1);
      expect(advanceMigrationTapCount(-2, 1000, 1500).count).assertEqual(1);
      expect(advanceMigrationTapCount(0, 1000, 1500).count).assertEqual(1);
      expect(advanceMigrationTapCount(3, 2000, 1500).count).assertEqual(1);
    });

    it('honors_custom_and_invalid_interval', 0, () => {
      const custom: MigrationTapResult = advanceMigrationTapCount(4, 1000, 1500, 500);
      expect(custom.triggered).assertTrue();
      expect(custom.count).assertEqual(0);
      const customExceeded: MigrationTapResult = advanceMigrationTapCount(4, 1000, 1501, 500);
      expect(customExceeded.triggered).assertFalse();
      expect(customExceeded.count).assertEqual(1);
      const invalidFallback: MigrationTapResult =
        advanceMigrationTapCount(1, 1000, 1000 + MIGRATION_STATUS_TAP_INTERVAL_MS, Number.NaN);
      expect(invalidFallback.count).assertEqual(2);
      expect(invalidFallback.triggered).assertFalse();
      const negativeFallback: MigrationTapResult =
        advanceMigrationTapCount(1, 1000, 1000 + MIGRATION_STATUS_TAP_INTERVAL_MS + 1, -100);
      expect(negativeFallback.count).assertEqual(1);
    });

    it('summarizes_complete_when_all_new_state_ready', 0, () => {
      const empty: MigrationSummary = summarizeMigrationStatus(makeSummaryInput());
      expect(empty.state).assertEqual(MigrationSummaryState.COMPLETE);
      expect(empty.legacyKeysRetained).assertFalse();
      expect(empty.legacyCachePresent).assertFalse();

      const migrated: MigrationSummaryInput = makeSummaryInput();
      migrated.folderUrisNew = true;
      migrated.folderUrisLegacy = true;
      migrated.autoSyncKeysNew = true;
      migrated.autoSyncKeysLegacy = true;
      migrated.legacyTempExists = true;
      const summary: MigrationSummary = summarizeMigrationStatus(migrated);
      expect(summary.state).assertEqual(MigrationSummaryState.COMPLETE);
      expect(summary.legacyKeysRetained).assertTrue();
      expect(summary.legacyCachePresent).assertTrue();
      expect(summary.schemaPending).assertFalse();
      expect(summary.folderPending).assertFalse();
      expect(summary.autoSyncPending).assertFalse();
    });

    it('summarizes_pending_items_for_unmigrated_data', 0, () => {
      const input: MigrationSummaryInput = makeSummaryInput();
      input.storedSchemaVersion = 9;
      input.legacySongRows = 3;
      input.folderUrisLegacy = true;
      input.autoSyncKeysLegacy = true;
      input.secretLegacyOnly = 2;
      const summary: MigrationSummary = summarizeMigrationStatus(input);
      expect(summary.state).assertEqual(MigrationSummaryState.PENDING);
      expect(summary.schemaPending).assertTrue();
      expect(summary.legacySongRows).assertEqual(3);
      expect(summary.folderPending).assertTrue();
      expect(summary.autoSyncPending).assertTrue();
      expect(summary.secretLegacyOnly).assertEqual(2);

      const singleFolder: MigrationSummaryInput = makeSummaryInput();
      singleFolder.folderUriLegacy = true;
      const singleSummary: MigrationSummary = summarizeMigrationStatus(singleFolder);
      expect(singleSummary.state).assertEqual(MigrationSummaryState.PENDING);
      expect(singleSummary.folderPending).assertTrue();

      const migratedFolder: MigrationSummaryInput = makeSummaryInput();
      migratedFolder.folderUrisNew = true;
      migratedFolder.folderUriLegacy = true;
      const migratedSummary: MigrationSummary = summarizeMigrationStatus(migratedFolder);
      expect(migratedSummary.state).assertEqual(MigrationSummaryState.COMPLETE);
      expect(migratedSummary.folderPending).assertFalse();
    });

    it('summarizes_unknown_when_database_state_unavailable', 0, () => {
      const notOpened: MigrationSummaryInput = makeSummaryInput();
      notOpened.storedSchemaVersion = -1;
      notOpened.legacySongRows = -1;
      notOpened.backupRows = -1;
      const first: MigrationSummary = summarizeMigrationStatus(notOpened);
      expect(first.state).assertEqual(MigrationSummaryState.UNKNOWN);
      expect(first.legacyCachePresent).assertFalse();

      const queryFailed: MigrationSummaryInput = makeSummaryInput();
      queryFailed.legacySongRows = -1;
      expect(summarizeMigrationStatus(queryFailed).state).assertEqual(MigrationSummaryState.UNKNOWN);
      const backupFailed: MigrationSummaryInput = makeSummaryInput();
      backupFailed.backupRows = -1;
      expect(summarizeMigrationStatus(backupFailed).state).assertEqual(MigrationSummaryState.UNKNOWN);
    });
  });
}
