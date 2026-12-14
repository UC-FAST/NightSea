import { UIContext } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { noteFailure } from '../../common/SafeTask';
import { I18n } from '../../common/I18n';
import { Theme } from '../../common/Theme';
import { TimerBag } from '../../common/TimerBag';
import { TOAST_DEFAULT_MS, TOAST_NORMAL_MS } from '../../common/Timing';
import { LibraryView, SongGroup } from '../../common/library/LibraryTypes';
import { Song } from '../../model/Song';
import { WebDavConnection, WebDavEntry } from '../../model/WebDavConnection';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../viewmodel/LibrarySelection';
import { LibraryViewState } from '../../viewmodel/LibraryViewState';
import { NasLibraryAdapter } from './NasLibraryAdapter';
import { IndexScrollController } from './IndexScrollController';
import { IndexTabsController } from './IndexTabsController';
import { managesConnections } from './IndexViewQueries';

export interface IndexManageHost {
  getUIContext: () => UIContext;
  toast: (message: string, duration: number) => void;
  syncSources: () => void;
  syncVisibleItemStates: () => void;
  ensureGroupDetailValid: () => void;
  refreshBlockedSources: () => void;
}

/**
 * Index 的管理模式：进入/退出（含滚动位置保存与恢复）、长按进入、批量移出歌单、
 * NAS 下载/删除连接，以及屏蔽相关确认框。
 */
export class IndexManageController {
  private manageSavedScroller: Scroller | null = null;
  private manageSavedFirst: number = 0;
  private manageSavedOffsetY: number = 0;
  private manageSavedAtTop: boolean = true;
  private manageSavedSearchText: string = '';
  private readonly vm: PlayerViewModel;
  private readonly state: LibraryViewState;
  private readonly selection: LibrarySelection;
  private readonly nasAdapter: NasLibraryAdapter;
  private readonly scroll: IndexScrollController;
  private readonly tabs: IndexTabsController;
  private readonly delayedUiTasks: TimerBag;
  private readonly host: IndexManageHost;

  constructor(vm: PlayerViewModel, state: LibraryViewState, selection: LibrarySelection,
    nasAdapter: NasLibraryAdapter, scroll: IndexScrollController, tabs: IndexTabsController,
    delayedUiTasks: TimerBag, host: IndexManageHost) {
    this.vm = vm;
    this.state = state;
    this.selection = selection;
    this.nasAdapter = nasAdapter;
    this.scroll = scroll;
    this.tabs = tabs;
    this.delayedUiTasks = delayedUiTasks;
    this.host = host;
  }

  enterManage(): void {
    if (this.selection.manageMode) {
      return;
    }
    this.saveManageScroll();
    this.host.getUIContext().getFocusController().clearFocus();
    this.selection.enter();
    const scroller: Scroller | null = this.manageSavedScroller;
    if (scroller !== null && this.manageSavedAtTop) {
      this.delayedUiTasks.schedule(() => {
        try {
          scroller.scrollEdge(Edge.Top);
        } catch (err) { // silent-ok: 进入管理态回顶失败时保持原位置
        }
      }, 0);
    }
  }

  /** 管理页出现时立即回顶，退出时恢复到进入前的位置。 */
  private saveManageScroll(): void {
    const scroller: Scroller = this.scroll.activeListScroller();
    this.manageSavedScroller = scroller;
    this.manageSavedFirst = this.scroll.activeListFirstIndex();
    try {
      this.manageSavedOffsetY = scroller.currentOffset().yOffset;
    } catch (err) {
      this.manageSavedOffsetY = 0;
    }
    this.manageSavedAtTop = this.manageSavedFirst <= 0 && this.manageSavedOffsetY <= 0.5;
    this.manageSavedSearchText = this.state.appliedSearchText;
  }

  private restoreManageScroll(): void {
    const scroller: Scroller | null = this.manageSavedScroller;
    if (scroller === null) {
      return;
    }
    const savedSearch: string = this.manageSavedSearchText;
    this.manageSavedSearchText = '';
    if (this.state.appliedSearchText !== savedSearch) {
      this.manageSavedScroller = null;
      return;
    }
    const first: number = this.manageSavedFirst;
    const offsetY: number = this.manageSavedOffsetY;
    const atTop: boolean = this.manageSavedAtTop;
    this.manageSavedScroller = null;
    this.delayedUiTasks.schedule(() => {
      try {
        if (atTop) {
          scroller.scrollEdge(Edge.Top);
        } else {
          scroller.scrollTo({ xOffset: 0, yOffset: offsetY, animation: false });
        }
      } catch (err) {
        try {
          scroller.scrollToIndex(first, false, ScrollAlign.START);
        } catch (err2) { // silent-ok: 恢复管理前位置失败时放弃回滚
        }
      }
    }, 0);
  }

  /** 排序会改变列表顺序，退出管理时不再恢复进入前的旧滚动位置。 */
  forgetManageScroll(): void {
    this.manageSavedScroller = null;
  }

  exitManage(): void {
    this.selection.exit();
    this.restoreManageScroll();
  }

  enterManageFromGroup(group: SongGroup): void {
    if (!managesConnections(this.state)) {
      return;
    }
    if (this.selection.manageMode) {
      this.selection.toggle(group.key);
      return;
    }
    this.enterManage();
    this.selection.toggle(group.key);
  }

  /** 长按歌曲进入管理模式，并选中该歌曲。*/
  enterManageFromSong(song: Song): void {
    if (this.state.viewMode === LibraryView.NAS && this.nasAdapter.isDirectorySong(song)) {
      return;
    }
    if (this.selection.manageMode) {
      this.selection.toggle(song.id);
      return;
    }
    this.enterManage();
    this.selection.toggle(song.id);
  }

  /** 管理模式：把选中歌曲从当前歌单移出，不删除本地文件。*/
  removeSelectedFromPlaylist(): void {
    if (this.selection.selectedIds.length === 0) {
      return;
    }
    const ids: string[] = this.selection.selectedIds.slice();
    const removed: number = this.vm.playlistManager.removeSongsFromPlaylist(this.state.selectedPlaylistId, ids);
    this.exitManage();
    if (removed > 0) {
      this.host.toast(I18n.t('applied_changes', I18n.t('applied_removed', removed)), TOAST_NORMAL_MS);
    }
  }

  // ---------------- NAS ----------------

  nasConnectionIds(): string[] {
    const groups: SongGroup[] = this.nasAdapter.connectionGroups(
      this.vm.nasImporter.connections, this.state.appliedSearchText,
      this.state.groupSortAscending[LibraryView.NAS]);
    const ids: string[] = [];
    for (let i = 0; i < groups.length; i++) {
      ids.push(groups[i].key);
    }
    return ids;
  }

  downloadSelectedNasEntries(): void {
    this.downloadNasEntries(this.nasAdapter.entriesForSelectedIds(this.selection.selectedIds), true);
  }

  downloadNasSong(song: Song): void {
    const entry: WebDavEntry | undefined = this.nasAdapter.entryForSong(song);
    if (entry === undefined || entry.isDirectory) {
      this.host.toast(I18n.t('webdav_import_failed'), TOAST_DEFAULT_MS);
      return;
    }
    this.downloadNasEntries([entry], false);
  }

  private downloadNasEntries(entries: WebDavEntry[], exitManage: boolean): void {
    if (entries.length === 0) {
      return;
    }
    if (exitManage) {
      this.selection.exit();
    }
    this.vm.nasImporter.downloadEntries(entries).catch((err: BusinessError) => {
      noteFailure('Index', 'downloadNasEntries', err);
    });
  }

  async deleteNasConnections(ids: string[]): Promise<void> {
    const targets: WebDavConnection[] = [];
    for (let i = 0; i < ids.length; i++) {
      for (let j = 0; j < this.vm.nasImporter.connections.length; j++) {
        const connection: WebDavConnection = this.vm.nasImporter.connections[j];
        if (connection.id === ids[i]) {
          targets.push(connection);
          break;
        }
      }
    }
    this.tabs.setNasConnectionsChanging(true);
    try {
      for (let i = 0; i < targets.length; i++) {
        try {
          await this.vm.nasImporter.deleteConnection(targets[i]);
        } catch (err) {
          noteFailure('Index', 'deleteNasConnection', err);
        }
      }
    } finally {
      this.tabs.setNasConnectionsChanging(false);
    }
    this.tabs.refreshNasTabsAfterConnectionsChanged();
    this.host.ensureGroupDetailValid();
    this.host.syncSources();
    this.host.syncVisibleItemStates();
  }

  // ---------------- 屏蔽确认 ----------------

  confirmUnblockAll(): void {
    const count: number = this.vm.blocklist.blockedSongs().length;
    if (count === 0) {
      return;
    }
    this.host.getUIContext().showAlertDialog({
      title: I18n.t('restore_all'),
      message: I18n.t('restore_all_confirm_message', count),
      autoCancel: true,
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('restore_all'),
        fontColor: Theme.DANGER,
        action: () => {
          this.vm.blocklist.unblockAll();
        }
      }
    });
  }

  confirmBlockSong(song: Song): void {
    this.host.getUIContext().showAlertDialog({
      title: I18n.t('block_song_title'),
      message: I18n.t('block_song_message', I18n.displaySongTitle(song.title)),
      autoCancel: true,
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('block'),
        fontColor: Theme.DANGER,
        action: () => {
          const changed: boolean = this.vm.blocklist.blockSong(song.id);
          this.host.refreshBlockedSources();
          this.host.ensureGroupDetailValid();
          this.host.toast(changed ? I18n.t('blocked_song') : I18n.t('already_blocked'), TOAST_NORMAL_MS);
        }
      }
    });
  }
}
