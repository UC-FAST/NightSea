import { describe, expect, it } from '@ohos/hypium';
import {
  ManageUploadAction,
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

    it('opens_menu_when_cloud_only_configured', 0, () => {
      expect(resolveManageUploadAction(true, 2, 0, 0)).assertEqual(ManageUploadAction.OPEN_MENU);
      expect(resolveManageUploadAction(true, 2, 0, 5)).assertEqual(ManageUploadAction.OPEN_MENU);
      expect(resolveManageUploadAction(true, 2, 1, 0)).assertEqual(ManageUploadAction.OPEN_MENU);
    });

    it('directs_to_nas_when_cloud_disabled_and_single_connection', 0, () => {
      expect(resolveManageUploadAction(false, 0, 1, 2)).assertEqual(ManageUploadAction.DIRECT_NAS);
      expect(resolveManageUploadAction(false, 5, 1, 2)).assertEqual(ManageUploadAction.DIRECT_NAS);
    });

    it('opens_menu_when_cloud_disabled_and_multiple_connections', 0, () => {
      expect(resolveManageUploadAction(false, 0, 2, 2)).assertEqual(ManageUploadAction.OPEN_MENU);
      expect(resolveManageUploadAction(false, 5, 3, 2)).assertEqual(ManageUploadAction.OPEN_MENU);
    });

    it('opens_menu_when_cloud_available_and_nas_configured', 0, () => {
      expect(resolveManageUploadAction(true, 2, 1, 2)).assertEqual(ManageUploadAction.OPEN_MENU);
      expect(resolveManageUploadAction(true, 0, 1, 2)).assertEqual(ManageUploadAction.OPEN_MENU);
      expect(resolveManageUploadAction(true, 2, 2, 0)).assertEqual(ManageUploadAction.OPEN_MENU);
    });
  });
}
