import { describe, expect, it } from '@ohos/hypium';
import {
  DEFAULT_SMB_PORT,
  defaultConnectionPort,
  isValidNasConnection,
  normalizeNasConnection,
  PROTOCOL_DLNA,
  PROTOCOL_SMB,
  NasConnection,
  NasError,
  NasErrorKind
} from '../main/ets/model/NasConnection';
import {
  SmbRawEntry,
  SmbRootTarget,
  isSmbAbiSupported,
  isSmbSessionRetryableError,
  isValidSmbRootPath,
  smbEntriesFromNative,
  smbErrorKindForNativeCode,
  smbRemotePath,
  smbRootTarget
} from '../main/ets/common/SmbRules';
import { nasStableFileKey } from '../main/ets/common/NasDedup';
import { nasConnectionSubtitle } from '../main/ets/common/NasPath';
import { isNasUploadConnection } from '../main/ets/service/nas/NasUploadRules';
import { nasErrorToastKey } from '../main/ets/service/nas/NasErrorMapping';

function makeSmbConnection(host: string, port: number, rootPath: string,
  username: string = 'music'): NasConnection {
  const connection: NasConnection = new NasConnection();
  connection.id = 'smb-1';
  connection.name = 'SMB NAS';
  connection.protocol = PROTOCOL_SMB;
  connection.host = host;
  connection.port = port;
  connection.rootPath = rootPath;
  connection.username = username;
  return connection;
}

function rawEntry(name: string, isDirectory: boolean, size: number = 0,
  modifiedAtSec: number = 0): SmbRawEntry {
  const entry: SmbRawEntry = new SmbRawEntry();
  entry.name = name;
  entry.isDirectory = isDirectory;
  entry.size = size;
  entry.modifiedAtSec = modifiedAtSec;
  return entry;
}

export default function smbRulesTest() {
  describe('smb_rules', () => {
    it('normalizes_smb_protocol_port_and_flags', 0, () => {
      const draft: NasConnection = new NasConnection();
      draft.protocol = PROTOCOL_SMB;
      draft.host = ' nas.local ';
      draft.port = 0;
      draft.rootPath = '/music/sub/';
      draft.useTls = true;
      draft.allowSelfSigned = true;
      const normalized: NasConnection = normalizeNasConnection(draft);
      expect(normalized.protocol).assertEqual(PROTOCOL_SMB);
      expect(normalized.host).assertEqual('nas.local');
      expect(normalized.port).assertEqual(DEFAULT_SMB_PORT);
      expect(normalized.rootPath).assertEqual('/music/sub');
      expect(normalized.useTls).assertFalse();
      expect(normalized.allowSelfSigned).assertFalse();
      expect(isValidNasConnection(normalized)).assertTrue();

      expect(defaultConnectionPort(PROTOCOL_SMB, false)).assertEqual(445);
      expect(defaultConnectionPort('webdav', false)).assertEqual(80);
      expect(defaultConnectionPort('webdav', true)).assertEqual(443);
    });

    it('validates_smb_share_root_and_parses_target', 0, () => {
      const root: NasConnection = makeSmbConnection('nas.local', 445, '/');
      expect(isValidNasConnection(root)).assertFalse();
      expect(isValidSmbRootPath('/')).assertFalse();

      const valid: NasConnection = makeSmbConnection('nas.local', 445, '/music/sub/dir');
      expect(isValidNasConnection(valid)).assertTrue();
      expect(isValidSmbRootPath('/music')).assertTrue();
      const target: SmbRootTarget | undefined = smbRootTarget('/music/sub/dir');
      expect(target === undefined).assertFalse();
      if (target !== undefined) {
        expect(target.share).assertEqual('music');
        expect(target.basePath).assertEqual('sub/dir');
      }
      const single: SmbRootTarget | undefined = smbRootTarget('/music');
      expect(single === undefined).assertFalse();
      if (single !== undefined) {
        expect(single.share).assertEqual('music');
        expect(single.basePath).assertEqual('');
      }
      expect(smbRootTarget('/') === undefined).assertTrue();
    });

    it('maps_smb_paths_and_filters_entries', 0, () => {
      expect(smbRemotePath('', '/a.mp3')).assertEqual('/a.mp3');
      expect(smbRemotePath('sub', '/')).assertEqual('/sub');
      expect(smbRemotePath('sub/dir', '/a b.mp3')).assertEqual('/sub/dir/a b.mp3');

      const raw: SmbRawEntry[] = [
        rawEntry('readme.txt', false, 10, 100),
        rawEntry('z-folder', true, 0, 200),
        rawEntry('b.mp3', false, 1024, 123),
        rawEntry('a-folder', true, 0, 300),
        rawEntry('c.FLAC', false, 2048, 456),
        rawEntry('.', true, 0, 0)
      ];
      const entries = smbEntriesFromNative(raw, '/dir');
      expect(entries.length).assertEqual(4);
      expect(entries[0].name).assertEqual('a-folder');
      expect(entries[0].isDirectory).assertTrue();
      expect(entries[0].path).assertEqual('/dir/a-folder');
      expect(entries[1].name).assertEqual('z-folder');
      expect(entries[2].name).assertEqual('b.mp3');
      expect(entries[2].path).assertEqual('/dir/b.mp3');
      expect(entries[2].size).assertEqual(1024);
      expect(entries[2].modifiedAt).assertEqual(123000);
      expect(entries[2].mimeType).assertEqual('audio/mpeg');
      expect(entries[3].name).assertEqual('c.FLAC');
      expect(entries[3].mimeType).assertEqual('audio/flac');
    });

    it('maps_native_smb_error_codes', 0, () => {
      const codes: number[] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 99];
      const kinds: NasErrorKind[] = [
        NasErrorKind.NETWORK, NasErrorKind.AUTH, NasErrorKind.NOT_FOUND,
        NasErrorKind.SMB_UNSUPPORTED, NasErrorKind.TIMEOUT, NasErrorKind.IO,
        NasErrorKind.PROTOCOL, NasErrorKind.DNS, NasErrorKind.PROTOCOL,
        NasErrorKind.CANCELLED, NasErrorKind.UNKNOWN
      ];
      for (let i = 0; i < codes.length; i++) {
        expect(smbErrorKindForNativeCode(codes[i])).assertEqual(kinds[i]);
      }
      expect(smbErrorKindForNativeCode(Number.NaN)).assertEqual(NasErrorKind.UNKNOWN);
      expect(nasErrorToastKey(NasErrorKind.SMB_UNSUPPORTED)).assertEqual('smb_unsupported');
    });

    it('retries_only_smb_session_failure_errors', 0, () => {
      expect(isSmbSessionRetryableError(new NasError(NasErrorKind.NETWORK, 'network'))).assertTrue();
      expect(isSmbSessionRetryableError(new NasError(NasErrorKind.TIMEOUT, 'timeout'))).assertTrue();
      expect(isSmbSessionRetryableError(new NasError(NasErrorKind.PROTOCOL, 'protocol'))).assertTrue();
      const nonRetryable: NasErrorKind[] = [
        NasErrorKind.AUTH, NasErrorKind.NOT_FOUND, NasErrorKind.UNSUPPORTED,
        NasErrorKind.CANCELLED, NasErrorKind.IO, NasErrorKind.UNKNOWN,
        NasErrorKind.DNS, NasErrorKind.TLS, NasErrorKind.CLEARTEXT,
        NasErrorKind.SMB_UNSUPPORTED, NasErrorKind.SMB_RUNTIME_UNSUPPORTED
      ];
      for (let i = 0; i < nonRetryable.length; i++) {
        expect(isSmbSessionRetryableError(new NasError(nonRetryable[i], 'other'))).assertFalse();
      }
      expect(isSmbSessionRetryableError(new Error('raw'))).assertFalse();
    });

    it('builds_smb_dedup_key_subtitle_and_upload_rule', 0, () => {
      const first: NasConnection = makeSmbConnection('NAS.local', 445, '/music', 'User');
      first.id = 'smb-1';
      first.name = 'Living Room';
      const renamed: NasConnection = makeSmbConnection('nas.local', 445, '/music', 'User');
      renamed.id = 'smb-2';
      renamed.name = 'Renamed';
      const otherShare: NasConnection = makeSmbConnection('nas.local', 445, '/video', 'User');
      const webdav: NasConnection = new NasConnection();
      webdav.protocol = 'webdav';
      webdav.host = 'nas.local';
      webdav.port = 445;
      webdav.rootPath = '/music';
      webdav.username = 'User';
      webdav.useTls = false;

      const key: string = nasStableFileKey(first, '/music', '/song.mp3');
      expect(nasStableFileKey(renamed, '/music', '/song.mp3')).assertEqual(key);
      expect(nasStableFileKey(otherShare, '/video', '/song.mp3') === key).assertFalse();
      expect(nasStableFileKey(webdav, '/music', '/song.mp3') === key).assertFalse();
      expect(key.indexOf('smb') >= 0).assertTrue();

      expect(nasConnectionSubtitle(first)).assertEqual('SMB · smb://NAS.local/music');
      const customPort: NasConnection = makeSmbConnection('nas.local', 1445, '/music');
      expect(nasConnectionSubtitle(customPort)).assertEqual('SMB · smb://nas.local:1445/music');

      expect(isNasUploadConnection(first)).assertTrue();
      const dlna: NasConnection = makeSmbConnection('nas.local', 445, '/music');
      dlna.protocol = PROTOCOL_DLNA;
      expect(isNasUploadConnection(dlna)).assertFalse();
    });

    it('supports_smb_on_arm64_and_x86_64_abi', 0, () => {
      expect(isSmbAbiSupported('arm64-v8a')).assertTrue();
      expect(isSmbAbiSupported('ARM64-V8A')).assertTrue();
      expect(isSmbAbiSupported('arm64-v8a,armeabi-v7a')).assertTrue();
      expect(isSmbAbiSupported('x86_64')).assertTrue();
      expect(isSmbAbiSupported('X86_64')).assertTrue();
      expect(isSmbAbiSupported('x86_64, arm64-v8a')).assertTrue();
      expect(isSmbAbiSupported('arm64')).assertFalse();
      expect(isSmbAbiSupported('armeabi-v7a')).assertFalse();
      expect(isSmbAbiSupported('')).assertFalse();
      expect(isSmbAbiSupported('   ')).assertFalse();
    });
  });
}
