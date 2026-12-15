import { describe, expect, it } from '@ohos/hypium';
import {
  ManageUploadAction,
  resolveManageUploadAction
} from '../main/ets/common/library/ManageUploadRules';

export default function manageUploadRulesTest() {
  describe('manage_upload_rules', () => {
    it('returns_none_when_no_target_enabled', 0, () => {
      expect(resolveManageUploadAction(false, 0, false, 0)).assertEqual(ManageUploadAction.NONE);
      expect(resolveManageUploadAction(true, 0, false, 0)).assertEqual(ManageUploadAction.NONE);
      expect(resolveManageUploadAction(false, 0, true, 0)).assertEqual(ManageUploadAction.NONE);
      expect(resolveManageUploadAction(true, 0, true, 0)).assertEqual(ManageUploadAction.NONE);
    });

    it('directs_to_cloud_when_only_cloud_configured', 0, () => {
      expect(resolveManageUploadAction(true, 2, false, 0)).assertEqual(ManageUploadAction.DIRECT_CLOUD);
      expect(resolveManageUploadAction(true, 2, false, 5)).assertEqual(ManageUploadAction.DIRECT_CLOUD);
    });

    it('directs_to_nas_when_only_nas_configured', 0, () => {
      expect(resolveManageUploadAction(false, 0, true, 2)).assertEqual(ManageUploadAction.DIRECT_NAS);
      expect(resolveManageUploadAction(false, 5, true, 2)).assertEqual(ManageUploadAction.DIRECT_NAS);
    });

    it('opens_menu_when_both_targets_configured', 0, () => {
      expect(resolveManageUploadAction(true, 2, true, 2)).assertEqual(ManageUploadAction.OPEN_MENU);
      expect(resolveManageUploadAction(true, 0, true, 2)).assertEqual(ManageUploadAction.OPEN_MENU);
      expect(resolveManageUploadAction(true, 2, true, 0)).assertEqual(ManageUploadAction.OPEN_MENU);
    });
  });
}
