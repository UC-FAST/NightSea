#ifndef NIGHTSEA_LOUDNESS_ANALYZER_H
#define NIGHTSEA_LOUDNESS_ANALYZER_H

#include <cstddef>
#include <cstdint>
#include <vector>

#include "ebur128.h"

namespace nightsea {

enum LoudnessErrorCode : int32_t {
  LOUDNESS_OK = 0,
  LOUDNESS_ERR_INVALID_ARGUMENT = 1,
  LOUDNESS_ERR_OPEN_FAILED = 2,
  LOUDNESS_ERR_UNSUPPORTED_FORMAT = 3,
  LOUDNESS_ERR_DECODE_FAILED = 4,
  LOUDNESS_ERR_TIMEOUT = 5,
  LOUDNESS_ERR_INSUFFICIENT_AUDIO = 6,
  LOUDNESS_ERR_INTERNAL = 7
};

struct LoudnessAnalysisResult {
  bool ok = false;
  int32_t error_code = LOUDNESS_ERR_INTERNAL;
  double lufs = 0.0;
  double peak = 0.0;
  int32_t sample_rate = 0;
  int32_t channels = 0;
  int64_t duration_ms = 0;
  int64_t scan_ms = 0;
  int64_t block_count = 0;
};

/** 是否支持该 OH_BitsPerSample 样本格式（U8/S16/S24/S32/F32 及对应 planar 变体）。 */
bool is_supported_sample_format(int32_t sample_format);

/** 把解码后的 PCM 流式喂给 libebur128，输出综合响度与采样峰值。 */
class LoudnessAnalyzer {
 public:
  LoudnessAnalyzer() = default;
  ~LoudnessAnalyzer();
  LoudnessAnalyzer(const LoudnessAnalyzer&) = delete;
  LoudnessAnalyzer& operator=(const LoudnessAnalyzer&) = delete;

  bool init(int32_t channels, int32_t sample_rate);
  bool feed(const uint8_t* data, int32_t byte_length, int32_t sample_format);
  bool finish(double* loudness_lufs, double* sample_peak, int64_t* block_count) const;
  int64_t frames() const { return frames_; }
  int32_t sample_rate() const { return sample_rate_; }
  int32_t channels() const { return channels_; }

 private:
  bool append_interleaved(const uint8_t* data, size_t byte_length, int32_t sample_format);
  bool append_planar(const uint8_t* data, size_t byte_length, int32_t sample_format);

  ebur128_state* state_ = nullptr;
  int32_t channels_ = 0;
  int32_t sample_rate_ = 0;
  int64_t frames_ = 0;
  std::vector<uint8_t> carry_;
  std::vector<float> scratch_;
};

}  // namespace nightsea

#endif  // NIGHTSEA_LOUDNESS_ANALYZER_H
