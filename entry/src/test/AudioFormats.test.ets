import { describe, expect, it } from '@ohos/hypium';
import {
  extensionWithDotFromMime,
  guessAudioExtension,
  isHeaderOnlyLoudnessTagFormat,
  mimeFromAudioExtension
} from '../main/ets/common/AudioFormats';

export default function audioFormatsTest() {
  describe('audio_formats', () => {
    it('maps_audio_mime_to_extensions', 0, () => {
      expect(extensionWithDotFromMime('audio/mpeg')).assertEqual('.mp3');
      expect(extensionWithDotFromMime('audio/x-flac')).assertEqual('.flac');
      expect(extensionWithDotFromMime('audio/mp4')).assertEqual('.m4a');
      expect(extensionWithDotFromMime('audio/ogg')).assertEqual('.ogg');
      expect(extensionWithDotFromMime('audio/opus')).assertEqual('.opus');
      expect(extensionWithDotFromMime('audio/amr')).assertEqual('.amr');
      expect(extensionWithDotFromMime('audio/unknown')).assertEqual('');
    });

    it('maps_audio_extensions_to_mime', 0, () => {
      expect(mimeFromAudioExtension('song.mp3')).assertEqual('audio/mpeg');
      expect(mimeFromAudioExtension('song.flac')).assertEqual('audio/flac');
      expect(mimeFromAudioExtension('song.m4a')).assertEqual('audio/mp4');
      expect(mimeFromAudioExtension('song.oga')).assertEqual('audio/ogg');
      expect(mimeFromAudioExtension('song.txt')).assertEqual('application/octet-stream');
    });

    it('guesses_audio_extension_from_name_or_mime', 0, () => {
      expect(guessAudioExtension('song.FLAC', '')).assertEqual('flac');
      expect(guessAudioExtension('song', 'audio/x-wav')).assertEqual('wav');
      expect(guessAudioExtension('song', 'audio/opus')).assertEqual('opus');
      expect(guessAudioExtension('song', 'application/octet-stream')).assertEqual('mp3');
    });

    it('recognizes_tag_writable_audio_paths', 0, () => {
      expect(isHeaderOnlyLoudnessTagFormat('/music/a.flac')).assertTrue();
      expect(isHeaderOnlyLoudnessTagFormat('/music/a.OPUS')).assertTrue();
      expect(isHeaderOnlyLoudnessTagFormat('/music/a.mp3')).assertFalse();
      expect(isHeaderOnlyLoudnessTagFormat('/music/a')).assertFalse();
    });
  });
}
