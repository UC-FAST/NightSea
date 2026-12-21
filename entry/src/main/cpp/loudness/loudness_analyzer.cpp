#include "loudness_analyzer.h"

#include <algorithm>
#include <cmath>
#include <cstring>

#include <multimedia/player_framework/native_avcodec_base.h>

namespace nightsea {
namespace {

constexpr size_t kChunkFrames = 8192;
constexpr double kSilenceLufsThreshold = -70.0;
constexpr int32_t kMaxSampleRate = 768000;

int32_t base_format(int32_t sample_format) {
  if (sample_format >= SAMPLE_U8 && sample_format <= SAMPLE_F32LE) {
    return sample_format;
  }
  if (sample_format >= SAMPLE_U8P && sample_format <= SAMPLE_F32P) {
    return sample_format - SAMPLE_U8P;
  }
  return -1;
}

bool is_planar_format(int32_t sample_format) {
  return sample_format >= SAMPLE_U8P && sample_format <= SAMPLE_F32P;
}

size_t bytes_per_sample(int32_t base_fmt) {
  switch (base_fmt) {
    case SAMPLE_U8:
      return 1;
    case SAMPLE_S16LE:
      return 2;
    case SAMPLE_S24LE:
      return 3;
    case SAMPLE_S32LE:
    case SAMPLE_F32LE:
      return 4;
    default:
      return 0;
  }
}

float read_sample(const uint8_t* p, int32_t base_fmt) {
  float value = 0.0f;
  switch (base_fmt) {
    case SAMPLE_U8:
      value = static_cast<float>((static_cast<int32_t>(p[0]) - 128) * (1.0f / 128.0f));
      break;
    case SAMPLE_S16LE: {
      const int16_t raw = static_cast<int16_t>(
        static_cast<uint16_t>(p[0]) | (static_cast<uint16_t>(p[1]) << 8));
      value = static_cast<float>(raw) * (1.0f / 32768.0f);
      break;
    }
    case SAMPLE_S24LE: {
      int32_t raw = static_cast<int32_t>(p[0]) |
        (static_cast<int32_t>(p[1]) << 8) |
        (static_cast<int32_t>(p[2]) << 16);
      if ((raw & 0x800000) != 0) {
        raw |= ~0xFFFFFF;
      }
      value = static_cast<float>(raw) * (1.0f / 8388608.0f);
      break;
    }
    case SAMPLE_S32LE: {
      const uint32_t raw = static_cast<uint32_t>(p[0]) |
        (static_cast<uint32_t>(p[1]) << 8) |
        (static_cast<uint32_t>(p[2]) << 16) |
        (static_cast<uint32_t>(p[3]) << 24);
      value = static_cast<float>(static_cast<double>(static_cast<int32_t>(raw)) / 2147483648.0);
      break;
    }
    case SAMPLE_F32LE: {
      float sample = 0.0f;
      std::memcpy(&sample, p, sizeof(sample));
      value = sample;
      break;
    }
    default:
      return 0.0f;
  }
  return std::isfinite(value) ? value : 0.0f;
}

}  // namespace

bool is_supported_sample_format(int32_t sample_format) {
  return base_format(sample_format) >= 0;
}

LoudnessAnalyzer::~LoudnessAnalyzer() {
  if (state_ != nullptr) {
    ebur128_destroy(&state_);
    state_ = nullptr;
  }
}

bool LoudnessAnalyzer::init(int32_t channels, int32_t sample_rate) {
  if (state_ != nullptr) {
    ebur128_destroy(&state_);
    state_ = nullptr;
  }
  channels_ = 0;
  sample_rate_ = 0;
  frames_ = 0;
  carry_.clear();
  scratch_.clear();
  if ((channels != 1 && channels != 2) || sample_rate <= 0 || sample_rate > kMaxSampleRate) {
    return false;
  }
  ebur128_state* state = ebur128_init(static_cast<unsigned int>(channels),
    static_cast<unsigned long>(sample_rate), EBUR128_MODE_I | EBUR128_MODE_SAMPLE_PEAK);
  if (state == nullptr) {
    return false;
  }
  if (ebur128_set_channel(state, 0, EBUR128_LEFT) != EBUR128_SUCCESS) {
    ebur128_destroy(&state);
    return false;
  }
  if (channels == 2 && ebur128_set_channel(state, 1, EBUR128_RIGHT) != EBUR128_SUCCESS) {
    ebur128_destroy(&state);
    return false;
  }
  state_ = state;
  channels_ = channels;
  sample_rate_ = sample_rate;
  return true;
}

bool LoudnessAnalyzer::feed(const uint8_t* data, int32_t byte_length, int32_t sample_format) {
  if (state_ == nullptr || data == nullptr || byte_length < 0) {
    return false;
  }
  if (byte_length == 0) {
    return true;
  }
  if (!is_supported_sample_format(sample_format)) {
    return false;
  }
  const size_t length = static_cast<size_t>(byte_length);
  if (is_planar_format(sample_format)) {
    return append_planar(data, length, sample_format);
  }
  return append_interleaved(data, length, sample_format);
}

bool LoudnessAnalyzer::append_interleaved(const uint8_t* data, size_t byte_length,
  int32_t sample_format) {
  const int32_t base = base_format(sample_format);
  const size_t bps = bytes_per_sample(base);
  if (bps == 0 || channels_ <= 0) {
    return false;
  }
  const size_t frame_bytes = bps * static_cast<size_t>(channels_);
  if (frame_bytes == 0) {
    return false;
  }
  const uint8_t* src = data;
  size_t length = byte_length;
  std::vector<uint8_t> joined;
  if (!carry_.empty()) {
    joined.reserve(carry_.size() + byte_length);
    joined.insert(joined.end(), carry_.begin(), carry_.end());
    if (byte_length > 0) {
      joined.insert(joined.end(), data, data + byte_length);
    }
    carry_.clear();
    src = joined.data();
    length = joined.size();
  }
  const size_t full_frames = length / frame_bytes;
  size_t processed = 0;
  while (processed < full_frames) {
    const size_t chunk = std::min(kChunkFrames, full_frames - processed);
    scratch_.resize(chunk * static_cast<size_t>(channels_));
    for (size_t f = 0; f < chunk; ++f) {
      const uint8_t* frame = src + (processed + f) * frame_bytes;
      for (int32_t c = 0; c < channels_; ++c) {
        scratch_[f * static_cast<size_t>(channels_) + static_cast<size_t>(c)] =
          read_sample(frame + static_cast<size_t>(c) * bps, base);
      }
    }
    if (ebur128_add_frames_float(state_, scratch_.data(), chunk) != EBUR128_SUCCESS) {
      return false;
    }
    frames_ += static_cast<int64_t>(chunk);
    processed += chunk;
  }
  const size_t consumed = processed * frame_bytes;
  if (consumed < length) {
    carry_.assign(src + consumed, src + length);
  }
  return true;
}

bool LoudnessAnalyzer::append_planar(const uint8_t* data, size_t byte_length,
  int32_t sample_format) {
  const int32_t base = base_format(sample_format);
  const size_t bps = bytes_per_sample(base);
  if (bps == 0 || channels_ <= 0) {
    return false;
  }
  const size_t frame_bytes = bps * static_cast<size_t>(channels_);
  if (frame_bytes == 0 || byte_length % frame_bytes != 0) {
    return false;
  }
  const size_t total_frames = byte_length / frame_bytes;
  const size_t plane_size = total_frames * bps;
  size_t processed = 0;
  while (processed < total_frames) {
    const size_t chunk = std::min(kChunkFrames, total_frames - processed);
    scratch_.resize(chunk * static_cast<size_t>(channels_));
    for (int32_t c = 0; c < channels_; ++c) {
      const uint8_t* plane = data + static_cast<size_t>(c) * plane_size + processed * bps;
      for (size_t f = 0; f < chunk; ++f) {
        scratch_[f * static_cast<size_t>(channels_) + static_cast<size_t>(c)] =
          read_sample(plane + f * bps, base);
      }
    }
    if (ebur128_add_frames_float(state_, scratch_.data(), chunk) != EBUR128_SUCCESS) {
      return false;
    }
    frames_ += static_cast<int64_t>(chunk);
    processed += chunk;
  }
  return true;
}

bool LoudnessAnalyzer::finish(double* loudness_lufs, double* sample_peak,
  int64_t* block_count) const {
  if (state_ == nullptr || loudness_lufs == nullptr || sample_peak == nullptr ||
    block_count == nullptr) {
    return false;
  }
  double lufs = 0.0;
  if (ebur128_loudness_global(state_, &lufs) != EBUR128_SUCCESS) {
    return false;
  }
  if (!std::isfinite(lufs) || lufs <= kSilenceLufsThreshold) {
    return false;
  }
  double peak = 0.0;
  for (int32_t c = 0; c < channels_; ++c) {
    double channel_peak = 0.0;
    if (ebur128_sample_peak(state_, static_cast<unsigned int>(c), &channel_peak) !=
      EBUR128_SUCCESS) {
      return false;
    }
    if (std::isfinite(channel_peak) && channel_peak > peak) {
      peak = channel_peak;
    }
  }
  if (!std::isfinite(peak) || peak < 0.0) {
    return false;
  }
  *loudness_lufs = lufs;
  *sample_peak = peak;
  *block_count = sample_rate_ > 0 ? (frames_ * 10 / sample_rate_) : 0;
  return true;
}

}  // namespace nightsea
