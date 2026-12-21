#include "loudness_decoder.h"

#include <fcntl.h>
#include <unistd.h>
#include <sys/stat.h>

#include <algorithm>
#include <chrono>
#include <cctype>
#include <cmath>
#include <cstring>
#include <string>

#include <multimedia/player_framework/native_avbuffer.h>
#include <multimedia/player_framework/native_avcodec_audiocodec.h>
#include <multimedia/player_framework/native_avcodec_base.h>
#include <multimedia/player_framework/native_avdemuxer.h>
#include <multimedia/player_framework/native_avformat.h>
#include <multimedia/player_framework/native_avsource.h>

namespace nightsea {
namespace {

using SteadyClock = std::chrono::steady_clock;

constexpr int32_t kDemuxBufferSize = 1024 * 1024;
constexpr int64_t kQueryTimeoutUs = 10000;

struct AudioFormatInfo {
  int32_t sample_rate = 0;
  int32_t channels = 0;
  int32_t sample_format = INVALID_WIDTH;
};

bool deadline_reached(SteadyClock::time_point deadline) {
  return SteadyClock::now() >= deadline;
}

int64_t elapsed_ms(SteadyClock::time_point started) {
  return std::chrono::duration_cast<std::chrono::milliseconds>(SteadyClock::now() - started).count();
}

bool read_audio_format(OH_AVFormat* format, bool allow_bits_fallback, AudioFormatInfo* info) {
  if (format == nullptr || info == nullptr) {
    return false;
  }
  int32_t sample_rate = 0;
  int32_t channels = 0;
  if (!OH_AVFormat_GetIntValue(format, OH_MD_KEY_AUD_SAMPLE_RATE, &sample_rate) || sample_rate <= 0) {
    return false;
  }
  if (!OH_AVFormat_GetIntValue(format, OH_MD_KEY_AUD_CHANNEL_COUNT, &channels) || channels <= 0) {
    return false;
  }
  int32_t sample_format = INVALID_WIDTH;
  const bool has_format = OH_AVFormat_GetIntValue(format, OH_MD_KEY_AUDIO_SAMPLE_FORMAT, &sample_format) &&
    sample_format != INVALID_WIDTH;
  if (!has_format) {
    if (!allow_bits_fallback) {
      return false;
    }
    int32_t bits = 0;
    if (!OH_AVFormat_GetIntValue(format, OH_MD_KEY_BITS_PER_CODED_SAMPLE, &bits)) {
      return false;
    }
    if (bits == 8) {
      sample_format = SAMPLE_U8;
    } else if (bits == 16) {
      sample_format = SAMPLE_S16LE;
    } else if (bits == 24) {
      sample_format = SAMPLE_S24LE;
    } else if (bits == 32) {
      sample_format = SAMPLE_S32LE;
    } else {
      return false;
    }
  }
  info->sample_rate = sample_rate;
  info->channels = channels;
  info->sample_format = sample_format;
  return true;
}

bool contains_ignore_case(const std::string& text, const char* needle) {
  if (needle == nullptr || needle[0] == '\0') {
    return false;
  }
  std::string lower_text = text;
  std::transform(lower_text.begin(), lower_text.end(), lower_text.begin(),
    [](unsigned char ch) { return static_cast<char>(std::tolower(ch)); });
  std::string lower_needle(needle);
  std::transform(lower_needle.begin(), lower_needle.end(), lower_needle.begin(),
    [](unsigned char ch) { return static_cast<char>(std::tolower(ch)); });
  return lower_text.find(lower_needle) != std::string::npos;
}

bool is_raw_pcm_mime(const std::string& mime) {
  if (mime.empty()) {
    return false;
  }
  if (OH_AVCODEC_MIMETYPE_AUDIO_RAW != nullptr && mime == OH_AVCODEC_MIMETYPE_AUDIO_RAW) {
    return true;
  }
  return contains_ignore_case(mime, "raw") || contains_ignore_case(mime, "pcm");
}

bool feed_avbuffer(LoudnessAnalyzer& analyzer, OH_AVBuffer* buffer,
  const OH_AVCodecBufferAttr& attr, int32_t sample_format) {
  if (attr.size <= 0) {
    return true;
  }
  if (attr.offset < 0) {
    return false;
  }
  const int32_t capacity = OH_AVBuffer_GetCapacity(buffer);
  if (capacity <= 0 || attr.offset > capacity || attr.size > capacity - attr.offset) {
    return false;
  }
  const uint8_t* addr = OH_AVBuffer_GetAddr(buffer);
  if (addr == nullptr) {
    return false;
  }
  return analyzer.feed(addr + attr.offset, attr.size, sample_format);
}

struct NativeGuard {
  int fd = -1;
  OH_AVSource* source = nullptr;
  OH_AVDemuxer* demuxer = nullptr;
  OH_AVCodec* codec = nullptr;
  bool codec_started = false;
  OH_AVBuffer* demux_buffer = nullptr;
  OH_AVFormat* source_format = nullptr;
  OH_AVFormat* track_format = nullptr;
  OH_AVFormat* codec_format = nullptr;

  ~NativeGuard() {
    release();
  }

  void release() {
    if (codec != nullptr) {
      if (codec_started) {
        OH_AudioCodec_Stop(codec);
        codec_started = false;
      }
      OH_AudioCodec_Destroy(codec);
      codec = nullptr;
    }
    if (demux_buffer != nullptr) {
      OH_AVBuffer_Destroy(demux_buffer);
      demux_buffer = nullptr;
    }
    if (codec_format != nullptr) {
      OH_AVFormat_Destroy(codec_format);
      codec_format = nullptr;
    }
    if (track_format != nullptr) {
      OH_AVFormat_Destroy(track_format);
      track_format = nullptr;
    }
    if (source_format != nullptr) {
      OH_AVFormat_Destroy(source_format);
      source_format = nullptr;
    }
    if (demuxer != nullptr) {
      OH_AVDemuxer_Destroy(demuxer);
      demuxer = nullptr;
    }
    if (source != nullptr) {
      OH_AVSource_Destroy(source);
      source = nullptr;
    }
    if (fd >= 0) {
      close(fd);
      fd = -1;
    }
  }
};

LoudnessAnalysisResult make_error(int32_t code) {
  LoudnessAnalysisResult result;
  result.ok = false;
  result.error_code = code;
  return result;
}

LoudnessAnalysisResult finish_analysis(LoudnessAnalyzer& analyzer, const AudioFormatInfo& format,
  int64_t track_duration_us) {
  double lufs = 0.0;
  double peak = 0.0;
  int64_t block_count = 0;
  if (!analyzer.finish(&lufs, &peak, &block_count)) {
    return make_error(LOUDNESS_ERR_INSUFFICIENT_AUDIO);
  }
  LoudnessAnalysisResult result;
  result.ok = true;
  result.error_code = LOUDNESS_OK;
  result.lufs = lufs;
  result.peak = peak;
  result.sample_rate = format.sample_rate;
  result.channels = format.channels;
  result.block_count = block_count;
  if (format.sample_rate > 0 && analyzer.frames() > 0) {
    result.duration_ms = analyzer.frames() * 1000 / format.sample_rate;
  } else if (track_duration_us > 0) {
    result.duration_ms = track_duration_us / 1000;
  }
  return result;
}

LoudnessAnalysisResult analyze_raw_pcm(NativeGuard& guard, int32_t audio_track,
  const AudioFormatInfo& format, int64_t track_duration_us, SteadyClock::time_point deadline) {
  LoudnessAnalyzer analyzer;
  if (!analyzer.init(format.channels, format.sample_rate)) {
    return make_error(LOUDNESS_ERR_INTERNAL);
  }
  guard.demux_buffer = OH_AVBuffer_Create(kDemuxBufferSize);
  if (guard.demux_buffer == nullptr) {
    return make_error(LOUDNESS_ERR_INTERNAL);
  }
  for (;;) {
    if (deadline_reached(deadline)) {
      return make_error(LOUDNESS_ERR_TIMEOUT);
    }
    const OH_AVErrCode read_ret =
      OH_AVDemuxer_ReadSampleBuffer(guard.demuxer, static_cast<uint32_t>(audio_track), guard.demux_buffer);
    if (read_ret != AV_ERR_OK) {
      return make_error(LOUDNESS_ERR_DECODE_FAILED);
    }
    OH_AVCodecBufferAttr attr;
    std::memset(&attr, 0, sizeof(attr));
    if (OH_AVBuffer_GetBufferAttr(guard.demux_buffer, &attr) != AV_ERR_OK) {
      return make_error(LOUDNESS_ERR_DECODE_FAILED);
    }
    if ((attr.flags & AVCODEC_BUFFER_FLAGS_EOS) != 0) {
      break;
    }
    if (!feed_avbuffer(analyzer, guard.demux_buffer, attr, format.sample_format)) {
      return make_error(LOUDNESS_ERR_DECODE_FAILED);
    }
  }
  return finish_analysis(analyzer, format, track_duration_us);
}

LoudnessAnalysisResult analyze_with_codec(NativeGuard& guard, int32_t audio_track,
  const std::string& mime, int64_t track_duration_us, SteadyClock::time_point deadline) {
  guard.codec = OH_AudioCodec_CreateByMime(mime.c_str(), false);
  if (guard.codec == nullptr) {
    return make_error(LOUDNESS_ERR_UNSUPPORTED_FORMAT);
  }
  guard.codec_format = OH_AVFormat_Create();
  if (guard.codec_format != nullptr && !OH_AVFormat_Copy(guard.codec_format, guard.track_format)) {
    OH_AVFormat_Destroy(guard.codec_format);
    guard.codec_format = nullptr;
  }
  OH_AVFormat* configure_format = guard.codec_format != nullptr ? guard.codec_format : guard.track_format;
  if (!OH_AVFormat_SetIntValue(configure_format, OH_MD_KEY_ENABLE_SYNC_MODE, 1)) {
    return make_error(LOUDNESS_ERR_INTERNAL);
  }
  if (OH_AudioCodec_Configure(guard.codec, configure_format) != AV_ERR_OK) {
    return make_error(LOUDNESS_ERR_UNSUPPORTED_FORMAT);
  }
  if (OH_AudioCodec_Prepare(guard.codec) != AV_ERR_OK) {
    return make_error(LOUDNESS_ERR_DECODE_FAILED);
  }
  if (OH_AudioCodec_Start(guard.codec) != AV_ERR_OK) {
    return make_error(LOUDNESS_ERR_DECODE_FAILED);
  }
  guard.codec_started = true;

  LoudnessAnalyzer analyzer;
  AudioFormatInfo format;
  bool format_ready = false;

  auto refresh_output_format = [&]() -> int32_t {
    OH_AVFormat* description = OH_AudioCodec_GetOutputDescription(guard.codec);
    if (description == nullptr) {
      return LOUDNESS_ERR_DECODE_FAILED;
    }
    AudioFormatInfo updated;
    const bool parsed = read_audio_format(description, false, &updated);
    OH_AVFormat_Destroy(description);
    if (!parsed) {
      return LOUDNESS_ERR_DECODE_FAILED;
    }
    if (updated.channels != 1 && updated.channels != 2) {
      return LOUDNESS_ERR_UNSUPPORTED_FORMAT;
    }
    if (!is_supported_sample_format(updated.sample_format)) {
      return LOUDNESS_ERR_UNSUPPORTED_FORMAT;
    }
    if (format_ready) {
      if (updated.sample_rate != format.sample_rate || updated.channels != format.channels) {
        return LOUDNESS_ERR_UNSUPPORTED_FORMAT;
      }
      format.sample_format = updated.sample_format;
      return LOUDNESS_OK;
    }
    if (!analyzer.init(updated.channels, updated.sample_rate)) {
      return LOUDNESS_ERR_INTERNAL;
    }
    format = updated;
    format_ready = true;
    return LOUDNESS_OK;
  };

  const int32_t initial_format_error = refresh_output_format();
  if (initial_format_error != LOUDNESS_OK) {
    return make_error(initial_format_error);
  }

  bool input_finished = false;
  bool output_finished = false;
  while (!output_finished) {
    if (deadline_reached(deadline)) {
      return make_error(LOUDNESS_ERR_TIMEOUT);
    }
    if (!input_finished) {
      uint32_t input_index = 0;
      const OH_AVErrCode query_ret = OH_AudioCodec_QueryInputBuffer(guard.codec, &input_index, kQueryTimeoutUs);
      if (query_ret == AV_ERR_OK) {
        OH_AVBuffer* input_buffer = OH_AudioCodec_GetInputBuffer(guard.codec, input_index);
        if (input_buffer == nullptr) {
          return make_error(LOUDNESS_ERR_DECODE_FAILED);
        }
        const OH_AVErrCode read_ret = OH_AVDemuxer_ReadSampleBuffer(guard.demuxer,
          static_cast<uint32_t>(audio_track), input_buffer);
        if (read_ret != AV_ERR_OK) {
          return make_error(LOUDNESS_ERR_DECODE_FAILED);
        }
        OH_AVCodecBufferAttr input_attr;
        std::memset(&input_attr, 0, sizeof(input_attr));
        if (OH_AVBuffer_GetBufferAttr(input_buffer, &input_attr) != AV_ERR_OK) {
          return make_error(LOUDNESS_ERR_DECODE_FAILED);
        }
        const bool input_eos = (input_attr.flags & AVCODEC_BUFFER_FLAGS_EOS) != 0;
        if (OH_AudioCodec_PushInputBuffer(guard.codec, input_index) != AV_ERR_OK) {
          return make_error(LOUDNESS_ERR_DECODE_FAILED);
        }
        if (input_eos) {
          input_finished = true;
        }
      } else if (query_ret != AV_ERR_TRY_AGAIN_LATER) {
        return make_error(LOUDNESS_ERR_DECODE_FAILED);
      }
    }

    uint32_t output_index = 0;
    const OH_AVErrCode out_query_ret =
      OH_AudioCodec_QueryOutputBuffer(guard.codec, &output_index, kQueryTimeoutUs);
    if (out_query_ret == AV_ERR_OK) {
      OH_AVBuffer* output_buffer = OH_AudioCodec_GetOutputBuffer(guard.codec, output_index);
      if (output_buffer == nullptr) {
        return make_error(LOUDNESS_ERR_DECODE_FAILED);
      }
      OH_AVCodecBufferAttr output_attr;
      std::memset(&output_attr, 0, sizeof(output_attr));
      if (OH_AVBuffer_GetBufferAttr(output_buffer, &output_attr) != AV_ERR_OK) {
        OH_AudioCodec_FreeOutputBuffer(guard.codec, output_index);
        return make_error(LOUDNESS_ERR_DECODE_FAILED);
      }
      if ((output_attr.flags & AVCODEC_BUFFER_FLAGS_EOS) != 0) {
        OH_AudioCodec_FreeOutputBuffer(guard.codec, output_index);
        output_finished = true;
        break;
      }
      if (output_attr.size > 0 && !format_ready) {
        const int32_t format_error = refresh_output_format();
        if (format_error != LOUDNESS_OK) {
          OH_AudioCodec_FreeOutputBuffer(guard.codec, output_index);
          return make_error(format_error);
        }
      }
      if (output_attr.size > 0) {
        const bool fed = feed_avbuffer(analyzer, output_buffer, output_attr, format.sample_format);
        OH_AudioCodec_FreeOutputBuffer(guard.codec, output_index);
        if (!fed) {
          return make_error(LOUDNESS_ERR_DECODE_FAILED);
        }
      } else {
        OH_AudioCodec_FreeOutputBuffer(guard.codec, output_index);
      }
    } else if (out_query_ret == AV_ERR_STREAM_CHANGED) {
      const int32_t format_error = refresh_output_format();
      if (format_error != LOUDNESS_OK) {
        return make_error(format_error);
      }
    } else if (out_query_ret != AV_ERR_TRY_AGAIN_LATER) {
      return make_error(LOUDNESS_ERR_DECODE_FAILED);
    }
  }
  if (!format_ready) {
    const int32_t format_error = refresh_output_format();
    if (format_error != LOUDNESS_OK) {
      return make_error(format_error);
    }
  }
  return finish_analysis(analyzer, format, track_duration_us);
}

LoudnessAnalysisResult run_analysis(const std::string& path, SteadyClock::time_point deadline) {
  NativeGuard guard;
  guard.fd = open(path.c_str(), O_RDONLY);
  if (guard.fd < 0) {
    return make_error(LOUDNESS_ERR_OPEN_FAILED);
  }
  struct stat file_stat;
  std::memset(&file_stat, 0, sizeof(file_stat));
  if (fstat(guard.fd, &file_stat) != 0 || !S_ISREG(file_stat.st_mode) || file_stat.st_size <= 0) {
    return make_error(LOUDNESS_ERR_OPEN_FAILED);
  }
  guard.source = OH_AVSource_CreateWithFD(guard.fd, 0, static_cast<int64_t>(file_stat.st_size));
  if (guard.source == nullptr) {
    return make_error(LOUDNESS_ERR_UNSUPPORTED_FORMAT);
  }
  guard.source_format = OH_AVSource_GetSourceFormat(guard.source);
  if (guard.source_format == nullptr) {
    return make_error(LOUDNESS_ERR_UNSUPPORTED_FORMAT);
  }
  int32_t track_count = 0;
  if (!OH_AVFormat_GetIntValue(guard.source_format, OH_MD_KEY_TRACK_COUNT, &track_count) ||
    track_count <= 0) {
    return make_error(LOUDNESS_ERR_UNSUPPORTED_FORMAT);
  }

  int32_t audio_track = -1;
  for (uint32_t i = 0; i < static_cast<uint32_t>(track_count); ++i) {
    OH_AVFormat* track_format = OH_AVSource_GetTrackFormat(guard.source, i);
    if (track_format == nullptr) {
      continue;
    }
    int32_t track_type = -1;
    const bool has_type = OH_AVFormat_GetIntValue(track_format, OH_MD_KEY_TRACK_TYPE, &track_type);
    if (has_type && track_type == OH_MediaType::MEDIA_TYPE_AUD) {
      guard.track_format = track_format;
      audio_track = static_cast<int32_t>(i);
      break;
    }
    OH_AVFormat_Destroy(track_format);
  }
  if (audio_track < 0 || guard.track_format == nullptr) {
    return make_error(LOUDNESS_ERR_UNSUPPORTED_FORMAT);
  }

  const char* mime_ptr = nullptr;
  const bool has_mime = OH_AVFormat_GetStringValue(guard.track_format, OH_MD_KEY_CODEC_MIME, &mime_ptr);
  std::string mime = (has_mime && mime_ptr != nullptr) ? std::string(mime_ptr) : std::string();
  if (mime.empty()) {
    return make_error(LOUDNESS_ERR_UNSUPPORTED_FORMAT);
  }
  int64_t track_duration_us = 0;
  OH_AVFormat_GetLongValue(guard.track_format, OH_MD_KEY_DURATION, &track_duration_us);

  guard.demuxer = OH_AVDemuxer_CreateWithSource(guard.source);
  if (guard.demuxer == nullptr) {
    return make_error(LOUDNESS_ERR_UNSUPPORTED_FORMAT);
  }
  if (OH_AVDemuxer_SelectTrackByID(guard.demuxer, static_cast<uint32_t>(audio_track)) != AV_ERR_OK) {
    return make_error(LOUDNESS_ERR_UNSUPPORTED_FORMAT);
  }

  if (is_raw_pcm_mime(mime)) {
    AudioFormatInfo format;
    if (!read_audio_format(guard.track_format, true, &format)) {
      return make_error(LOUDNESS_ERR_UNSUPPORTED_FORMAT);
    }
    if ((format.channels != 1 && format.channels != 2) ||
      !is_supported_sample_format(format.sample_format)) {
      return make_error(LOUDNESS_ERR_UNSUPPORTED_FORMAT);
    }
    return analyze_raw_pcm(guard, audio_track, format, track_duration_us, deadline);
  }
  return analyze_with_codec(guard, audio_track, mime, track_duration_us, deadline);
}

}  // namespace

LoudnessAnalysisResult analyze_audio_file(const std::string& path, int64_t timeout_ms) {
  const SteadyClock::time_point started = SteadyClock::now();
  LoudnessAnalysisResult result;
  if (path.empty() || timeout_ms <= 0) {
    result.ok = false;
    result.error_code = LOUDNESS_ERR_INVALID_ARGUMENT;
    return result;
  }
  const SteadyClock::time_point deadline = started + std::chrono::milliseconds(timeout_ms);
  try {
    result = run_analysis(path, deadline);
  } catch (...) {
    result = make_error(LOUDNESS_ERR_INTERNAL);
  }
  result.scan_ms = elapsed_ms(started);
  return result;
}

}  // namespace nightsea
