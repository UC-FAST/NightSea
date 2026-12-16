import { describe, expect, it } from '@ohos/hypium';
import {
  UploadTargetKind,
  resolveUploadTargetKind,
  uploadTargetIconName
} from '../main/ets/common/library/UploadTargetRules';

export default function uploadTargetRulesTest() {
  describe('upload_target_rules', () => {
    it('resolves_all_target_kinds', 0, () => {
      expect(resolveUploadTargetKind(false, false)).assertEqual(UploadTargetKind.NONE);
      expect(resolveUploadTargetKind(true, false)).assertEqual(UploadTargetKind.CLOUD);
      expect(resolveUploadTargetKind(false, true)).assertEqual(UploadTargetKind.NAS);
      expect(resolveUploadTargetKind(true, true)).assertEqual(UploadTargetKind.BOTH);
    });

    it('maps_icon_names_by_target_kind', 0, () => {
      expect(uploadTargetIconName(UploadTargetKind.CLOUD)).assertEqual('cloud-arrow-up');
      expect(uploadTargetIconName(UploadTargetKind.NAS)).assertEqual('externaldrive-3');
      expect(uploadTargetIconName(UploadTargetKind.BOTH)).assertEqual('upload');
      expect(uploadTargetIconName(UploadTargetKind.NONE)).assertEqual('upload');
    });
  });
}
