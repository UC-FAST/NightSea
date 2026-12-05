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
      session.show(SheetKind.SPEED);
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
