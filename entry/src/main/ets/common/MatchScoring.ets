/** 歌词搜索结果匹配评分：四个歌词源共用同一套权重与时长边界。 */
export const MATCH_TITLE_SCORE: number = 20;
export const MATCH_ARTIST_SCORE: number = 20;

const MATCH_DURATION_EXACT_SEC: number = 2;
const MATCH_DURATION_CLOSE_SEC: number = 5;
const MATCH_DURATION_LOOSE_SEC: number = 10;
const MATCH_DURATION_FAR_SEC: number = 30;

const MATCH_DURATION_EXACT_SCORE: number = 30;
const MATCH_DURATION_CLOSE_SCORE: number = 15;
const MATCH_DURATION_LOOSE_SCORE: number = 5;
const MATCH_DURATION_FAR_PENALTY: number = 20;

export const MATCH_MIN_SCORE: number = 20;
/** 歌名不匹配的哨兵分数（Lrclib 使用）。 */
export const MATCH_UNMATCHED_SCORE: number = -1000;

/** 根据时长差（秒）返回应加的分数；10 < diff <= 30 不加不减。 */
export function durationScore(diffSec: number): number {
  if (diffSec <= MATCH_DURATION_EXACT_SEC) {
    return MATCH_DURATION_EXACT_SCORE;
  }
  if (diffSec <= MATCH_DURATION_CLOSE_SEC) {
    return MATCH_DURATION_CLOSE_SCORE;
  }
  if (diffSec <= MATCH_DURATION_LOOSE_SEC) {
    return MATCH_DURATION_LOOSE_SCORE;
  }
  if (diffSec > MATCH_DURATION_FAR_SEC) {
    return -MATCH_DURATION_FAR_PENALTY;
  }
  return 0;
}
