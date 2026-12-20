import { describe, expect, it } from '@ohos/hypium';
import { CloudAudioActionResult } from '../main/ets/model/CloudAudioActionResult';
import { CloudBadgeUiState } from '../main/ets/model/CloudBadgeUiState';
import { Song } from '../main/ets/model/Song';
import {
  UploadActionController,
  UploadActionHost
} from '../main/ets/pages/index/UploadActionController';

class RecordingUploadHost implements UploadActionHost {
  songs: Map<string, Song> = new Map<string, Song>();
  badge: CloudBadgeUiState = new CloudBadgeUiState();
  selectedIds: string[] = [];
  exitSelectionCount: number = 0;
  closeSheetCount: number = 0;
  cloudUploads: string[][] = [];
  nasUploads: string[][] = [];
  nasConnections: string[] = [];
  toasts: string[] = [];
  cloudResult: CloudAudioActionResult = CloudAudioActionResult.SUCCESS;
  cloudReject: boolean = false;

  constructor() {
    this.badge.songStatusReady = true;
  }

  getSong(id: string): Song | undefined {
    return this.songs.get(id);
  }

  getCloudBadge(): CloudBadgeUiState {
    return this.badge;
  }

  getSelectedIds(): string[] {
    return this.selectedIds;
  }

  exitSelection(): void {
    this.exitSelectionCount++;
  }

  closeActionSheet(): void {
    this.closeSheetCount++;
  }

  uploadSongsToCloud(ids: string[]): Promise<CloudAudioActionResult> {
    this.cloudUploads.push(ids.slice());
    if (this.cloudReject) {
      return Promise.reject(new Error('upload failed'));
    }
    return Promise.resolve(this.cloudResult);
  }

  openNasUpload(ids: string[], connectionId: string): void {
    this.nasUploads.push(ids.slice());
    this.nasConnections.push(connectionId);
  }

  toast(message: string, duration: number): void {
    this.toasts.push(message);
  }
}

function makeSong(id: string, filePath: string): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = id;
  song.filePath = filePath;
  return song;
}

function setupHost(): RecordingUploadHost {
  const host: RecordingUploadHost = new RecordingUploadHost();
  host.songs.set('local-a', makeSong('local-a', '/data/a.mp3'));
  host.songs.set('local-b', makeSong('local-b', '/data/b.mp3'));
  const cloud: Song = makeSong('cloud', '/data/cloud.mp3');
  cloud.cloudOnly = true;
  host.songs.set('cloud', cloud);
  const online: Song = makeSong('online', '/data/online.mp3');
  online.remoteOnly = true;
  host.songs.set('online', online);
  return host;
}

export default function uploadActionControllerTest() {
  describe('upload_action_controller', () => {
    it('uploads_filtered_selection_to_cloud_and_exits_selection', 0, async () => {
      const host: RecordingUploadHost = setupHost();
      host.selectedIds = ['local-b', 'cloud', 'local-a'];
      host.cloudResult = CloudAudioActionResult.SUCCESS;
      const controller: UploadActionController = new UploadActionController(host);
      await controller.uploadCloudForSelection();
      expect(host.exitSelectionCount).assertEqual(1);
      expect(host.closeSheetCount).assertEqual(0);
      expect(host.cloudUploads.length).assertEqual(1);
      expect(host.cloudUploads[0].length).assertEqual(2);
      expect(host.cloudUploads[0][0]).assertEqual('local-b');
      expect(host.cloudUploads[0][1]).assertEqual('local-a');
      expect(host.toasts[0]).assertEqual('cloud_audio_upload_done');
    });

    it('toasts_when_cloud_selection_has_no_local_song', 0, async () => {
      const host: RecordingUploadHost = setupHost();
      host.selectedIds = ['cloud'];
      const controller: UploadActionController = new UploadActionController(host);
      await controller.uploadCloudForSelection();
      expect(host.exitSelectionCount).assertEqual(1);
      expect(host.cloudUploads.length).assertEqual(0);
      expect(host.toasts[0]).assertEqual('cloud_audio_upload_no_local');
    });

    it('toasts_upload_failed_when_cloud_upload_rejects', 0, async () => {
      const host: RecordingUploadHost = setupHost();
      host.selectedIds = ['local-a'];
      host.cloudReject = true;
      const controller: UploadActionController = new UploadActionController(host);
      await controller.uploadCloudForSelection();
      expect(host.cloudUploads.length).assertEqual(1);
      expect(host.toasts[0]).assertEqual('cloud_audio_upload_failed');
    });

    it('uploads_single_song_to_cloud_and_closes_action_sheet', 0, async () => {
      const host: RecordingUploadHost = setupHost();
      const controller: UploadActionController = new UploadActionController(host);
      await controller.uploadCloudForSong('local-a');
      expect(host.closeSheetCount).assertEqual(1);
      expect(host.exitSelectionCount).assertEqual(0);
      expect(host.cloudUploads.length).assertEqual(1);
      expect(host.cloudUploads[0][0]).assertEqual('local-a');
    });

    it('uploads_filtered_selection_to_nas_and_exits_selection', 0, () => {
      const host: RecordingUploadHost = setupHost();
      host.selectedIds = ['online', 'local-a'];
      const controller: UploadActionController = new UploadActionController(host);
      controller.uploadNasForSelection('nas-1');
      expect(host.exitSelectionCount).assertEqual(1);
      expect(host.closeSheetCount).assertEqual(0);
      expect(host.nasUploads.length).assertEqual(1);
      expect(host.nasUploads[0].length).assertEqual(1);
      expect(host.nasUploads[0][0]).assertEqual('local-a');
      expect(host.nasConnections[0]).assertEqual('nas-1');
    });

    it('toasts_when_nas_selection_has_no_local_song', 0, () => {
      const host: RecordingUploadHost = setupHost();
      host.selectedIds = ['online'];
      const controller: UploadActionController = new UploadActionController(host);
      controller.uploadNasForSelection('');
      expect(host.exitSelectionCount).assertEqual(1);
      expect(host.nasUploads.length).assertEqual(0);
      expect(host.toasts[0]).assertEqual('nas_upload_no_local');
    });

    it('uploads_single_song_to_nas_without_closing_action_sheet_first', 0, () => {
      const host: RecordingUploadHost = setupHost();
      const controller: UploadActionController = new UploadActionController(host);
      controller.uploadNasForSong('local-b', 'nas-2');
      expect(host.closeSheetCount).assertEqual(0);
      expect(host.exitSelectionCount).assertEqual(0);
      expect(host.nasUploads.length).assertEqual(1);
      expect(host.nasUploads[0][0]).assertEqual('local-b');
      expect(host.nasConnections[0]).assertEqual('nas-2');
    });

    it('closes_action_sheet_when_single_song_nas_upload_has_no_local_song', 0, () => {
      const host: RecordingUploadHost = setupHost();
      const controller: UploadActionController = new UploadActionController(host);
      controller.uploadNasForSong('online', '');
      expect(host.closeSheetCount).assertEqual(1);
      expect(host.exitSelectionCount).assertEqual(0);
      expect(host.nasUploads.length).assertEqual(0);
      expect(host.toasts[0]).assertEqual('nas_upload_no_local');
    });

    it('routes_target_menu_actions_by_song_id_source', 0, async () => {
      const host: RecordingUploadHost = setupHost();
      host.selectedIds = ['local-a'];
      const controller: UploadActionController = new UploadActionController(host);
      await controller.uploadMenuCloud('');
      expect(host.exitSelectionCount).assertEqual(1);
      expect(host.closeSheetCount).assertEqual(0);
      expect(host.cloudUploads[0][0]).assertEqual('local-a');

      await controller.uploadMenuCloud('local-b');
      expect(host.closeSheetCount).assertEqual(1);
      expect(host.cloudUploads[1][0]).assertEqual('local-b');

      host.selectedIds = ['local-b'];
      controller.uploadMenuNas('', 'nas-selection');
      expect(host.exitSelectionCount).assertEqual(2);
      expect(host.nasUploads[0][0]).assertEqual('local-b');
      expect(host.nasConnections[0]).assertEqual('nas-selection');

      controller.uploadMenuNas('local-a', 'nas-song');
      expect(host.closeSheetCount).assertEqual(1);
      expect(host.nasUploads[1][0]).assertEqual('local-a');
      expect(host.nasConnections[1]).assertEqual('nas-song');
    });
  });
}
