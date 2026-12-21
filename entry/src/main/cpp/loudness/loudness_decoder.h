#ifndef NIGHTSEA_LOUDNESS_DECODER_H
#define NIGHTSEA_LOUDNESS_DECODER_H

#include <cstdint>
#include <string>

#include "loudness_analyzer.h"

namespace nightsea {

/** 解码本地音频文件全曲并计算综合响度与采样峰值；不抛异常，失败通过结果码返回。 */
LoudnessAnalysisResult analyze_audio_file(const std::string& path, int64_t timeout_ms);

}  // namespace nightsea

#endif  // NIGHTSEA_LOUDNESS_DECODER_H
