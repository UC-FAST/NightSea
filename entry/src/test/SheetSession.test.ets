import { describe, expect, it } from '@ohos/hypium';
import { LyricsSubmenu, SheetKind } from '../main/ets/common/library/LibraryTypes';
import {
  SheetDismissResult, SheetSession
} from '../main/ets/pages/index/sheets/SheetSession';

export default function sheetSessionTest() {
  describe('sheet_session', () => {
    it('opens_immediately_when_closed', 0, () => {
      const session: SheetSession = new SheetSession();
      let opened: number = 0;
      session.requestOpen(() => {
        opened++;
        session.show(SheetKind.SORT);
      });
      expect(opened).assertEqual(1);
      expect(session.active).assertEqual(SheetKind.SORT);
      expect(session.isDismissing()).assertFalse();
    });

    it('queues_open_until_dismiss_finishes', 0, () => {
      const session: SheetSession = new SheetSession();
      session.show(SheetKind.SONG_ACTIONS);
      session.close();
      expect(session.active).assertEqual(SheetKind.NONE);
      expect(session.isDismissing()).assertTrue();

      let opened: number = 0;
      session.requestOpen(() => {
        opened++;
        session.show(SheetKind.SETTINGS);
      });
      expect(opened).assertEqual(0);
      expect(session.active).assertEqual(SheetKind.NONE);

      const result: SheetDismissResult = session.finishDismiss();
      expect(result.closedKind).assertEqual(SheetKind.SONG_ACTIONS);
      expect(session.isDismissing()).assertFalse();
      const reopen: (() => void) | undefined = result.reopenAction;
      expect(reopen !== undefined).assertTrue();
      if (reopen === undefined) {
        return;
      }
      reopen();
      expect(opened).assertEqual(1);
      expect(session.active).assertEqual(SheetKind.SETTINGS);
    });

    it('gesture_dismiss_queues_open_until_disappear', 0, () => {
      const session: SheetSession = new SheetSession();
      session.show(SheetKind.SETTINGS);
      session.beginDismiss();
      expect(session.active).assertEqual(SheetKind.SETTINGS);
      expect(session.isDismissing()).assertTrue();

      let opened: number = 0;
      session.requestOpen(() => {
        opened++;
        session.show(SheetKind.IMPORT);
      });
      expect(opened).assertEqual(0);

      const result: SheetDismissResult = session.finishDismiss();
      expect(result.closedKind).assertEqual(SheetKind.SETTINGS);
      expect(session.active).assertEqual(SheetKind.NONE);
      const reopen: (() => void) | undefined = result.reopenAction;
      expect(reopen !== undefined).assertTrue();
      if (reopen === undefined) {
        return;
      }
      reopen();
      expect(opened).assertEqual(1);
      expect(session.active).assertEqual(SheetKind.IMPORT);
    });

    it('ignores_show_while_dismissing', 0, () => {
      const session: SheetSession = new SheetSession();
      session.show(SheetKind.QUEUE);
      session.beginDismiss();
      session.show(SheetKind.PLAYLIST_SORT);
      expect(session.active).assertEqual(SheetKind.QUEUE);
      session.finishDismiss();
      expect(session.active).assertEqual(SheetKind.NONE);
    });

    it('close_then_open_replays_after_dismiss', 0, () => {
      const session: SheetSession = new SheetSession();
      session.show(SheetKind.IMPORT);
      let opened: number = 0;
      session.closeThenOpen(() => {
        opened++;
        session.show(SheetKind.SETTINGS);
      });
      expect(opened).assertEqual(0);
      const result: SheetDismissResult = session.finishDismiss();
      expect(result.closedKind).assertEqual(SheetKind.IMPORT);
      const reopen: (() => void) | undefined = result.reopenAction;
      expect(reopen !== undefined).assertTrue();
      if (reopen === undefined) {
        return;
      }
      reopen();
      expect(opened).assertEqual(1);
      expect(session.active).assertEqual(SheetKind.SETTINGS);
    });

    it('replaces_song_actions_with_nas_upload_in_place', 0, () => {
      const session: SheetSession = new SheetSession();
      session.show(SheetKind.SONG_ACTIONS, SheetKind.NONE);
      let opened: number = 0;
      session.requestOpen(() => {
        opened++;
        session.show(SheetKind.NAS_UPLOAD, SheetKind.NONE);
      });
      expect(opened).assertEqual(1);
      expect(session.active).assertEqual(SheetKind.NAS_UPLOAD);
      expect(session.isDismissing()).assertFalse();
      session.close();
      const result: SheetDismissResult = session.finishDismiss();
      expect(result.closedKind).assertEqual(SheetKind.NAS_UPLOAD);
    });

    it('returns_from_nas_upload_root_to_upload_targets', 0, () => {
      const session: SheetSession = new SheetSession();
      session.uploadTargetSongId = 'song-1';
      session.uploadTargetCloudEnabled = true;
      session.uploadTargetNasEnabled = true;
      session.uploadSongIds = ['song-1'];
      session.uploadTargetConnectionId = 'nas-1';
      session.show(SheetKind.UPLOAD_TARGET, SheetKind.NONE);
      session.show(SheetKind.NAS_UPLOAD, SheetKind.UPLOAD_TARGET);
      expect(session.parent).assertEqual(SheetKind.UPLOAD_TARGET);

      session.backToUploadTargets();
      expect(session.active).assertEqual(SheetKind.UPLOAD_TARGET);
      expect(session.parent).assertEqual(SheetKind.NONE);
      expect(session.uploadSongIds.length).assertEqual(0);
      expect(session.uploadTargetConnectionId).assertEqual('');
      expect(session.uploadTargetSongId).assertEqual('song-1');
      expect(session.uploadTargetCloudEnabled).assertTrue();
      expect(session.uploadTargetNasEnabled).assertTrue();

      const unrelated: SheetSession = new SheetSession();
      unrelated.show(SheetKind.NAS_UPLOAD, SheetKind.NONE);
      unrelated.backToUploadTargets();
      expect(unrelated.active).assertEqual(SheetKind.NAS_UPLOAD);
      expect(unrelated.parent).assertEqual(SheetKind.NONE);
    });

    it('clears_transient_state_after_dismiss', 0, () => {
      const session: SheetSession = new SheetSession();
      session.show(SheetKind.SONG_INFO, SheetKind.SONG_ACTIONS);
      session.lyricsMenu = true;
      session.lyricsSubmenu = LyricsSubmenu.SOURCES;
      session.actionPlaylistId = 'playlist';
      session.lyricsApplyUri = 'file://song.lrc';
      session.lyricsApplyFileName = 'song.lrc';
      session.close();
      session.finishDismiss();
      session.clearAfterDismiss();
      expect(session.active).assertEqual(SheetKind.NONE);
      expect(session.parent).assertEqual(SheetKind.NONE);
      expect(session.lyricsMenu).assertFalse();
      expect(session.actionPlaylistId).assertEqual('');
      expect(session.lyricsApplyUri).assertEqual('');
      expect(session.lyricsApplyFileName).assertEqual('');
      expect(session.isDismissing()).assertFalse();
    });
  });
}
