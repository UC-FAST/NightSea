import { describe, expect, it } from '@ohos/hypium';
import { I18n } from '../main/ets/common/I18n';
import { ContinuationSnapshot, ensureContinuationSnapshotDefaults } from '../main/ets/model/ContinuationSnapshot';
import { Song } from '../main/ets/model/Song';
import {
  PROTOCOL_DLNA,
  PROTOCOL_SMB,
  NasConnection,
  NasError,
  NasErrorKind
} from '../main/ets/model/NasConnection';
import { NasProbeOutcome, nasProbeOutcomeForError } from '../main/ets/service/nas/NasConnectionProbe';
import { ContinuationAuthPromptState } from '../main/ets/viewmodel/ContinuationAuthPromptState';
import {
  buildNasContinuationSong, clampContinuationPosition, fillNasSnapshotFields,
  findNasConnectionForContinuation
} from '../main/ets/viewmodel/controllers/ContinuationNasRules';
import { NasContinuationHost, NasContinuationRestorer } from '../main/ets/viewmodel/controllers/NasContinuationRestorer';

function makeConnection(id: string, protocol: string = 'webdav'): NasConnection {
  const connection: NasConnection = new NasConnection();
  connection.id = id;
  connection.name = `NAS ${id}`;
  connection.protocol = protocol;
  connection.host = 'nas.local';
  connection.port = protocol === PROTOCOL_SMB ? 445 : 80;
  connection.rootPath = protocol === PROTOCOL_SMB ? '/music' : '/';
  connection.username = 'user';
  connection.useTls = false;
  connection.allowSelfSigned = false;
  return connection;
}

function makeDlnaConnection(id: string, udn: string, host: string): NasConnection {
  const connection: NasConnection = makeConnection(id, PROTOCOL_DLNA);
  connection.host = host;
  connection.port = 80;
  connection.rootPath = '/';
  connection.username = '';
  connection.protocolConfig = JSON.stringify({
    udn: udn,
    friendlyName: 'DLNA',
    manufacturer: '',
    modelName: '',
    descriptionUrl: `http://${host}:80/desc.xml`,
    controlUrl: `http://${host}:80/control`,
    serviceType: 'urn:schemas-upnp-org:service:ContentDirectory:1',
    eventUrl: ''
  });
  return connection;
}

function makeOnlineSnapshot(connection: NasConnection, path: string = '/Music/song.flac'): ContinuationSnapshot {
  const snapshot: ContinuationSnapshot = new ContinuationSnapshot();
  snapshot.songId = `nas:${connection.id}:${path}`;
  snapshot.sourcePath = path;
  snapshot.title = 'Song';
  snapshot.artist = 'Artist';
  snapshot.album = 'Album';
  snapshot.durationMs = 200000;
  snapshot.size = 1024;
  snapshot.positionMs = 45000;
  snapshot.playing = true;
  snapshot.playbackSpeed = 1.5;
  snapshot.remoteOnly = true;
  snapshot.onlineOnly = true;
  snapshot.remoteConnectionId = connection.id;
  snapshot.remoteProtocol = connection.protocol;
  snapshot.remoteHost = connection.host;
  snapshot.remotePort = connection.port;
  snapshot.remoteRootPath = connection.rootPath;
  snapshot.remoteUsername = connection.username;
  snapshot.remoteUseTls = connection.useTls;
  return snapshot;
}

class RestorerState {
  initialized: boolean = true;
  connections: NasConnection[] = [];
  refreshedConnections: NasConnection[] = [];
  refreshCalls: number = 0;
  probeOutcomes: NasProbeOutcome[] = [];
  probeCalls: number = 0;
  saveCalls: number = 0;
  saveReturnsUndefined: boolean = false;
  restoreCalls: number = 0;
  restoredSong: Song | undefined = undefined;
  restoredPositionMs: number = -1;
  restoredPlaying: boolean = false;
  restoredSpeed: number = 0;
  notices: string[] = [];
}

class DeferredOutcome {
  promise: Promise<NasProbeOutcome>;
  private resolveFn: (value: NasProbeOutcome) => void = (value: NasProbeOutcome): void => {
  };

  constructor() {
    this.promise = new Promise<NasProbeOutcome>((resolve: (value: NasProbeOutcome) => void): void => {
      this.resolveFn = resolve;
    });
  }

  resolve(value: NasProbeOutcome): void {
    this.resolveFn(value);
  }
}

function makeHost(state: RestorerState): NasContinuationHost {
  const host: NasContinuationHost = {
    isInitialized: (): boolean => state.initialized,
    nasConnections: (): NasConnection[] => state.connections,
    refreshNasBrowseConnections: (): NasConnection[] => {
      state.refreshCalls++;
      state.connections = state.refreshedConnections;
      return state.refreshedConnections;
    },
    probeNasConnection: (connectionId: string): Promise<NasProbeOutcome> => {
      state.probeCalls++;
      if (state.probeOutcomes.length === 0) {
        return Promise.resolve(NasProbeOutcome.OK);
      }
      const next: NasProbeOutcome = state.probeOutcomes[0];
      state.probeOutcomes.splice(0, 1);
      return Promise.resolve(next);
    },
    saveNasCredential: (connection: NasConnection, username: string, password: string):
      Promise<NasConnection | undefined> => {
      state.saveCalls++;
      if (state.saveReturnsUndefined) {
        return Promise.resolve(undefined);
      }
      const updated: NasConnection = new NasConnection();
      updated.id = connection.id;
      updated.name = connection.name;
      updated.protocol = connection.protocol;
      updated.host = connection.host;
      updated.port = connection.port;
      updated.rootPath = connection.rootPath;
      updated.username = username;
      updated.useTls = connection.useTls;
      updated.allowSelfSigned = connection.allowSelfSigned;
      updated.hasPassword = password.length > 0;
      updated.protocolConfig = connection.protocolConfig;
      return Promise.resolve(updated);
    },
    restoreNasPlayback: (song: Song, positionMs: number, playing: boolean, speed: number): void => {
      state.restoreCalls++;
      state.restoredSong = song;
      state.restoredPositionMs = positionMs;
      state.restoredPlaying = playing;
      state.restoredSpeed = speed;
    },
    notify: (message: string): void => {
      state.notices.push(message);
    }
  };
  return host;
}

async function flushAsync(): Promise<void> {
  await Promise.resolve();
  await Promise.resolve();
  await Promise.resolve();
}

export default function continuationNasTest() {
  describe('continuation_nas_rules', () => {
    it('fills_nas_snapshot_fields_from_connection', 0, () => {
      const connection: NasConnection = makeConnection('nas-1');
      const song: Song = new Song();
      song.remoteOnly = true;
      song.sourcePath = '/Music/song.flac';
      const snapshot: ContinuationSnapshot = new ContinuationSnapshot();
      const filled: boolean = fillNasSnapshotFields(snapshot, song, connection);
      expect(filled).assertTrue();
      expect(snapshot.remoteOnly).assertTrue();
      expect(snapshot.onlineOnly).assertTrue();
      expect(snapshot.remoteConnectionId).assertEqual('nas-1');
      expect(snapshot.remoteProtocol).assertEqual('webdav');
      expect(snapshot.remoteHost).assertEqual('nas.local');
      expect(snapshot.remotePort).assertEqual(80);
      expect(snapshot.remoteRootPath).assertEqual('/');
      expect(snapshot.remoteUsername).assertEqual('user');
      expect(snapshot.remoteUseTls).assertFalse();
      expect(snapshot.remoteUdn).assertEqual('');
    });

    it('rejects_self_signed_and_empty_path_snapshot_fields', 0, () => {
      const signed: NasConnection = makeConnection('nas-1');
      signed.useTls = true;
      signed.allowSelfSigned = true;
      const song: Song = new Song();
      song.remoteOnly = true;
      song.sourcePath = '/Music/song.flac';
      const snapshot: ContinuationSnapshot = new ContinuationSnapshot();
      expect(fillNasSnapshotFields(snapshot, song, signed)).assertFalse();
      expect(snapshot.remoteOnly).assertFalse();
      expect(snapshot.onlineOnly).assertFalse();
      const plain: NasConnection = makeConnection('nas-2');
      song.sourcePath = '';
      expect(fillNasSnapshotFields(snapshot, song, plain)).assertFalse();
      song.sourcePath = '/';
      expect(fillNasSnapshotFields(snapshot, song, plain)).assertFalse();
    });

    it('prefers_connection_id_then_endpoint_match', 0, () => {
      const source: NasConnection = makeConnection('nas-source');
      const endpointTwin: NasConnection = makeConnection('nas-twin');
      const snapshot: ContinuationSnapshot = makeOnlineSnapshot(source);
      const byId: NasConnection | undefined =
        findNasConnectionForContinuation([endpointTwin, source], snapshot);
      expect(byId !== undefined && byId.id === 'nas-source').assertTrue();
      snapshot.remoteConnectionId = 'missing-id';
      const byEndpoint: NasConnection | undefined =
        findNasConnectionForContinuation([endpointTwin, source], snapshot);
      expect(byEndpoint !== undefined && byEndpoint.id === 'nas-twin').assertTrue();
      snapshot.remoteProtocol = 'smb';
      expect(findNasConnectionForContinuation([endpointTwin, source], snapshot) === undefined).assertTrue();
    });

    it('ignores_deleted_connections_when_matching', 0, () => {
      const deleted: NasConnection = makeConnection('nas-1');
      deleted.deleted = true;
      const source: NasConnection = makeConnection('nas-1');
      const snapshot: ContinuationSnapshot = makeOnlineSnapshot(source);
      expect(findNasConnectionForContinuation([deleted], snapshot) === undefined).assertTrue();
    });

    it('matches_dlna_by_udn', 0, () => {
      const source: NasConnection = makeDlnaConnection('dlna-1', 'uuid:same-server', '10.0.0.2');
      const targetOnOtherHost: NasConnection =
        makeDlnaConnection('dlna-2', 'uuid:same-server', '192.168.1.9');
      const otherServer: NasConnection = makeDlnaConnection('dlna-3', 'uuid:other', '10.0.0.2');
      const snapshot: ContinuationSnapshot = makeOnlineSnapshot(source, '/oid/oid%3A123');
      snapshot.remoteUdn = 'uuid:same-server';
      snapshot.remoteConnectionId = 'missing';
      const matched: NasConnection | undefined =
        findNasConnectionForContinuation([otherServer, targetOnOtherHost], snapshot);
      expect(matched !== undefined && matched.id === 'dlna-2').assertTrue();
    });

    it('builds_online_song_from_snapshot', 0, () => {
      const source: NasConnection = makeConnection('nas-source');
      const target: NasConnection = makeConnection('nas-target');
      target.name = 'Target NAS';
      const snapshot: ContinuationSnapshot = makeOnlineSnapshot(source);
      const song: Song = buildNasContinuationSong(snapshot, target);
      expect(song.id).assertEqual('nas:nas-target:/Music/song.flac');
      expect(song.remoteOnly).assertTrue();
      expect(song.remoteConnectionId).assertEqual('nas-target');
      expect(song.sourcePath).assertEqual('/Music/song.flac');
      expect(song.folder).assertEqual('/Music');
      expect(song.title).assertEqual('Song');
      expect(song.artist).assertEqual('Artist');
      expect(song.album).assertEqual('Album');
      expect(song.durationMs).assertEqual(200000);
      expect(song.size).assertEqual(1024);
      const untitled: ContinuationSnapshot = makeOnlineSnapshot(source, '/Music/plain.mp3');
      untitled.title = '';
      untitled.artist = '';
      const fallbackSong: Song = buildNasContinuationSong(untitled, target);
      expect(fallbackSong.title).assertEqual('plain.mp3');
      expect(fallbackSong.artist).assertEqual('Target NAS');
    });

    it('clamps_continuation_position', 0, () => {
      expect(clampContinuationPosition(-5, 100000)).assertEqual(0);
      expect(clampContinuationPosition(45000, 100000)).assertEqual(45000);
      expect(clampContinuationPosition(120000, 100000)).assertEqual(0);
      expect(clampContinuationPosition(99500, 100000)).assertEqual(0);
      expect(clampContinuationPosition(45000, 0)).assertEqual(45000);
    });

    it('maps_probe_error_kinds', 0, () => {
      expect(nasProbeOutcomeForError(new NasError(NasErrorKind.AUTH, 'http 401')))
        .assertEqual(NasProbeOutcome.AUTH);
      expect(nasProbeOutcomeForError(new NasError(NasErrorKind.NETWORK, 'offline')))
        .assertEqual(NasProbeOutcome.UNAVAILABLE);
      expect(nasProbeOutcomeForError(new NasError(NasErrorKind.NOT_FOUND, '404')))
        .assertEqual(NasProbeOutcome.UNAVAILABLE);
      expect(nasProbeOutcomeForError(new Error('boom'))).assertEqual(NasProbeOutcome.UNAVAILABLE);
    });

    it('defaults_old_snapshot_nas_fields', 0, () => {
      const snapshot: ContinuationSnapshot =
        JSON.parse('{"schemaVersion":1,"songId":"old","onlineOnly":"yes","remotePort":"x"}'
        ) as ContinuationSnapshot;
      ensureContinuationSnapshotDefaults(snapshot);
      expect(snapshot.onlineOnly).assertFalse();
      expect(snapshot.remoteOnly).assertFalse();
      expect(snapshot.album).assertEqual('');
      expect(snapshot.remoteConnectionId).assertEqual('');
      expect(snapshot.remoteProtocol).assertEqual('');
      expect(snapshot.remoteHost).assertEqual('');
      expect(snapshot.remotePort).assertEqual(0);
      expect(snapshot.remoteRootPath).assertEqual('/');
      expect(snapshot.remoteUsername).assertEqual('');
      expect(snapshot.remoteUseTls).assertFalse();
      expect(snapshot.remoteUdn).assertEqual('');
    });

    it('normalizes_legacy_online_only_and_remote_only_fields', 0, () => {
      const legacy: ContinuationSnapshot =
        JSON.parse('{"schemaVersion":1,"songId":"old","onlineOnly":true}'
        ) as ContinuationSnapshot;
      ensureContinuationSnapshotDefaults(legacy);
      expect(legacy.remoteOnly).assertTrue();
      expect(legacy.onlineOnly).assertTrue();
      expect(legacy.schemaVersion).assertEqual(1);

      const nextOnly: ContinuationSnapshot =
        JSON.parse('{"schemaVersion":1,"songId":"new","remoteOnly":true}'
        ) as ContinuationSnapshot;
      ensureContinuationSnapshotDefaults(nextOnly);
      expect(nextOnly.remoteOnly).assertTrue();
      expect(nextOnly.onlineOnly).assertTrue();

      const conflicts: ContinuationSnapshot =
        JSON.parse('{"schemaVersion":1,"songId":"conflict","remoteOnly":false,"onlineOnly":true}'
        ) as ContinuationSnapshot;
      ensureContinuationSnapshotDefaults(conflicts);
      expect(conflicts.remoteOnly).assertFalse();
      expect(conflicts.onlineOnly).assertFalse();

      const plain: ContinuationSnapshot = new ContinuationSnapshot();
      expect(plain.remoteOnly).assertFalse();
      expect(plain.onlineOnly).assertFalse();
      expect(plain.schemaVersion).assertEqual(1);
    });
  });

  describe('nas_continuation_restorer', () => {
    it('restores_online_song_when_probe_ok', 0, async () => {
      const state: RestorerState = new RestorerState();
      const connection: NasConnection = makeConnection('nas-1');
      state.connections = [connection];
      state.probeOutcomes = [NasProbeOutcome.OK];
      const prompt: ContinuationAuthPromptState = new ContinuationAuthPromptState();
      const restorer: NasContinuationRestorer = new NasContinuationRestorer(makeHost(state), prompt);
      const snapshot: ContinuationSnapshot = makeOnlineSnapshot(connection);
      restorer.apply(snapshot);
      await flushAsync();
      expect(state.probeCalls).assertEqual(1);
      expect(state.restoreCalls).assertEqual(1);
      expect(state.notices.length).assertEqual(0);
      expect(prompt.authPromptVisible).assertFalse();
      expect(state.restoredPositionMs).assertEqual(45000);
      expect(state.restoredPlaying).assertTrue();
      expect(state.restoredSpeed).assertEqual(1.5);
      const restored: Song | undefined = state.restoredSong;
      expect(restored !== undefined && restored.id === 'nas:nas-1:/Music/song.flac').assertTrue();
      expect(restored !== undefined && restored.remoteOnly).assertTrue();
    });

    it('refreshes_connections_when_not_found_initially', 0, async () => {
      const state: RestorerState = new RestorerState();
      const connection: NasConnection = makeConnection('nas-1');
      state.refreshedConnections = [connection];
      const prompt: ContinuationAuthPromptState = new ContinuationAuthPromptState();
      const restorer: NasContinuationRestorer = new NasContinuationRestorer(makeHost(state), prompt);
      restorer.apply(makeOnlineSnapshot(connection));
      await flushAsync();
      expect(state.refreshCalls).assertEqual(1);
      expect(state.restoreCalls).assertEqual(1);
      expect(state.notices.length).assertEqual(0);
    });

    it('notifies_when_connection_missing', 0, async () => {
      const state: RestorerState = new RestorerState();
      const connection: NasConnection = makeConnection('nas-1');
      const prompt: ContinuationAuthPromptState = new ContinuationAuthPromptState();
      const restorer: NasContinuationRestorer = new NasContinuationRestorer(makeHost(state), prompt);
      restorer.apply(makeOnlineSnapshot(connection));
      await flushAsync();
      expect(state.restoreCalls).assertEqual(0);
      expect(state.notices.length).assertEqual(1);
      expect(state.notices[0]).assertEqual(I18n.t('continue_nas_connection_missing'));
    });

    it('notifies_when_probe_unavailable', 0, async () => {
      const state: RestorerState = new RestorerState();
      const connection: NasConnection = makeConnection('nas-1');
      state.connections = [connection];
      state.probeOutcomes = [NasProbeOutcome.UNAVAILABLE];
      const prompt: ContinuationAuthPromptState = new ContinuationAuthPromptState();
      const restorer: NasContinuationRestorer = new NasContinuationRestorer(makeHost(state), prompt);
      restorer.apply(makeOnlineSnapshot(connection));
      await flushAsync();
      expect(state.restoreCalls).assertEqual(0);
      expect(state.notices.length).assertEqual(1);
      expect(state.notices[0]).assertEqual(I18n.t('continue_nas_unavailable'));
    });

    it('notifies_self_signed_connection_without_probe', 0, async () => {
      const state: RestorerState = new RestorerState();
      const connection: NasConnection = makeConnection('nas-1');
      connection.useTls = true;
      connection.allowSelfSigned = true;
      state.connections = [connection];
      const prompt: ContinuationAuthPromptState = new ContinuationAuthPromptState();
      const restorer: NasContinuationRestorer = new NasContinuationRestorer(makeHost(state), prompt);
      restorer.apply(makeOnlineSnapshot(connection));
      await flushAsync();
      expect(state.probeCalls).assertEqual(0);
      expect(state.restoreCalls).assertEqual(0);
      expect(state.notices.length).assertEqual(1);
      expect(state.notices[0]).assertEqual(I18n.t('nas_stream_self_signed_unsupported'));
    });

    it('shows_auth_prompt_on_auth_failure', 0, async () => {
      const state: RestorerState = new RestorerState();
      const connection: NasConnection = makeConnection('nas-1');
      state.connections = [connection];
      state.probeOutcomes = [NasProbeOutcome.AUTH];
      const prompt: ContinuationAuthPromptState = new ContinuationAuthPromptState();
      const restorer: NasContinuationRestorer = new NasContinuationRestorer(makeHost(state), prompt);
      restorer.apply(makeOnlineSnapshot(connection));
      await flushAsync();
      expect(state.restoreCalls).assertEqual(0);
      expect(prompt.authPromptVisible).assertTrue();
      expect(prompt.authPromptUsername).assertEqual('user');
      expect(prompt.authPromptHost).assertEqual('nas.local');
      expect(prompt.authPromptConnectionName).assertEqual('NAS nas-1');
    });

    it('saves_credentials_and_restores_after_auth_prompt', 0, async () => {
      const state: RestorerState = new RestorerState();
      const connection: NasConnection = makeConnection('nas-1');
      state.connections = [connection];
      state.probeOutcomes = [NasProbeOutcome.AUTH, NasProbeOutcome.OK];
      const prompt: ContinuationAuthPromptState = new ContinuationAuthPromptState();
      const restorer: NasContinuationRestorer = new NasContinuationRestorer(makeHost(state), prompt);
      restorer.apply(makeOnlineSnapshot(connection));
      await flushAsync();
      expect(prompt.authPromptVisible).assertTrue();
      const ok: boolean = await prompt.submitAuthPrompt('newuser', 'secret');
      expect(ok).assertTrue();
      expect(state.saveCalls).assertEqual(1);
      expect(state.probeCalls).assertEqual(2);
      expect(state.restoreCalls).assertEqual(1);
      expect(prompt.authPromptVisible).assertFalse();
      expect(prompt.authPromptBusy).assertFalse();
    });

    it('keeps_prompt_open_when_credentials_still_invalid', 0, async () => {
      const state: RestorerState = new RestorerState();
      const connection: NasConnection = makeConnection('nas-1');
      state.connections = [connection];
      state.probeOutcomes = [NasProbeOutcome.AUTH, NasProbeOutcome.AUTH];
      const prompt: ContinuationAuthPromptState = new ContinuationAuthPromptState();
      const restorer: NasContinuationRestorer = new NasContinuationRestorer(makeHost(state), prompt);
      restorer.apply(makeOnlineSnapshot(connection));
      await flushAsync();
      const ok: boolean = await prompt.submitAuthPrompt('newuser', 'wrong');
      expect(ok).assertFalse();
      expect(state.restoreCalls).assertEqual(0);
      expect(prompt.authPromptVisible).assertTrue();
      expect(prompt.authPromptError).assertEqual(I18n.t('nas_auth_failed'));
      expect(prompt.authPromptBusy).assertFalse();
    });

    it('validates_empty_auth_prompt_input', 0, async () => {
      const state: RestorerState = new RestorerState();
      const connection: NasConnection = makeConnection('nas-1');
      state.connections = [connection];
      state.probeOutcomes = [NasProbeOutcome.AUTH];
      const prompt: ContinuationAuthPromptState = new ContinuationAuthPromptState();
      const restorer: NasContinuationRestorer = new NasContinuationRestorer(makeHost(state), prompt);
      restorer.apply(makeOnlineSnapshot(connection));
      await flushAsync();
      const ok: boolean = await prompt.submitAuthPrompt('', '');
      expect(ok).assertFalse();
      expect(state.saveCalls).assertEqual(0);
      expect(prompt.authPromptError).assertEqual(I18n.t('nas_login_required'));
    });

    it('cancel_auth_prompt_clears_pending_restore', 0, async () => {
      const state: RestorerState = new RestorerState();
      const connection: NasConnection = makeConnection('nas-1');
      state.connections = [connection];
      state.probeOutcomes = [NasProbeOutcome.AUTH];
      const prompt: ContinuationAuthPromptState = new ContinuationAuthPromptState();
      const restorer: NasContinuationRestorer = new NasContinuationRestorer(makeHost(state), prompt);
      restorer.apply(makeOnlineSnapshot(connection));
      await flushAsync();
      expect(prompt.authPromptVisible).assertTrue();
      prompt.cancelAuthPrompt();
      expect(prompt.authPromptVisible).assertFalse();
      const ok: boolean = await prompt.submitAuthPrompt('newuser', 'secret');
      expect(ok).assertFalse();
      expect(state.saveCalls).assertEqual(0);
      expect(state.restoreCalls).assertEqual(0);
    });

    it('ignores_stale_probe_after_cancel', 0, async () => {
      const state: RestorerState = new RestorerState();
      const connection: NasConnection = makeConnection('nas-1');
      state.connections = [connection];
      const deferred: DeferredOutcome = new DeferredOutcome();
      const host: NasContinuationHost = makeHost(state);
      host.probeNasConnection = (connectionId: string): Promise<NasProbeOutcome> => deferred.promise;
      const prompt: ContinuationAuthPromptState = new ContinuationAuthPromptState();
      const restorer: NasContinuationRestorer = new NasContinuationRestorer(host, prompt);
      restorer.apply(makeOnlineSnapshot(connection));
      restorer.cancel();
      deferred.resolve(NasProbeOutcome.OK);
      await flushAsync();
      expect(state.restoreCalls).assertEqual(0);
      expect(prompt.authPromptVisible).assertFalse();
      expect(state.notices.length).assertEqual(0);
    });
  });
}
