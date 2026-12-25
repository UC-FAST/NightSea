/**
 * 网页端鉴权题库：8 类只依赖个人听歌/收藏统计的易答题（纯函数，可单测）。
 * 出题时把正确项与干扰项放在清晰不同的"听歌分层"里，不考排名、时长、专辑、歌词等可搜索冷知识。
 */

export enum WebQuizKind {
  RECENT_FREQUENT = 0,
  RECENT_PLAYED = 1,
  NEVER_PLAYED = 2,
  FAVORITE_PICK = 3,
  FAVORITE_RECENT = 4,
  LONG_UNPLAYED = 5,
  FREQUENT_PICK = 6,
  LATEST_PLAYED = 7
}

export const WEB_QUIZ_RECENT_WINDOW_MS: number = 14 * 24 * 60 * 60 * 1000;
export const WEB_QUIZ_FREQUENT_WINDOW_MS: number = 30 * 24 * 60 * 60 * 1000;
export const WEB_QUIZ_STALE_RECENT_MS: number = 60 * 24 * 60 * 60 * 1000;
export const WEB_QUIZ_STALE_RARE_MS: number = 90 * 24 * 60 * 60 * 1000;
export const WEB_QUIZ_LONG_UNPLAYED_MS: number = 180 * 24 * 60 * 60 * 1000;
export const WEB_QUIZ_LATEST_MARGIN_MS: number = 24 * 60 * 60 * 1000;
export const WEB_QUIZ_FREQUENT_MIN_COUNT: number = 3;
export const WEB_QUIZ_RARE_MAX_COUNT: number = 1;
export const WEB_QUIZ_SINGLE_OPTION_COUNT: number = 4;

const WEB_QUIZ_OPTION_IDS: string[] = ['a', 'b', 'c', 'd', 'e', 'f'];

/** 曲库单曲的答题事实（标题/歌手仅用于展示，其余为个人行为统计）。 */
export interface WebQuizSong {
  id: string;
  title: string;
  artist: string;
  fav: boolean;
  playCount: number;
  lastPlayedAt: number;
}

export interface WebQuizOptionDraft {
  id: string;
  label: string;
  sub: string;
  /** 仅服务端判分使用，绝不序列化到题目 JSON。 */
  correct: boolean;
}

export interface WebQuizDraft {
  kind: WebQuizKind;
  multi: boolean;
  options: WebQuizOptionDraft[];
}

export function webQuizKindKey(kind: WebQuizKind): string {
  switch (kind) {
    case WebQuizKind.RECENT_FREQUENT:
      return 'recent_frequent';
    case WebQuizKind.RECENT_PLAYED:
      return 'recent_played';
    case WebQuizKind.NEVER_PLAYED:
      return 'never_played';
    case WebQuizKind.FAVORITE_PICK:
      return 'favorite_pick';
    case WebQuizKind.FAVORITE_RECENT:
      return 'favorite_recent';
    case WebQuizKind.LONG_UNPLAYED:
      return 'long_unplayed';
    case WebQuizKind.FREQUENT_PICK:
      return 'frequent_pick';
    case WebQuizKind.LATEST_PLAYED:
      return 'latest_played';
    default:
      return 'recent_frequent';
  }
}

export function isWebQuizMulti(kind: WebQuizKind): boolean {
  return kind === WebQuizKind.RECENT_FREQUENT || kind === WebQuizKind.RECENT_PLAYED ||
    kind === WebQuizKind.NEVER_PLAYED || kind === WebQuizKind.FAVORITE_PICK ||
    kind === WebQuizKind.FAVORITE_RECENT || kind === WebQuizKind.LONG_UNPLAYED;
}

function allWebQuizKinds(): WebQuizKind[] {
  return [
    WebQuizKind.RECENT_FREQUENT,
    WebQuizKind.RECENT_PLAYED,
    WebQuizKind.NEVER_PLAYED,
    WebQuizKind.FAVORITE_PICK,
    WebQuizKind.FAVORITE_RECENT,
    WebQuizKind.LONG_UNPLAYED,
    WebQuizKind.FREQUENT_PICK,
    WebQuizKind.LATEST_PLAYED
  ];
}

function randomIndex(rng: () => number, bound: number): number {
  if (bound <= 1) {
    return 0;
  }
  const value: number = rng();
  if (!Number.isFinite(value) || value <= 0) {
    return 0;
  }
  if (value >= 1) {
    return bound - 1;
  }
  return Math.floor(value * bound);
}

function shuffledIndices(length: number, rng: () => number): number[] {
  const order: number[] = [];
  for (let i = 0; i < length; i++) {
    order.push(i);
  }
  for (let i = length - 1; i > 0; i--) {
    const j: number = randomIndex(rng, i + 1);
    const tmp: number = order[i];
    order[i] = order[j];
    order[j] = tmp;
  }
  return order;
}

function pickSongs(pool: WebQuizSong[], count: number, rng: () => number): WebQuizSong[] {
  const picked: WebQuizSong[] = [];
  if (count <= 0 || pool.length < count) {
    return picked;
  }
  const order: number[] = shuffledIndices(pool.length, rng);
  for (let i = 0; i < count; i++) {
    picked.push(pool[order[i]]);
  }
  return picked;
}

/** 多选每侧 2~3 项；数据不足时返回 0 由调用方作废本题。 */
function pickMultiCount(poolSize: number, rng: () => number): number {
  if (poolSize < 2) {
    return 0;
  }
  if (poolSize === 2) {
    return 2;
  }
  return 2 + randomIndex(rng, 2);
}

function isRecent(song: WebQuizSong, now: number): boolean {
  return song.lastPlayedAt > 0 && song.lastPlayedAt >= now - WEB_QUIZ_RECENT_WINDOW_MS;
}

function isStaleRecent(song: WebQuizSong, now: number): boolean {
  return song.lastPlayedAt <= 0 || song.lastPlayedAt < now - WEB_QUIZ_STALE_RECENT_MS;
}

function isFrequent30(song: WebQuizSong, now: number): boolean {
  return song.playCount >= WEB_QUIZ_FREQUENT_MIN_COUNT && song.lastPlayedAt > 0 &&
    song.lastPlayedAt >= now - WEB_QUIZ_FREQUENT_WINDOW_MS;
}

function isRare90(song: WebQuizSong, now: number): boolean {
  return song.playCount <= WEB_QUIZ_RARE_MAX_COUNT &&
    (song.lastPlayedAt <= 0 || song.lastPlayedAt < now - WEB_QUIZ_STALE_RARE_MS);
}

function isNeverPlayed(song: WebQuizSong): boolean {
  return song.playCount <= 0 && song.lastPlayedAt <= 0;
}

function buildSongOptions(correct: WebQuizSong[], wrong: WebQuizSong[], rng: () => number):
  WebQuizOptionDraft[] | undefined {
  const total: number = correct.length + wrong.length;
  if (total <= 0 || total > WEB_QUIZ_OPTION_IDS.length) {
    return undefined;
  }
  const seen: Set<string> = new Set<string>();
  const options: WebQuizOptionDraft[] = [];
  for (let i = 0; i < correct.length; i++) {
    const song: WebQuizSong = correct[i];
    if (seen.has(song.id)) {
      return undefined;
    }
    seen.add(song.id);
    options.push({ id: '', label: song.title, sub: song.artist, correct: true });
  }
  for (let i = 0; i < wrong.length; i++) {
    const song: WebQuizSong = wrong[i];
    if (seen.has(song.id)) {
      return undefined;
    }
    seen.add(song.id);
    options.push({ id: '', label: song.title, sub: song.artist, correct: false });
  }
  for (let i = options.length - 1; i > 0; i--) {
    const j: number = randomIndex(rng, i + 1);
    const tmp: WebQuizOptionDraft = options[i];
    options[i] = options[j];
    options[j] = tmp;
  }
  for (let i = 0; i < options.length; i++) {
    options[i].id = WEB_QUIZ_OPTION_IDS[i];
  }
  return options;
}

function finishDraft(kind: WebQuizKind, correct: WebQuizSong[], wrong: WebQuizSong[],
  rng: () => number): WebQuizDraft | undefined {
  const options: WebQuizOptionDraft[] | undefined = buildSongOptions(correct, wrong, rng);
  if (options === undefined) {
    return undefined;
  }
  const draft: WebQuizDraft = {
    kind: kind,
    multi: isWebQuizMulti(kind),
    options: options
  };
  return draft;
}

function generateMultiFromPools(kind: WebQuizKind, correctPool: WebQuizSong[], wrongPool: WebQuizSong[],
  rng: () => number): WebQuizDraft | undefined {
  if (correctPool.length < 2 || wrongPool.length < 2) {
    return undefined;
  }
  const correctCount: number = pickMultiCount(correctPool.length, rng);
  const wrongCount: number = pickMultiCount(wrongPool.length, rng);
  if (correctCount <= 0 || wrongCount <= 0) {
    return undefined;
  }
  const correct: WebQuizSong[] = pickSongs(correctPool, correctCount, rng);
  const wrong: WebQuizSong[] = pickSongs(wrongPool, wrongCount, rng);
  return finishDraft(kind, correct, wrong, rng);
}

function generateRecentFrequent(songs: WebQuizSong[], now: number, rng: () => number): WebQuizDraft | undefined {
  const pool: WebQuizSong[] = [];
  const distractors: WebQuizSong[] = [];
  for (let i = 0; i < songs.length; i++) {
    const song: WebQuizSong = songs[i];
    if (isRecent(song, now) && song.playCount >= 2) {
      pool.push(song);
    } else if (isNeverPlayed(song) || (song.playCount <= 2 && song.lastPlayedAt > 0 &&
      song.lastPlayedAt < now - WEB_QUIZ_STALE_RARE_MS)) {
      distractors.push(song);
    }
  }
  if (pool.length < 2 || distractors.length < 2) {
    return undefined;
  }
  const sorted: WebQuizSong[] = pool.slice();
  sorted.sort((a: WebQuizSong, b: WebQuizSong): number => {
    if (a.playCount !== b.playCount) {
      return b.playCount - a.playCount;
    }
    return b.lastPlayedAt - a.lastPlayedAt;
  });
  const correct: WebQuizSong[] = [sorted[0], sorted[1]];
  const wrongCount: number = pickMultiCount(distractors.length, rng);
  if (wrongCount <= 0) {
    return undefined;
  }
  const wrong: WebQuizSong[] = pickSongs(distractors, wrongCount, rng);
  return finishDraft(WebQuizKind.RECENT_FREQUENT, correct, wrong, rng);
}

function generateRecentPlayed(songs: WebQuizSong[], now: number, rng: () => number): WebQuizDraft | undefined {
  const correctPool: WebQuizSong[] = [];
  const wrongPool: WebQuizSong[] = [];
  for (let i = 0; i < songs.length; i++) {
    const song: WebQuizSong = songs[i];
    if (isRecent(song, now)) {
      correctPool.push(song);
    } else if (isStaleRecent(song, now)) {
      wrongPool.push(song);
    }
  }
  return generateMultiFromPools(WebQuizKind.RECENT_PLAYED, correctPool, wrongPool, rng);
}

function generateNeverPlayed(songs: WebQuizSong[], now: number, rng: () => number): WebQuizDraft | undefined {
  const correctPool: WebQuizSong[] = [];
  const wrongPool: WebQuizSong[] = [];
  for (let i = 0; i < songs.length; i++) {
    const song: WebQuizSong = songs[i];
    if (isNeverPlayed(song)) {
      correctPool.push(song);
    } else if (isFrequent30(song, now)) {
      wrongPool.push(song);
    }
  }
  return generateMultiFromPools(WebQuizKind.NEVER_PLAYED, correctPool, wrongPool, rng);
}

function generateFavoritePick(songs: WebQuizSong[], now: number, rng: () => number): WebQuizDraft | undefined {
  const correctPool: WebQuizSong[] = [];
  const wrongPool: WebQuizSong[] = [];
  for (let i = 0; i < songs.length; i++) {
    const song: WebQuizSong = songs[i];
    if (song.fav) {
      correctPool.push(song);
    } else {
      wrongPool.push(song);
    }
  }
  return generateMultiFromPools(WebQuizKind.FAVORITE_PICK, correctPool, wrongPool, rng);
}

function generateFavoriteRecent(songs: WebQuizSong[], now: number, rng: () => number): WebQuizDraft | undefined {
  const correctPool: WebQuizSong[] = [];
  const wrongPool: WebQuizSong[] = [];
  for (let i = 0; i < songs.length; i++) {
    const song: WebQuizSong = songs[i];
    if (song.fav && song.lastPlayedAt > 0 && song.lastPlayedAt >= now - WEB_QUIZ_FREQUENT_WINDOW_MS) {
      correctPool.push(song);
    } else if (!song.fav && (song.lastPlayedAt <= 0 || song.lastPlayedAt < now - WEB_QUIZ_STALE_RARE_MS)) {
      wrongPool.push(song);
    }
  }
  return generateMultiFromPools(WebQuizKind.FAVORITE_RECENT, correctPool, wrongPool, rng);
}

function generateLongUnplayed(songs: WebQuizSong[], now: number, rng: () => number): WebQuizDraft | undefined {
  const correctPool: WebQuizSong[] = [];
  const wrongPool: WebQuizSong[] = [];
  for (let i = 0; i < songs.length; i++) {
    const song: WebQuizSong = songs[i];
    if (song.playCount >= 1 && song.lastPlayedAt > 0 && song.lastPlayedAt < now - WEB_QUIZ_LONG_UNPLAYED_MS) {
      correctPool.push(song);
    } else if (isRecent(song, now) && song.playCount >= 2) {
      wrongPool.push(song);
    }
  }
  return generateMultiFromPools(WebQuizKind.LONG_UNPLAYED, correctPool, wrongPool, rng);
}

function generateFrequentPick(songs: WebQuizSong[], now: number, rng: () => number): WebQuizDraft | undefined {
  const correctPool: WebQuizSong[] = [];
  const wrongPool: WebQuizSong[] = [];
  for (let i = 0; i < songs.length; i++) {
    const song: WebQuizSong = songs[i];
    if (isFrequent30(song, now)) {
      correctPool.push(song);
    } else if (isRare90(song, now)) {
      wrongPool.push(song);
    }
  }
  if (correctPool.length < 1 || wrongPool.length < WEB_QUIZ_SINGLE_OPTION_COUNT - 1) {
    return undefined;
  }
  const correct: WebQuizSong[] = pickSongs(correctPool, 1, rng);
  const wrong: WebQuizSong[] = pickSongs(wrongPool, WEB_QUIZ_SINGLE_OPTION_COUNT - 1, rng);
  return finishDraft(WebQuizKind.FREQUENT_PICK, correct, wrong, rng);
}

function generateLatestPlayed(songs: WebQuizSong[], now: number, rng: () => number): WebQuizDraft | undefined {
  let maxAt: number = 0;
  let maxCount: number = 0;
  let correctIndex: number = -1;
  for (let i = 0; i < songs.length; i++) {
    const at: number = songs[i].lastPlayedAt;
    if (at > maxAt) {
      maxAt = at;
      maxCount = 1;
      correctIndex = i;
    } else if (at === maxAt && at > 0) {
      maxCount++;
    }
  }
  if (maxAt <= 0 || maxCount !== 1 || correctIndex < 0) {
    return undefined;
  }
  const wrongPool: WebQuizSong[] = [];
  for (let i = 0; i < songs.length; i++) {
    if (i === correctIndex) {
      continue;
    }
    const at: number = songs[i].lastPlayedAt;
    if (at <= 0 || at <= maxAt - WEB_QUIZ_LATEST_MARGIN_MS) {
      wrongPool.push(songs[i]);
    }
  }
  if (wrongPool.length < WEB_QUIZ_SINGLE_OPTION_COUNT - 1) {
    return undefined;
  }
  const wrong: WebQuizSong[] = pickSongs(wrongPool, WEB_QUIZ_SINGLE_OPTION_COUNT - 1, rng);
  return finishDraft(WebQuizKind.LATEST_PLAYED, [songs[correctIndex]], wrong, rng);
}

/** 按题型生成一题；数据不足或分层不成立返回 undefined。 */
export function generateWebQuizForKind(kind: WebQuizKind, songs: WebQuizSong[], now: number,
  rng: () => number): WebQuizDraft | undefined {
  if (!Number.isFinite(now)) {
    return undefined;
  }
  switch (kind) {
    case WebQuizKind.RECENT_FREQUENT:
      return generateRecentFrequent(songs, now, rng);
    case WebQuizKind.RECENT_PLAYED:
      return generateRecentPlayed(songs, now, rng);
    case WebQuizKind.NEVER_PLAYED:
      return generateNeverPlayed(songs, now, rng);
    case WebQuizKind.FAVORITE_PICK:
      return generateFavoritePick(songs, now, rng);
    case WebQuizKind.FAVORITE_RECENT:
      return generateFavoriteRecent(songs, now, rng);
    case WebQuizKind.LONG_UNPLAYED:
      return generateLongUnplayed(songs, now, rng);
    case WebQuizKind.FREQUENT_PICK:
      return generateFrequentPick(songs, now, rng);
    case WebQuizKind.LATEST_PLAYED:
      return generateLatestPlayed(songs, now, rng);
    default:
      return undefined;
  }
}

/** 随机打乱 8 类题型，返回首个可生成的题目；全部不可生成返回 undefined。 */
export function generateWebQuiz(songs: WebQuizSong[], now: number, rng: () => number): WebQuizDraft | undefined {
  if (!Number.isFinite(now)) {
    return undefined;
  }
  const kinds: WebQuizKind[] = allWebQuizKinds();
  const order: number[] = shuffledIndices(kinds.length, rng);
  for (let i = 0; i < order.length; i++) {
    const draft: WebQuizDraft | undefined = generateWebQuizForKind(kinds[order[i]], songs, now, rng);
    if (draft !== undefined) {
      return draft;
    }
  }
  return undefined;
}
