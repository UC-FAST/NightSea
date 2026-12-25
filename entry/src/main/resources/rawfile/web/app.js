/* 夜海音乐 · 本地网页播放器（版式与交互对齐 App：播放页/歌词页/并排/紧凑/队列/歌词菜单） */
(function () {
  'use strict';

  var POLL_INTERVAL_MS = 20000;
  var SPEEDS = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  var MODES = ['SEQUENCE', 'SINGLE', 'LIST', 'SHUFFLE'];
  var PREV_RESTART_THRESHOLD_SEC = 10;
  var COVER_COMMIT_RATIO = 0.26;
  var COVER_MIN_THRESHOLD = 24;
  var HEADER_COMMIT_RATIO = 0.39;
  var HEADER_MIN_THRESHOLD = 60;
  var MARQUEE_GAP = 64;
  var SWIPE_DOWN_COMMIT_PX = 64;
  var SWIPE_DOWN_VELOCITY = 1.0;
  var PAGE_COMMIT_RATIO = 0.3;
  var PAGE_COMMIT_VELOCITY = 0.35;
  var FOLLOW_RESUME_MS = 3000;
  var STORAGE_PREFIX = 'nightsea.web.';
  var WEB_VERSION = '1';
  var VERSION_RELOAD_KEY = 'nightsea.web.versionReload';
  var GATE_FALLBACK_STYLE_ID = 'gate-fallback-style';
  var GATE_REQUIRED_IDS = ['gate', 'gate-panel', 'gate-title', 'gate-intro',
    'gate-system-zone', 'gate-system', 'gate-system-hint', 'gate-system-wait', 'gate-system-wait-title',
    'gate-system-code-label', 'gate-system-code', 'gate-system-wait-desc', 'gate-system-countdown',
    'gate-system-cancel', 'gate-system-error',
    'gate-pin-zone', 'gate-pin-input', 'gate-pin-submit', 'gate-pin-hint', 'gate-pin-error',
    'gate-quiz-zone', 'gate-or-quiz',
    'gate-question', 'gate-hint', 'gate-options', 'gate-error', 'gate-submit', 'gate-guest', 'gate-guest-hint'];

  var STRINGS = {
    zh: {
      appName: '夜海在线',
      library: '曲库',
      lyrics: '歌词',
      player: '播放页',
      backToPlayer: '返回播放页',
      play: '播放',
      pause: '暂停',
      prev: '上一首',
      next: '下一首',
      modeSequence: '顺序播放',
      modeSingle: '单曲循环',
      modeList: '列表循环',
      modeShuffle: '随机播放',
      modeLabel: '切换播放模式',
      favorite: '喜欢',
      unfavorite: '取消喜欢',
      speed: '播放速度',
      downloadSong: '保存歌曲',
      translate: '翻译',
      romaji: '罗马音',
      searchPlaceholder: '搜索歌曲、歌手或专辑',
      clearSearch: '清除搜索',
      refresh: '刷新',
      close: '关闭',
      noLyrics: '暂无歌词',
      lyricsLoading: '正在加载歌词',
      libraryEmpty: '曲库为空，请先在 App 中导入音乐',
      libraryEmptyShort: '暂无歌曲',
      noMatch: '没有找到匹配的歌曲',
      connectFailed: '无法连接设备，请确认同一 Wi-Fi 且服务器已开启',
      playFailed: '无法播放该歌曲（格式不支持或文件不可用）',
      favoriteFailed: '收藏失败，请重试',
      unknownSong: '未知歌曲',
      coverSwipe: '封面，左右滑动切歌，点击切换播放页与歌词页',
      progress: '播放进度',
      queueTitle: '播放队列',
      queueEmpty: '播放队列为空',
      lyricsMenuTitle: '歌词',
      lyricsMenuEmpty: '该歌曲暂无翻译或罗马音',
      lyricsSourceTitle: '歌词来源',
      lyricsSourceDefault: '默认',
      lyricsSourceNetease: '网易云音乐',
      lyricsSourceQq: 'QQ 音乐',
      lyricsDisplayTitle: '显示',
      lyricsSourceEmpty: '该来源暂无歌词',
      lyricsSearchFailed: '歌词搜索失败，请检查网络后重试',
      countSongs: '共 {n} 首',
      lowPowerOn: '低功耗模式：不自动刷新',
      lowPowerOff: '每 20 秒自动刷新',
      gateIntro: '在设备上验证，或回答一个关于你听歌习惯的问题即可进入',
      gateLoading: '正在获取题目…',
      gateSubmit: '进入',
      gateGuest: '以游客身份进入',
      gateGuestHint: '游客可浏览并播放歌曲，会话 2 小时有效。',
      gateMultiHint: '可多选：至少选对 2 项且不能选错',
      gateWrong: '回答不正确，已换一题，再试试吧',
      gateExpired: '题目已过期，已为你换一题',
      gateRateLimited: '尝试次数过多，请 {sec} 秒后再试',
      gateOpenFailed: '无法获取题目，请刷新重试或使用游客模式',
      gateSessionExpired: '会话已失效，请重新验证',
      gateSystem: '在设备上验证',
      gateSystemHint: '在运行夜海音乐的设备上，用指纹、人脸或锁屏密码确认。',
      gateSystemStarting: '正在发起…',
      gateSystemOrQuiz: '或回答问题',
      gateSystemWaitingTitle: '等待设备确认',
      gateSystemWaiting: '请在设备上打开夜海音乐，核对确认码并完成验证。',
      gateSystemVerifying: '已在设备上发起验证，请完成指纹、人脸或锁屏密码确认。',
      gateSystemCodeLabel: '确认码',
      gateSystemCountdown: '{sec} 秒后过期',
      gateSystemCancel: '取消',
      gateSystemDenied: '已在设备上拒绝验证',
      gateSystemCanceled: '已取消验证',
      gateSystemExpired: '验证请求已过期，请重试',
      gateSystemTimeout: '设备验证超时，请重试',
      gateSystemNotEnrolled: '设备未设置锁屏密码或生物识别，请改用听歌答题或游客模式',
      gateSystemUnsupported: '设备不支持系统验证，请改用听歌答题或游客模式',
      gateSystemLocked: '系统验证已锁定，请稍后重试或使用锁屏密码',
      gateSystemBusy: '系统验证繁忙，请稍后重试',
      gateSystemPinExpired: '设备锁屏密码已过期，请先更新系统锁屏密码',
      gateSystemFailed: '验证失败，请重试',
      gateSystemRateLimited: '请求过于频繁，请 {sec} 秒后再试',
      gateSystemStartFailed: '无法发起设备验证，请重试或使用答题/游客模式',
      gatePinPlaceholder: '4位PIN码，由数字和字母组成',
      gatePinSubmit: '验证',
      gatePinChecking: '验证中…',
      gatePinHint: 'PIN 码显示在设备端 App 的音乐服务器设置中。',
      gatePinInvalid: '请输入 4 位字母或数字',
      gatePinWrong: 'PIN 码不正确，请重试',
      gatePinUnavailable: 'PIN 码不可用，请在设备上重新开启音乐服务器',
      guestNoFavorite: '游客模式下无法收藏歌曲',
      quiz_recent_frequent: '选出最近常听的 2 首歌',
      quiz_recent_played: '以下哪些歌曲你最近播放过？',
      quiz_never_played: '以下哪些歌曲你从未播放过？',
      quiz_favorite_pick: '以下哪些歌曲已加入收藏？',
      quiz_favorite_recent: '以下哪些歌曲已收藏且最近播放过？',
      quiz_long_unplayed: '以下哪些歌曲你很久没听了？',
      quiz_frequent_pick: '以下哪首歌较为常听？',
      quiz_latest_played: '最近一次播放的是哪首歌？'
    },
    en: {
      appName: 'NightSea Online',
      library: 'Library',
      lyrics: 'Lyrics',
      player: 'Player',
      backToPlayer: 'Back to player',
      play: 'Play',
      pause: 'Pause',
      prev: 'Previous',
      next: 'Next',
      modeSequence: 'Play in order',
      modeSingle: 'Repeat one',
      modeList: 'Repeat all',
      modeShuffle: 'Shuffle',
      modeLabel: 'Change play mode',
      favorite: 'Like',
      unfavorite: 'Unlike',
      speed: 'Playback speed',
      downloadSong: 'Save song',
      translate: 'Translation',
      romaji: 'Romaji',
      searchPlaceholder: 'Search songs, artists, or albums',
      clearSearch: 'Clear search',
      refresh: 'Refresh',
      close: 'Close',
      noLyrics: 'No lyrics',
      lyricsLoading: 'Loading lyrics',
      libraryEmpty: 'Library is empty. Import music in the app first.',
      libraryEmptyShort: 'No songs',
      noMatch: 'No matching songs',
      connectFailed: "Can't reach the device. Make sure both devices are on the same Wi-Fi and the server is on.",
      playFailed: "Can't play this song (unsupported format or file unavailable)",
      favoriteFailed: "Couldn't update favorite. Try again.",
      unknownSong: 'Unknown song',
      coverSwipe: 'Cover: swipe to change songs, tap to switch player and lyrics',
      progress: 'Playback progress',
      queueTitle: 'Play queue',
      queueEmpty: 'Play queue is empty',
      lyricsMenuTitle: 'Lyrics',
      lyricsMenuEmpty: 'No translation or romaji for this song',
      lyricsSourceTitle: 'Lyrics source',
      lyricsSourceDefault: 'Default',
      lyricsSourceNetease: 'NetEase Cloud Music',
      lyricsSourceQq: 'QQ Music',
      lyricsDisplayTitle: 'Display',
      lyricsSourceEmpty: 'No lyrics found from this source',
      lyricsSearchFailed: "Couldn't search lyrics. Check your connection and try again.",
      countSongs: '{n} songs',
      lowPowerOn: 'Low power mode: no auto refresh',
      lowPowerOff: 'Auto refresh every 20s',
      gateIntro: 'Verify on your device, or answer a question about your listening habits to enter',
      gateLoading: 'Loading question…',
      gateSubmit: 'Enter',
      gateGuest: 'Continue as guest',
      gateGuestHint: 'Guests can browse and play music. Guest sessions last 2 hours.',
      gateMultiHint: 'Multi-select: pick at least 2 correct options; any wrong choice fails',
      gateWrong: 'Incorrect. Here is a new question — try again.',
      gateExpired: 'The question expired. Here is a new one.',
      gateRateLimited: 'Too many attempts. Try again in {sec}s.',
      gateOpenFailed: "Couldn't load a question. Refresh to retry or continue as guest.",
      gateSessionExpired: 'Your session expired. Please verify again.',
      gateSystem: 'Verify on device',
      gateSystemHint: 'Confirm with fingerprint, face, or lock screen password on the device running NightSea.',
      gateSystemStarting: 'Starting…',
      gateSystemOrQuiz: 'Or answer a question',
      gateSystemWaitingTitle: 'Waiting for device confirmation',
      gateSystemWaiting: 'Open NightSea on your device, check the code, and complete verification.',
      gateSystemVerifying: 'Verification started on your device. Finish with fingerprint, face, or lock screen password.',
      gateSystemCodeLabel: 'Confirmation code',
      gateSystemCountdown: 'Expires in {sec}s',
      gateSystemCancel: 'Cancel',
      gateSystemDenied: 'Verification was declined on the device',
      gateSystemCanceled: 'Verification canceled',
      gateSystemExpired: 'The request expired. Try again.',
      gateSystemTimeout: 'Device verification timed out. Try again.',
      gateSystemNotEnrolled: 'The device has no lock screen password or biometrics. Use the quiz or guest mode.',
      gateSystemUnsupported: 'System verification is not supported on the device. Use the quiz or guest mode.',
      gateSystemLocked: 'System verification is locked. Try again later or use the lock screen password.',
      gateSystemBusy: 'System verification is busy. Try again later.',
      gateSystemPinExpired: 'The device lock screen password has expired. Update it first.',
      gateSystemFailed: 'Verification failed. Try again.',
      gateSystemRateLimited: 'Too many requests. Try again in {sec}s.',
      gateSystemStartFailed: "Couldn't start device verification. Try again or use the quiz/guest mode.",
      gatePinPlaceholder: '4-character PIN (letters and digits)',
      gatePinSubmit: 'Verify',
      gatePinChecking: 'Verifying…',
      gatePinHint: 'Find the PIN in the music server settings in the app.',
      gatePinInvalid: 'Enter the 4-character PIN.',
      gatePinWrong: 'Incorrect PIN. Try again.',
      gatePinUnavailable: 'PIN is unavailable. Turn the music server off and on again on your device.',
      guestNoFavorite: "Guests can't favorite songs.",
      quiz_recent_frequent: "Select the 2 songs you've been listening to most lately",
      quiz_recent_played: 'Which of these songs did you play recently?',
      quiz_never_played: 'Which of these songs have you never played?',
      quiz_favorite_pick: 'Which of these songs are in your favorites?',
      quiz_favorite_recent: 'Which of these songs are favorited and played recently?',
      quiz_long_unplayed: "Which of these songs haven't you played in a long time?",
      quiz_frequent_pick: 'Which of these songs do you listen to more often?',
      quiz_latest_played: 'Which song did you play most recently?'
    }
  };

  var ICONS = {
    back: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M6 9l6 6 6-6"/></svg>',
    lyrics: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M5 6h14M5 11h9M5 16h6"/><path d="M17 13v5.2"/><circle cx="15.2" cy="18.2" r="1.8"/><path d="M17 13l3-1v3"/></svg>',
    queue: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M4 6h11M4 11h11M4 16h6"/><path d="M15 13.6l5.2 2.9-5.2 2.9z" fill="currentColor" stroke="none"/></svg>',
    play: '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M7.6 4.8v14.4a.8.8 0 0 0 1.2.7l11.6-7.2a.8.8 0 0 0 0-1.4L8.8 4.1a.8.8 0 0 0-1.2.7z"/></svg>',
    pause: '<svg viewBox="0 0 24 24" fill="currentColor"><rect x="6.5" y="4.5" width="4.2" height="15" rx="1.3"/><rect x="13.3" y="4.5" width="4.2" height="15" rx="1.3"/></svg>',
    prev: '<svg viewBox="0 0 24 24" fill="currentColor"><rect x="5" y="5.5" width="2.2" height="13" rx="1.1"/><path d="M19 6.4v11.2a.7.7 0 0 1-1.1.6l-8.6-5.6a.7.7 0 0 1 0-1.2l8.6-5.6a.7.7 0 0 1 1.1.6z"/></svg>',
    next: '<svg viewBox="0 0 24 24" fill="currentColor"><rect x="16.8" y="5.5" width="2.2" height="13" rx="1.1"/><path d="M5 6.4v11.2a.7.7 0 0 0 1.1.6l8.6-5.6a.7.7 0 0 0 0-1.2L6.1 5.8A.7.7 0 0 0 5 6.4z"/></svg>',
    heart: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 20.2s-7.2-4.5-7.2-10.2a4.1 4.1 0 0 1 7.2-2.7 4.1 4.1 0 0 1 7.2 2.7c0 5.7-7.2 10.2-7.2 10.2z"/></svg>',
    heartFill: '<svg viewBox="0 0 24 24" fill="currentColor" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 20.2s-7.2-4.5-7.2-10.2a4.1 4.1 0 0 1 7.2-2.7 4.1 4.1 0 0 1 7.2 2.7c0 5.7-7.2 10.2-7.2 10.2z"/></svg>',
    modeSequence: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M4 7h12M4 12h12M4 17h8"/><path d="M16.5 11l4 3.5-4 3.5z" fill="currentColor" stroke="none"/></svg>',
    modeSingle: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M17 3.5l3 3-3 3"/><path d="M4 11.5V10a3.5 3.5 0 0 1 3.5-3.5H20"/><path d="M7 20.5l-3-3 3-3"/><path d="M20 12.5V14a3.5 3.5 0 0 1-3.5 3.5H4"/><path d="M11.4 11.4l1.5-1.1v4"/></svg>',
    modeList: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M17 3.5l3 3-3 3"/><path d="M4 11.5V10a3.5 3.5 0 0 1 3.5-3.5H20"/><path d="M7 20.5l-3-3 3-3"/><path d="M20 12.5V14a3.5 3.5 0 0 1-3.5 3.5H4"/></svg>',
    modeShuffle: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M3.5 7h3.2c4.2 0 5.8 10 10 10h3.3"/><path d="M17 4l3.5 3L17 10"/><path d="M3.5 17h3.2c1.7 0 2.9-1.5 4-3.4"/><path d="M14.5 7h5.5"/><path d="M17 14l3.5 3-3.5 3"/></svg>',
    refresh: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M19 12a7 7 0 1 1-2.1-5"/><path d="M19 4.5V8h-3.5"/></svg>',
    close: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 6l12 12M18 6L6 18"/></svg>',
    check: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>',
    save: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M5.5 4h10.2L20 8.3V19a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V5a1 1 0 0 1 .5-1z"/><path d="M8.5 4v5h6.5V4"/><path d="M8.5 20v-6h7v6"/></svg>',
    search: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="6.5"/><path d="M16 16l4.5 4.5"/></svg>',
    xmark: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M7 7l10 10M17 7L7 17"/></svg>',
    playing: '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M8 5.2v13.6a.8.8 0 0 0 1.2.7l11-6.8a.8.8 0 0 0 0-1.4l-11-6.8A.8.8 0 0 0 8 5.2z"/></svg>',
    translate: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M4 6h9M8.5 4v2M6 6c0 3.2 2.2 5.8 5 7M11 6c-.6 3.4-3 6.2-7 8"/><path d="M13 20l4-10 4 10M14.4 16.5h5.2"/></svg>',
    romaji: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="5" width="16" height="14" rx="3"/><path d="M8 10h2.5M8 14h2.5M13.5 14V10l2 4v-4"/></svg>',
    musicSlash: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M12 7.2v6.6"/><circle cx="10" cy="14.6" r="2"/><path d="M12 7.2l4.5-1.2v3"/><path d="M4.5 4.5l15 15"/></svg>'
  };

  var lang = (navigator.language || 'zh').toLowerCase().indexOf('zh') === 0 ? 'zh' : 'en';
  var TR = STRINGS[lang] || STRINGS.zh;

  function t(key, vars) {
    var text = Object.prototype.hasOwnProperty.call(TR, key) ? TR[key] : key;
    if (vars) {
      Object.keys(vars).forEach(function (name) {
        text = text.split('{' + name + '}').join(String(vars[name]));
      });
    }
    return text;
  }

  function $(id) {
    return document.getElementById(id);
  }

  var els = {};
  var state = {
    songs: [],
    rev: '',
    lowPower: false,
    currentId: '',
    mode: 'LIST',
    speed: 1.0,
    showTranslation: true,
    showRomaji: true,
    shuffleOrder: [],
    page: 'player',
    sideBySide: false,
    compact: false,
    libraryOpen: false,
    queueOpen: false,
    lyricsMenuOpen: false,
    speedPopOpen: false,
    search: '',
    searchTimer: -1,
    refreshing: false,
    pollTimer: -1,
    lyricsCache: new Map(),
    lyricsSourceCache: new Map(),
    lyricsSource: 'default',
    lyricsRequestSeq: 0,
    lyrics: null,
    lyricsSongId: '',
    lyricsLoading: false,
    lineEls: [],
    currentLine: -1,
    pinnedLine: -1,
    followSuspended: false,
    followTimer: -1,
    programmaticScrollUntil: 0,
    lyricActive: false,
    isPlaying: false,
    audioSwitching: false,
    bgUrl: '',
    bgFrontKey: 'base',
    bgToken: 0,
    lyricsAnimate: false,
    draggingProgress: false,
    progressPreviewMs: 0,
    failCount: 0,
    skipTimer: -1,
    toastTimer: -1,
    loadToken: 0,
    savedCurrentId: '',
    savedPositionMs: 0,
    lastSaveAt: 0,
    lyricPointerStart: null,
    focusY: 300,
    authenticated: false,
    role: '',
    started: false,
    gateOpen: false,
    gateBusy: false,
    gateLocked: false,
    gateLockSec: 0,
    gateQuiz: null,
    gateSelected: [],
    gateLockTicker: -1,
    systemStarting: false,
    systemWaiting: false,
    systemRequestId: '',
    systemExpireAt: 0,
    systemPollInterval: 1500,
    systemPollTimer: -1,
    systemCountdownTimer: -1,
    systemSeq: 0,
    systemLocked: false,
    systemLockSec: 0,
    systemLockTicker: -1,
    pinBusy: false,
    pinLocked: false,
    pinLockSec: 0,
    pinLockTicker: -1
  };

  var layout = { mode: 'normal' };
  var mqSbs = null;
  var mqCompact = null;
  var preloadedCovers = new Set();
  var mainScrubber = null;
  var miniScrubber = null;
  var speedPopTicks = [];

  function cacheEls() {
    els.bgImg = $('bg-img');
    els.bgImgNext = $('bg-img-next');
    els.topbar = $('topbar');
    els.btnBack = $('btn-back');
    els.dots = [$('dot-0'), $('dot-1')];
    els.stage = $('stage');
    els.pages = $('pages');
    els.pagePlayer = $('page-player');
    els.cover = $('cover');
    els.coverBase = $('cover-base');
    els.coverPreview = $('cover-preview');
    els.btnDownload = $('btn-download');
    els.title = $('title');
    els.artist = $('artist');
    els.btnFav = $('btn-fav');

    els.pageLyrics = $('page-lyrics');
    els.lyricsViewport = $('lyrics-viewport');
    els.lyricsList = $('lyrics-list');
    els.lyricsEmpty = $('lyrics-empty');
    els.lyricsHeader = $('lyrics-header');
    els.lyricsCover = $('lyrics-cover');
    els.lyricsCoverBase = $('lyrics-cover-base');
    els.lyricsCoverPreview = $('lyrics-cover-preview');
    els.lyricsHeadText = $('lyrics-head-text');
    els.headPrev = $('head-prev');
    els.headCur = $('head-cur');
    els.headNext = $('head-next');
    els.lyricsTitle = $('lyrics-title');
    els.lyricsArtist = $('lyrics-artist');
    els.btnFav2 = $('btn-fav-2');

    els.dock = $('dock');
    els.btnSpeed = $('btn-speed');
    els.btnLyricsMenu = $('btn-lyrics-menu');
    els.progress = $('progress');
    els.progressFill = $('progress-fill');
    els.timeCur = $('time-cur');
    els.timeTotal = $('time-total');
    els.btnMode = $('btn-mode');
    els.btnPrev = $('btn-prev');
    els.btnPlay = $('btn-play');
    els.btnNext = $('btn-next');
    els.btnQueue = $('btn-queue');

    els.library = $('library');
    els.libraryBackdrop = $('library-backdrop');
    els.librarySheet = $('library-sheet');
    els.libraryTitle = $('library-title');
    els.btnRefresh = $('btn-refresh');
    els.btnLibraryClose = $('btn-library-close');
    els.search = $('search');
    els.searchClear = $('search-clear');
    els.searchIcon = $('search-icon');
    els.libraryMeta = $('library-meta');
    els.libraryList = $('library-list');
    els.libraryEmpty = $('library-empty');

    els.queue = $('queue');
    els.queueBackdrop = $('queue-backdrop');
    els.queueSheet = $('queue-sheet');
    els.queueTitle = $('queue-title');
    els.queueMeta = $('queue-meta');
    els.queueList = $('queue-list');
    els.queueEmpty = $('queue-empty');
    els.btnQueueClose = $('btn-queue-close');

    els.lyricsMenu = $('lyrics-menu');
    els.lyricsMenuBackdrop = $('lyrics-menu-backdrop');
    els.lyricsMenuSheet = $('lyrics-menu-sheet');
    els.lyricsMenuTitle = $('lyrics-menu-title');
    els.lyricsMenuRows = $('lyrics-menu-rows');
    els.lyricsMenuEmpty = $('lyrics-menu-empty');
    els.btnLyricsMenuClose = $('btn-lyrics-menu-close');

    els.speedPop = $('speed-pop');
    els.speedPopBackdrop = $('speed-pop-backdrop');
    els.speedPopPanel = $('speed-pop-panel');
    els.speedPopLabel = $('speed-pop-label');
    els.speedPopTrack = $('speed-pop-track');
    els.speedPopFill = $('speed-pop-fill');
    els.speedPopTicks = $('speed-ticks');

    els.toast = $('toast');
    els.audio = $('audio');

    els.gate = $('gate');
    els.gatePanel = $('gate-panel');
    els.gateTitle = $('gate-title');
    els.gateIntro = $('gate-intro');
    els.gateSystemZone = $('gate-system-zone');
    els.gateSystem = $('gate-system');
    els.gateSystemHint = $('gate-system-hint');
    els.gateSystemWait = $('gate-system-wait');
    els.gateSystemWaitTitle = $('gate-system-wait-title');
    els.gateSystemCodeLabel = $('gate-system-code-label');
    els.gateSystemCode = $('gate-system-code');
    els.gateSystemWaitDesc = $('gate-system-wait-desc');
    els.gateSystemCountdown = $('gate-system-countdown');
    els.gateSystemCancel = $('gate-system-cancel');
    els.gateSystemError = $('gate-system-error');
    els.gatePinZone = $('gate-pin-zone');
    els.gatePinInput = $('gate-pin-input');
    els.gatePinSubmit = $('gate-pin-submit');
    els.gatePinHint = $('gate-pin-hint');
    els.gatePinError = $('gate-pin-error');
    els.gateQuizZone = $('gate-quiz-zone');
    els.gateOrQuiz = $('gate-or-quiz');
    els.gateQuestion = $('gate-question');
    els.gateHint = $('gate-hint');
    els.gateOptions = $('gate-options');
    els.gateError = $('gate-error');
    els.gateSubmit = $('gate-submit');
    els.gateGuest = $('gate-guest');
    els.gateGuestHint = $('gate-guest-hint');
  }

  /* ---------------- 基础工具 ---------------- */

  function readPersisted(key) {
    try {
      return window.localStorage.getItem(STORAGE_PREFIX + key);
    } catch (err) {
      return null;
    }
  }

  function writePersisted(key, value) {
    try {
      window.localStorage.setItem(STORAGE_PREFIX + key, String(value));
    } catch (err) {
      // 忽略隐私模式下的存储失败
    }
  }

  function formatTime(ms) {
    var total = Math.max(0, Math.floor((ms || 0) / 1000));
    var m = Math.floor(total / 60);
    var s = total % 60;
    return m + ':' + (s < 10 ? '0' : '') + s;
  }

  function formatSpeed(value) {
    return (Math.abs(value - Math.round(value)) < 0.0001 ? value.toFixed(1) : String(value)) + 'x';
  }

  function findSong(id) {
    for (var i = 0; i < state.songs.length; i++) {
      if (state.songs[i].id === id) {
        return state.songs[i];
      }
    }
    return null;
  }

  function currentIndex() {
    for (var i = 0; i < state.songs.length; i++) {
      if (state.songs[i].id === state.currentId) {
        return i;
      }
    }
    return -1;
  }

  function coverUrl(song) {
    if (!song) {
      return '';
    }
    var base = '/api/cover/' + encodeURIComponent(song.id);
    return song.cover ? base + '?v=' + encodeURIComponent(song.cover) : base;
  }

  function apiGet(path) {
    return fetch(path, { cache: 'no-store' }).then(function (res) {
      if (!res.ok) {
        var err = new Error('http_' + res.status);
        err.status = res.status;
        if (res.status === 401) {
          handleAuthLost();
        }
        throw err;
      }
      return res.json();
    });
  }

  function toast(message) {
    if (!message) {
      return;
    }
    els.toast.textContent = message;
    els.toast.hidden = false;
    if (state.toastTimer >= 0) {
      clearTimeout(state.toastTimer);
    }
    state.toastTimer = setTimeout(function () {
      state.toastTimer = -1;
      els.toast.hidden = true;
    }, 1900);
  }

  function modeLabel(mode) {
    if (mode === 'SEQUENCE') {
      return t('modeSequence');
    }
    if (mode === 'SINGLE') {
      return t('modeSingle');
    }
    if (mode === 'SHUFFLE') {
      return t('modeShuffle');
    }
    return t('modeList');
  }

  function modeIcon(mode) {
    if (mode === 'SEQUENCE') {
      return ICONS.modeSequence;
    }
    if (mode === 'SINGLE') {
      return ICONS.modeSingle;
    }
    if (mode === 'SHUFFLE') {
      return ICONS.modeShuffle;
    }
    return ICONS.modeList;
  }

  /* ---------------- 静态文本与图标 ---------------- */

  function injectIcons() {
    els.btnBack.innerHTML = ICONS.back;
    els.btnPrev.innerHTML = ICONS.prev;
    els.btnNext.innerHTML = ICONS.next;
    els.btnQueue.innerHTML = ICONS.queue;
    els.btnLyricsMenu.innerHTML = ICONS.lyrics;
    els.btnDownload.innerHTML = ICONS.save;
    els.btnRefresh.innerHTML = ICONS.refresh;
    els.btnLibraryClose.innerHTML = ICONS.close;
    els.btnQueueClose.innerHTML = ICONS.close;
    els.btnLyricsMenuClose.innerHTML = ICONS.close;
    els.searchIcon.innerHTML = ICONS.search;
    els.searchClear.innerHTML = ICONS.xmark;
  }

  function applyStaticStrings() {
    document.title = t('appName');
    document.documentElement.lang = lang === 'en' ? 'en' : 'zh-CN';
    els.btnBack.setAttribute('aria-label', t('library'));
    els.btnBack.title = t('library');
    els.cover.setAttribute('aria-label', t('coverSwipe'));
    els.pagePlayer.setAttribute('aria-label', t('player'));
    els.pageLyrics.setAttribute('aria-label', t('lyrics'));
    els.lyricsCover.title = t('backToPlayer');
    els.lyricsCover.setAttribute('aria-label', t('backToPlayer'));
    els.btnPrev.setAttribute('aria-label', t('prev'));
    els.btnNext.setAttribute('aria-label', t('next'));
    els.btnQueue.setAttribute('aria-label', t('queueTitle'));
    els.btnQueue.title = t('queueTitle');
    els.btnLyricsMenu.setAttribute('aria-label', t('lyricsMenuTitle'));
    els.btnLyricsMenu.title = t('lyricsMenuTitle');
    els.progress.setAttribute('aria-label', t('progress'));
    els.btnSpeed.setAttribute('aria-label', t('speed'));
    els.btnSpeed.title = t('speed');
    els.btnDownload.setAttribute('aria-label', t('downloadSong'));
    els.btnDownload.title = t('downloadSong');
    els.speedPopPanel.setAttribute('aria-label', t('speed'));
    els.speedPopPanel.setAttribute('aria-valuemin', String(SPEEDS[0]));
    els.speedPopPanel.setAttribute('aria-valuemax', String(SPEEDS[SPEEDS.length - 1]));

    els.libraryTitle.textContent = t('library');
    els.librarySheet.setAttribute('aria-label', t('library'));
    els.btnRefresh.setAttribute('aria-label', t('refresh'));
    els.btnRefresh.title = t('refresh');
    els.btnLibraryClose.setAttribute('aria-label', t('close'));
    els.search.placeholder = t('searchPlaceholder');
    els.search.setAttribute('aria-label', t('searchPlaceholder'));
    els.searchClear.setAttribute('aria-label', t('clearSearch'));

    els.queueTitle.textContent = t('queueTitle');
    els.queueSheet.setAttribute('aria-label', t('queueTitle'));
    els.btnQueueClose.setAttribute('aria-label', t('close'));

    els.lyricsMenuTitle.textContent = t('lyricsMenuTitle');
    els.lyricsMenuSheet.setAttribute('aria-label', t('lyricsMenuTitle'));
    els.btnLyricsMenuClose.setAttribute('aria-label', t('close'));

    applyGateStaticStrings();
  }

  function applyGateStaticStrings() {
    if (els.gateTitle) {
      els.gateTitle.textContent = t('appName');
    }
    if (els.gatePanel) {
      els.gatePanel.setAttribute('aria-label', t('appName'));
    }
    if (els.gateIntro) {
      els.gateIntro.textContent = t('gateIntro');
    }
    if (els.gateSystem) {
      els.gateSystem.textContent = t('gateSystem');
    }
    if (els.gateSystemHint) {
      els.gateSystemHint.textContent = t('gateSystemHint');
    }
    if (els.gateSystemWaitTitle) {
      els.gateSystemWaitTitle.textContent = t('gateSystemWaitingTitle');
    }
    if (els.gateSystemCodeLabel) {
      els.gateSystemCodeLabel.textContent = t('gateSystemCodeLabel');
    }
    if (els.gateSystemWaitDesc) {
      els.gateSystemWaitDesc.textContent = t('gateSystemWaiting');
    }
    if (els.gateSystemCancel) {
      els.gateSystemCancel.textContent = t('gateSystemCancel');
    }
    if (els.gatePinInput) {
      els.gatePinInput.placeholder = t('gatePinPlaceholder');
      els.gatePinInput.setAttribute('aria-label', t('gatePinPlaceholder'));
    }
    if (els.gatePinSubmit) {
      els.gatePinSubmit.textContent = t('gatePinSubmit');
    }
    if (els.gatePinHint) {
      els.gatePinHint.textContent = t('gatePinHint');
    }
    if (els.gateOrQuiz) {
      els.gateOrQuiz.textContent = t('gateSystemOrQuiz');
    }
    if (els.gateSubmit) {
      els.gateSubmit.textContent = t('gateSubmit');
    }
    if (els.gateGuest) {
      els.gateGuest.textContent = t('gateGuest');
    }
    if (els.gateGuestHint) {
      els.gateGuestHint.textContent = t('gateGuestHint');
    }
  }

  /* ---------------- 播放模式与曲序 ---------------- */

  function ensureShuffleOrder(force) {
    var ids = state.songs.map(function (song) {
      return song.id;
    });
    var valid = state.shuffleOrder.length === ids.length && state.shuffleOrder.every(function (id) {
      return ids.indexOf(id) >= 0;
    });
    if (!force && valid && (!state.currentId || state.shuffleOrder.indexOf(state.currentId) >= 0)) {
      return;
    }
    for (var i = ids.length - 1; i > 0; i--) {
      var j = Math.floor(Math.random() * (i + 1));
      var tmp = ids[i];
      ids[i] = ids[j];
      ids[j] = tmp;
    }
    if (state.currentId) {
      var at = ids.indexOf(state.currentId);
      if (at > 0) {
        ids.splice(at, 1);
        ids.unshift(state.currentId);
      }
    }
    state.shuffleOrder = ids;
  }

  function maxStepsFor(dir) {
    var n = state.songs.length;
    if (n <= 1 || !state.currentId) {
      return 0;
    }
    if (state.mode === 'SHUFFLE') {
      ensureShuffleOrder(false);
      return Math.max(0, state.shuffleOrder.length - 1);
    }
    if (state.mode === 'SEQUENCE' && dir < 0) {
      return Math.max(0, currentIndex());
    }
    return n - 1;
  }

  /** 预览相对当前曲第 step 步的歌曲（0=当前）；不改动随机序与播放状态，规则对齐 App。 */
  function peekRelative(step) {
    var n = state.songs.length;
    if (n === 0) {
      return null;
    }
    if (!state.currentId) {
      return state.songs[0];
    }
    var steps = Math.trunc(step);
    if (steps === 0) {
      return findSong(state.currentId);
    }
    var dir = steps > 0 ? 1 : -1;
    var count = Math.min(Math.abs(steps), 10000);
    if (state.mode === 'SHUFFLE') {
      ensureShuffleOrder(false);
      var order = state.shuffleOrder;
      var pos = order.indexOf(state.currentId);
      if (pos < 0 || order.length === 0) {
        return findSong(state.currentId);
      }
      var target = ((pos + dir * count) % order.length + order.length) % order.length;
      return findSong(order[target]);
    }
    var cursor = currentIndex();
    if (cursor < 0) {
      cursor = dir > 0 ? n - 1 : 0;
    }
    for (var i = 0; i < count; i++) {
      var next = cursor + dir;
      if (next >= n) {
        next = 0;
      } else if (next < 0) {
        next = state.mode === 'SEQUENCE' ? 0 : n - 1;
      }
      if (next === cursor) {
        break;
      }
      cursor = next;
    }
    return state.songs[cursor] || null;
  }

  function queueIds() {
    if (state.mode === 'SHUFFLE') {
      ensureShuffleOrder(false);
      return state.shuffleOrder.slice();
    }
    return state.songs.map(function (song) {
      return song.id;
    });
  }

  function computeNextId(auto) {
    var n = state.songs.length;
    if (n === 0) {
      return null;
    }
    if (!state.currentId) {
      return state.songs[0].id;
    }
    if (state.mode === 'SHUFFLE') {
      ensureShuffleOrder(false);
      var pos = state.shuffleOrder.indexOf(state.currentId);
      if (pos < 0) {
        return state.songs[0].id;
      }
      return state.shuffleOrder[(pos + 1) % state.shuffleOrder.length];
    }
    var idx = currentIndex();
    if (idx < 0) {
      return state.songs[0].id;
    }
    if (state.mode === 'SEQUENCE' && auto && idx === n - 1) {
      return null;
    }
    return state.songs[(idx + 1) % n].id;
  }

  /* ---------------- 音频加载与播放控制 ---------------- */

  function setPlaying(flag) {
    state.isPlaying = flag;
    renderPlayButton();
  }

  function applySpeedToAudio() {
    try {
      els.audio.playbackRate = state.speed;
    } catch (err) {
      // 忽略未加载媒体时的速率设置异常
    }
  }

  function startAudio() {
    if (!state.currentId) {
      if (state.songs.length > 0) {
        selectSong(state.songs[0].id, true);
      }
      return;
    }
    var p = els.audio.play();
    if (p && typeof p.catch === 'function') {
      p.catch(function () {
        setPlaying(false);
      });
    }
  }

  function pauseAudioForSwitch() {
    var audio = els.audio;
    if (!audio) {
      return;
    }
    try {
      if (!audio.paused) {
        audio.pause();
      }
    } catch (err) {
      // 忽略暂停失败，后续仍会切换 src
    }
  }

  function selectSong(id, autoplay, startMs, keepFailures) {
    var song = findSong(id);
    if (!song) {
      return;
    }
    var audio = els.audio;
    if (!keepFailures) {
      state.failCount = 0;
    }
    if (state.skipTimer >= 0) {
      clearTimeout(state.skipTimer);
      state.skipTimer = -1;
    }
    if (state.currentId === id && audio.getAttribute('src')) {
      if (autoplay && audio.paused) {
        startAudio();
      }
      return;
    }
    state.audioSwitching = true;
    pauseAudioForSwitch();
    state.currentId = id;
    writePersisted('currentId', id);
    state.pinnedLine = -1;
    state.currentLine = -1;
    state.followSuspended = false;
    if (state.mode === 'SHUFFLE') {
      ensureShuffleOrder(false);
    }
    var token = ++state.loadToken;
    audio.src = '/api/stream/' + encodeURIComponent(id);
    audio.load();
    applySpeedToAudio();
    if (startMs && startMs > 0) {
      var onMeta = function () {
        audio.removeEventListener('loadedmetadata', onMeta);
        if (state.loadToken !== token) {
          return;
        }
        try {
          var dur = isFinite(audio.duration) && audio.duration > 0 ? audio.duration : (song.durationMs || 0) / 1000;
          audio.currentTime = Math.min(startMs / 1000, Math.max(0, dur - 0.05));
        } catch (err) {
          // 忽略无效的可定位时间
        }
        updateProgressUI();
      };
      audio.addEventListener('loadedmetadata', onMeta);
    }
    renderNowPlaying();
    loadLyrics(id);
    updateProgressUI();
    if (state.libraryOpen) {
      renderLibraryList();
    }
    if (state.queueOpen) {
      renderQueueList();
    }
    if (autoplay) {
      startAudio();
    }
  }

  function togglePlay() {
    if (state.songs.length === 0) {
      toast(t('libraryEmpty'));
      return;
    }
    if (!state.currentId) {
      selectSong(state.songs[0].id, true);
      return;
    }
    if (els.audio.paused) {
      startAudio();
    } else {
      els.audio.pause();
    }
    if (state.lyricActive) {
      state.followSuspended = false;
      if (state.followTimer >= 0) {
        clearTimeout(state.followTimer);
        state.followTimer = -1;
      }
      recenterLyrics(true);
    }
  }

  function goNext(auto) {
    if (state.songs.length === 0) {
      return;
    }
    if (!state.currentId) {
      selectSong(state.songs[0].id, true);
      return;
    }
    var nextId = computeNextId(auto);
    if (!nextId) {
      setPlaying(false);
      updateProgressUI();
      return;
    }
    if (nextId === state.currentId) {
      seekAudioMs(0);
      startAudio();
      return;
    }
    selectSong(nextId, true);
  }

  function goPrev() {
    if (state.songs.length === 0) {
      return;
    }
    if (!state.currentId) {
      selectSong(state.songs[0].id, true);
      return;
    }
    if ((els.audio.currentTime || 0) > PREV_RESTART_THRESHOLD_SEC) {
      seekAudioMs(0);
      return;
    }
    var prevId = null;
    if (state.mode === 'SHUFFLE') {
      ensureShuffleOrder(false);
      var order = state.shuffleOrder;
      var pos = order.indexOf(state.currentId);
      if (order.length > 0) {
        prevId = order[pos < 0 ? 0 : (pos - 1 + order.length) % order.length];
      }
    } else {
      var n = state.songs.length;
      var idx = currentIndex();
      if (idx < 0) {
        idx = 0;
      }
      var target = idx - 1;
      if (target < 0) {
        target = state.mode === 'SEQUENCE' ? 0 : n - 1;
      }
      prevId = state.songs[target].id;
    }
    if (!prevId) {
      return;
    }
    if (prevId === state.currentId) {
      seekAudioMs(0);
      startAudio();
      return;
    }
    selectSong(prevId, true);
  }

  function switchAdjacent(dir) {
    if (state.songs.length === 0) {
      return;
    }
    var target = null;
    if (!state.currentId) {
      target = state.songs[0];
    } else if (state.mode === 'SHUFFLE') {
      target = peekRelative(dir);
    } else {
      var n = state.songs.length;
      var idx = currentIndex();
      if (idx < 0) {
        idx = 0;
      }
      var at = idx + dir;
      if (at >= n) {
        at = 0;
      } else if (at < 0) {
        at = state.mode === 'SEQUENCE' ? 0 : n - 1;
      }
      target = state.songs[at];
    }
    if (target && target.id !== state.currentId) {
      selectSong(target.id, true);
    } else if (target) {
      startAudio();
    }
  }

  function handleEnded() {
    if (state.audioSwitching) {
      return;
    }
    if (state.songs.length === 0) {
      return;
    }
    if (state.mode === 'SINGLE') {
      seekAudioMs(0);
      startAudio();
      return;
    }
    if (state.mode === 'LIST' || state.mode === 'SHUFFLE') {
      goNext(true);
      return;
    }
    var idx = currentIndex();
    if (idx >= 0 && idx < state.songs.length - 1) {
      goNext(true);
    } else {
      setPlaying(false);
      updateProgressUI();
    }
  }

  function handleAudioError() {
    state.audioSwitching = false;
    if (!state.currentId) {
      return;
    }
    var failedId = state.currentId;
    setPlaying(false);
    toast(t('playFailed'));
    if (state.failCount >= 3) {
      return;
    }
    state.failCount++;
    if (state.skipTimer >= 0) {
      clearTimeout(state.skipTimer);
    }
    state.skipTimer = setTimeout(function () {
      state.skipTimer = -1;
      if (state.currentId !== failedId) {
        return;
      }
      var nextId = computeNextId(false);
      if (nextId && nextId !== failedId) {
        selectSong(nextId, true, 0, true);
      } else {
        setPlaying(false);
      }
    }, 1200);
  }

  function cycleMode() {
    var next = MODES[(MODES.indexOf(state.mode) + 1) % MODES.length];
    state.mode = next;
    if (state.mode === 'SHUFFLE') {
      ensureShuffleOrder(true);
    }
    writePersisted('mode', state.mode);
    renderModeButton();
    if (state.queueOpen) {
      renderQueueList();
    }
    toast(modeLabel(state.mode));
  }

  function setSpeed(value) {
    if (SPEEDS.indexOf(value) < 0) {
      value = 1.0;
    }
    if (state.speed === value) {
      return;
    }
    state.speed = value;
    writePersisted('speed', String(value));
    applySpeedToAudio();
    renderSpeedButton();
    if (state.speedPopOpen) {
      renderSpeedPop();
    }
  }

  function toggleFavorite() {
    if (state.role === 'guest') {
      toast(t('guestNoFavorite'));
      return;
    }
    var song = findSong(state.currentId);
    if (!song) {
      return;
    }
    var next = !song.fav;
    song.fav = next;
    renderFavorite(true);
    fetch('/api/favorite/' + encodeURIComponent(song.id), {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ favorite: next })
    }).then(function (res) {
      if (!res.ok) {
        var err = new Error('http_' + res.status);
        err.status = res.status;
        if (res.status === 401) {
          handleAuthLost();
        }
        throw err;
      }
      return res.json().then(function (data) {
        if (!data || !data.ok) {
          var bad = new Error('favorite_failed');
          bad.status = res.status;
          throw bad;
        }
        return data;
      });
    }).then(function (data) {
      var latest = findSong(song.id);
      if (latest) {
        latest.fav = !!data.favorite;
      }
      if (data.rev) {
        state.rev = data.rev;
      }
      renderFavorite(false);
      if (state.libraryOpen) {
        renderLibraryList();
      }
    }).catch(function (err) {
      var latest = findSong(song.id);
      if (latest) {
        latest.fav = !next;
      }
      renderFavorite(false);
      if (state.libraryOpen) {
        renderLibraryList();
      }
      if (err && err.status === 403) {
        toast(t('guestNoFavorite'));
      } else if (!err || err.status !== 401) {
        toast(t('favoriteFailed'));
      }
    });
  }

  /* ---------------- 进度与时间 ---------------- */

  function currentDurationMs() {
    var audio = els.audio;
    if (isFinite(audio.duration) && audio.duration > 0) {
      return audio.duration * 1000;
    }
    var song = findSong(state.currentId);
    return song ? Math.max(0, song.durationMs || 0) : 0;
  }

  function updateProgressUI() {
    var dur = currentDurationMs();
    var pos = state.draggingProgress ? state.progressPreviewMs
      : (state.audioSwitching ? 0 : Math.max(0, (els.audio.currentTime || 0) * 1000));
    var clamped = Math.max(0, Math.min(pos, dur > 0 ? dur : pos));
    var ratio = dur > 0 ? clamped / dur : 0;
    els.progressFill.style.width = (ratio * 100).toFixed(2) + '%';
    els.timeCur.textContent = formatTime(clamped);
    els.timeTotal.textContent = formatTime(dur);
    els.progress.setAttribute('aria-valuemax', String(Math.round(dur)));
    els.progress.setAttribute('aria-valuenow', String(Math.round(clamped)));
    els.progress.setAttribute('aria-valuetext', formatTime(clamped) + ' / ' + formatTime(dur));
  }

  function progressMsFromEvent(clientX) {
    var rect = els.progress.getBoundingClientRect();
    var ratio = Math.max(0, Math.min(1, (clientX - rect.left) / Math.max(1, rect.width)));
    return ratio * currentDurationMs();
  }

  function seekAudioMs(ms) {
    var dur = currentDurationMs();
    var clamped = Math.max(0, Math.min(ms, dur > 0 ? dur : ms));
    try {
      els.audio.currentTime = clamped / 1000;
    } catch (err) {
      // 忽略未加载媒体时的定位异常
    }
    updateProgressUI();
  }

  function savePosition() {
    if (!state.currentId || !els.audio) {
      return;
    }
    var pos = Math.max(0, Math.round((els.audio.currentTime || 0) * 1000));
    writePersisted('positionMs', pos);
  }

  function savePositionThrottled() {
    var now = Date.now();
    if (now - state.lastSaveAt >= 5000) {
      state.lastSaveAt = now;
      savePosition();
    }
  }

  /* ---------------- 渲染 ---------------- */

  function preloadNeighbors() {
    for (var k = -2; k <= 2; k++) {
      if (k === 0) {
        continue;
      }
      var song = peekRelative(k);
      if (!song || song.id === state.currentId) {
        continue;
      }
      var url = coverUrl(song);
      if (preloadedCovers.has(url)) {
        continue;
      }
      preloadedCovers.add(url);
      var img = new Image();
      img.decoding = 'async';
      img.src = url;
    }
    if (preloadedCovers.size > 120) {
      preloadedCovers.clear();
    }
  }

  function measureMarquee(el) {
    if (!el) {
      return;
    }
    var content = el.querySelector('.marquee-content');
    var primary = content ? content.querySelector('.marquee-text') : null;
    var text = el.dataset.marqueeText || '';
    if (!content || !primary || text.length === 0) {
      el.classList.remove('marquee-on');
      return;
    }
    var available = el.clientWidth;
    if (available <= 0) {
      el.classList.remove('marquee-on');
      return;
    }
    var textWidth = primary.getBoundingClientRect().width;
    if (!isFinite(textWidth) || textWidth <= available + 1) {
      el.classList.remove('marquee-on');
      return;
    }
    var distance = textWidth + MARQUEE_GAP;
    el.style.setProperty('--marquee-shift', (-distance).toFixed(1) + 'px');
    el.style.setProperty('--marquee-duration', Math.max(6, distance / 36).toFixed(2) + 's');
    el.classList.add('marquee-on');
  }

  function setMarqueeText(el, text) {
    if (!el) {
      return;
    }
    var value = text || '';
    el.dataset.marqueeText = value;
    el.setAttribute('aria-label', value);
    if (value.length > 0) {
      el.setAttribute('title', value);
    } else {
      el.removeAttribute('title');
    }
    el.classList.remove('marquee-on');
    el.textContent = '';
    var content = document.createElement('span');
    content.className = 'marquee-content';
    var primary = document.createElement('span');
    primary.className = 'marquee-text';
    primary.textContent = value;
    var dup = document.createElement('span');
    dup.className = 'marquee-text marquee-dup';
    dup.setAttribute('aria-hidden', 'true');
    dup.textContent = value;
    content.appendChild(primary);
    content.appendChild(dup);
    el.appendChild(content);
    measureMarquee(el);
  }

  function refreshMarquees() {
    measureMarquee(els.title);
    measureMarquee(els.lyricsTitle);
  }

  function updateLyricsMarqueeActivity() {
    if (!els.lyricsTitle) {
      return;
    }
    var visible = state.sideBySide || state.page === 'lyrics';
    var busy = false;
    if (typeof headSwipe !== 'undefined' && headSwipe) {
      busy = headSwipe.dragging || headSwipe.animating;
    }
    els.lyricsTitle.classList.toggle('marquee-paused', !visible || busy);
  }

  function setHeadLayerText(layer, song) {
    var titleEl = layer.querySelector('.head-title');
    var artistEl = layer.querySelector('.head-artist');
    var title = song ? (song.title || t('unknownSong')) : '';
    if (titleEl) {
      if (layer === els.headCur) {
        setMarqueeText(titleEl, title);
      } else {
        titleEl.classList.remove('marquee-on');
        titleEl.textContent = title;
      }
    }
    if (artistEl) {
      artistEl.textContent = song ? (song.artist || '') : '';
    }
  }

  function resetHeadLayers() {
    if (headSwipe.timer >= 0) {
      clearTimeout(headSwipe.timer);
      headSwipe.timer = -1;
    }
    headSwipe.offset = 0;
    headSwipe.width = 0;
    headSwipe.dragging = false;
    headSwipe.cancelled = false;
    headSwipe.animating = false;
    headSwipe.active = false;
    [els.headPrev, els.headCur, els.headNext].forEach(function (layer) {
      layer.classList.remove('anim');
      layer.style.transform = 'translate3d(0,0,0)';
    });
    els.headPrev.style.visibility = 'hidden';
    els.headNext.style.visibility = 'hidden';
    updateLyricsMarqueeActivity();
  }

  function clearBackgroundCover() {
    state.bgUrl = '';
    state.bgToken++;
    [els.bgImg, els.bgImgNext].forEach(function (img) {
      if (!img) {
        return;
      }
      img.onload = null;
      img.onerror = null;
      img.classList.add('is-empty');
    });
  }

  function setBackgroundCover(url) {
    if (!url) {
      clearBackgroundCover();
      return;
    }
    if (state.bgUrl === url || !els.bgImg || !els.bgImgNext) {
      return;
    }
    state.bgUrl = url;
    var token = ++state.bgToken;
    var frontIsBase = state.bgFrontKey !== 'next';
    var outgoing = frontIsBase ? els.bgImg : els.bgImgNext;
    var incoming = frontIsBase ? els.bgImgNext : els.bgImg;
    incoming.onload = function () {
      if (token !== state.bgToken || state.bgUrl !== url) {
        return;
      }
      incoming.onload = null;
      incoming.onerror = null;
      outgoing.classList.add('is-empty');
      incoming.classList.remove('is-empty');
      state.bgFrontKey = frontIsBase ? 'next' : 'base';
    };
    incoming.onerror = function () {
      if (token === state.bgToken) {
        incoming.onerror = null;
        if (state.bgUrl === url) {
          state.bgUrl = '';
        }
      }
    };
    incoming.classList.add('is-empty');
    incoming.src = url;
  }

  function renderNowPlaying() {
    var song = findSong(state.currentId);
    resetHeadLayers();
    if (!song) {
      var emptyTitle = t('libraryEmptyShort');
      setMarqueeText(els.title, emptyTitle);
      els.artist.textContent = '';
      setMarqueeText(els.lyricsTitle, emptyTitle);
      els.lyricsArtist.textContent = '';
      clearBackgroundCover();
      setFavEnabled(false);
      setDownloadEnabled(false);
      renderFavorite(false);
      if (mainScrubber) {
        mainScrubber.renderIdle();
      }
      if (miniScrubber) {
        miniScrubber.renderIdle();
      }
      return;
    }
    var titleText = song.title || t('unknownSong');
    var artistText = song.artist || '';
    setMarqueeText(els.title, titleText);
    els.artist.textContent = artistText;
    setMarqueeText(els.lyricsTitle, titleText);
    els.lyricsArtist.textContent = artistText;
    setBackgroundCover(coverUrl(song));
    setFavEnabled(true);
    setDownloadEnabled(true);
    renderFavorite(false);
    if (mainScrubber) {
      mainScrubber.renderIdle();
    }
    if (miniScrubber) {
      miniScrubber.renderIdle();
    }
    preloadNeighbors();
    if (state.queueOpen) {
      renderQueueList();
    }
  }

  function setFavEnabled(enabled) {
    els.btnFav.disabled = !enabled;
    els.btnFav2.disabled = !enabled;
  }

  function setDownloadEnabled(enabled) {
    els.btnDownload.disabled = !enabled;
  }

  function downloadCurrentSong() {
    var song = findSong(state.currentId);
    if (!song) {
      return;
    }
    var name = song.downloadName || ((song.title || t('unknownSong')) +
      (song.artist ? ' - ' + song.artist : ''));
    var anchor = document.createElement('a');
    anchor.href = '/api/stream/' + encodeURIComponent(song.id);
    anchor.download = name;
    anchor.style.display = 'none';
    document.body.appendChild(anchor);
    anchor.click();
    document.body.removeChild(anchor);
  }

  function renderFavorite(pop) {
    var song = findSong(state.currentId);
    var fav = !!(song && song.fav);
    var html = fav ? ICONS.heartFill : ICONS.heart;
    var label = fav ? t('unfavorite') : t('favorite');
    [els.btnFav, els.btnFav2].forEach(function (btn) {
      btn.innerHTML = html;
      btn.classList.toggle('on', fav);
      btn.setAttribute('aria-label', label);
      btn.setAttribute('aria-pressed', fav ? 'true' : 'false');
      if (pop) {
        btn.classList.remove('fav-pop');
        // 触发重排以重播动画
        void btn.offsetWidth;
        btn.classList.add('fav-pop');
      }
    });
  }

  function renderPlayButton() {
    els.btnPlay.innerHTML = state.isPlaying ? ICONS.pause : ICONS.play;
    els.btnPlay.setAttribute('aria-label', state.isPlaying ? t('pause') : t('play'));
  }

  function renderModeButton() {
    els.btnMode.innerHTML = modeIcon(state.mode);
    els.btnMode.setAttribute('aria-label', t('modeLabel') + ': ' + modeLabel(state.mode));
    els.btnMode.title = modeLabel(state.mode);
  }

  function renderSpeedButton() {
    els.btnSpeed.textContent = formatSpeed(state.speed);
    els.btnSpeed.setAttribute('aria-label', t('speed') + ' ' + formatSpeed(state.speed));
  }

  function renderDots() {
    els.dots.forEach(function (dot, index) {
      dot.classList.toggle('active', (index === 1) === (state.page === 'lyrics'));
    });
    document.body.classList.toggle('on-lyrics', state.page === 'lyrics');
  }

  function updateLyricsMenuButton() {
    var hasLines = currentLyricLines().length > 0;
    var loading = state.lyricsLoading && state.lyricsSongId === state.currentId;
    els.btnLyricsMenu.classList.toggle('strong', !hasLines && !loading);
  }

  /* ---------------- 歌词 ---------------- */

  function emptyLyricsPayload(songId) {
    return {
      songId: songId || '',
      hasLyrics: false,
      hasTimeline: false,
      hasTranslation: false,
      hasRomaji: false,
      copyright: '',
      source: '',
      networkFailed: false,
      lines: []
    };
  }

  function isOnlineLyricsSource(source) {
    return source === 'netease' || source === 'qq';
  }

  function sourceLyricsCacheKey(songId, source) {
    return songId + '\n' + source;
  }

  function fetchDefaultLyrics(id, token) {
    apiGet('/api/lyrics/' + encodeURIComponent(id)).then(function (data) {
      if (token !== state.lyricsRequestSeq || state.currentId !== id || state.lyricsSource !== 'default') {
        return;
      }
      state.lyricsCache.set(id, data);
      applyLyrics(data);
    }).catch(function () {
      if (token !== state.lyricsRequestSeq || state.currentId !== id || state.lyricsSource !== 'default') {
        return;
      }
      applyLyrics(emptyLyricsPayload(id));
    });
  }

  function loadLyrics(id) {
    state.lyricsSource = 'default';
    state.lyricsSongId = id;
    state.pinnedLine = -1;
    state.currentLine = -1;
    var token = ++state.lyricsRequestSeq;
    var cached = state.lyricsCache.get(id);
    if (cached) {
      state.lyricsLoading = false;
      applyLyrics(cached);
      return;
    }
    state.lyrics = null;
    state.lyricsLoading = true;
    renderLyrics();
    fetchDefaultLyrics(id, token);
  }

  function restoreSourceLyrics(id, source, payload) {
    state.lyricsSongId = id;
    state.lyricsSource = source;
    state.lyrics = payload;
    state.lyricsLoading = false;
    state.pinnedLine = -1;
    state.currentLine = -1;
    state.lyricsAnimate = true;
    renderLyrics();
    if (payload && payload.hasLyrics && state.lyricActive) {
      jumpToCurrentLine();
    }
  }

  function rollbackSourceLyricsFailure(id, source, snapshot, networkFailed) {
    if (state.currentId !== id || state.lyricsSource !== source) {
      return;
    }
    toast(t(networkFailed ? 'lyricsSearchFailed' : 'lyricsSourceEmpty'));
    var prevSource = snapshot.source;
    var prevPayload = snapshot.lyrics;
    if (!prevPayload && isOnlineLyricsSource(prevSource)) {
      prevPayload = state.lyricsSourceCache.get(sourceLyricsCacheKey(id, prevSource)) || null;
    }
    state.lyricsRequestSeq++;
    if (prevSource === 'default' && !prevPayload) {
      loadLyrics(id);
      return;
    }
    if (prevPayload) {
      restoreSourceLyrics(id, prevSource, prevPayload);
      return;
    }
    loadLyrics(id);
  }

  function fetchSourceLyrics(id, source, snapshot) {
    var token = ++state.lyricsRequestSeq;
    state.lyricsSongId = id;
    state.lyricsSource = source;
    state.pinnedLine = -1;
    state.currentLine = -1;
    state.lyrics = null;
    state.lyricsLoading = true;
    renderLyrics();
    apiGet('/api/lyrics/' + encodeURIComponent(id) + '?source=' + encodeURIComponent(source))
      .then(function (data) {
        if (token !== state.lyricsRequestSeq || state.currentId !== id || state.lyricsSource !== source) {
          return;
        }
        if (data && data.hasLyrics) {
          state.lyricsSourceCache.set(sourceLyricsCacheKey(id, source), data);
          applyLyrics(data);
          return;
        }
        rollbackSourceLyricsFailure(id, source, snapshot, !!(data && data.networkFailed));
      }).catch(function (err) {
        if (token !== state.lyricsRequestSeq || state.currentId !== id || state.lyricsSource !== source) {
          return;
        }
        if (err && err.status === 401) {
          state.lyricsLoading = false;
          return;
        }
        rollbackSourceLyricsFailure(id, source, snapshot, true);
      });
  }

  function switchLyricsSource(source) {
    var song = findSong(state.currentId);
    if (!song) {
      return;
    }
    if (source !== 'default' && !isOnlineLyricsSource(source)) {
      return;
    }
    closeLyricsMenu();
    if (source === state.lyricsSource) {
      return;
    }
    var id = song.id;
    var snapshot = {
      source: state.lyricsSource,
      lyrics: state.lyrics
    };
    if (source === 'default') {
      state.lyricsSource = 'default';
      state.lyricsSongId = id;
      state.pinnedLine = -1;
      state.currentLine = -1;
      var defaultToken = ++state.lyricsRequestSeq;
      var cachedDefault = state.lyricsCache.get(id);
      if (cachedDefault) {
        state.lyricsLoading = false;
        applyLyrics(cachedDefault);
        return;
      }
      state.lyrics = null;
      state.lyricsLoading = true;
      renderLyrics();
      fetchDefaultLyrics(id, defaultToken);
      return;
    }
    var cachedSource = state.lyricsSourceCache.get(sourceLyricsCacheKey(id, source));
    if (cachedSource) {
      state.lyricsSongId = id;
      state.lyricsSource = source;
      state.lyricsLoading = false;
      state.pinnedLine = -1;
      state.currentLine = -1;
      state.lyricsRequestSeq++;
      applyLyrics(cachedSource);
      return;
    }
    fetchSourceLyrics(id, source, snapshot);
  }

  function applyLyrics(data) {
    if (data && data.songId && data.songId !== state.currentId) {
      return;
    }
    state.lyrics = data || emptyLyricsPayload(state.currentId);
    state.lyricsLoading = false;
    state.pinnedLine = -1;
    state.currentLine = -1;
    state.lyricsAnimate = true;
    renderLyrics();
    if (state.lyricActive) {
      jumpToCurrentLine();
    }
  }

  function currentLyricLines() {
    return state.lyrics && state.lyrics.hasLyrics && state.lyrics.lines ? state.lyrics.lines : [];
  }

  function updateLyricsEmpty() {
    var lines = currentLyricLines();
    var loading = state.lyricsLoading && state.lyricsSongId === state.currentId;
    var show = lines.length === 0;
    els.lyricsEmpty.hidden = !show;
    if (!show) {
      return;
    }
    var kind = loading ? 'loading' : 'empty';
    if (els.lyricsEmpty.dataset.kind === kind) {
      return;
    }
    els.lyricsEmpty.dataset.kind = kind;
    els.lyricsEmpty.textContent = '';
    if (loading) {
      els.lyricsEmpty.removeAttribute('aria-label');
      var spinner = document.createElement('div');
      spinner.className = 'spinner';
      els.lyricsEmpty.appendChild(spinner);
    } else {
      var icon = document.createElement('span');
      icon.className = 'lyrics-empty-icon';
      icon.innerHTML = ICONS.musicSlash;
      var text = document.createElement('span');
      text.className = 'lyrics-empty-text';
      text.textContent = t('noLyrics');
      els.lyricsEmpty.appendChild(icon);
      els.lyricsEmpty.appendChild(text);
      els.lyricsEmpty.setAttribute('aria-label', t('noLyrics'));
    }
  }

  function buildCopyrightElement(text) {
    var el = document.createElement('div');
    el.className = 'lyric-copyright';
    el.textContent = text;
    return el;
  }

  function renderLyrics() {
    var list = els.lyricsList;
    list.classList.remove('switch-in');
    list.textContent = '';
    state.lineEls = [];
    var payload = state.lyrics;
    var lines = payload && payload.hasLyrics && payload.lines ? payload.lines : [];
    var hasLines = lines.length > 0;
    var canTr = !!(payload && payload.hasTranslation && hasLines);
    var canRo = !!(payload && payload.hasRomaji && hasLines);
    var showTr = canTr && state.showTranslation;
    var showRo = canRo && state.showRomaji;
    state.currentLine = -1;
    updateLyricsEmpty();
    updateLyricsMenuButton();
    if (hasLines) {
      var copyright = payload.copyright || '';
      if (copyright) {
        list.appendChild(buildCopyrightElement(copyright));
      }
      var frag = document.createDocumentFragment();
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i];
        var row = document.createElement('div');
        row.className = 'lyric-line';
        row.dataset.index = String(i);
        row.setAttribute('role', 'button');
        row.setAttribute('tabindex', '0');
        var textEl = document.createElement('span');
        textEl.className = 'lyric-text';
        textEl.textContent = line.text || '♪';
        row.appendChild(textEl);
        if (showRo && line.ro) {
          var ro = document.createElement('span');
          ro.className = 'lyric-ro';
          ro.textContent = line.ro;
          row.appendChild(ro);
        }
        if (showTr && line.tr) {
          var tr = document.createElement('span');
          tr.className = 'lyric-tr';
          tr.textContent = line.tr;
          row.appendChild(tr);
        }
        frag.appendChild(row);
        state.lineEls.push(row);
      }
      list.appendChild(frag);
      if (copyright) {
        list.appendChild(buildCopyrightElement(copyright));
      }
      if (state.lyricsAnimate) {
        void list.offsetWidth;
        list.classList.add('switch-in');
      }
    }
    state.lyricsAnimate = false;
    if (state.lyricsMenuOpen) {
      renderLyricsMenu();
    }
  }

  function computeLineIndex(lines, ms) {
    var pinned = state.pinnedLine;
    if (pinned >= 0 && pinned < lines.length && lines[pinned].t <= ms) {
      var end = pinned;
      while (end + 1 < lines.length && lines[end + 1].t === lines[pinned].t) {
        end++;
      }
      var nextT = end + 1 < lines.length ? lines[end + 1].t : Infinity;
      if (ms < nextT) {
        return pinned;
      }
    }
    if (pinned >= 0) {
      state.pinnedLine = -1;
    }
    var low = 0;
    var high = lines.length - 1;
    var answer = -1;
    while (low <= high) {
      var mid = (low + high) >> 1;
      if (lines[mid].t <= ms) {
        answer = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return answer;
  }

  function applyLineClasses() {
    for (var i = 0; i < state.lineEls.length; i++) {
      state.lineEls[i].classList.toggle('current', i === state.currentLine);
    }
  }

  /** 当前行中心对齐到窗口 Y = state.focusY（竖屏 H/2-96、并排 H/2-48、紧凑 band 中心）。 */
  function scrollToLine(index, smooth) {
    var el = state.lineEls[index];
    var vp = els.lyricsViewport;
    if (!el) {
      return;
    }
    var vpRect = vp.getBoundingClientRect();
    if (vpRect.height <= 0) {
      return;
    }
    var rect = el.getBoundingClientRect();
    var target = vp.scrollTop + (rect.top + rect.height / 2 - state.focusY);
    var top = Math.max(0, target);
    state.programmaticScrollUntil = performance.now() + (smooth ? 750 : 180);
    if (smooth && typeof vp.scrollTo === 'function') {
      vp.scrollTo({ top: top, behavior: 'smooth' });
    } else {
      vp.scrollTop = top;
    }
  }

  function updateLyricsHighlight() {
    if (!state.lyricActive) {
      return;
    }
    var lines = currentLyricLines();
    if (lines.length === 0) {
      return;
    }
    var ms = (els.audio.currentTime || 0) * 1000;
    var idx = computeLineIndex(lines, ms);
    if (idx !== state.currentLine) {
      state.currentLine = idx;
      applyLineClasses();
      if (!state.followSuspended && idx >= 0) {
        scrollToLine(idx, true);
      }
    }
  }

  function jumpToCurrentLine() {
    if (state.followTimer >= 0) {
      clearTimeout(state.followTimer);
      state.followTimer = -1;
    }
    state.followSuspended = false;
    var lines = currentLyricLines();
    if (lines.length === 0) {
      return;
    }
    var idx = computeLineIndex(lines, (els.audio.currentTime || 0) * 1000);
    state.currentLine = idx;
    applyLineClasses();
    if (idx >= 0) {
      scrollToLine(idx, false);
    } else {
      state.programmaticScrollUntil = performance.now() + 180;
      els.lyricsViewport.scrollTop = 0;
    }
  }

  function recenterLyrics(smooth) {
    var lines = currentLyricLines();
    if (lines.length === 0) {
      return;
    }
    var idx = state.currentLine >= 0 ? state.currentLine : computeLineIndex(lines, (els.audio.currentTime || 0) * 1000);
    if (idx >= 0) {
      scrollToLine(idx, smooth);
    }
  }

  function noteUserLyricInteraction() {
    if (!state.lyricActive) {
      return;
    }
    state.followSuspended = true;
    if (state.followTimer >= 0) {
      clearTimeout(state.followTimer);
    }
    state.followTimer = setTimeout(function () {
      state.followTimer = -1;
      if (!state.lyricActive) {
        return;
      }
      state.followSuspended = false;
      recenterLyrics(true);
    }, FOLLOW_RESUME_MS);
  }

  function seekToLine(index) {
    var lines = currentLyricLines();
    if (!lines[index]) {
      return;
    }
    state.pinnedLine = index;
    seekAudioMs(lines[index].t);
    state.currentLine = index;
    state.followSuspended = false;
    if (state.followTimer >= 0) {
      clearTimeout(state.followTimer);
      state.followTimer = -1;
    }
    applyLineClasses();
    scrollToLine(index, true);
    updateProgressUI();
    if (els.audio.paused) {
      startAudio();
    }
  }

  /** 歌词文案/开关重绘后恢复高亮并滚动到当前行（切开关用平滑）。 */
  function refreshLyricsView(smooth) {
    if (!state.lyricActive) {
      return;
    }
    state.followSuspended = false;
    if (state.followTimer >= 0) {
      clearTimeout(state.followTimer);
      state.followTimer = -1;
    }
    var lines = currentLyricLines();
    if (lines.length === 0) {
      return;
    }
    state.currentLine = computeLineIndex(lines, (els.audio.currentTime || 0) * 1000);
    applyLineClasses();
    if (state.currentLine >= 0) {
      scrollToLine(state.currentLine, !!smooth);
    }
  }

  function activateLyrics() {
    state.lyricActive = true;
    jumpToCurrentLine();
  }

  function deactivateLyrics() {
    state.lyricActive = false;
    if (state.followTimer >= 0) {
      clearTimeout(state.followTimer);
      state.followTimer = -1;
    }
    state.followSuspended = false;
  }

  /* ---------------- 布局（竖屏 / 并排 / 紧凑） ---------------- */

  function safeTopPx() {
    var value = parseFloat(getComputedStyle(els.topbar).paddingTop);
    return isFinite(value) ? value : 0;
  }

  function updateLayoutVars() {
    var w = window.innerWidth;
    var h = window.innerHeight;
    var safeTop = safeTopPx();
    var wide = w >= 600;
    document.body.classList.toggle('wide-player', wide && !state.sideBySide);
    var cover;
    var focusY;
    var padTop;
    var padBottom;
    var sidePad;
    var infoMarginTop;
    if (layout.mode === 'sbs') {
      var wideCover = Math.max(150, Math.min(w * 0.62 - 32 - 24, h * 0.52));
      var colW = w * 0.5;
      cover = Math.max(120, Math.min(wideCover * 0.85, h - (safeTop + 48) - 12 - 84 - (160 + 44), colW - 32));
      focusY = h / 2 - 48;
      var blank = Math.min(240, Math.max(72, h * 0.3));
      padTop = blank;
      padBottom = blank;
      sidePad = Math.max(40, (colW - 620) / 2);
      infoMarginTop = 16;
    } else if (wide) {
      var compactWide = h < 480;
      var wideMin = compactWide ? 120 : 150;
      var wideRatio = compactWide ? 0.46 : 0.52;
      cover = Math.max(wideMin, Math.min(w * 0.62 - 32 - 24, h * wideRatio));
      focusY = h / 2 - 96;
      padTop = Math.max(0, h * 0.4 - 114 - safeTop);
      padBottom = h * 0.4;
      sidePad = Math.max(40, (w - 620) / 2);
      infoMarginTop = compactWide ? 8 : 16;
    } else if (layout.mode === 'compact') {
      cover = Math.max(72, Math.min(130, h - safeTop - 24 - 56 - 120, w - 32));
      var bandTop = safeTop + 48 + 8;
      var bandBottom = Math.max(bandTop + 48, h - 120);
      var bandCenter = (bandTop + bandBottom) / 2;
      focusY = bandCenter;
      padTop = bandCenter;
      padBottom = h - bandCenter;
      sidePad = Math.max(40, (w - 620) / 2);
      infoMarginTop = 4;
    } else {
      cover = Math.max(190, Math.min(w - 32, h * 0.40));
      focusY = h / 2 - 96;
      padTop = Math.max(0, h * 0.4 - 114 - safeTop);
      padBottom = h * 0.4;
      sidePad = Math.max(40, (w - 620) / 2);
      infoMarginTop = 24;
    }
    state.focusY = focusY;
    var rootStyle = document.documentElement.style;
    rootStyle.setProperty('--cover-size', cover.toFixed(1) + 'px');
    rootStyle.setProperty('--info-margin-top', infoMarginTop + 'px');
    rootStyle.setProperty('--lyric-side-padding', sidePad.toFixed(1) + 'px');
    rootStyle.setProperty('--lyric-pad-top', padTop.toFixed(1) + 'px');
    rootStyle.setProperty('--lyric-pad-bottom', padBottom.toFixed(1) + 'px');
    refreshMarquees();
  }

  function applyPageTransform(anim) {
    if (state.sideBySide) {
      els.pages.classList.remove('anim');
      els.pages.style.transform = '';
      return;
    }
    var w = window.innerWidth;
    els.pages.classList.toggle('anim', !!anim);
    els.pages.style.transform = 'translate3d(' + (state.page === 'lyrics' ? -w : 0) + 'px,0,0)';
  }

  function setPage(page, anim) {
    if (page !== 'player' && page !== 'lyrics') {
      page = 'player';
    }
    state.page = page;
    if (page === 'lyrics') {
      activateLyrics();
    } else {
      deactivateLyrics();
    }
    if (!state.sideBySide) {
      applyPageTransform(anim !== false);
    }
    renderDots();
    updateLyricsMarqueeActivity();
  }

  function applyLayoutMode(initial) {
    var prevMode = layout.mode;
    var sbs = mqSbs.matches;
    var compact = !sbs && mqCompact.matches;
    var wide = window.innerWidth >= 600;
    layout.mode = sbs ? 'sbs' : (compact ? 'compact' : 'normal');
    state.sideBySide = sbs;
    state.compact = compact;
    document.body.classList.toggle('side-by-side', sbs);
    document.body.classList.toggle('compact', compact);
    document.body.classList.toggle('wide-player', wide && !sbs);
    if (sbs) {
      if (els.dock.parentNode !== els.pagePlayer) {
        els.pagePlayer.appendChild(els.dock);
      }
    } else if (els.dock.parentNode !== els.stage) {
      els.stage.appendChild(els.dock);
    }
    closeSpeedPop();
    updateLayoutVars();
    updateLyricsMarqueeActivity();
    if (sbs) {
      els.pages.classList.remove('anim');
      els.pages.style.transform = '';
      activateLyrics();
    } else {
      if (state.page === 'lyrics') {
        activateLyrics();
      } else {
        deactivateLyrics();
      }
      applyPageTransform(false);
    }
    renderDots();
    if (!initial && layout.mode !== prevMode) {
      requestAnimationFrame(function () {
        if (state.lyricActive) {
          jumpToCurrentLine();
        }
      });
    }
  }

  /* ---------------- 曲库拉取与轮询 ---------------- */

  function updatePollTimer() {
    if (state.pollTimer >= 0) {
      clearInterval(state.pollTimer);
      state.pollTimer = -1;
    }
    if (!state.authenticated || state.lowPower) {
      return;
    }
    state.pollTimer = setInterval(function () {
      if (document.visibilityState === 'visible' && state.authenticated) {
        refreshLibrary(false);
      }
    }, POLL_INTERVAL_MS);
  }

  function applyLowPower(value) {
    var next = !!value;
    if (state.lowPower === next) {
      return;
    }
    state.lowPower = next;
    updatePollTimer();
    if (state.libraryOpen) {
      renderLibraryList();
    }
  }

  function reconcileAfterLibraryChange() {
    if (state.mode === 'SHUFFLE') {
      ensureShuffleOrder(true);
    }
    if (state.currentId && !findSong(state.currentId)) {
      try {
        els.audio.pause();
        els.audio.removeAttribute('src');
        els.audio.load();
      } catch (err) {
        // 忽略空源重置异常
      }
      state.currentId = '';
      state.lyrics = null;
      state.currentLine = -1;
      state.pinnedLine = -1;
      var first = state.songs[0];
      if (first) {
        selectSong(first.id, false);
      } else {
        renderNowPlaying();
        renderLyrics();
        updateProgressUI();
        if (state.queueOpen) {
          renderQueueList();
        }
      }
      return;
    }
    if (!state.currentId && state.songs.length > 0) {
      var savedId = state.savedCurrentId && findSong(state.savedCurrentId) ? state.savedCurrentId : '';
      var targetId = savedId || state.songs[0].id;
      var startMs = savedId ? state.savedPositionMs : 0;
      state.savedCurrentId = '';
      state.savedPositionMs = 0;
      selectSong(targetId, false, startMs);
      return;
    }
    renderNowPlaying();
    if (state.libraryOpen) {
      renderLibraryList();
    }
    if (state.queueOpen) {
      renderQueueList();
    }
  }

  function refreshLibrary(manual) {
    if (!state.authenticated) {
      return Promise.resolve(false);
    }
    if (state.refreshing && !manual) {
      return Promise.resolve(false);
    }
    state.refreshing = true;
    var url = '/api/library' + (state.rev ? '?rev=' + encodeURIComponent(state.rev) : '');
    return apiGet(url).then(function (data) {
      state.refreshing = false;
      applyLowPower(!!data.lowPower);
      if (!data.unchanged) {
        state.songs = Array.isArray(data.songs) ? data.songs : [];
        state.rev = data.rev || '';
        reconcileAfterLibraryChange();
      }
      return true;
    }).catch(function (err) {
      state.refreshing = false;
      if (manual && (!err || err.status !== 401)) {
        toast(t('connectFailed'));
      }
      return false;
    });
  }

  /* ---------------- 半模态通用 ---------------- */

  function showSheet(el) {
    el.hidden = false;
    requestAnimationFrame(function () {
      requestAnimationFrame(function () {
        if (!el.hidden) {
          el.classList.add('open');
        }
      });
    });
  }

  function hideSheet(el) {
    el.classList.remove('open');
    setTimeout(function () {
      if (!el.classList.contains('open')) {
        el.hidden = true;
      }
    }, 280);
  }

  /* ---------------- 曲库抽屉 ---------------- */

  function openLibrary() {
    if (state.libraryOpen) {
      return;
    }
    closeQueue();
    closeLyricsMenu();
    closeSpeedPop();
    state.libraryOpen = true;
    renderLibraryList();
    showSheet(els.library);
  }

  function closeLibrary() {
    if (!state.libraryOpen) {
      return;
    }
    state.libraryOpen = false;
    if (typeof els.search.blur === 'function') {
      els.search.blur();
    }
    hideSheet(els.library);
  }

  function appendSongRow(frag, song, withClass) {
    var row = document.createElement('button');
    row.type = 'button';
    row.className = withClass + (song.id === state.currentId ? ' current' : '');
    row.dataset.id = song.id;
    var img = document.createElement('img');
    img.className = 'lib-cover';
    img.loading = 'lazy';
    img.alt = '';
    img.src = coverUrl(song);
    var text = document.createElement('span');
    text.className = 'lib-text';
    var title = document.createElement('span');
    title.className = 'lib-title';
    title.textContent = song.title || t('unknownSong');
    var artist = document.createElement('span');
    artist.className = 'lib-artist';
    artist.textContent = song.artist || '';
    text.appendChild(title);
    text.appendChild(artist);
    row.appendChild(img);
    row.appendChild(text);
    if (song.id === state.currentId) {
      var now = document.createElement('span');
      now.className = 'lib-now';
      now.innerHTML = ICONS.playing;
      row.appendChild(now);
    }
    frag.appendChild(row);
  }

  function renderLibraryList() {
    var query = (state.search || '').trim().toLowerCase();
    var filtered = state.songs.filter(function (song) {
      if (!query) {
        return true;
      }
      return (song.title || '').toLowerCase().indexOf(query) >= 0 ||
        (song.artist || '').toLowerCase().indexOf(query) >= 0 ||
        (song.album || '').toLowerCase().indexOf(query) >= 0;
    });
    els.libraryMeta.textContent = t('countSongs', { n: state.songs.length }) + ' · ' +
      (state.lowPower ? t('lowPowerOn') : t('lowPowerOff'));
    els.libraryList.textContent = '';
    var emptyText = state.songs.length === 0 ? t('libraryEmpty') : (filtered.length === 0 ? t('noMatch') : '');
    els.libraryEmpty.hidden = emptyText.length === 0;
    els.libraryEmpty.textContent = emptyText;
    els.libraryList.hidden = emptyText.length > 0;
    if (emptyText.length > 0) {
      return;
    }
    var frag = document.createDocumentFragment();
    for (var i = 0; i < filtered.length; i++) {
      appendSongRow(frag, filtered[i], 'lib-row');
    }
    els.libraryList.appendChild(frag);
  }

  /* ---------------- 播放队列面板 ---------------- */

  function openQueue() {
    if (state.queueOpen) {
      return;
    }
    closeLibrary();
    closeLyricsMenu();
    closeSpeedPop();
    state.queueOpen = true;
    renderQueueList();
    showSheet(els.queue);
  }

  function closeQueue() {
    if (!state.queueOpen) {
      return;
    }
    state.queueOpen = false;
    hideSheet(els.queue);
  }

  function renderQueueList() {
    var ids = queueIds();
    var songs = [];
    for (var i = 0; i < ids.length; i++) {
      var song = findSong(ids[i]);
      if (song) {
        songs.push(song);
      }
    }
    els.queueMeta.textContent = t('countSongs', { n: songs.length });
    els.queueList.textContent = '';
    els.queueEmpty.hidden = songs.length > 0;
    els.queueEmpty.textContent = t('queueEmpty');
    els.queueList.hidden = songs.length === 0;
    if (songs.length === 0) {
      return;
    }
    var frag = document.createDocumentFragment();
    for (var j = 0; j < songs.length; j++) {
      appendSongRow(frag, songs[j], 'lib-row');
    }
    els.queueList.appendChild(frag);
  }

  /* ---------------- 歌词菜单（歌词来源 + 翻译/罗马音开关） ---------------- */

  function lyricsMenuAvailability() {
    var lines = currentLyricLines();
    var payload = state.lyrics;
    return {
      canTr: !!(payload && payload.hasTranslation && lines.length > 0),
      canRo: !!(payload && payload.hasRomaji && lines.length > 0)
    };
  }

  function buildMenuRow(iconName, label, checked, onToggle) {
    var row = document.createElement('div');
    row.className = 'menu-row';
    row.setAttribute('role', 'switch');
    row.setAttribute('aria-checked', checked ? 'true' : 'false');
    row.setAttribute('tabindex', '0');
    var icon = document.createElement('span');
    icon.className = 'menu-icon';
    icon.innerHTML = ICONS[iconName];
    var text = document.createElement('span');
    text.className = 'menu-label';
    text.textContent = label;
    var sw = document.createElement('span');
    sw.className = 'switch' + (checked ? ' on' : '');
    var knob = document.createElement('span');
    knob.className = 'switch-knob';
    sw.appendChild(knob);
    row.appendChild(icon);
    row.appendChild(text);
    row.appendChild(sw);
    row.addEventListener('click', function () {
      onToggle();
    });
    row.addEventListener('keydown', function (e) {
      if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault();
        onToggle();
      }
    });
    return row;
  }

  function toggleLyricsOption(kind) {
    if (kind === 'translation') {
      state.showTranslation = !state.showTranslation;
      writePersisted('showTranslation', String(state.showTranslation));
    } else {
      state.showRomaji = !state.showRomaji;
      writePersisted('showRomaji', String(state.showRomaji));
    }
    renderLyrics();
    if (state.lyricActive) {
      refreshLyricsView(true);
    }
  }

  function buildMenuSectionTitle(text) {
    var el = document.createElement('div');
    el.className = 'menu-section-title';
    el.textContent = text;
    return el;
  }

  function buildSourceRow(label, selected, onSelect) {
    var row = document.createElement('div');
    row.className = 'menu-row source-row' + (selected ? ' selected' : '');
    row.setAttribute('role', 'radio');
    row.setAttribute('aria-checked', selected ? 'true' : 'false');
    row.setAttribute('tabindex', '0');
    var text = document.createElement('span');
    text.className = 'menu-label';
    text.textContent = label;
    var check = document.createElement('span');
    check.className = 'menu-check';
    check.innerHTML = ICONS.check;
    row.appendChild(text);
    row.appendChild(check);
    row.addEventListener('click', function () {
      onSelect();
    });
    row.addEventListener('keydown', function (e) {
      if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault();
        onSelect();
      }
    });
    return row;
  }

  function renderLyricsMenu() {
    var av = lyricsMenuAvailability();
    els.lyricsMenuRows.textContent = '';
    els.lyricsMenuRows.appendChild(buildMenuSectionTitle(t('lyricsSourceTitle')));
    var sourceGroup = document.createElement('div');
    sourceGroup.className = 'menu-group';
    sourceGroup.setAttribute('role', 'radiogroup');
    sourceGroup.setAttribute('aria-label', t('lyricsSourceTitle'));
    sourceGroup.appendChild(buildSourceRow(t('lyricsSourceDefault'), state.lyricsSource === 'default',
      function () {
        switchLyricsSource('default');
      }));
    sourceGroup.appendChild(buildSourceRow(t('lyricsSourceNetease'), state.lyricsSource === 'netease',
      function () {
        switchLyricsSource('netease');
      }));
    sourceGroup.appendChild(buildSourceRow(t('lyricsSourceQq'), state.lyricsSource === 'qq',
      function () {
        switchLyricsSource('qq');
      }));
    els.lyricsMenuRows.appendChild(sourceGroup);
    var count = 0;
    if (av.canTr) {
      els.lyricsMenuRows.appendChild(buildMenuSectionTitle(t('lyricsDisplayTitle')));
      els.lyricsMenuRows.appendChild(buildMenuRow('translate', t('translate'), state.showTranslation,
        function () {
          toggleLyricsOption('translation');
        }));
      count++;
    }
    if (av.canRo) {
      if (count === 0) {
        els.lyricsMenuRows.appendChild(buildMenuSectionTitle(t('lyricsDisplayTitle')));
      }
      els.lyricsMenuRows.appendChild(buildMenuRow('romaji', t('romaji'), state.showRomaji,
        function () {
          toggleLyricsOption('romaji');
        }));
      count++;
    }
    els.lyricsMenuEmpty.hidden = count > 0;
    els.lyricsMenuEmpty.textContent = t('lyricsMenuEmpty');
  }

  function openLyricsMenu() {
    if (!findSong(state.currentId)) {
      return;
    }
    if (state.lyricsMenuOpen) {
      return;
    }
    closeLibrary();
    closeQueue();
    closeSpeedPop();
    state.lyricsMenuOpen = true;
    renderLyricsMenu();
    showSheet(els.lyricsMenu);
  }

  function closeLyricsMenu() {
    if (!state.lyricsMenuOpen) {
      return;
    }
    state.lyricsMenuOpen = false;
    hideSheet(els.lyricsMenu);
  }

  /* ---------------- 倍速竖向胶囊 ---------------- */

  function createSpeedTicks() {
    els.speedPopTicks.textContent = '';
    speedPopTicks = [];
    for (var i = 0; i < SPEEDS.length; i++) {
      var tick = document.createElement('span');
      tick.className = 'speed-tick';
      tick.style.bottom = ((i / (SPEEDS.length - 1)) * 100).toFixed(2) + '%';
      els.speedPopTicks.appendChild(tick);
      speedPopTicks.push(tick);
    }
  }

  function speedIndexOf(value) {
    var idx = SPEEDS.indexOf(value);
    return idx >= 0 ? idx : SPEEDS.indexOf(1.0);
  }

  function renderSpeedPop() {
    var idx = speedIndexOf(state.speed);
    els.speedPopLabel.textContent = formatSpeed(state.speed);
    els.speedPopFill.style.height = ((idx / (SPEEDS.length - 1)) * 100).toFixed(2) + '%';
    for (var i = 0; i < speedPopTicks.length; i++) {
      speedPopTicks[i].classList.toggle('active', i <= idx);
    }
    els.speedPopPanel.setAttribute('aria-valuenow', String(state.speed));
    els.speedPopPanel.setAttribute('aria-valuetext', formatSpeed(state.speed));
  }

  function openSpeedPop() {
    if (layout.mode === 'compact') {
      return;
    }
    var rect = els.btnSpeed.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) {
      return;
    }
    var panelW = 52;
    var left = Math.round(rect.left + rect.width / 2 - panelW / 2);
    left = Math.max(8, Math.min(window.innerWidth - panelW - 8, left));
    var bottom = Math.round(window.innerHeight - rect.top + 8);
    els.speedPop.style.left = left + 'px';
    els.speedPop.style.bottom = Math.max(8, bottom) + 'px';
    renderSpeedPop();
    els.speedPop.hidden = false;
    state.speedPopOpen = true;
    try {
      els.speedPopPanel.focus({ preventScroll: true });
    } catch (err) {
      // 忽略旧浏览器的 focus 选项不支持
    }
  }

  function closeSpeedPop() {
    if (els.speedPop && !els.speedPop.hidden) {
      els.speedPop.hidden = true;
    }
    state.speedPopOpen = false;
    speedPointer.active = false;
  }

  function speedFromPointerY(clientY) {
    var rect = els.speedPopTrack.getBoundingClientRect();
    var ratio = 1 - (clientY - rect.top) / Math.max(1, rect.height);
    ratio = Math.max(0, Math.min(1, ratio));
    return SPEEDS[Math.round(ratio * (SPEEDS.length - 1))];
  }

  var speedPointer = { active: false, pointerId: -1 };

  function applySpeedFromY(clientY) {
    var value = speedFromPointerY(clientY);
    if (Math.abs(value - state.speed) > 0.0001) {
      setSpeed(value);
    }
  }

  function speedPointerDown(e) {
    if (e.pointerType === 'mouse' && e.button !== 0) {
      return;
    }
    speedPointer.active = true;
    speedPointer.pointerId = e.pointerId;
    try {
      els.speedPopTrack.setPointerCapture(e.pointerId);
    } catch (err) {
      // 忽略不支持的指针捕获
    }
    applySpeedFromY(e.clientY);
    e.preventDefault();
  }

  function speedPointerMove(e) {
    if (!speedPointer.active || e.pointerId !== speedPointer.pointerId) {
      return;
    }
    applySpeedFromY(e.clientY);
  }

  function speedPointerUp(e) {
    if (!speedPointer.active || e.pointerId !== speedPointer.pointerId) {
      return;
    }
    speedPointer.active = false;
    try {
      els.speedPopTrack.releasePointerCapture(e.pointerId);
    } catch (err) {
      // 忽略未捕获的指针
    }
    applySpeedFromY(e.clientY);
  }

  /* ---------------- 速度采样工具 ---------------- */

  function updateGestureVelocity(g, x, y, now) {
    var dt = now - g.prevT;
    if (dt > 0) {
      g.vx = (x - g.prevX) / dt;
      g.vy = (y - g.prevY) / dt;
      g.prevX = x;
      g.prevY = y;
      g.prevT = now;
    }
  }

  /* ---------------- 封面滑动切歌（主封面与小封面共用算法） ---------------- */

  function isMainCoverPassthrough(e) {
    if (state.sideBySide || state.page !== 'player') {
      return false;
    }
    var rect = els.cover.getBoundingClientRect();
    return e.clientY - rect.top > rect.height / 2;
  }

  function onCoverTap() {
    if (state.sideBySide) {
      return;
    }
    setPage(state.page === 'player' ? 'lyrics' : 'player', true);
  }

  function onMiniCoverTap() {
    if (state.sideBySide) {
      return;
    }
    setPage('player', true);
  }

  function createCoverScrubber(opts) {
    var g = {
      active: false,
      pointerId: -1,
      startX: 0,
      startY: 0,
      prevX: 0,
      prevY: 0,
      prevT: 0,
      vx: 0,
      vy: 0,
      downT: 0,
      dragging: false,
      mode: '',
      span: 1,
      dir: 0,
      passed: 0,
      rem: 0,
      baseId: '',
      previewId: '',
      frozen: false
    };

    function setLayer(img, url, x, visible) {
      if (!visible) {
        img.classList.add('is-hidden');
        return;
      }
      img.classList.remove('is-hidden');
      if (img.getAttribute('src') !== url) {
        img.src = url;
      }
      img.style.transform = 'translate3d(' + x + 'px,0,0)';
    }

    function renderIdle() {
      var song = findSong(state.currentId);
      opts.base.classList.remove('anim');
      opts.preview.classList.remove('anim');
      opts.preview.classList.add('is-hidden');
      opts.preview.style.transform = 'translate3d(0,0,0)';
      if (song) {
        var url = coverUrl(song);
        opts.base.classList.remove('is-hidden');
        if (opts.base.getAttribute('src') !== url) {
          opts.base.src = url;
        }
      } else {
        opts.base.classList.add('is-hidden');
      }
      opts.base.style.transform = 'translate3d(0,0,0)';
    }

    function updateDrag(dx) {
      var span = g.span;
      var total = -dx;
      var dir = total > 0 ? 1 : -1;
      var abs = Math.abs(total);
      if (abs < 0.01) {
        renderIdle();
        g.dir = 0;
        g.previewId = '';
        g.frozen = false;
        return;
      }
      var maxSteps = maxStepsFor(dir);
      g.dir = dir;
      if (maxSteps <= 0) {
        setLayer(opts.base, coverUrl(findSong(state.currentId)), 0, true);
        opts.preview.classList.add('is-hidden');
        g.previewId = '';
        g.frozen = true;
        g.passed = 0;
        g.rem = 0;
        return;
      }
      var passed = Math.floor(abs / span);
      var rem = abs - passed * span;
      if (passed >= maxSteps) {
        var edge = peekRelative(dir * maxSteps);
        setLayer(opts.base, coverUrl(edge), 0, true);
        opts.preview.classList.add('is-hidden');
        g.baseId = edge ? edge.id : state.currentId;
        g.previewId = '';
        g.dir = dir;
        g.frozen = true;
        g.passed = maxSteps;
        g.rem = 0;
        return;
      }
      var baseSong = peekRelative(dir * passed);
      var previewSong = peekRelative(dir * (passed + 1));
      var shift = -dir * rem;
      setLayer(opts.base, coverUrl(baseSong), shift, true);
      setLayer(opts.preview, coverUrl(previewSong), shift + dir * span, true);
      g.dir = dir;
      g.frozen = false;
      g.passed = passed;
      g.rem = rem;
      g.baseId = baseSong ? baseSong.id : state.currentId;
      g.previewId = previewSong ? previewSong.id : '';
    }

    function snapBack() {
      opts.base.classList.add('anim');
      opts.preview.classList.add('anim');
      opts.base.style.transform = 'translate3d(0,0,0)';
      if (g.previewId) {
        opts.preview.style.transform = 'translate3d(' + (g.dir * g.span) + 'px,0,0)';
      }
      setTimeout(function () {
        if (!g.active) {
          renderIdle();
        }
      }, 210);
    }

    function commitTo(targetId, dir, span, usePreview) {
      pauseAudioForSwitch();
      opts.base.classList.add('anim');
      opts.preview.classList.add('anim');
      if (usePreview) {
        opts.preview.style.transform = 'translate3d(0,0,0)';
        opts.base.style.transform = 'translate3d(' + (-dir * span) + 'px,0,0)';
      } else {
        opts.base.style.transform = 'translate3d(0,0,0)';
        if (g.previewId) {
          opts.preview.style.transform = 'translate3d(' + (dir * span) + 'px,0,0)';
        }
      }
      setTimeout(function () {
        selectSong(targetId, true);
      }, 180);
    }

    function finish() {
      var dir = g.dir;
      var span = g.span;
      if (dir === 0) {
        renderIdle();
        return;
      }
      var maxSteps = maxStepsFor(dir);
      if (maxSteps <= 0) {
        snapBack();
        return;
      }
      var commit = 0;
      if (g.frozen) {
        commit = maxSteps;
      } else {
        var threshold = Math.max(COVER_MIN_THRESHOLD, COVER_COMMIT_RATIO * span);
        commit = Math.min(maxSteps, g.passed + (g.rem >= threshold ? 1 : 0));
      }
      if (commit <= 0) {
        snapBack();
        return;
      }
      var target = peekRelative(dir * commit);
      if (!target || target.id === state.currentId) {
        snapBack();
        return;
      }
      var usePreview = !g.frozen && commit === g.passed + 1;
      commitTo(target.id, dir, span, usePreview);
    }

    function onDown(e) {
      if (e.pointerType === 'mouse' && e.button !== 0) {
        return;
      }
      if (e.target && e.target.closest && e.target.closest('button')) {
        return;
      }
      if (g.active) {
        return;
      }
      if (!findSong(state.currentId) || state.songs.length === 0) {
        return;
      }
      if (opts.isPassthrough && opts.isPassthrough(e)) {
        return;
      }
      var now = performance.now();
      g.active = true;
      g.pointerId = e.pointerId;
      g.startX = e.clientX;
      g.startY = e.clientY;
      g.prevX = e.clientX;
      g.prevY = e.clientY;
      g.prevT = now;
      g.vx = 0;
      g.vy = 0;
      g.downT = now;
      g.dragging = false;
      g.mode = '';
      g.span = Math.max(1, opts.span());
      g.dir = 0;
      g.passed = 0;
      g.rem = 0;
      g.baseId = state.currentId;
      g.previewId = '';
      g.frozen = false;
      try {
        opts.root.setPointerCapture(e.pointerId);
      } catch (err) {
        // 忽略不支持的指针捕获
      }
      e.preventDefault();
    }

    function onMove(e) {
      if (!g.active || e.pointerId !== g.pointerId) {
        return;
      }
      var now = performance.now();
      var dx = e.clientX - g.startX;
      var dy = e.clientY - g.startY;
      if (g.mode === '') {
        if (Math.abs(dx) < 8 && Math.abs(dy) < 8) {
          return;
        }
        if (Math.abs(dy) > Math.abs(dx)) {
          if (opts.allowDown) {
            g.mode = 'down';
          } else {
            g.mode = 'cancel';
          }
        } else {
          g.mode = 'swipe';
          g.dragging = true;
          opts.root.classList.add('dragging');
          opts.base.classList.remove('anim');
          opts.preview.classList.remove('anim');
        }
      }
      updateGestureVelocity(g, e.clientX, e.clientY, now);
      if (g.mode === 'swipe') {
        updateDrag(dx);
      }
    }

    function onUp(e) {
      if (!g.active || e.pointerId !== g.pointerId) {
        return;
      }
      try {
        opts.root.releasePointerCapture(e.pointerId);
      } catch (err) {
        // 忽略未捕获的指针
      }
      var now = performance.now();
      var dx = e.clientX - g.startX;
      var dy = e.clientY - g.startY;
      var elapsed = now - g.downT;
      var mode = g.mode;
      if (mode === '') {
        g.active = false;
        if (Math.abs(dx) < 8 && Math.abs(dy) < 8 && elapsed < 500) {
          opts.onTap();
        }
        return;
      }
      if (mode === 'down') {
        g.active = false;
        if (dy >= SWIPE_DOWN_COMMIT_PX || g.vy >= SWIPE_DOWN_VELOCITY) {
          openLibrary();
        }
        return;
      }
      g.active = false;
      g.dragging = false;
      opts.root.classList.remove('dragging');
      if (mode === 'cancel') {
        renderIdle();
        return;
      }
      finish();
    }

    function onCancel(e) {
      if (!g.active || e.pointerId !== g.pointerId) {
        return;
      }
      g.active = false;
      g.dragging = false;
      g.mode = '';
      opts.root.classList.remove('dragging');
      renderIdle();
    }

    opts.root.addEventListener('pointerdown', onDown);
    opts.root.addEventListener('pointermove', onMove);
    opts.root.addEventListener('pointerup', onUp);
    opts.root.addEventListener('pointercancel', onCancel);

    return {
      renderIdle: renderIdle,
      isActive: function () {
        return g.active;
      }
    };
  }

  function initScrubbers() {
    mainScrubber = createCoverScrubber({
      root: els.cover,
      base: els.coverBase,
      preview: els.coverPreview,
      span: function () {
        return els.cover.clientWidth || 1;
      },
      allowDown: true,
      isPassthrough: isMainCoverPassthrough,
      onTap: onCoverTap
    });
    miniScrubber = createCoverScrubber({
      root: els.lyricsCover,
      base: els.lyricsCoverBase,
      preview: els.lyricsCoverPreview,
      span: function () {
        return els.lyricsCover.clientWidth || 48;
      },
      allowDown: false,
      isPassthrough: null,
      onTap: onMiniCoverTap
    });
    els.lyricsCover.addEventListener('keydown', function (e) {
      if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault();
        onMiniCoverTap();
      }
    });
  }

  /* ---------------- 歌词头部文字跟手切歌（含相邻歌曲标题预览） ---------------- */

  var headSwipe = {
    active: false,
    pointerId: -1,
    startX: 0,
    startY: 0,
    prevX: 0,
    prevY: 0,
    prevT: 0,
    vx: 0,
    vy: 0,
    dragging: false,
    cancelled: false,
    animating: false,
    offset: 0,
    width: 0,
    timer: -1
  };

  function setHeadLayers(offset) {
    headSwipe.offset = offset;
    var w = headSwipe.width || 1;
    els.headCur.style.transform = 'translate3d(' + offset + 'px,0,0)';
    els.headPrev.style.transform = 'translate3d(' + (offset - w) + 'px,0,0)';
    els.headNext.style.transform = 'translate3d(' + (offset + w) + 'px,0,0)';
    var show = Math.abs(offset) > 0.5;
    els.headPrev.style.visibility = show ? 'visible' : 'hidden';
    els.headNext.style.visibility = show ? 'visible' : 'hidden';
  }

  function populateHeadSides() {
    var cur = findSong(state.currentId);
    var prevSong = peekRelative(-1);
    var nextSong = peekRelative(1);
    setHeadLayerText(els.headPrev, prevSong && cur && prevSong.id !== cur.id ? prevSong : null);
    setHeadLayerText(els.headNext, nextSong && cur && nextSong.id !== cur.id ? nextSong : null);
  }

  function settleHeadSwipe() {
    headSwipe.animating = true;
    [els.headPrev, els.headCur, els.headNext].forEach(function (layer) {
      layer.classList.add('anim');
    });
    setHeadLayers(0);
    updateLyricsMarqueeActivity();
    headSwipe.timer = setTimeout(function () {
      headSwipe.timer = -1;
      resetHeadLayers();
    }, 170);
  }

  function commitHeadSwipe(step) {
    pauseAudioForSwitch();
    headSwipe.animating = true;
    updateLyricsMarqueeActivity();
    var w = headSwipe.width || 1;
    [els.headPrev, els.headCur, els.headNext].forEach(function (layer) {
      layer.classList.add('anim');
    });
    setHeadLayers(step > 0 ? -w : w);
    headSwipe.timer = setTimeout(function () {
      headSwipe.timer = -1;
      resetHeadLayers();
      switchAdjacent(step);
    }, 190);
  }

  function headPointerDown(e) {
    if (e.pointerType === 'mouse' && e.button !== 0) {
      return;
    }
    if (headSwipe.active || headSwipe.animating) {
      return;
    }
    if (!findSong(state.currentId)) {
      return;
    }
    var now = performance.now();
    headSwipe.active = true;
    headSwipe.pointerId = e.pointerId;
    headSwipe.startX = e.clientX;
    headSwipe.startY = e.clientY;
    headSwipe.prevX = e.clientX;
    headSwipe.prevY = e.clientY;
    headSwipe.prevT = now;
    headSwipe.vx = 0;
    headSwipe.vy = 0;
    headSwipe.dragging = false;
    headSwipe.cancelled = false;
    headSwipe.width = Math.max(1, els.lyricsHeadText.clientWidth);
    try {
      els.lyricsHeadText.setPointerCapture(e.pointerId);
    } catch (err) {
      // 忽略不支持的指针捕获
    }
    e.preventDefault();
  }

  function headPointerMove(e) {
    if (!headSwipe.active || e.pointerId !== headSwipe.pointerId) {
      return;
    }
    var now = performance.now();
    var dx = e.clientX - headSwipe.startX;
    var dy = e.clientY - headSwipe.startY;
    if (!headSwipe.dragging) {
      if (Math.abs(dx) < 8 && Math.abs(dy) < 8) {
        return;
      }
      if (Math.abs(dy) > Math.abs(dx)) {
        headSwipe.cancelled = true;
        return;
      }
      headSwipe.dragging = true;
      updateLyricsMarqueeActivity();
      populateHeadSides();
      [els.headPrev, els.headCur, els.headNext].forEach(function (layer) {
        layer.classList.remove('anim');
      });
      setHeadLayers(0);
    }
    if (headSwipe.cancelled) {
      return;
    }
    updateGestureVelocity(headSwipe, e.clientX, e.clientY, now);
    var w = headSwipe.width;
    var offset = Math.max(-w, Math.min(w, dx));
    setHeadLayers(offset);
  }

  function headPointerUp(e) {
    if (!headSwipe.active || e.pointerId !== headSwipe.pointerId) {
      return;
    }
    try {
      els.lyricsHeadText.releasePointerCapture(e.pointerId);
    } catch (err) {
      // 忽略未捕获的指针
    }
    headSwipe.active = false;
    var dx = e.clientX - headSwipe.startX;
    var dy = e.clientY - headSwipe.startY;
    var wasDragging = headSwipe.dragging;
    var cancelled = headSwipe.cancelled;
    headSwipe.dragging = false;
    headSwipe.cancelled = false;
    if (cancelled) {
      resetHeadLayers();
      return;
    }
    if (!wasDragging) {
      // 点击标题区：网页不做歌曲信息页，无操作
      updateLyricsMarqueeActivity();
      return;
    }
    var w = headSwipe.width || 1;
    var threshold = Math.max(w * HEADER_COMMIT_RATIO, HEADER_MIN_THRESHOLD);
    var offset = headSwipe.offset;
    if (offset <= -threshold) {
      commitHeadSwipe(1);
    } else if (offset >= threshold) {
      commitHeadSwipe(-1);
    } else {
      settleHeadSwipe();
    }
  }

  function headPointerCancel(e) {
    if (!headSwipe.active || e.pointerId !== headSwipe.pointerId) {
      return;
    }
    var wasDragging = headSwipe.dragging;
    headSwipe.active = false;
    headSwipe.dragging = false;
    headSwipe.cancelled = false;
    if (wasDragging) {
      settleHeadSwipe();
    } else {
      resetHeadLayers();
    }
  }

  /* ---------------- 播放页空白区手势（翻页 / 下滑开曲库 / 封面下半区穿透） ---------------- */

  var favClickSuppressUntil = 0;
  var pageGesture = {
    active: false,
    pointerId: -1,
    startX: 0,
    startY: 0,
    prevX: 0,
    prevY: 0,
    prevT: 0,
    vx: 0,
    vy: 0,
    downT: 0,
    mode: '',
    pageStart: 0,
    fromCover: false,
    fromFav: false
  };

  function pagePointerDown(e) {
    if (e.pointerType === 'mouse' && e.button !== 0) {
      return;
    }
    if (pageGesture.active) {
      return;
    }
    var target = e.target;
    var fromFav = !!(target && target.closest && target.closest('#btn-fav'));
    if (!fromFav && target && target.closest && target.closest('#progress, button')) {
      return;
    }
    var inCover = !!(target && target.closest && target.closest('#cover'));
    if (inCover && !isMainCoverPassthrough(e)) {
      return;
    }
    var now = performance.now();
    pageGesture.active = true;
    pageGesture.pointerId = e.pointerId;
    pageGesture.startX = e.clientX;
    pageGesture.startY = e.clientY;
    pageGesture.prevX = e.clientX;
    pageGesture.prevY = e.clientY;
    pageGesture.prevT = now;
    pageGesture.vx = 0;
    pageGesture.vy = 0;
    pageGesture.downT = now;
    pageGesture.mode = '';
    pageGesture.pageStart = state.page === 'lyrics' ? 1 : 0;
    pageGesture.fromCover = inCover;
    pageGesture.fromFav = fromFav;
    try {
      els.pagePlayer.setPointerCapture(e.pointerId);
    } catch (err) {
      // 忽略不支持的指针捕获
    }
    e.preventDefault();
  }

  function pagePointerMove(e) {
    if (!pageGesture.active || e.pointerId !== pageGesture.pointerId) {
      return;
    }
    var now = performance.now();
    var dx = e.clientX - pageGesture.startX;
    var dy = e.clientY - pageGesture.startY;
    if (pageGesture.mode === '') {
      if (Math.abs(dx) < 10 && Math.abs(dy) < 10) {
        return;
      }
      if (Math.abs(dx) > Math.abs(dy) && !state.sideBySide) {
        pageGesture.mode = 'page';
        els.pages.classList.remove('anim');
      } else if (dy > 0) {
        pageGesture.mode = 'down';
      } else {
        pageGesture.mode = 'none';
      }
    }
    updateGestureVelocity(pageGesture, e.clientX, e.clientY, now);
    if (pageGesture.mode === 'page') {
      var w = window.innerWidth;
      var offset = dx;
      if (pageGesture.pageStart === 0 && offset > 0) {
        offset *= 0.3;
      }
      if (pageGesture.pageStart === 1 && offset < 0) {
        offset *= 0.3;
      }
      var base = -pageGesture.pageStart * w;
      els.pages.style.transform = 'translate3d(' + (base + offset) + 'px,0,0)';
    }
  }

  function pagePointerUp(e) {
    if (!pageGesture.active || e.pointerId !== pageGesture.pointerId) {
      return;
    }
    try {
      els.pagePlayer.releasePointerCapture(e.pointerId);
    } catch (err) {
      // 忽略未捕获的指针
    }
    pageGesture.active = false;
    var dx = e.clientX - pageGesture.startX;
    var dy = e.clientY - pageGesture.startY;
    var elapsed = performance.now() - pageGesture.downT;
    var mode = pageGesture.mode;
    var fromCover = pageGesture.fromCover;
    var fromFav = pageGesture.fromFav;
    pageGesture.mode = '';
    pageGesture.fromCover = false;
    pageGesture.fromFav = false;
    if (fromFav) {
      favClickSuppressUntil = performance.now() + 400;
    }
    if (mode === '') {
      if (fromFav && Math.abs(dx) < 8 && Math.abs(dy) < 8) {
        toggleFavorite();
        return;
      }
      // 封面下半区轻点 = 切页（与上半区点击一致）
      if (fromCover && !state.sideBySide && Math.abs(dx) < 8 && Math.abs(dy) < 8 && elapsed < 500) {
        onCoverTap();
      }
      return;
    }
    if (mode === 'page' && !state.sideBySide) {
      var w = window.innerWidth;
      var commit = 0;
      if (dx < -w * PAGE_COMMIT_RATIO || pageGesture.vx < -PAGE_COMMIT_VELOCITY) {
        commit = 1;
      } else if (dx > w * PAGE_COMMIT_RATIO || pageGesture.vx > PAGE_COMMIT_VELOCITY) {
        commit = -1;
      }
      var targetPage = (pageGesture.pageStart + commit) === 1 ? 'lyrics' : 'player';
      if (targetPage !== state.page) {
        setPage(targetPage, true);
      } else {
        applyPageTransform(true);
      }
      return;
    }
    if (mode === 'down') {
      if (dy >= SWIPE_DOWN_COMMIT_PX || pageGesture.vy >= SWIPE_DOWN_VELOCITY) {
        openLibrary();
      }
      return;
    }
    if (mode === 'page') {
      applyPageTransform(true);
    }
  }

  function pagePointerCancel(e) {
    if (!pageGesture.active || e.pointerId !== pageGesture.pointerId) {
      return;
    }
    pageGesture.active = false;
    pageGesture.mode = '';
    pageGesture.fromCover = false;
    pageGesture.fromFav = false;
    applyPageTransform(true);
  }

  /* ---------------- 歌词页翻页手势（竖屏右滑返回播放页） ---------------- */

  var lyricsPageGesture = {
    active: false,
    pointerId: -1,
    startX: 0,
    startY: 0,
    prevX: 0,
    prevY: 0,
    prevT: 0,
    vx: 0,
    vy: 0,
    downT: 0,
    mode: ''
  };

  function lyricsPagePointerDown(e) {
    if (e.pointerType === 'mouse' && e.button !== 0) {
      return;
    }
    if (state.sideBySide || state.page !== 'lyrics' || pageGesture.active || lyricsPageGesture.active) {
      return;
    }
    var target = e.target;
    if (target && target.closest && target.closest('#lyrics-header, button')) {
      return;
    }
    var now = performance.now();
    lyricsPageGesture.active = true;
    lyricsPageGesture.pointerId = e.pointerId;
    lyricsPageGesture.startX = e.clientX;
    lyricsPageGesture.startY = e.clientY;
    lyricsPageGesture.prevX = e.clientX;
    lyricsPageGesture.prevY = e.clientY;
    lyricsPageGesture.prevT = now;
    lyricsPageGesture.vx = 0;
    lyricsPageGesture.vy = 0;
    lyricsPageGesture.downT = now;
    lyricsPageGesture.mode = '';
    // 不 preventDefault、不立即捕获，避免干扰列表原生纵向滚动
  }

  function lyricsPagePointerMove(e) {
    if (!lyricsPageGesture.active || e.pointerId !== lyricsPageGesture.pointerId) {
      return;
    }
    if (state.sideBySide || state.page !== 'lyrics') {
      lyricsPageGesture.active = false;
      lyricsPageGesture.mode = '';
      applyPageTransform(true);
      return;
    }
    var now = performance.now();
    var dx = e.clientX - lyricsPageGesture.startX;
    var dy = e.clientY - lyricsPageGesture.startY;
    if (lyricsPageGesture.mode === '') {
      if (Math.abs(dx) < 10 && Math.abs(dy) < 10) {
        return;
      }
      if (Math.abs(dx) > Math.abs(dy) * 1.2) {
        lyricsPageGesture.mode = 'page';
        els.pages.classList.remove('anim');
        try {
          els.pageLyrics.setPointerCapture(e.pointerId);
        } catch (err) {
          // 忽略不支持的指针捕获
        }
      } else {
        lyricsPageGesture.mode = 'scroll';
        return;
      }
    }
    if (lyricsPageGesture.mode !== 'page') {
      return;
    }
    updateGestureVelocity(lyricsPageGesture, e.clientX, e.clientY, now);
    var w = window.innerWidth;
    var offset = dx;
    if (offset < 0) {
      offset *= 0.3; // 末页左滑阻尼
    }
    if (offset > w) {
      offset = w;
    }
    els.pages.style.transform = 'translate3d(' + (-w + offset) + 'px,0,0)';
  }

  function lyricsPagePointerUp(e) {
    if (!lyricsPageGesture.active || e.pointerId !== lyricsPageGesture.pointerId) {
      return;
    }
    lyricsPageGesture.active = false;
    var mode = lyricsPageGesture.mode;
    lyricsPageGesture.mode = '';
    if (mode !== 'page') {
      return;
    }
    try {
      els.pageLyrics.releasePointerCapture(e.pointerId);
    } catch (err) {
      // 忽略未捕获的指针
    }
    var dx = e.clientX - lyricsPageGesture.startX;
    var w = window.innerWidth;
    if (!state.sideBySide && (dx > w * PAGE_COMMIT_RATIO || lyricsPageGesture.vx > PAGE_COMMIT_VELOCITY)) {
      setPage('player', true);
    } else {
      applyPageTransform(true);
    }
  }

  function lyricsPagePointerCancel(e) {
    if (!lyricsPageGesture.active || e.pointerId !== lyricsPageGesture.pointerId) {
      return;
    }
    lyricsPageGesture.active = false;
    var mode = lyricsPageGesture.mode;
    lyricsPageGesture.mode = '';
    if (mode === 'page') {
      applyPageTransform(true);
    }
  }

  /* ---------------- 顶栏下滑开曲库 ---------------- */

  var topGesture = { active: false, pointerId: -1, startX: 0, startY: 0, prevY: 0, prevT: 0, vy: 0, downT: 0 };

  function topPointerDown(e) {
    if (e.pointerType === 'mouse' && e.button !== 0) {
      return;
    }
    var target = e.target;
    if (target && target.closest && target.closest('button')) {
      return;
    }
    if (topGesture.active) {
      return;
    }
    var now = performance.now();
    topGesture.active = true;
    topGesture.pointerId = e.pointerId;
    topGesture.startX = e.clientX;
    topGesture.startY = e.clientY;
    topGesture.prevY = e.clientY;
    topGesture.prevT = now;
    topGesture.vy = 0;
    topGesture.downT = now;
    try {
      els.topbar.setPointerCapture(e.pointerId);
    } catch (err) {
      // 忽略不支持的指针捕获
    }
    e.preventDefault();
  }

  function topPointerMove(e) {
    if (!topGesture.active || e.pointerId !== topGesture.pointerId) {
      return;
    }
    var now = performance.now();
    var dt = now - topGesture.prevT;
    if (dt > 0 && e.clientY > topGesture.prevY) {
      topGesture.vy = (e.clientY - topGesture.prevY) / dt;
    }
    topGesture.prevY = e.clientY;
    topGesture.prevT = now;
  }

  function topPointerUp(e) {
    if (!topGesture.active || e.pointerId !== topGesture.pointerId) {
      return;
    }
    topGesture.active = false;
    var dy = e.clientY - topGesture.startY;
    if (dy >= SWIPE_DOWN_COMMIT_PX || topGesture.vy >= SWIPE_DOWN_VELOCITY) {
      openLibrary();
    }
  }

  function topPointerCancel(e) {
    if (topGesture.active && e.pointerId === topGesture.pointerId) {
      topGesture.active = false;
    }
  }

  /* ---------------- 进度条拖动 ---------------- */

  var progressPointer = { active: false, pointerId: -1 };

  function setProgressActive(active) {
    els.progress.classList.toggle('active', active);
    els.dock.classList.toggle('progress-active', active);
  }

  function progressPointerDown(e) {
    if (e.pointerType === 'mouse' && e.button !== 0) {
      return;
    }
    if (!state.currentId) {
      return;
    }
    progressPointer.active = true;
    progressPointer.pointerId = e.pointerId;
    try {
      els.progress.setPointerCapture(e.pointerId);
    } catch (err) {
      // 忽略不支持的指针捕获
    }
    state.draggingProgress = true;
    els.progress.classList.add('dragging');
    setProgressActive(true);
    state.progressPreviewMs = progressMsFromEvent(e.clientX);
    updateProgressUI();
    e.preventDefault();
  }

  function progressPointerMove(e) {
    if (!progressPointer.active || e.pointerId !== progressPointer.pointerId) {
      return;
    }
    state.progressPreviewMs = progressMsFromEvent(e.clientX);
    updateProgressUI();
  }

  function progressPointerUp(e) {
    if (!progressPointer.active || e.pointerId !== progressPointer.pointerId) {
      return;
    }
    try {
      els.progress.releasePointerCapture(e.pointerId);
    } catch (err) {
      // 忽略未捕获的指针
    }
    progressPointer.active = false;
    els.progress.classList.remove('dragging');
    setProgressActive(false);
    var ms = progressMsFromEvent(e.clientX);
    state.draggingProgress = false;
    if (state.currentId) {
      seekAudioMs(ms);
    } else {
      updateProgressUI();
    }
    if (state.lyricActive) {
      state.followSuspended = false;
      if (state.followTimer >= 0) {
        clearTimeout(state.followTimer);
        state.followTimer = -1;
      }
      recenterLyrics(true);
    }
  }

  function progressPointerCancel(e) {
    if (!progressPointer.active || e.pointerId !== progressPointer.pointerId) {
      return;
    }
    progressPointer.active = false;
    els.progress.classList.remove('dragging');
    setProgressActive(false);
    state.draggingProgress = false;
    updateProgressUI();
  }

  /* ---------------- 事件绑定 ---------------- */

  function bindEvents() {
    var audio = els.audio;

    els.btnBack.addEventListener('click', openLibrary);
    els.topbar.addEventListener('pointerdown', topPointerDown);
    els.topbar.addEventListener('pointermove', topPointerMove);
    els.topbar.addEventListener('pointerup', topPointerUp);
    els.topbar.addEventListener('pointercancel', topPointerCancel);

    els.btnPlay.addEventListener('click', togglePlay);
    els.btnPrev.addEventListener('click', goPrev);
    els.btnNext.addEventListener('click', function () {
      goNext(false);
    });
    els.btnMode.addEventListener('click', cycleMode);
    els.btnQueue.addEventListener('click', openQueue);
    els.btnLyricsMenu.addEventListener('click', openLyricsMenu);
    els.btnSpeed.addEventListener('click', function () {
      if (state.speedPopOpen) {
        closeSpeedPop();
      } else {
        openSpeedPop();
      }
    });
    els.btnFav.addEventListener('click', function () {
      if (performance.now() < favClickSuppressUntil) {
        return;
      }
      toggleFavorite();
    });
    els.btnFav2.addEventListener('click', toggleFavorite);
    els.btnDownload.addEventListener('click', downloadCurrentSong);

    // 倍速竖向胶囊
    els.speedPopBackdrop.addEventListener('click', closeSpeedPop);
    els.speedPopTrack.addEventListener('pointerdown', speedPointerDown);
    els.speedPopTrack.addEventListener('pointermove', speedPointerMove);
    els.speedPopTrack.addEventListener('pointerup', speedPointerUp);
    els.speedPopTrack.addEventListener('pointercancel', function (e) {
      if (speedPointer.active && e.pointerId === speedPointer.pointerId) {
        speedPointer.active = false;
      }
    });
    els.speedPopPanel.addEventListener('keydown', function (e) {
      var idx = speedIndexOf(state.speed);
      if (e.key === 'ArrowUp' || e.key === 'ArrowRight') {
        setSpeed(SPEEDS[Math.min(SPEEDS.length - 1, idx + 1)]);
        e.preventDefault();
      } else if (e.key === 'ArrowDown' || e.key === 'ArrowLeft') {
        setSpeed(SPEEDS[Math.max(0, idx - 1)]);
        e.preventDefault();
      } else if (e.key === 'Home') {
        setSpeed(SPEEDS[0]);
        e.preventDefault();
      } else if (e.key === 'End') {
        setSpeed(SPEEDS[SPEEDS.length - 1]);
        e.preventDefault();
      }
    });

    // 进度条
    els.progress.addEventListener('pointerdown', progressPointerDown);
    els.progress.addEventListener('pointermove', progressPointerMove);
    els.progress.addEventListener('pointerup', progressPointerUp);
    els.progress.addEventListener('pointercancel', progressPointerCancel);
    els.progress.addEventListener('keydown', function (e) {
      if (!state.currentId) {
        return;
      }
      var cur = (audio.currentTime || 0) * 1000;
      var dur = currentDurationMs();
      if (e.key === 'ArrowLeft') {
        seekAudioMs(Math.max(0, cur - 5000));
        e.preventDefault();
      } else if (e.key === 'ArrowRight') {
        seekAudioMs(Math.min(dur, cur + 5000));
        e.preventDefault();
      } else if (e.key === 'Home') {
        seekAudioMs(0);
        e.preventDefault();
      } else if (e.key === 'End') {
        seekAudioMs(dur);
        e.preventDefault();
      }
    });

    // 播放页手势（封面下半区穿透 / 空白区翻页与下滑）
    els.pagePlayer.addEventListener('pointerdown', pagePointerDown);
    els.pagePlayer.addEventListener('pointermove', pagePointerMove);
    els.pagePlayer.addEventListener('pointerup', pagePointerUp);
    els.pagePlayer.addEventListener('pointercancel', pagePointerCancel);

    // 歌词页翻页手势（竖屏右滑返回播放页）
    els.pageLyrics.addEventListener('pointerdown', lyricsPagePointerDown);
    els.pageLyrics.addEventListener('pointermove', lyricsPagePointerMove);
    els.pageLyrics.addEventListener('pointerup', lyricsPagePointerUp);
    els.pageLyrics.addEventListener('pointercancel', lyricsPagePointerCancel);

    // 歌词页头部文字跟手切歌
    els.lyricsHeadText.addEventListener('pointerdown', headPointerDown);
    els.lyricsHeadText.addEventListener('pointermove', headPointerMove);
    els.lyricsHeadText.addEventListener('pointerup', headPointerUp);
    els.lyricsHeadText.addEventListener('pointercancel', headPointerCancel);

    // 歌词列表滚动 / 点击行
    els.lyricsViewport.addEventListener('pointerdown', function (e) {
      state.lyricPointerStart = { x: e.clientX, y: e.clientY };
      noteUserLyricInteraction();
    });
    els.lyricsViewport.addEventListener('pointerup', function () {
      if (state.lyricActive && state.followSuspended) {
        noteUserLyricInteraction();
      }
    });
    els.lyricsViewport.addEventListener('pointercancel', function () {
      if (state.lyricActive && state.followSuspended) {
        noteUserLyricInteraction();
      }
    });
    els.lyricsViewport.addEventListener('touchstart', function () {
      noteUserLyricInteraction();
    }, { passive: true });
    els.lyricsViewport.addEventListener('touchend', function () {
      if (state.lyricActive) {
        noteUserLyricInteraction();
      }
    }, { passive: true });
    els.lyricsViewport.addEventListener('wheel', function () {
      noteUserLyricInteraction();
    }, { passive: true });
    els.lyricsViewport.addEventListener('scroll', function () {
      if (performance.now() > state.programmaticScrollUntil) {
        noteUserLyricInteraction();
      }
    }, { passive: true });

    els.lyricsList.addEventListener('click', function (e) {
      var start = state.lyricPointerStart;
      if (start && Math.hypot(e.clientX - start.x, e.clientY - start.y) > 10) {
        return;
      }
      var row = e.target && e.target.closest ? e.target.closest('.lyric-line') : null;
      if (!row) {
        return;
      }
      seekToLine(Number(row.dataset.index));
    });
    els.lyricsList.addEventListener('keydown', function (e) {
      if (e.key !== 'Enter' && e.key !== ' ') {
        return;
      }
      var row = e.target && e.target.closest ? e.target.closest('.lyric-line') : null;
      if (!row) {
        return;
      }
      e.preventDefault();
      seekToLine(Number(row.dataset.index));
    });

    // 曲库
    els.libraryBackdrop.addEventListener('click', closeLibrary);
    els.btnLibraryClose.addEventListener('click', closeLibrary);
    els.btnRefresh.addEventListener('click', function () {
      refreshLibrary(true).then(function (ok) {
        if (ok && state.libraryOpen) {
          renderLibraryList();
        }
      });
    });
    els.search.addEventListener('input', function () {
      var value = els.search.value || '';
      els.searchClear.hidden = value.length === 0;
      if (state.searchTimer >= 0) {
        clearTimeout(state.searchTimer);
      }
      state.searchTimer = setTimeout(function () {
        state.searchTimer = -1;
        state.search = value;
        renderLibraryList();
      }, 120);
    });
    els.search.addEventListener('keydown', function (e) {
      if (e.key === 'Escape') {
        els.search.blur();
      }
    });
    els.searchClear.addEventListener('click', function () {
      els.search.value = '';
      els.searchClear.hidden = true;
      state.search = '';
      renderLibraryList();
      els.search.focus();
    });
    els.libraryList.addEventListener('click', function (e) {
      var row = e.target && e.target.closest ? e.target.closest('.lib-row') : null;
      if (!row) {
        return;
      }
      var id = row.dataset.id;
      closeLibrary();
      selectSong(id, true);
    });

    // 队列
    els.queueBackdrop.addEventListener('click', closeQueue);
    els.btnQueueClose.addEventListener('click', closeQueue);
    els.queueList.addEventListener('click', function (e) {
      var row = e.target && e.target.closest ? e.target.closest('.lib-row') : null;
      if (!row) {
        return;
      }
      var id = row.dataset.id;
      closeQueue();
      selectSong(id, true);
    });

    // 歌词菜单
    els.lyricsMenuBackdrop.addEventListener('click', closeLyricsMenu);
    els.btnLyricsMenuClose.addEventListener('click', closeLyricsMenu);

    // 音频事件
    audio.addEventListener('play', function () {
      setPlaying(true);
      if (state.lyricActive && !state.followSuspended) {
        recenterLyrics(true);
      }
    });
    audio.addEventListener('pause', function () {
      setPlaying(false);
      if (!state.audioSwitching) {
        savePosition();
      }
    });
    audio.addEventListener('playing', function () {
      state.failCount = 0;
      state.audioSwitching = false;
      updateProgressUI();
    });
    audio.addEventListener('canplay', function () {
      state.failCount = 0;
      state.audioSwitching = false;
      updateProgressUI();
    });
    audio.addEventListener('ended', handleEnded);
    audio.addEventListener('error', handleAudioError);
    audio.addEventListener('durationchange', updateProgressUI);
    audio.addEventListener('loadedmetadata', function () {
      state.audioSwitching = false;
      updateProgressUI();
    });
    audio.addEventListener('timeupdate', function () {
      if (state.audioSwitching) {
        return;
      }
      updateProgressUI();
      updateLyricsHighlight();
      savePositionThrottled();
    });

    // 全局键盘
    document.addEventListener('keydown', function (e) {
      if (state.gateOpen) {
        return;
      }
      var target = e.target;
      var inInput = !!(target && (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA'));
      if (e.key === 'Escape') {
        if (state.speedPopOpen) {
          closeSpeedPop();
        } else if (state.lyricsMenuOpen) {
          closeLyricsMenu();
        } else if (state.queueOpen) {
          closeQueue();
        } else if (state.libraryOpen) {
          closeLibrary();
        }
        return;
      }
      if (inInput) {
        return;
      }
      if (e.key === ' ' || e.code === 'Space') {
        if (target && target.closest && target.closest('button, .lyric-line, .menu-row')) {
          return;
        }
        e.preventDefault();
        togglePlay();
      }
    });

    document.addEventListener('visibilitychange', function () {
      if (document.visibilityState === 'visible') {
        if (state.authenticated && !state.lowPower) {
          refreshLibrary(false);
        }
      } else {
        closeSpeedPop();
        savePosition();
      }
    });
    window.addEventListener('pagehide', savePosition);
    window.addEventListener('beforeunload', savePosition);

    function onMediaChange() {
      applyLayoutMode(false);
    }

    if (typeof mqSbs.addEventListener === 'function') {
      mqSbs.addEventListener('change', onMediaChange);
      mqCompact.addEventListener('change', onMediaChange);
    } else if (typeof mqSbs.addListener === 'function') {
      mqSbs.addListener(onMediaChange);
      mqCompact.addListener(onMediaChange);
    }

    window.addEventListener('resize', function () {
      requestAnimationFrame(function () {
        updateLayoutVars();
        if (!state.sideBySide) {
          applyPageTransform(false);
        }
        if (state.speedPopOpen) {
          closeSpeedPop();
        }
        if (state.lyricActive && !state.followSuspended) {
          jumpToCurrentLine();
        }
      });
    });
  }

  /* ---------------- 答题鉴权与游客模式 ---------------- */

  function gateDomComplete() {
    for (var i = 0; i < GATE_REQUIRED_IDS.length; i++) {
      if (!document.getElementById(GATE_REQUIRED_IDS[i])) {
        return false;
      }
    }
    return true;
  }

  function ensureGateDom() {
    if (gateDomComplete()) {
      return;
    }
    var oldGate = document.getElementById('gate');
    if (oldGate && oldGate.parentNode) {
      oldGate.parentNode.removeChild(oldGate);
    }
    var holder = document.createElement('div');
    holder.innerHTML = '<div id="gate" class="gate" hidden>' +
      '<section id="gate-panel" class="gate-panel" role="dialog" aria-modal="true" aria-labelledby="gate-title">' +
      '<h1 id="gate-title" class="gate-title"></h1>' +
      '<p id="gate-intro" class="gate-intro"></p>' +
      '<div id="gate-system-zone" class="gate-system-zone">' +
      '<button id="gate-system" class="gate-primary gate-system-btn" type="button"></button>' +
      '<p id="gate-system-hint" class="gate-system-hint"></p>' +
      '<div id="gate-system-wait" class="gate-system-wait" hidden>' +
      '<p id="gate-system-wait-title" class="gate-system-wait-title"></p>' +
      '<p id="gate-system-code-label" class="gate-system-code-label"></p>' +
      '<div id="gate-system-code" class="gate-system-code" aria-live="polite"></div>' +
      '<p id="gate-system-wait-desc" class="gate-system-wait-desc"></p>' +
      '<p id="gate-system-countdown" class="gate-system-countdown"></p>' +
      '<button id="gate-system-cancel" class="gate-secondary" type="button"></button>' +
      '</div>' +
      '<p id="gate-system-error" class="gate-error gate-system-error" role="alert" hidden></p>' +
      '</div>' +
      '<div id="gate-pin-zone" class="gate-pin-zone">' +
      '<div class="gate-pin-row">' +
      '<input id="gate-pin-input" class="gate-pin-input" type="text" maxlength="4" autocomplete="off" ' +
      'autocapitalize="characters" spellcheck="false" inputmode="text">' +
      '<button id="gate-pin-submit" class="gate-secondary gate-pin-submit" type="button"></button>' +
      '</div>' +
      '<p id="gate-pin-hint" class="gate-pin-hint"></p>' +
      '<p id="gate-pin-error" class="gate-error gate-pin-error" role="alert" hidden></p>' +
      '</div>' +
      '<div id="gate-quiz-zone" class="gate-quiz-zone">' +
      '<p id="gate-or-quiz" class="gate-or-quiz"></p>' +
      '<p id="gate-question" class="gate-question"></p>' +
      '<p id="gate-hint" class="gate-hint" hidden></p>' +
      '<div id="gate-options" class="gate-options" role="group"></div>' +
      '<p id="gate-error" class="gate-error" role="alert" hidden></p>' +
      '<button id="gate-submit" class="gate-primary" type="button" disabled></button>' +
      '<div class="gate-divider" aria-hidden="true"></div>' +
      '<button id="gate-guest" class="gate-secondary" type="button"></button>' +
      '<p id="gate-guest-hint" class="gate-guest-hint"></p>' +
      '</div>' +
      '</section></div>';
    if (holder.firstChild) {
      document.body.appendChild(holder.firstChild);
    }
    if (!document.getElementById(GATE_FALLBACK_STYLE_ID)) {
      var style = document.createElement('style');
      style.id = GATE_FALLBACK_STYLE_ID;
      style.textContent = [
        '[hidden]{display:none!important}',
        '.gate{position:fixed;inset:0;z-index:80;display:flex;align-items:center;justify-content:center;',
        'padding:24px 20px;background:#000;color:#fff;overflow-y:auto;',
        'font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}',
        '.gate-panel{width:100%;max-width:420px;margin:auto;padding:24px 20px;border-radius:18px;',
        'background:#222;border:1px solid rgba(255,255,255,.14)}',
        '.gate-title{margin:0 0 6px;font-size:22px;color:#fff}',
        '.gate-intro{margin:0 0 16px;font-size:13px;line-height:1.5;color:rgba(255,255,255,.6)}',
        '.gate-system-zone{margin:0 0 4px}',
        '.gate-system-hint{margin:8px 0 0;font-size:12px;line-height:1.45;color:rgba(255,255,255,.5)}',
        '.gate-system-wait{padding:14px;border-radius:14px;border:1px solid rgba(255,255,255,.14);',
        'background:rgba(255,255,255,.06);margin-bottom:8px;text-align:center}',
        '.gate-system-wait-title{margin:0 0 8px;font-size:16px;font-weight:600;color:#fff}',
        '.gate-system-code-label{margin:0;font-size:12px;color:rgba(255,255,255,.6)}',
        '.gate-system-code{margin:4px 0 8px;font-size:32px;font-weight:700;letter-spacing:.18em;',
        'font-variant-numeric:tabular-nums;color:#fff}',
        '.gate-system-wait-desc{margin:0 0 6px;font-size:13px;line-height:1.5;color:rgba(255,255,255,.72)}',
        '.gate-system-countdown{margin:0 0 12px;font-size:12px;color:rgba(255,255,255,.55)}',
        '.gate-system-error{margin:10px 0 0}',
        '.gate-pin-zone{margin:12px 0 0}',
        '.gate-pin-row{display:flex;gap:8px;align-items:center}',
        '.gate-pin-input{flex:1;min-width:0;min-height:44px;padding:0 14px;border-radius:12px;',
        'border:1px solid rgba(255,255,255,.14);background:rgba(255,255,255,.06);color:#fff;',
        'font-size:18px;font-weight:600;letter-spacing:.16em;text-align:center;text-transform:uppercase;outline:none}',
        '.gate-pin-input:focus{border-color:#256A3C;box-shadow:inset 0 0 0 1px #256A3C}',
        '.gate-pin-input::placeholder{color:rgba(255,255,255,.45);font-size:12px;font-weight:400;letter-spacing:0}',
        '.gate-pin-input:disabled{opacity:.55}',
        '.gate-secondary.gate-pin-submit{width:auto;flex:none;padding:0 16px}',
        '.gate-secondary.gate-pin-submit:not(:disabled){background:#256A3C;border-color:#256A3C;color:#fff}',
        '.gate-secondary.gate-pin-submit:not(:disabled):hover,',
        '.gate-secondary.gate-pin-submit:not(:disabled):focus-visible{filter:brightness(1.08)}',
        '.gate-secondary.gate-pin-submit:not(:disabled):active{filter:brightness(.94)}',
        '.gate-pin-hint{margin:8px 0 0;font-size:12px;line-height:1.45;color:rgba(255,255,255,.5);text-align:left}',
        '.gate-error.gate-pin-error{margin:8px 0 0}',
        '.gate-quiz-zone{margin-top:4px}',
        '.gate-or-quiz{margin:0 0 8px;font-size:12px;color:rgba(255,255,255,.55);text-align:left}',
        '.gate-question{margin:0 0 6px;font-size:17px;font-weight:600;line-height:1.45;color:#fff}',
        '.gate-hint{margin:0 0 12px;font-size:12px;color:rgba(255,255,255,.6)}',
        '.gate-options{display:flex;flex-direction:column;gap:8px;margin:12px 0}',
        '.gate-option{display:flex;gap:10px;align-items:center;width:100%;min-height:46px;padding:10px 12px;',
        'border-radius:12px;border:1px solid rgba(255,255,255,.14);background:rgba(255,255,255,.06);',
        'color:#fff;text-align:left;font-size:14px}',
        '.gate-option.selected{border-color:#256A3C;background:rgba(37,106,60,.18)}',
        '.gate-mark{flex:none;width:18px;height:18px;border-radius:5px;border:1.5px solid rgba(255,255,255,.4)}',
        '.gate-option.single .gate-mark{border-radius:50%}',
        '.gate-option.selected .gate-mark{border-color:#256A3C;background:#256A3C}',
        '.gate-option-text{display:flex;flex-direction:column;gap:2px;min-width:0}',
        '.gate-option-label{font-size:14px;color:#fff;word-break:break-word}',
        '.gate-option-sub{font-size:12px;color:rgba(255,255,255,.6);word-break:break-word}',
        '.gate-error{margin:0 0 10px;font-size:12px;color:#E57373}',
        '.gate-primary,.gate-secondary{width:100%;min-height:44px;border-radius:12px;font-size:15px;font-weight:600}',
        '.gate-primary{border:none;background:#256A3C;color:#fff;margin-top:4px}',
        '.gate-primary:disabled,.gate-secondary:disabled,.gate-link:disabled{opacity:.45}',
        '.gate-divider{height:1px;margin:12px 0;background:rgba(255,255,255,.14)}',
        '.gate-secondary{border:1px solid rgba(255,255,255,.14);background:rgba(255,255,255,.06);color:#fff}',
        '.gate-guest-hint{margin:8px 0 0;font-size:12px;line-height:1.45;color:rgba(255,255,255,.5)}'
      ].join('');
      document.head.appendChild(style);
    }
  }

  function clearVersionReloadMark() {
    try {
      window.sessionStorage.removeItem(VERSION_RELOAD_KEY);
    } catch (err) {
      // 忽略存储不可用
    }
  }

  function checkWebVersionOnce() {
    fetch('/', { method: 'HEAD', cache: 'no-store' }).then(function (res) {
      var serverVersion = res.headers ? res.headers.get('X-NightSea-Web-Version') : '';
      if (!serverVersion || serverVersion === WEB_VERSION) {
        clearVersionReloadMark();
        return;
      }
      try {
        if (window.sessionStorage.getItem(VERSION_RELOAD_KEY) === '1') {
          return;
        }
        window.sessionStorage.setItem(VERSION_RELOAD_KEY, '1');
      } catch (err) {
        return;
      }
      window.location.reload();
    }).catch(function () {
      // 忽略版本探测失败，不影响拦截页
    });
  }

  function readJsonResponse(res) {
    return res.json().then(function (data) {
      return { ok: res.ok, status: res.status, data: data };
    }, function () {
      return { ok: false, status: res.status, data: null };
    });
  }

  function setGateError(message) {
    if (!message) {
      els.gateError.textContent = '';
      els.gateError.hidden = true;
      return;
    }
    els.gateError.textContent = message;
    els.gateError.hidden = false;
  }

  function setSystemError(message) {
    if (!els.gateSystemError) {
      return;
    }
    if (!message) {
      els.gateSystemError.textContent = '';
      els.gateSystemError.hidden = true;
      return;
    }
    els.gateSystemError.textContent = message;
    els.gateSystemError.hidden = false;
  }

  function stopSystemPollTimer() {
    if (state.systemPollTimer >= 0) {
      clearTimeout(state.systemPollTimer);
      state.systemPollTimer = -1;
    }
  }

  function stopSystemCountdownTimer() {
    if (state.systemCountdownTimer >= 0) {
      clearInterval(state.systemCountdownTimer);
      state.systemCountdownTimer = -1;
    }
  }

  function stopSystemWaitTimers() {
    stopSystemPollTimer();
    stopSystemCountdownTimer();
  }

  function stopSystemLockTicker() {
    if (state.systemLockTicker >= 0) {
      clearInterval(state.systemLockTicker);
      state.systemLockTicker = -1;
    }
  }

  function clearSystemLock() {
    stopSystemLockTicker();
    state.systemLocked = false;
    state.systemLockSec = 0;
  }

  function renderSystemButton() {
    if (!els.gateSystem) {
      return;
    }
    if (state.systemWaiting) {
      els.gateSystem.hidden = true;
      els.gateSystemHint.hidden = true;
      return;
    }
    els.gateSystem.hidden = false;
    els.gateSystemHint.hidden = false;
    els.gateSystem.disabled = state.systemStarting || state.systemLocked;
    els.gateSystem.textContent = state.systemStarting ? t('gateSystemStarting') : t('gateSystem');
  }

  function enterSystemWaitView() {
    if (els.gateIntro) {
      els.gateIntro.hidden = true;
    }
    if (els.gatePinZone) {
      els.gatePinZone.hidden = true;
    }
    if (els.gateSystemWait) {
      els.gateSystemWait.hidden = false;
    }
    if (els.gateQuizZone) {
      els.gateQuizZone.hidden = true;
    }
    renderSystemButton();
  }

  function exitSystemWaitView() {
    if (els.gateIntro) {
      els.gateIntro.hidden = false;
    }
    if (els.gatePinZone) {
      els.gatePinZone.hidden = false;
    }
    if (els.gateSystemWait) {
      els.gateSystemWait.hidden = true;
    }
    if (els.gateQuizZone) {
      els.gateQuizZone.hidden = false;
    }
    renderSystemButton();
    renderPinSubmit();
  }

  function resetSystemAuthUi() {
    state.systemSeq += 1;
    state.systemStarting = false;
    state.systemWaiting = false;
    state.systemRequestId = '';
    state.systemExpireAt = 0;
    stopSystemWaitTimers();
    clearSystemLock();
    exitSystemWaitView();
    setSystemError('');
  }

  function systemRemainingSec() {
    return Math.max(0, Math.ceil((state.systemExpireAt - Date.now()) / 1000));
  }

  function finishSystemWaitWithError(seq, message) {
    if (seq !== state.systemSeq) {
      return;
    }
    stopSystemWaitTimers();
    state.systemWaiting = false;
    state.systemRequestId = '';
    exitSystemWaitView();
    setSystemError(message);
  }

  function updateSystemCountdown() {
    if (!state.systemWaiting) {
      return;
    }
    var left = systemRemainingSec();
    if (els.gateSystemCountdown) {
      els.gateSystemCountdown.textContent = t('gateSystemCountdown', { sec: left });
    }
    if (left <= 0) {
      finishSystemWaitWithError(state.systemSeq, t('gateSystemExpired'));
    }
  }

  function startSystemRateLimit(sec) {
    var wait = parseInt(sec, 10);
    if (!isFinite(wait) || wait <= 0) {
      wait = 3;
    }
    clearSystemLock();
    state.systemLocked = true;
    state.systemLockSec = wait;
    setSystemError(t('gateSystemRateLimited', { sec: wait }));
    renderSystemButton();
    state.systemLockTicker = setInterval(function () {
      if (!state.gateOpen || !state.systemLocked) {
        stopSystemLockTicker();
        return;
      }
      state.systemLockSec -= 1;
      if (state.systemLockSec <= 0) {
        stopSystemLockTicker();
        state.systemLocked = false;
        state.systemLockSec = 0;
        setSystemError('');
        renderSystemButton();
        return;
      }
      setSystemError(t('gateSystemRateLimited', { sec: state.systemLockSec }));
    }, 1000);
  }

  function systemErrorText(status, error) {
    if (status === 'expired') {
      return t('gateSystemExpired');
    }
    if (status === 'canceled') {
      return t('gateSystemCanceled');
    }
    switch (error) {
      case 'denied':
        return t('gateSystemDenied');
      case 'canceled':
        return t('gateSystemCanceled');
      case 'timeout':
        return t('gateSystemTimeout');
      case 'not_enrolled':
        return t('gateSystemNotEnrolled');
      case 'unsupported':
        return t('gateSystemUnsupported');
      case 'locked':
        return t('gateSystemLocked');
      case 'busy':
        return t('gateSystemBusy');
      case 'pin_expired':
        return t('gateSystemPinExpired');
      default:
        return t('gateSystemFailed');
    }
  }

  function scheduleSystemPoll(seq) {
    if (seq !== state.systemSeq || !state.systemWaiting) {
      return;
    }
    state.systemPollTimer = setTimeout(function () {
      state.systemPollTimer = -1;
      if (seq !== state.systemSeq || !state.systemWaiting || !state.gateOpen) {
        return;
      }
      var id = state.systemRequestId;
      if (!id) {
        return;
      }
      fetch('/api/auth/system/status?id=' + encodeURIComponent(id), { cache: 'no-store' }).then(readJsonResponse).then(function (result) {
        if (seq !== state.systemSeq || !state.systemWaiting || !state.gateOpen) {
          return;
        }
        var data = result.data || {};
        if (result.ok && data.status === 'approved' && data.authed) {
          stopSystemWaitTimers();
          state.systemWaiting = false;
          state.systemRequestId = '';
          enterApp(data.role || 'member');
          return;
        }
        if (result.ok && data.status === 'pending') {
          scheduleSystemPoll(seq);
          return;
        }
        if (result.ok && data.status === 'verifying') {
          if (els.gateSystemWaitDesc) {
            els.gateSystemWaitDesc.textContent = t('gateSystemVerifying');
          }
          scheduleSystemPoll(seq);
          return;
        }
        if (result.ok && (data.status === 'denied' || data.status === 'canceled' || data.status === 'expired')) {
          finishSystemWaitWithError(seq, systemErrorText(data.status, data.error));
          return;
        }
        finishSystemWaitWithError(seq, t('gateSystemFailed'));
      }).catch(function () {
        if (seq !== state.systemSeq || !state.systemWaiting || !state.gateOpen) {
          return;
        }
        finishSystemWaitWithError(seq, t('gateSystemFailed'));
      });
    }, state.systemPollInterval || 1500);
  }

  function beginSystemWait(seq, data) {
    var ttl = parseInt(data.expiresInSec, 10);
    if (!isFinite(ttl) || ttl <= 0) {
      ttl = 120;
    }
    var pollInterval = parseInt(data.pollIntervalMs, 10);
    if (!isFinite(pollInterval) || pollInterval < 500) {
      pollInterval = 1500;
    }
    stopSystemWaitTimers();
    clearSystemLock();
    state.systemRequestId = data.requestId;
    state.systemWaiting = true;
    state.systemExpireAt = Date.now() + ttl * 1000;
    state.systemPollInterval = pollInterval;
    if (els.gateSystemWaitTitle) {
      els.gateSystemWaitTitle.textContent = t('gateSystemWaitingTitle');
    }
    if (els.gateSystemCodeLabel) {
      els.gateSystemCodeLabel.textContent = t('gateSystemCodeLabel');
    }
    els.gateSystemCode.textContent = data.code;
    els.gateSystemCode.setAttribute('aria-label', t('gateSystemCodeLabel') + ' ' + data.code);
    els.gateSystemWaitDesc.textContent = t('gateSystemWaiting');
    els.gateSystemCancel.textContent = t('gateSystemCancel');
    updateSystemCountdown();
    if (!state.systemWaiting) {
      return;
    }
    state.systemCountdownTimer = setInterval(updateSystemCountdown, 1000);
    enterSystemWaitView();
    scheduleSystemPoll(seq);
  }

  function startSystemAuth() {
    if (state.systemStarting || state.systemWaiting || state.systemLocked || !state.gateOpen) {
      return;
    }
    state.systemStarting = true;
    setSystemError('');
    renderSystemButton();
    state.systemSeq += 1;
    var seq = state.systemSeq;
    fetch('/api/auth/system/start', { method: 'POST', cache: 'no-store' }).then(readJsonResponse).then(function (result) {
      if (seq !== state.systemSeq || !state.gateOpen) {
        return;
      }
      state.systemStarting = false;
      renderSystemButton();
      var data = result.data || {};
      if (result.ok && data.ok && typeof data.requestId === 'string' && data.requestId &&
        typeof data.code === 'string' && data.code) {
        beginSystemWait(seq, data);
        return;
      }
      if (result.status === 429 || data.error === 'rate_limited') {
        startSystemRateLimit(data.retryAfterSec);
        return;
      }
      setSystemError(t('gateSystemStartFailed'));
    }).catch(function () {
      if (seq !== state.systemSeq || !state.gateOpen) {
        return;
      }
      state.systemStarting = false;
      renderSystemButton();
      setSystemError(t('gateSystemStartFailed'));
    });
  }

  function cancelSystemAuth() {
    var id = state.systemRequestId;
    state.systemSeq += 1;
    state.systemStarting = false;
    state.systemWaiting = false;
    state.systemRequestId = '';
    state.systemExpireAt = 0;
    stopSystemWaitTimers();
    exitSystemWaitView();
    setSystemError('');
    if (id) {
      fetch('/api/auth/system/cancel', {
        method: 'POST',
        cache: 'no-store',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ requestId: id })
      }).catch(function () {
        // 忽略取消失败：服务端请求会按 TTL 自动过期
      });
    }
  }

  function setPinError(message) {
    if (!els.gatePinError) {
      return;
    }
    if (!message) {
      els.gatePinError.textContent = '';
      els.gatePinError.hidden = true;
      return;
    }
    els.gatePinError.textContent = message;
    els.gatePinError.hidden = false;
  }

  function stopPinLockTicker() {
    if (state.pinLockTicker >= 0) {
      clearInterval(state.pinLockTicker);
      state.pinLockTicker = -1;
    }
  }

  function clearPinLock() {
    stopPinLockTicker();
    state.pinLocked = false;
    state.pinLockSec = 0;
  }

  function pinInputValue() {
    return els.gatePinInput && els.gatePinInput.value ? els.gatePinInput.value.trim() : '';
  }

  function renderPinSubmit() {
    if (!els.gatePinSubmit || !els.gatePinInput) {
      return;
    }
    var value = pinInputValue();
    var disabled = state.pinBusy || state.pinLocked;
    els.gatePinInput.disabled = disabled;
    els.gatePinSubmit.disabled = disabled || value.length !== 4;
    els.gatePinSubmit.textContent = state.pinBusy ? t('gatePinChecking') : t('gatePinSubmit');
  }

  function resetPinAuthUi() {
    state.pinBusy = false;
    clearPinLock();
    if (els.gatePinInput) {
      els.gatePinInput.value = '';
      els.gatePinInput.disabled = false;
    }
    setPinError('');
    renderPinSubmit();
  }

  function onPinInput() {
    if (!els.gatePinInput) {
      return;
    }
    var raw = els.gatePinInput.value || '';
    var cleaned = raw.replace(/[^0-9a-zA-Z]/g, '').slice(0, 4).toUpperCase();
    if (cleaned !== raw) {
      els.gatePinInput.value = cleaned;
    }
    setPinError('');
    renderPinSubmit();
  }

  function startPinRateLimit(sec) {
    var wait = parseInt(sec, 10);
    if (!isFinite(wait) || wait <= 0) {
      wait = 60;
    }
    clearPinLock();
    state.pinLocked = true;
    state.pinLockSec = wait;
    setPinError(t('gateRateLimited', { sec: wait }));
    renderPinSubmit();
    state.pinLockTicker = setInterval(function () {
      if (!state.gateOpen || !state.pinLocked) {
        stopPinLockTicker();
        return;
      }
      state.pinLockSec -= 1;
      if (state.pinLockSec <= 0) {
        stopPinLockTicker();
        state.pinLocked = false;
        state.pinLockSec = 0;
        setPinError('');
        renderPinSubmit();
        if (els.gatePinInput && els.gatePinInput.offsetParent !== null) {
          els.gatePinInput.focus();
        }
        return;
      }
      setPinError(t('gateRateLimited', { sec: state.pinLockSec }));
    }, 1000);
  }

  function submitPin() {
    if (!state.gateOpen || state.pinBusy || state.pinLocked) {
      return;
    }
    var pin = pinInputValue().toUpperCase();
    if (pin.length !== 4 || !/^[0-9A-Z]{4}$/.test(pin)) {
      setPinError(t('gatePinInvalid'));
      return;
    }
    state.pinBusy = true;
    setPinError('');
    renderPinSubmit();
    fetch('/api/auth/pin', {
      method: 'POST',
      cache: 'no-store',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ pin: pin })
    }).then(readJsonResponse).then(function (result) {
      var data = result.data || {};
      if (result.ok && data.ok && data.authed) {
        state.pinBusy = false;
        enterApp(data.role || 'member');
        return;
      }
      state.pinBusy = false;
      if (result.status === 429 || data.error === 'rate_limited') {
        startPinRateLimit(data.retryAfterSec);
        return;
      }
      if (data.error === 'pin_unavailable') {
        renderPinSubmit();
        setPinError(t('gatePinUnavailable'));
        return;
      }
      if (data.error === 'wrong_pin' || result.status === 400) {
        if (els.gatePinInput) {
          els.gatePinInput.value = '';
        }
        renderPinSubmit();
        setPinError(t('gatePinWrong'));
        if (els.gatePinInput && !state.pinLocked && els.gatePinInput.offsetParent !== null) {
          els.gatePinInput.focus();
        }
        return;
      }
      renderPinSubmit();
      setPinError(t('gateSystemFailed'));
    }).catch(function () {
      state.pinBusy = false;
      renderPinSubmit();
      setPinError(t('gateSystemFailed'));
    });
  }

  function showGate(messageKey) {
    stopGateLockTicker();
    state.gateLockSec = 0;
    state.gateOpen = true;
    state.authenticated = false;
    state.gateBusy = false;
    state.gateLocked = false;
    state.gateQuiz = null;
    state.gateSelected = [];
    resetSystemAuthUi();
    resetPinAuthUi();
    els.gate.hidden = false;
    els.gateTitle.textContent = t('appName');
    els.gateIntro.textContent = t('gateIntro');
    els.gateGuestHint.textContent = t('gateGuestHint');
    setGateError(messageKey ? t(messageKey) : '');
    loadQuiz();
  }

  function loadQuiz() {
    if (state.gateBusy) {
      return;
    }
    stopGateLockTicker();
    state.gateBusy = true;
    state.gateQuiz = null;
    state.gateSelected = [];
    renderGate();
    fetch('/api/auth/quiz', { method: 'POST', cache: 'no-store' }).then(readJsonResponse).then(function (result) {
      state.gateBusy = false;
      var data = result.data;
      if (result.ok && data && data.authed) {
        enterApp(data.role || 'member');
        return;
      }
      if (result.ok && data && data.quiz && typeof data.quiz.quizId === 'string' &&
        Array.isArray(data.quiz.options)) {
        state.gateQuiz = data.quiz;
        state.gateSelected = [];
        setGateError('');
        renderGate();
        return;
      }
      setGateError(t('gateOpenFailed'));
      renderGate();
    }).catch(function () {
      state.gateBusy = false;
      setGateError(t('gateOpenFailed'));
      renderGate();
    });
  }

  function renderGate() {
    var quiz = state.gateQuiz;
    var loading = state.gateBusy || !quiz;
    els.gateQuestion.textContent = loading ? t('gateLoading') : t('quiz_' + quiz.kind);
    els.gateHint.hidden = loading || !quiz.multi;
    els.gateHint.textContent = (!loading && quiz.multi) ? t('gateMultiHint') : '';
    els.gateOptions.innerHTML = '';
    if (!loading && Array.isArray(quiz.options)) {
      for (var i = 0; i < quiz.options.length; i++) {
        appendGateOption(quiz.options[i], !!quiz.multi);
      }
    }
    var count = state.gateSelected.length;
    var locked = !!state.gateLocked;
    var canSubmit = !state.gateBusy && !locked && !!quiz && (quiz.multi ? count >= 2 : count === 1);
    els.gateSubmit.disabled = !canSubmit;
    els.gateGuest.disabled = state.gateBusy;
  }

  function appendGateOption(option, multi) {
    var selected = state.gateSelected.indexOf(option.id) >= 0;
    var btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'gate-option' + (multi ? '' : ' single') + (selected ? ' selected' : '');
    btn.setAttribute('role', multi ? 'checkbox' : 'radio');
    btn.setAttribute('aria-checked', selected ? 'true' : 'false');
    btn.disabled = state.gateBusy || state.gateLocked;
    var mark = document.createElement('span');
    mark.className = 'gate-mark';
    mark.setAttribute('aria-hidden', 'true');
    var text = document.createElement('span');
    text.className = 'gate-option-text';
    var label = document.createElement('span');
    label.className = 'gate-option-label';
    label.textContent = option.label || t('unknownSong');
    text.appendChild(label);
    if (option.sub) {
      var sub = document.createElement('span');
      sub.className = 'gate-option-sub';
      sub.textContent = option.sub;
      text.appendChild(sub);
    }
    btn.appendChild(mark);
    btn.appendChild(text);
    btn.addEventListener('click', function () {
      toggleGateOption(option.id);
    });
    els.gateOptions.appendChild(btn);
  }

  function toggleGateOption(id) {
    var quiz = state.gateQuiz;
    if (!quiz || state.gateBusy || state.gateLocked) {
      return;
    }
    if (!quiz.multi) {
      state.gateSelected = [id];
    } else {
      var at = state.gateSelected.indexOf(id);
      if (at >= 0) {
        state.gateSelected.splice(at, 1);
      } else {
        state.gateSelected.push(id);
      }
    }
    setGateError('');
    renderGate();
  }

  function stopGateLockTicker() {
    if (state.gateLockTicker >= 0) {
      clearInterval(state.gateLockTicker);
      state.gateLockTicker = -1;
    }
  }

  function updateGateRateLimitMessage() {
    setGateError(t('gateRateLimited', { sec: state.gateLockSec }));
  }

  function handleGateRateLimited(sec) {
    var wait = parseInt(sec, 10);
    if (!isFinite(wait) || wait <= 0) {
      wait = 60;
    }
    stopGateLockTicker();
    state.gateBusy = false;
    state.gateLocked = true;
    state.gateSelected = [];
    state.gateLockSec = wait;
    updateGateRateLimitMessage();
    renderGate();
    state.gateLockTicker = setInterval(function () {
      if (!state.gateOpen || !state.gateLocked) {
        stopGateLockTicker();
        return;
      }
      state.gateLockSec -= 1;
      if (state.gateLockSec <= 0) {
        state.gateLockSec = 0;
        stopGateLockTicker();
        state.gateLocked = false;
        if (state.gateOpen) {
          setGateError('');
          state.gateBusy = false;
          loadQuiz();
        }
        return;
      }
      updateGateRateLimitMessage();
    }, 1000);
  }

  function submitGateAnswer() {
    var quiz = state.gateQuiz;
    if (!quiz || state.gateBusy || state.gateLocked) {
      return;
    }
    if (quiz.multi ? state.gateSelected.length < 2 : state.gateSelected.length !== 1) {
      return;
    }
    state.gateBusy = true;
    renderGate();
    fetch('/api/auth/answer', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ quizId: quiz.quizId, selected: state.gateSelected.slice() })
    }).then(readJsonResponse).then(function (result) {
      state.gateBusy = false;
      var data = result.data || {};
      if (result.ok && data.ok && data.authed) {
        enterApp(data.role || 'member');
        return;
      }
      if (result.status === 429 || data.error === 'rate_limited') {
        handleGateRateLimited(data.retryAfterSec);
        return;
      }
      if (data.error === 'wrong_answer') {
        setGateError(t('gateWrong'));
        loadQuiz();
        return;
      }
      if (data.error === 'quiz_expired') {
        setGateError(t('gateExpired'));
        loadQuiz();
        return;
      }
      setGateError(t('gateOpenFailed'));
      loadQuiz();
    }).catch(function () {
      state.gateBusy = false;
      setGateError(t('gateOpenFailed'));
      renderGate();
    });
  }

  function enterGuest() {
    if (state.gateBusy) {
      return;
    }
    state.gateBusy = true;
    renderGate();
    fetch('/api/auth/guest', { method: 'POST', cache: 'no-store' }).then(readJsonResponse).then(function (result) {
      state.gateBusy = false;
      var data = result.data || {};
      if (result.ok && data.ok && data.authed) {
        enterApp(data.role || 'guest');
        return;
      }
      setGateError(t('gateOpenFailed'));
      renderGate();
    }).catch(function () {
      state.gateBusy = false;
      setGateError(t('gateOpenFailed'));
      renderGate();
    });
  }

  function enterApp(role) {
    resetSystemAuthUi();
    resetPinAuthUi();
    state.authenticated = true;
    state.role = role || '';
    state.gateOpen = false;
    state.gateLocked = false;
    applyRoleUi();
    stopGateLockTicker();
    state.gateLockSec = 0;
    els.gate.hidden = true;
    if (!state.started) {
      state.started = true;
      startApp();
    } else {
      updatePollTimer();
      refreshLibrary(false);
    }
  }

  function handleAuthLost() {
    if (state.gateOpen) {
      return;
    }
    state.authenticated = false;
    state.rev = '';
    if (state.pollTimer >= 0) {
      clearInterval(state.pollTimer);
      state.pollTimer = -1;
    }
    try {
      if (els.audio) {
        els.audio.pause();
      }
    } catch (err) {
      // 忽略会话失效时暂停音频失败
    }
    showGate('gateSessionExpired');
  }

  function bindGateEvents() {
    els.gateSubmit.addEventListener('click', submitGateAnswer);
    els.gateGuest.addEventListener('click', enterGuest);
    if (els.gateSystem) {
      els.gateSystem.addEventListener('click', startSystemAuth);
    }
    if (els.gateSystemCancel) {
      els.gateSystemCancel.addEventListener('click', cancelSystemAuth);
    }
    if (els.gatePinSubmit) {
      els.gatePinSubmit.addEventListener('click', submitPin);
    }
    if (els.gatePinInput) {
      els.gatePinInput.addEventListener('input', onPinInput);
      els.gatePinInput.addEventListener('keydown', function (event) {
        if (event.key === 'Enter') {
          event.preventDefault();
          submitPin();
        }
      });
    }
  }

  function applyRoleUi() {
    var isGuest = state.role === 'guest';
    els.btnFav.hidden = isGuest;
    els.btnFav2.hidden = isGuest;
  }

  /* ---------------- 偏好恢复与启动 ---------------- */

  function restorePrefs() {
    var mode = readPersisted('mode');
    if (MODES.indexOf(mode) >= 0) {
      state.mode = mode;
    }
    var speed = parseFloat(readPersisted('speed'));
    if (SPEEDS.indexOf(speed) >= 0) {
      state.speed = speed;
    }
    state.showTranslation = readPersisted('showTranslation') !== 'false';
    state.showRomaji = readPersisted('showRomaji') !== 'false';
    state.savedCurrentId = readPersisted('currentId') || '';
    var pos = parseFloat(readPersisted('positionMs'));
    state.savedPositionMs = isFinite(pos) && pos > 0 ? pos : 0;
  }

  function renderAll() {
    renderNowPlaying();
    renderPlayButton();
    renderModeButton();
    renderSpeedButton();
    renderDots();
    renderLyrics();
    updateProgressUI();
  }

  function startApp() {
    applyLayoutMode(true);
    renderAll();
    updatePollTimer();
    refreshLibrary(false);
  }

  function init() {
    ensureGateDom();
    cacheEls();
    mqSbs = window.matchMedia('(min-width: 600px) and (min-height: 520px) and (orientation: landscape)');
    mqCompact = window.matchMedia('(max-height: 519.98px)');
    injectIcons();
    restorePrefs();
    applyStaticStrings();
    createSpeedTicks();
    initScrubbers();
    bindEvents();
    bindGateEvents();
    renderAll();
    // 每次进入网页都重新鉴权：不读取旧会话自动进入，始终先显示拦截页
    showGate('');
    checkWebVersionOnce();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
