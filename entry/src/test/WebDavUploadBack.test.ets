import { describe, expect, it } from '@ohos/hypium';
import { common } from '@kit.AbilityKit';
import { WebDavConnection } from '../main/ets/model/WebDavConnection';
import { Song } from '../main/ets/model/Song';
import {
  WebDavUploadController,
  WebDavUploadHost,
  WebDavUploadPhase,
  WebDavUploadView
} from '../main/ets/service/webdav/WebDavUploadController';

function makeConnection(id: string): WebDavConnection {
  const connection: WebDavConnection = new WebDavConnection();
  connection.id = id;
  connection.name = id;
  return connection;
}

function makeController(): WebDavUploadController {
  const host: WebDavUploadHost = {
    getContext: (): common.UIAbilityContext | undefined => undefined,
    ensureNotificationPermission: (): Promise<boolean> => Promise.resolve(false),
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
  return new WebDavUploadController(host);
}

function prepareBrowse(controller: WebDavUploadController, connections: WebDavConnection[]): void {
  controller.connections = connections;
  controller.phase = WebDavUploadPhase.IDLE;
  controller.view = WebDavUploadView.BROWSE;
  controller.currentPath = '/';
}

export default function webDavUploadBackTest() {
  describe('web_dav_upload_back', () => {
    it('exits_on_single_connection_root_back', 0, () => {
      const controller: WebDavUploadController = makeController();
      prepareBrowse(controller, [makeConnection('only')]);
      expect(controller.handleBack()).assertFalse();
      expect(controller.view).assertEqual(WebDavUploadView.BROWSE);
    });

    it('returns_to_connections_on_multi_connection_root_back', 0, () => {
      const controller: WebDavUploadController = makeController();
      prepareBrowse(controller, [makeConnection('a'), makeConnection('b')]);
      expect(controller.handleBack()).assertTrue();
      expect(controller.view).assertEqual(WebDavUploadView.CONNECTIONS);
    });

    it('keeps_uploading_when_panel_released', 0, () => {
      const controller: WebDavUploadController = makeController();
      prepareBrowse(controller, [makeConnection('only')]);
      controller.phase = WebDavUploadPhase.UPLOADING;
      controller.releasePanel();
      expect(controller.isUploading()).assertTrue();
      expect(controller.phase).assertEqual(WebDavUploadPhase.UPLOADING);
      expect(controller.view).assertEqual(WebDavUploadView.BROWSE);
    });

    it('preflight_returns_true_without_context', 0, async () => {
      const controller: WebDavUploadController = makeController();
      const ready: boolean = await controller.preflightTarget([new Song()], 'missing');
      expect(ready).assertTrue();
      expect(controller.authPromptVisible).assertFalse();
    });

    it('preserves_session_when_auth_prompt_visible_on_panel_release', 0, () => {
      const controller: WebDavUploadController = makeController();
      prepareBrowse(controller, [makeConnection('only')]);
      controller.authPromptVisible = true;
      controller.releasePanel();
      expect(controller.authPromptVisible).assertTrue();
      expect(controller.connections.length).assertEqual(1);
      expect(controller.view).assertEqual(WebDavUploadView.BROWSE);
    });

    it('resets_session_when_idle_panel_released', 0, () => {
      const controller: WebDavUploadController = makeController();
      prepareBrowse(controller, [makeConnection('only')]);
      expect(controller.isUploading()).assertFalse();
      controller.releasePanel();
      expect(controller.phase).assertEqual(WebDavUploadPhase.IDLE);
    });

    it('exits_from_connections_and_busy_states', 0, () => {
      const single: WebDavUploadController = makeController();
      single.connections = [makeConnection('only')];
      single.view = WebDavUploadView.CONNECTIONS;
      single.phase = WebDavUploadPhase.IDLE;
      expect(single.handleBack()).assertFalse();

      const multiple: WebDavUploadController = makeController();
      multiple.connections = [makeConnection('a'), makeConnection('b')];
      multiple.view = WebDavUploadView.CONNECTIONS;
      multiple.phase = WebDavUploadPhase.IDLE;
      expect(multiple.handleBack()).assertFalse();

      const uploading: WebDavUploadController = makeController();
      prepareBrowse(uploading, [makeConnection('only')]);
      uploading.phase = WebDavUploadPhase.UPLOADING;
      expect(uploading.handleBack()).assertFalse();
      expect(uploading.view).assertEqual(WebDavUploadView.BROWSE);
    });
  });
}
