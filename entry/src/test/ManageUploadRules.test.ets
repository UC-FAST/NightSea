import { describe, expect, it } from '@ohos/hypium';
import {
  ManageUploadAction,
  isManageCloudUploadEnabled,
  isManageNasUploadEnabled,
  resolveManageUploadAction
} from '../main/ets/common/library/ManageUploadRules';

export default function manageUploadRulesTest() {
  describe('manage_upload_rules', () => {
    it('returns_none_when_no_target_enabled', 0, () => {
      expect(resolveManageUploadAction(false, 0, 0, 0)).assertEqual(ManageUploadAction.NONE);
      expect(resolveManageUploadAction(true, 0, 0, 0)).assertEqual(ManageUploadAction.NONE);
      expect(resolveManageUploadAction(false, 0, 1, 0)).assertEqual(ManageUploadAction.NONE);
      expect(resolveManageUploadAction(true, 0, 2, 0)).assertEqual(ManageUploadAction.NONE);
      expect(resolveManageUploadAction(false, 5, 0, 2)).assertEqual(ManageUploadAction.NONE);
    });

    it('checks_available_target_helpers', 0, () => {
      expect(isManageCloudUploadEnabled(false, 2)).assertFalse();
      expect(isManageCloudUploadEnabled(true, 0)).assertFalse();
      expect(isManageCloudUploadEnabled(true, 2)).assertTrue();
      expect(isManageNasUploadEnabled(0, 2)).assertFalse();
      expect(isManageNasUploadEnabled(1, 0)).assertFalse();
      expect(isManageNasUploadEnabled(1, 2)).assertTrue();
    });

    it('directs_to_cloud_when_only_cloud_uploadable', 0, () => {
      expect(resolveManageUploadAction(true, 2, 0, 0)).assertEqual(ManageUploadAction.DIRECT_CLOUD);
      expect(resolveManageUploadAction(true, 2, 0, 5)).assertEqual(ManageUploadAction.DIRECT_CLOUD);
      expect(resolveManageUploadAction(true, 2, 1, 0)).assertEqual(ManageUploadAction.DIRECT_CLOUD);
      expect(resolveManageUploadAction(true, 2, 2, 0)).assertEqual(ManageUploadAction.DIRECT_CLOUD);
    });

    it('directs_to_nas_when_only_single_nas_uploadable', 0, () => {
      expect(resolveManageUploadAction(false, 0, 1, 2)).assertEqual(ManageUploadAction.DIRECT_NAS);
      expect(resolveManageUploadAction(false, 5, 1, 2)).assertEqual(ManageUploadAction.DIRECT_NAS);
      expect(resolveManageUploadAction(true, 0, 1, 2)).assertEqual(ManageUploadAction.DIRECT_NAS);
    });

    it('opens_menu_when_multiple_destinations_available', 0, () => {
      expect(resolveManageUploadAction(false, 0, 2, 2)).assertEqual(ManageUploadAction.OPEN_MENU);
      expect(resolveManageUploadAction(false, 5, 3, 2)).assertEqual(ManageUploadAction.OPEN_MENU);
      expect(resolveManageUploadAction(true, 0, 2, 2)).assertEqual(ManageUploadAction.OPEN_MENU);
      expect(resolveManageUploadAction(true, 2, 1, 2)).assertEqual(ManageUploadAction.OPEN_MENU);
      expect(resolveManageUploadAction(true, 2, 2, 2)).assertEqual(ManageUploadAction.OPEN_MENU);
    });
  });
}
