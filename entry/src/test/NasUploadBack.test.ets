import { describe, expect, it } from '@ohos/hypium';
import { common } from '@kit.AbilityKit';
import { NasConnection } from '../main/ets/model/NasConnection';
import { Song } from '../main/ets/model/Song';
import {
  NasUploadController,
  NasUploadHost,
  NasUploadPhase,
  NasUploadView
} from '../main/ets/service/nas/NasUploadController';

function makeConnection(id: string): NasConnection {
  const connection: NasConnection = new NasConnection();
  connection.id = id;
  connection.name = id;
  return connection;
}

function makeController(): NasUploadController {
  const host: NasUploadHost = {
    getContext: (): common.UIAbilityContext | undefined => undefined,
    requestNotificationPermission: (): Promise<boolean> => Promise.resolve(false),
    showToast: (message: string, durationMs?: number): void => {
    },
    getSongs: () => [],
    onUploadFinished: (connectionId: string, remotePath: string, succeeded: number,
      failed: number, cancelled: boolean): void => {
    },
    dismissUploadPanel: (): void => {
    },
    showUploadPanel: (songIds: Song[], connectionId: string): void => {
    }
  };
  return new NasUploadController(host);
}

function prepareBrowse(controller: NasUploadController, connections: NasConnection[]): void {
  controller.connections = connections;
  controller.phase = NasUploadPhase.IDLE;
  controller.view = NasUploadView.BROWSE;
  controller.currentPath = '/';
}

export default function nasUploadBackTest() {
  describe('nas_upload_back', () => {
    it('exits_on_single_connection_root_back', 0, () => {
      const controller: NasUploadController = makeController();
      prepareBrowse(controller, [makeConnection('only')]);
      expect(controller.handleBack()).assertFalse();
      expect(controller.view).assertEqual(NasUploadView.BROWSE);
    });

    it('returns_to_connections_on_multi_connection_root_back', 0, () => {
      const controller: NasUploadController = makeController();
      prepareBrowse(controller, [makeConnection('a'), makeConnection('b')]);
      expect(controller.handleBack()).assertTrue();
      expect(controller.view).assertEqual(NasUploadView.CONNECTIONS);
    });

    it('keeps_uploading_when_panel_released', 0, () => {
      const controller: NasUploadController = makeController();
      prepareBrowse(controller, [makeConnection('only')]);
      controller.phase = NasUploadPhase.UPLOADING;
      controller.releasePanel();
      expect(controller.isUploading()).assertTrue();
      expect(controller.phase).assertEqual(NasUploadPhase.UPLOADING);
      expect(controller.view).assertEqual(NasUploadView.BROWSE);
    });

    it('preflight_returns_true_without_context', 0, async () => {
      const controller: NasUploadController = makeController();
      const ready: boolean = await controller.preflightTarget([new Song()], 'missing');
      expect(ready).assertTrue();
      expect(controller.authPromptVisible).assertFalse();
    });

    it('preserves_session_when_auth_prompt_visible_on_panel_release', 0, () => {
      const controller: NasUploadController = makeController();
      prepareBrowse(controller, [makeConnection('only')]);
      controller.authPromptVisible = true;
      controller.releasePanel();
      expect(controller.authPromptVisible).assertTrue();
      expect(controller.connections.length).assertEqual(1);
      expect(controller.view).assertEqual(NasUploadView.BROWSE);
    });

    it('resets_session_when_idle_panel_released', 0, () => {
      const controller: NasUploadController = makeController();
      prepareBrowse(controller, [makeConnection('only')]);
      expect(controller.isUploading()).assertFalse();
      controller.releasePanel();
      expect(controller.phase).assertEqual(NasUploadPhase.IDLE);
    });

    it('exits_from_connections_and_busy_states', 0, () => {
      const single: NasUploadController = makeController();
      single.connections = [makeConnection('only')];
      single.view = NasUploadView.CONNECTIONS;
      single.phase = NasUploadPhase.IDLE;
      expect(single.handleBack()).assertFalse();

      const multiple: NasUploadController = makeController();
      multiple.connections = [makeConnection('a'), makeConnection('b')];
      multiple.view = NasUploadView.CONNECTIONS;
      multiple.phase = NasUploadPhase.IDLE;
      expect(multiple.handleBack()).assertFalse();

      const uploading: NasUploadController = makeController();
      prepareBrowse(uploading, [makeConnection('only')]);
      uploading.phase = NasUploadPhase.UPLOADING;
      expect(uploading.handleBack()).assertFalse();
      expect(uploading.view).assertEqual(NasUploadView.BROWSE);
    });
  });
}
